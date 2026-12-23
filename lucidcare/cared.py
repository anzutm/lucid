#!/usr/bin/env python3
"""cared.py — JSON-lines backend daemon for LucidCare.

Streams real-time hardware, Hybrid GPU (Intel + NVIDIA), and system health
telemetry only while the LucidCare window is active.
"""

from __future__ import annotations

from collections import deque
import glob
import json
import os
import platform
import re
import shlex
import shutil
import subprocess
import sys
import threading
import time
from typing import Any

import app_memory
import apps as care_apps


EMIT_LOCK = threading.Lock()


def emit(obj: dict[str, Any]) -> None:
    line = json.dumps(obj, separators=(",", ":")) + "\n"
    with EMIT_LOCK:
        sys.stdout.write(line)
        sys.stdout.flush()


def read_text(path: str, default: str = "") -> str:
    try:
        with open(path, "r", encoding="utf-8", errors="ignore") as f:
            return f.read().strip()
    except OSError:
        return default


def read_int(path: str, default: int = 0) -> int:
    txt = read_text(path)
    try:
        return int(txt)
    except ValueError:
        return default


def run_cmd(args: list[str], timeout: float = 3.0) -> tuple[int, str, str]:
    try:
        proc = subprocess.run(
            args,
            capture_output=True,
            text=True,
            timeout=timeout,
            check=False,
        )
        return proc.returncode, proc.stdout, proc.stderr
    except (OSError, subprocess.TimeoutExpired) as exc:
        return -1, "", str(exc)


class TelemetryCollector:
    """Collects CPU, RAM, Zram, Disk, Power, Intel iGPU, and NVIDIA dGPU metrics."""

    def __init__(self) -> None:
        self._prev_cpu: tuple[int, int] | None = None
        self._cpu_model = self._detect_cpu_model()
        self._cpu_cores = os.cpu_count() or 1
        self._gpu_slowdown_c: float | None = None
        self._gpu_limit_probed = False
        self._nvidia_pci = self._find_pci_gpu("0x10de")
        self._intel_drm = self._find_intel_drm_card()
        self._has_nvidia_smi = shutil.which("nvidia-smi") is not None
        # Rolling 60-second history (30 samples @ 2s)
        self._hist_cpu_pct: deque[float] = deque(maxlen=30)
        self._hist_cpu_temp: deque[float | None] = deque(maxlen=30)
        self._hist_ram_pct: deque[float] = deque(maxlen=30)
        self._hist_gpu_temp: deque[float | None] = deque(maxlen=30)
        self._hist_gpu_watts: deque[float | None] = deque(maxlen=30)

    @staticmethod
    def _detect_cpu_model() -> str:
        for line in read_text("/proc/cpuinfo").splitlines():
            if line.startswith("model name"):
                _, val = line.split(":", 1)
                return val.strip().replace("(R)", "").replace("(TM)", "")
        return platform.processor() or "CPU"

    @staticmethod
    def _find_pci_gpu(vendor_hex: str) -> str | None:
        for dev in sorted(glob.glob("/sys/bus/pci/devices/*")):
            if read_text(os.path.join(dev, "vendor")).lower() != vendor_hex:
                continue
            cls = read_text(os.path.join(dev, "class")).lower()
            # 0x0300xx VGA, 0x0302xx 3D controller
            if cls.startswith("0x0300") or cls.startswith("0x0302"):
                return dev
        return None

    @staticmethod
    def _find_intel_drm_card() -> str | None:
        for card in sorted(glob.glob("/sys/class/drm/card[0-9]*")):
            if "-" in os.path.basename(card):
                continue
            vendor = read_text(os.path.join(card, "device/vendor")).lower()
            if vendor == "0x8086":
                return card
        return None

    def _cpu_usage_pct(self) -> float:
        line = read_text("/proc/stat").splitlines()[0]
        parts = [int(x) for x in line.split()[1:9]]
        idle = parts[3] + parts[4]
        total = sum(parts)
        if self._prev_cpu is None:
            self._prev_cpu = (idle, total)
            return 0.0
        prev_idle, prev_total = self._prev_cpu
        self._prev_cpu = (idle, total)
        dt = total - prev_total
        di = idle - prev_idle
        if dt <= 0:
            return 0.0
        return round(max(0.0, min(100.0, (1.0 - di / dt) * 100.0)), 1)

    @staticmethod
    def _cpu_freq_mhz() -> int:
        freqs = []
        for path in glob.glob("/sys/devices/system/cpu/cpu[0-9]*/cpufreq/scaling_cur_freq"):
            val = read_int(path, 0)
            if val > 0:
                freqs.append(val)
        if not freqs:
            return 0
        return int(round(sum(freqs) / len(freqs) / 1000.0))

    @staticmethod
    def _temps() -> dict[str, float | None]:
        cpu_temp: float | None = None
        cpu_limit: float | None = None
        nvme_temp: float | None = None
        wifi_temp: float | None = None

        for hwmon in sorted(glob.glob("/sys/class/hwmon/hwmon*")):
            name = read_text(os.path.join(hwmon, "name")).lower()
            t_raw = read_int(os.path.join(hwmon, "temp1_input"), -1)
            if t_raw <= 0:
                continue
            t_c = round(t_raw / 1000.0, 1)
            if name in ("coretemp", "k10temp", "zenpower") or (name == "acpitz" and cpu_temp is None):
                cpu_temp = t_c
                limit = read_int(os.path.join(hwmon, "temp1_max"), -1)
                if limit <= 0:
                    limit = read_int(os.path.join(hwmon, "temp1_crit"), -1)
                cpu_limit = limit / 1000 if limit > 0 else None
            elif name == "nvme" and nvme_temp is None:
                nvme_temp = t_c
            elif ("mt79" in name or "iwlwifi" in name) and wifi_temp is None:
                wifi_temp = t_c

        return {"cpu": cpu_temp, "cpuLimitC": cpu_limit, "nvme": nvme_temp, "wifi": wifi_temp}

    @staticmethod
    def _memory() -> dict[str, Any]:
        info: dict[str, int] = {}
        for line in read_text("/proc/meminfo").splitlines():
            if ":" not in line:
                continue
            k, v = line.split(":", 1)
            toks = v.strip().split()
            if toks:
                try:
                    info[k] = int(toks[0]) * 1024  # bytes
                except ValueError:
                    pass

        total = info.get("MemTotal", 0)
        avail = info.get("MemAvailable", 0)
        used = max(0, total - avail)
        swap_total = info.get("SwapTotal", 0)
        swap_free = info.get("SwapFree", 0)
        swap_used = max(0, swap_total - swap_free)

        zram = {"present": False, "diskBytes": 0, "dataBytes": 0, "comprBytes": 0, "algo": "", "ratio": 0.0}
        if shutil.which("zramctl"):
            rc, out, _ = run_cmd(
                ["zramctl", "--bytes", "--noheadings", "--output", "NAME,DISKSIZE,DATA,COMPR,ALGORITHM"],
                timeout=1.5,
            )
            if rc == 0 and out.strip():
                parts = out.strip().splitlines()[0].split()
                if len(parts) >= 5:
                    disk_b = int(parts[1])
                    data_b = int(parts[2])
                    compr_b = int(parts[3])
                    algo = parts[4]
                    ratio = round(data_b / compr_b, 2) if compr_b > 0 else 0.0
                    zram = {
                        "present": True,
                        "diskBytes": disk_b,
                        "dataBytes": data_b,
                        "comprBytes": compr_b,
                        "algo": algo,
                        "ratio": ratio,
                    }

        return {
            "totalBytes": total,
            "usedBytes": used,
            "availBytes": avail,
            "usedPct": round((used / total) * 100.0, 1) if total > 0 else 0.0,
            "swapTotalBytes": swap_total,
            "swapUsedBytes": swap_used,
            "zram": zram,
        }

    @staticmethod
    def _disk_root() -> dict[str, Any]:
        st = shutil.disk_usage("/")
        used_pct = round((st.used / st.total) * 100.0, 1) if st.total > 0 else 0.0
        return {
            "mount": "/",
            "totalBytes": st.total,
            "usedBytes": st.used,
            "freeBytes": st.free,
            "usedPct": used_pct,
        }

    @staticmethod
    def _power() -> dict[str, Any]:
        battery = None
        ac_online = False

        for ps in sorted(glob.glob("/sys/class/power_supply/*")):
            ptype = read_text(os.path.join(ps, "type"))
            if ptype == "Mains":
                if read_int(os.path.join(ps, "online"), 0) == 1:
                    ac_online = True
            elif ptype == "Battery":
                cap = read_int(os.path.join(ps, "capacity"), -1)
                status = read_text(os.path.join(ps, "status"), "Unknown")
                p_uw = read_int(os.path.join(ps, "power_now"), 0)
                if p_uw == 0:
                    v_uv = read_int(os.path.join(ps, "voltage_now"), 0)
                    c_ua = read_int(os.path.join(ps, "current_now"), 0)
                    if v_uv > 0 and c_ua > 0:
                        p_uw = int((v_uv * c_ua) / 1_000_000)
                watts = round(p_uw / 1_000_000.0, 1) if p_uw > 0 else None
                battery = {
                    "present": True,
                    "capacity": cap,
                    "status": status,
                    "watts": watts,
                }

        if battery is None:
            return {"batteryPresent": False, "acOnline": ac_online, "status": "AC Power" if ac_online else "Unknown", "capacity": -1, "watts": None}
        return {
            "batteryPresent": True,
            "acOnline": ac_online,
            "status": battery["status"],
            "capacity": battery["capacity"],
            "watts": battery["watts"],
        }

    def _intel_igpu(self) -> dict[str, Any]:
        if not self._intel_drm:
            return {"present": False}
        cur = read_int(os.path.join(self._intel_drm, "gt_cur_freq_mhz"), 0)
        mx = read_int(os.path.join(self._intel_drm, "gt_max_freq_mhz"), 0)
        # Try newer xe / i915 paths if needed
        if cur == 0:
            cur = read_int(os.path.join(self._intel_drm, "gt/gt0/rps_cur_freq_mhz"), 0)
        if mx == 0:
            mx = read_int(os.path.join(self._intel_drm, "gt/gt0/rps_max_freq_mhz"), 0)
        return {
            "present": True,
            "name": "Intel Iris Xe Graphics",
            "card": os.path.basename(self._intel_drm),
            "curMhz": cur,
            "maxMhz": mx,
            "freqPct": round((cur / mx) * 100.0, 1) if mx > 0 else 0.0,
        }

    def _nvidia_dgpu(self) -> dict[str, Any]:
        if not self._nvidia_pci:
            return {"present": False}

        runtime_status = read_text(os.path.join(self._nvidia_pci, "power/runtime_status"), "unknown")
        # Never call nvidia-smi when the GPU is suspended in D3cold — calling it would wake the GPU!
        if runtime_status == "suspended":
            return {
                "present": True,
                "runtimeStatus": "suspended",
                "awake": False,
                "name": "NVIDIA dGPU",
                "pstate": "D3cold",
                "watts": 0.0,
                "tempC": None,
                "utilPct": 0,
                "vramUsedMb": 0,
                "vramTotalMb": 0,
                "processes": [],
            }

        if not self._has_nvidia_smi:
            return {"present": True, "runtimeStatus": runtime_status, "awake": True, "error": "nvidia-smi not found", "processes": []}

        rc, out, _ = run_cmd(
            [
                "nvidia-smi",
                "--query-gpu=name,driver_version,pstate,temperature.gpu,power.draw,power.limit,utilization.gpu,memory.used,memory.total",
                "--format=csv,noheader,nounits",
            ],
            timeout=2.0,
        )
        if rc != 0 or not out.strip():
            return {"present": True, "runtimeStatus": runtime_status, "awake": False, "processes": []}

        cols = [c.strip() for c in out.strip().splitlines()[0].split(",")]
        if len(cols) < 9:
            return {"present": True, "runtimeStatus": runtime_status, "awake": False, "processes": []}

        def to_float(s: str) -> float | None:
            try:
                return round(float(s), 1)
            except ValueError:
                return None

        def to_int(s: str) -> int:
            try:
                return int(round(float(s)))
            except ValueError:
                return 0

        if not self._gpu_limit_probed:
            self._gpu_limit_probed = True
            rc, thermal, _ = run_cmd(["nvidia-smi", "-q", "-d", "TEMPERATURE"], timeout=2.0)
            if rc == 0:
                match = re.search(r"GPU Slowdown Temp\s*:\s*([0-9.]+) C", thermal)
                if match:
                    self._gpu_slowdown_c = float(match.group(1))

        # Collect processes using VRAM or GPU engine (both graphics & compute)
        proc_map: dict[int, dict[str, Any]] = {}

        rc_c, out_c, _ = run_cmd(
            ["nvidia-smi", "--query-compute-apps=pid,process_name,used_memory", "--format=csv,noheader,nounits"],
            timeout=1.5,
        )
        if rc_c == 0:
            for line in out_c.splitlines():
                parts = [p.strip() for p in line.split(",")]
                if len(parts) >= 3 and parts[0].isdigit():
                    pid = int(parts[0])
                    name = os.path.basename(parts[1]) or read_text(f"/proc/{pid}/comm", f"pid:{pid}")
                    proc_map[pid] = {
                        "pid": pid,
                        "name": name,
                        "type": "Compute",
                        "vramMb": to_int(parts[2]),
                        "smPct": 0,
                    }

        rc_p, out_p, _ = run_cmd(["nvidia-smi", "pmon", "-c", "1"], timeout=1.5)
        if rc_p == 0:
            for line in out_p.splitlines():
                s = line.strip()
                if not s or s.startswith("#"):
                    continue
                parts = s.split()
                if len(parts) < 10 or not parts[1].isdigit():
                    continue
                pid = int(parts[1])
                ptype_raw = parts[2]
                sm = to_int(parts[3]) if parts[3].isdigit() else 0
                comm = read_text(f"/proc/{pid}/comm") or parts[9]
                ptype = "Graphics" if ptype_raw == "G" else ("Compute" if ptype_raw == "C" else ptype_raw)
                if pid in proc_map:
                    proc_map[pid]["smPct"] = max(proc_map[pid]["smPct"], sm)
                    if ptype_raw == "G":
                        proc_map[pid]["type"] = "G+C"
                else:
                    proc_map[pid] = {
                        "pid": pid,
                        "name": comm,
                        "type": ptype,
                        "vramMb": 0,
                        "smPct": sm,
                    }

        processes = sorted(proc_map.values(), key=lambda x: (-x["vramMb"], -x["smPct"], x["name"]))

        return {
            "present": True,
            "runtimeStatus": runtime_status,
            "awake": True,
            "name": cols[0],
            "driver": cols[1],
            "pstate": cols[2],
            "tempC": to_float(cols[3]),
            "watts": to_float(cols[4]),
            "powerLimitW": to_float(cols[5]),
            "utilPct": to_float(cols[6]),
            "vramUsedMb": to_float(cols[7]),
            "vramTotalMb": to_float(cols[8]),
            "processes": processes,
        }

    def collect_telemetry(self) -> dict[str, Any]:
        temps = self._temps()
        uptime_sec = int(float(read_text("/proc/uptime", "0 0").split()[0]))
        load1, load5, load15 = os.getloadavg()
        cpu_pct = self._cpu_usage_pct()
        mem = self._memory()
        dgpu = self._nvidia_dgpu()

        self._hist_cpu_pct.append(cpu_pct)
        self._hist_cpu_temp.append(temps["cpu"])
        self._hist_ram_pct.append(mem["usedPct"])
        if dgpu.get("present"):
            self._hist_gpu_temp.append(dgpu.get("tempC") if dgpu.get("awake") else None)
            self._hist_gpu_watts.append(dgpu.get("watts") if dgpu.get("awake") else None)

        return {
            "ev": "telemetry",
            "ts": int(time.time()),
            "uptimeSec": uptime_sec,
            "loadAvg": [round(load1, 2), round(load5, 2), round(load15, 2)],
            "cpu": {
                "model": self._cpu_model,
                "cores": self._cpu_cores,
                "usagePct": cpu_pct,
                "freqMhz": self._cpu_freq_mhz(),
                "tempC": temps["cpu"],
            },
            "temps": temps,
            "memory": mem,
            "disk": self._disk_root(),
            "power": self._power(),
            "igpu": self._intel_igpu(),
            "dgpu": {**dgpu, "thermalLimitC": self._gpu_slowdown_c},
            "history": {
                "cpuPct": list(self._hist_cpu_pct),
                "cpuTemp": list(self._hist_cpu_temp),
                "ramPct": list(self._hist_ram_pct),
                "gpuTemp": list(self._hist_gpu_temp),
                "gpuWatts": list(self._hist_gpu_watts),
            },
        }

    @staticmethod
    def collect_health_summary() -> dict[str, Any]:
        # Failed systemd units (system + user)
        _, out_sys, _ = run_cmd(["systemctl", "--failed", "--no-legend", "--plain"], timeout=2.0)
        _, out_usr, _ = run_cmd(["systemctl", "--user", "--failed", "--no-legend", "--plain"], timeout=2.0)
        failed_sys = [l.split()[0] for l in out_sys.splitlines() if l.strip()]
        failed_usr = [l.split()[0] for l in out_usr.splitlines() if l.strip()]

        # .pacnew / .pacsave count in /etc
        pacnew_count = 0
        for root_dir, _, files in os.walk("/etc"):
            for fn in files:
                if fn.endswith(".pacnew") or fn.endswith(".pacsave"):
                    pacnew_count += 1

        # Scheduler state
        scx_state = read_text("/sys/kernel/sched_ext/state", "unavailable")
        scx_ops = read_text("/sys/kernel/sched_ext/root/ops", "") if scx_state == "enabled" else ""
        _, ananicy_out, _ = run_cmd(["systemctl", "is-active", "ananicy-cpp.service"], timeout=1.5)
        ananicy_active = ananicy_out.strip() == "active"

        # Limine-snapper-sync status
        _, limine_out, _ = run_cmd(["systemctl", "is-enabled", "limine-snapper-sync.service"], timeout=1.5)
        limine_enabled = limine_out.strip() == "enabled"

        # Orphan packages count
        _, orph_out, _ = run_cmd(["pacman", "-Qdtq"], timeout=2.0)
        orphan_count = len([l for l in orph_out.splitlines() if l.strip()])

        # Compute high-level health level
        failed_total = len(failed_sys) + len(failed_usr)
        issues: list[str] = []
        if failed_total > 0:
            issues.append(f"{failed_total} failed systemd units")
        if pacnew_count > 0:
            issues.append(f"{pacnew_count} .pacnew files need review")
        if orphan_count > 0:
            issues.append(f"{orphan_count} orphaned packages")

        if failed_total > 0:
            level = "critical"
        elif pacnew_count > 0 or orphan_count > 0:
            level = "attention"
        else:
            level = "healthy"

        return {
            "ev": "health",
            "ts": int(time.time()),
            "level": level,
            "issues": issues,
            "failedSystem": failed_sys,
            "failedUser": failed_usr,
            "failedCount": failed_total,
            "pacnewCount": pacnew_count,
            "orphanCount": orphan_count,
            "scheduler": {
                "scxState": scx_state,
                "scxOps": scx_ops,
                "ananicyActive": ananicy_active,
            },
            "limineSnapperEnabled": limine_enabled,
        }


class BtrfsManager:
    """Reads Btrfs allocation/subvolumes, Snapper configs/snapshots, and Limine sync state."""

    def __init__(self) -> None:
        self._cached_snapshots: dict[str, list[dict[str, Any]]] = {}
        self._has_snapper = shutil.which("snapper") is not None
        self._has_btrfs = shutil.which("btrfs") is not None
        self._has_limine_sync = shutil.which("limine-snapper-sync") is not None
        self._has_pkexec = shutil.which("pkexec") is not None

    @staticmethod
    def _parse_subvolumes() -> list[dict[str, str]]:
        rc, out, _ = run_cmd(["findmnt", "-J", "-t", "btrfs"], timeout=2.0)
        if rc != 0 or not out.strip():
            return []
        try:
            tree = json.loads(out)
        except json.JSONDecodeError:
            return []

        result: list[dict[str, str]] = []

        def walk(nodes: list[dict[str, Any]]) -> None:
            for n in nodes:
                src = n.get("source", "")
                m = re.search(r"\[(.+)\]$", src)
                subvol = m.group(1) if m else "/"
                device = src[: m.start()] if m else src
                opts = n.get("options", "")
                comp_m = re.search(r"compress=([^,]+)", opts)
                compress = comp_m.group(1) if comp_m else "none"
                result.append({
                    "target": n.get("target", ""),
                    "subvolume": subvol,
                    "device": device,
                    "compress": compress,
                    "ssd": "ssd" in opts.split(","),
                    "discard": "discard=async" in opts,
                })
                if n.get("children"):
                    walk(n["children"])

        walk(tree.get("filesystems", []))
        return result

    @staticmethod
    def _parse_btrfs_df() -> dict[str, Any]:
        st = shutil.disk_usage("/")
        alloc: dict[str, Any] = {
            "totalBytes": st.total,
            "usedBytes": st.used,
            "freeBytes": st.free,
            "usedPct": round((st.used / st.total) * 100.0, 1) if st.total > 0 else 0.0,
            "profiles": [],
        }
        rc, out, _ = run_cmd(["btrfs", "filesystem", "df", "/"], timeout=2.0)
        if rc != 0:
            return alloc

        for line in out.splitlines():
            # e.g. "Data, single: total=42.01GiB, used=36.67GiB"
            m = re.match(r"^([^:,]+),\s*([^:]+):\s*total=([^,]+),\s*used=(.+)$", line.strip())
            if m:
                alloc["profiles"].append({
                    "kind": m.group(1).strip(),
                    "profile": m.group(2).strip(),
                    "total": m.group(3).strip(),
                    "used": m.group(4).strip(),
                })
        return alloc

    @staticmethod
    def _unit_status(unit: str) -> dict[str, Any]:
        _, en_out, _ = run_cmd(["systemctl", "is-enabled", unit], timeout=1.5)
        _, ac_out, _ = run_cmd(["systemctl", "is-active", unit], timeout=1.5)
        en = en_out.strip() or "disabled"
        ac = ac_out.strip() or "inactive"
        return {
            "unit": unit,
            "enabled": en == "enabled",
            "enabledText": en,
            "active": ac == "active",
            "activeText": ac,
        }

    def _list_configs(self) -> list[dict[str, str]]:
        if not self._has_snapper:
            return []
        rc, out, _ = run_cmd(["snapper", "--jsonout", "list-configs"], timeout=2.0)
        if rc != 0 or not out.strip():
            return []
        try:
            data = json.loads(out)
            return data.get("configs", [])
        except json.JSONDecodeError:
            return []

    @staticmethod
    def _parse_snapper_json(raw: str, config: str) -> list[dict[str, Any]]:
        try:
            data = json.loads(raw)
        except json.JSONDecodeError:
            return []
        items = data.get(config, [])
        if not isinstance(items, list):
            # Fallback to first list value in object
            for v in data.values():
                if isinstance(v, list):
                    items = v
                    break
        snaps: list[dict[str, Any]] = []
        for s in items:
            num = int(s.get("number", 0))
            if num == 0:
                continue  # #0 is current active root, never deletable
            snaps.append({
                "number": num,
                "type": s.get("type", "single"),
                "preNumber": s.get("pre-number"),
                "date": s.get("date", ""),
                "user": s.get("user", "root"),
                "cleanup": s.get("cleanup", ""),
                "description": s.get("description", "") or "(no description)",
                "important": str((s.get("userdata") or {}).get("important", "")).lower() == "yes",
                "active": bool(s.get("active", False)),
                "default": bool(s.get("default", False)),
            })
        snaps.sort(key=lambda x: -x["number"])
        return snaps

    @staticmethod
    def _last_limine_sync() -> float | None:
        rc, out, _ = run_cmd([
            "journalctl", "-u", "limine-snapper-sync.service", "--no-pager",
            "--grep=^Updated: .*limine[.]conf$", "-n", "1", "-o", "json",
        ], timeout=2.0)
        if rc == 0 and out.strip():
            try:
                return int(json.loads(out.splitlines()[-1])["__REALTIME_TIMESTAMP"]) / 1_000_000
            except (TypeError, ValueError, KeyError):
                pass
        return None

    def snapshot_changes(self, config: str, pre: int, post: int) -> dict[str, Any]:
        cfg = self._validate_config(config)
        if not 0 < pre < post:
            return {"ok": False, "detail": "Invalid snapshot pair numbers"}
        rc, out, err = run_cmd(["snapper", "-c", cfg, "status", f"{pre}..{post}"], timeout=45.0)
        if rc != 0:
            return {"ok": False, "detail": (err or out).strip() or "Could not read snapshot changes"}
        lines = out.splitlines()
        return {"ok": True, "lines": lines[:2000], "count": len(lines)}

    def collect_overview(self, config: str = "root") -> dict[str, Any]:
        configs = self._list_configs()
        cfg_names = [c.get("config", "") for c in configs if c.get("config")]
        if config not in cfg_names and cfg_names:
            config = cfg_names[0]

        snapshots: list[dict[str, Any]] = []
        needs_auth = False
        snap_error = ""

        if self._has_snapper and config:
            rc, out, err = run_cmd(["snapper", "--jsonout", "-c", config, "list"], timeout=3.0)
            if rc == 0 and out.strip():
                snapshots = self._parse_snapper_json(out, config)
                self._cached_snapshots[config] = snapshots
            else:
                msg = (err or out).strip()
                if "No permissions" in msg or "Permission" in msg or rc != 0:
                    needs_auth = True
                    snapshots = self._cached_snapshots.get(config, [])
                else:
                    snap_error = msg

        services = {
            "limineSync": self._unit_status("limine-snapper-sync.service"),
            "timeline": self._unit_status("snapper-timeline.timer"),
            "cleanup": self._unit_status("snapper-cleanup.timer"),
            "boot": self._unit_status("snapper-boot.timer"),
        }

        return {
            "ev": "btrfs",
            "ts": int(time.time()),
            "hasSnapper": self._has_snapper,
            "hasBtrfs": self._has_btrfs,
            "hasLimineSync": self._has_limine_sync,
            "config": config,
            "configs": configs,
            "allocation": self._parse_btrfs_df(),
            "subvolumes": self._parse_subvolumes(),
            "services": services,
            "lastLimineSync": self._last_limine_sync(),
            "snapshots": snapshots,
            "needsAuth": needs_auth,
            "hasCachedSnapshots": len(snapshots) > 0 and needs_auth,
            "error": snap_error,
        }

    def _validate_config(self, config: str) -> str:
        if not re.match(r"^[A-Za-z0-9_.-]+$", config or ""):
            raise ValueError("Invalid Snapper configuration name")
        return config

    def list_snapshots_pkexec(self, config: str = "root") -> dict[str, Any]:
        cfg = self._validate_config(config)
        rc, out, err = run_cmd(["pkexec", "snapper", "--jsonout", "-c", cfg, "list"], timeout=60.0)
        if rc != 0:
            if rc in (126, 127):
                return {"ok": False, "error": "denied", "detail": "Authentication canceled"}
            return {"ok": False, "error": "snapper_failed", "detail": (err or out).strip() or f"exit {rc}"}
        snaps = self._parse_snapper_json(out, cfg)
        self._cached_snapshots[cfg] = snaps
        return {"ok": True, "snapshots": snaps, "count": len(snaps)}

    def grant_wheel_access(self, config: str = "root") -> dict[str, Any]:
        cfg = self._validate_config(config)
        rc, out, err = run_cmd(
            ["pkexec", "snapper", "-c", cfg, "set-config", "ALLOW_GROUPS=wheel", "SYNC_ACL=yes"],
            timeout=60.0,
        )
        if rc != 0:
            if rc in (126, 127):
                return {"ok": False, "error": "denied", "detail": "Authentication canceled"}
            return {"ok": False, "error": "grant_failed", "detail": (err or out).strip() or f"exit {rc}"}
        return {"ok": True}

    def create_snapshot(self, config: str, description: str, cleanup: str = "number", sync_limine: bool = True) -> dict[str, Any]:
        cfg = self._validate_config(config)
        desc = (description or "").strip()[:120]
        if not desc:
            return {"ok": False, "error": "invalid", "detail": "Enter a snapshot description"}
        if cleanup not in ("", "number", "timeline", "empty-pre-post"):
            cleanup = "number"

        cmd = ["pkexec", "snapper", "-c", cfg, "create", "--print-number", "--description", desc]
        if cleanup:
            cmd.extend(["--cleanup-algorithm", cleanup])

        rc, out, err = run_cmd(cmd, timeout=90.0)
        if rc != 0:
            if rc in (126, 127):
                return {"ok": False, "error": "denied", "detail": "Authentication canceled"}
            return {"ok": False, "error": "create_failed", "detail": (err or out).strip() or f"exit {rc}"}

        snap_num = out.strip().splitlines()[-1] if out.strip() else ""
        # Refresh cached list immediately (using unprivileged first; if still restricted, skip extra pkexec prompt)
        rc_l, out_l, _ = run_cmd(["snapper", "--jsonout", "-c", cfg, "list"], timeout=3.0)
        if rc_l == 0 and out_l.strip():
            self._cached_snapshots[cfg] = self._parse_snapper_json(out_l, cfg)
        elif snap_num.isdigit():
            # Optimistically prepend newly created snapshot when read access is still restricted
            prev = list(self._cached_snapshots.get(cfg, []))
            prev.insert(0, {
                "number": int(snap_num),
                "type": "single",
                "preNumber": None,
                "date": time.strftime("%Y-%m-%d %H:%M:%S"),
                "user": "root",
                "cleanup": cleanup,
                "description": desc,
                "important": False,
                "active": False,
                "default": False,
            })
            self._cached_snapshots[cfg] = prev

        return {"ok": True, "number": snap_num}

    def delete_snapshot(self, config: str, number: int, post: int | None = None) -> dict[str, Any]:
        cfg = self._validate_config(config)
        if not isinstance(number, int) or number <= 0:
            return {"ok": False, "error": "invalid", "detail": "Invalid snapshot number"}

        numbers = [number]
        if post is not None:
            cached = self._cached_snapshots.get(cfg, [])
            pre_snap = next((s for s in cached if s["number"] == number and s["type"] == "pre"), None)
            post_snap = next((s for s in cached if s["number"] == post and s["type"] == "post"), None)
            if (not pre_snap or not post_snap or str(post_snap["preNumber"]) != str(number)
                    or any(s["active"] or s["default"] for s in (pre_snap, post_snap))):
                return {"ok": False, "detail": "The snapshot pair has changed or is protected. Refresh the snapshot list."}
            numbers.append(post)

        deleted = []
        # Delete the post first so a second failure leaves the pre intact.
        for target in reversed(numbers):
            rc, out, err = run_cmd(["pkexec", "snapper", "-c", cfg, "delete", "--sync", str(target)], timeout=120.0)
            if rc != 0:
                detail = "Authentication canceled" if rc in (126, 127) else (err or out).strip() or f"exit {rc}"
                if deleted:
                    detail = f"Removed snapshot #{deleted[0]}. Could not remove #{target}: {detail}"
                return {"ok": False, "detail": detail, "deletedNumbers": deleted}
            deleted.append(target)
            if cfg in self._cached_snapshots:
                self._cached_snapshots[cfg] = [s for s in self._cached_snapshots[cfg] if s["number"] != target]
        return {"ok": True, "deleted": number, "deletedNumbers": deleted}

    def run_limine_sync(self) -> dict[str, Any]:
        if not self._has_limine_sync:
            return {"ok": False, "error": "missing", "detail": "limine-snapper-sync is not installed"}
        rc, out, err = run_cmd(["pkexec", "limine-snapper-sync"], timeout=90.0)
        if rc != 0:
            if rc in (126, 127):
                return {"ok": False, "error": "denied", "detail": "Authentication canceled"}
            return {"ok": False, "error": "sync_failed", "detail": (err or out).strip() or f"exit {rc}"}
        return {"ok": True, "output": (out or "").strip()[:240]}


class SystemManager:
    """Manages Systemd failed units, grouped journal errors, updates, orphans, .pacnew, and schedulers."""

    def __init__(self) -> None:
        self._updates_cache: dict[str, Any] = {
            "checked": False,
            "checking": False,
            "count": 0,
            "items": [],
            "error": "",
            "checkedAt": 0,
        }
        self._updates_lock = threading.Lock()
        self._terminal = self._detect_terminal()
        self._has_meld = shutil.which("meld") is not None
        self._has_checkupdates = shutil.which("checkupdates") is not None
        self._has_paru = shutil.which("paru") is not None
        self._has_scxctl = shutil.which("scxctl") is not None

    @staticmethod
    def _detect_terminal() -> str | None:
        for term in ("alacritty", "kitty", "foot", "ghostty", "konsole", "wezterm"):
            path = shutil.which(term)
            if path:
                return path
        return None

    def _spawn_terminal_cmd(self, title: str, shell_cmd: str) -> dict[str, Any]:
        if not self._terminal:
            return {"ok": False, "error": "missing_terminal", "detail": "No supported terminal emulator found (Alacritty, Kitty, or Konsole)"}
        tname = os.path.basename(self._terminal)
        wrapped = f'{shell_cmd}; echo ""; read -rp "Done. Press Enter to close..." _'
        if tname == "alacritty":
            cmd = [self._terminal, "--title", title, "-e", "bash", "-c", wrapped]
        elif tname == "kitty":
            cmd = [self._terminal, "--title", title, "bash", "-c", wrapped]
        elif tname == "konsole":
            cmd = [self._terminal, "-e", "bash", "-c", wrapped]
        else:
            cmd = [self._terminal, "-e", "bash", "-c", wrapped]
        try:
            subprocess.Popen(cmd, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, start_new_session=True)
            return {"ok": True, "terminal": tname}
        except OSError as exc:
            return {"ok": False, "error": "spawn_failed", "detail": str(exc)}

    @staticmethod
    def _failed_units(user: bool) -> list[dict[str, str]]:
        cmd = ["systemctl"] + (["--user"] if user else []) + ["--failed", "--no-legend", "--plain", "--no-pager"]
        rc, out, _ = run_cmd(cmd, timeout=2.0)
        if rc != 0:
            return []
        items: list[dict[str, str]] = []
        for line in out.splitlines():
            parts = line.strip().split(None, 4)
            if not parts:
                continue
            items.append({
                "unit": parts[0],
                "scope": "user" if user else "system",
                "sub": parts[3] if len(parts) > 3 else "failed",
                "description": parts[4] if len(parts) > 4 else "",
            })
        return items

    @staticmethod
    def _grouped_journal_errors() -> dict[str, Any]:
        rc, out, _ = run_cmd(["journalctl", "-b", "-p", "err", "-o", "json", "--no-pager", "-n", "1200"], timeout=3.0)
        if rc != 0:
            return {"available": False, "total": 0, "uniqueCount": 0, "groups": []}

        groups: dict[tuple[str, str], dict[str, Any]] = {}
        total = 0
        for line in out.splitlines():
            if not line.strip():
                continue
            try:
                rec = json.loads(line)
            except json.JSONDecodeError:
                continue
            msg = rec.get("MESSAGE", "")
            if isinstance(msg, list):
                msg = "".join(chr(b) for b in msg if isinstance(b, int))
            msg = str(msg).strip()
            if not msg:
                continue
            total += 1
            src = str(rec.get("SYSLOG_IDENTIFIER") or rec.get("_COMM") or "system")
            ts_us = int(rec.get("__REALTIME_TIMESTAMP", 0) or 0)
            ts_sec = ts_us / 1_000_000.0 if ts_us > 0 else 0.0

            # Normalize transient tokens/line numbers to collapse repeated noise
            norm = re.sub(r"\(\d{8}/[a-z0-9_-]+-\d+\)", "(acpi)", msg)
            norm = re.sub(r"0x[0-9a-fA-F]+", "0x...", norm)
            key = (src, norm)
            if key not in groups:
                groups[key] = {
                    "source": src,
                    "message": msg,
                    "count": 1,
                    "lastTs": ts_sec,
                    "isAcpi": "ACPI" in msg and ("AE_NOT_FOUND" in msg or "AE_ALREADY_EXISTS" in msg),
                }
            else:
                g = groups[key]
                g["count"] += 1
                if ts_sec >= g["lastTs"]:
                    g["lastTs"] = ts_sec
                    g["message"] = msg

        ordered = sorted(groups.values(), key=lambda x: (-x["count"], -x["lastTs"]))
        for g in ordered:
            g["lastSeen"] = time.strftime("%H:%M:%S", time.localtime(g["lastTs"])) if g["lastTs"] > 0 else ""
            g.pop("lastTs", None)

        return {"available": True, "total": total, "limitReached": len(out.splitlines()) >= 1200,
                "uniqueCount": len(groups), "groups": ordered}

    @staticmethod
    def _scan_pacnew() -> list[dict[str, Any]]:
        found: list[dict[str, Any]] = []
        for root_dir, _, files in os.walk("/etc"):
            for fn in files:
                if not (fn.endswith(".pacnew") or fn.endswith(".pacsave")):
                    continue
                full = os.path.join(root_dir, fn)
                kind = "pacnew" if fn.endswith(".pacnew") else "pacsave"
                target = full[: -len("." + kind)]
                target_exists = os.path.exists(target)
                try:
                    mtime = time.strftime("%Y-%m-%d %H:%M", time.localtime(os.path.getmtime(full)))
                except OSError:
                    mtime = ""

                added = 0
                removed = 0
                diff_readable = False
                if target_exists and os.access(full, os.R_OK) and os.access(target, os.R_OK):
                    rc, dout, _ = run_cmd(["diff", "-u", target, full], timeout=1.5)
                    if rc in (0, 1):
                        diff_readable = True
                        for dl in dout.splitlines():
                            if dl.startswith("+") and not dl.startswith("+++"):
                                added += 1
                            elif dl.startswith("-") and not dl.startswith("---"):
                                removed += 1

                found.append({
                    "path": full,
                    "target": target,
                    "name": os.path.basename(target),
                    "kind": kind,
                    "targetExists": target_exists,
                    "mtime": mtime,
                    "diffReadable": diff_readable,
                    "addedLines": added,
                    "removedLines": removed,
                })
        found.sort(key=lambda x: x["path"])
        return found

    @staticmethod
    def _validate_pacnew_path(path: str) -> str:
        norm = os.path.normpath(path or "")
        if not norm.startswith("/etc/"):
            raise ValueError("The path must be inside /etc/")
        if not (norm.endswith(".pacnew") or norm.endswith(".pacsave")):
            raise ValueError("Only .pacnew and .pacsave files are allowed")
        if not os.path.isfile(norm):
            raise ValueError("File not found")
        return norm

    def _scheduler_choices(self) -> list[str] | None:
        if not self._has_scxctl:
            return None
        rc, out, _ = run_cmd(["scxctl", "list"], timeout=2.0)
        match = re.search(r"supported schedulers:\s*(\[[^\n]*\])", out, re.I)
        if rc != 0 or not match:
            return None
        try:
            return list(dict.fromkeys(
                name for name in json.loads(match.group(1))
                if isinstance(name, str) and re.fullmatch(r"[a-z0-9_-]+", name)
            ))
        except (ValueError, TypeError):
            return None

    def _scheduler_controller(self) -> tuple[str, str]:
        rc, out, _ = run_cmd(["scxctl", "get"], timeout=2.0)
        if rc == 0:
            match = re.search(r"running\s+(\S+)(?:\s+in\s+(\S+)\s+mode)?", out, re.I)
            if match:
                return match[1].lower(), (match[2] or "auto").lower()
        return "", ""

    def collect_overview(self) -> dict[str, Any]:
        failed_sys = self._failed_units(user=False)
        failed_usr = self._failed_units(user=True)
        _, orph_out, _ = run_cmd(["pacman", "-Qdtq"], timeout=2.0)
        orphans = [l.strip() for l in orph_out.splitlines() if l.strip()]

        scx_state = read_text("/sys/kernel/sched_ext/state", "unavailable")
        scx_ops = read_text("/sys/kernel/sched_ext/root/ops", "") if scx_state == "enabled" else ""
        scx_active_name, scx_active_mode = self._scheduler_controller() if self._has_scxctl else ("", "")
        scheduler_choices = self._scheduler_choices()
        modes = []
        if scx_active_name and scheduler_choices and scx_active_name in scheduler_choices:
            rc, out, _ = run_cmd(["scxctl", "modes", "--sched", scx_active_name], timeout=2.0)
            match = re.search(r"modes configured for [^:\n]+:\s*\[([^\]]*)\]", out, re.I)
            if rc == 0 and match:
                modes = [name.strip().lower() for name in match[1].split(",") if name.strip()]
        _, scx_ldr_out, _ = run_cmd(["systemctl", "is-enabled", "scx_loader.service"], timeout=1.5)

        with self._updates_lock:
            updates_snap = dict(self._updates_cache)

        return {
            "ev": "system",
            "ts": int(time.time()),
            "failedUnits": failed_sys + failed_usr,
            "failedSystemCount": len(failed_sys),
            "failedUserCount": len(failed_usr),
            "journal": self._grouped_journal_errors(),
            "pacnew": self._scan_pacnew(),
            "orphans": orphans,
            "updates": updates_snap,
            "scheduler": {
                "scxState": scx_state,
                "scxOps": scx_ops,
                "scxName": scx_active_name,
                "scxMode": scx_active_mode,
                "scxLoaderEnabled": scx_ldr_out.strip() == "enabled",
                "choices": scheduler_choices,
                "modes": modes,
                "managed": scx_state == "enabled" and bool(scx_active_name),
                "hasScxctl": self._has_scxctl,
            },
            "tools": {
                "hasMeld": self._has_meld,
                "hasCheckupdates": self._has_checkupdates,
                "hasParu": self._has_paru,
                "terminal": os.path.basename(self._terminal) if self._terminal else "",
            },
        }

    def set_scheduler(self, sched: str, mode: str = "auto") -> dict[str, Any]:
        if not self._has_scxctl:
            return {"ok": False, "error": "missing", "detail": "scxctl is not installed"}
        sched = (sched or "").strip().lower()
        mode = (mode or "auto").strip().lower()
        allowed_scheds = {"none", "default", "eevdf_default", *(self._scheduler_choices() or [])}
        allowed_modes = {"auto", "gaming", "lowlatency", "powersave", "server"}
        if sched not in allowed_scheds:
            return {"ok": False, "error": "invalid", "detail": f"Unknown scheduler: {sched}"}
        if mode not in allowed_modes:
            mode = "auto"

        state = read_text("/sys/kernel/sched_ext/state", "unavailable")
        if state not in {"enabled", "disabled"}:
            return {"ok": False, "detail": "Kernel scheduler status unavailable"}
        if state == "enabled" and not self._scheduler_controller()[0]:
            return {"ok": False, "detail": "The active scheduler is managed outside scx_loader"}

        if sched in ("none", "default", "eevdf_default"):
            if state == "disabled":
                return {"ok": True, "sched": "default", "mode": ""}
            command = ["scxctl", "stop"]
        else:
            command = ["scxctl", "switch" if state == "enabled" else "start",
                       "--sched", sched, "--mode", mode]

        rc, out, err = run_cmd(command, timeout=60.0)
        if rc != 0:
            msg = (err or out).strip()
            if any(reason in msg.lower() for reason in ("denied", "not authorized", "dismissed")):
                return {"ok": False, "error": "denied", "detail": "Administrator authentication was canceled or denied"}
            return {"ok": False, "error": "scx_failed", "detail": msg or f"exit {rc}"}
        return {"ok": True, "sched": sched, "mode": mode}

    def check_updates(self) -> dict[str, Any]:
        if not self._has_checkupdates:
            return {"ok": False, "error": "missing", "detail": "checkupdates is not installed. Install pacman-contrib."}

        with self._updates_lock:
            if self._updates_cache["checking"]:
                return {"ok": True, "alreadyChecking": True}
            self._updates_cache["checking"] = True
            self._updates_cache["error"] = ""

        rc, out, err = run_cmd(["checkupdates", "--nocolor"], timeout=60.0)
        items: list[dict[str, str]] = []
        error = ""
        # checkupdates exits 2 when no updates are available, 0 when updates exist
        if rc in (0, 2):
            for line in out.splitlines():
                m = re.match(r"^(\S+)\s+(\S+)\s+->\s+(\S+)$", line.strip())
                if m:
                    items.append({"name": m.group(1), "oldVer": m.group(2), "newVer": m.group(3)})
        else:
            error = (err or out).strip() or f"checkupdates failed (exit {rc})"

        with self._updates_lock:
            self._updates_cache = {
                "checked": True,
                "checking": False,
                "count": len(items),
                "items": items,
                "error": error,
                "checkedAt": int(time.time()),
            }

        if error:
            return {"ok": False, "error": "checkupdates_failed", "detail": error}
        return {"ok": True, "count": len(items)}

    def restart_unit(self, unit: str, scope: str) -> dict[str, Any]:
        if not re.match(r"^[A-Za-z0-9@._:-]+$", unit or ""):
            return {"ok": False, "error": "invalid", "detail": "Invalid systemd unit name"}
        if scope == "user":
            rc, out, err = run_cmd(["systemctl", "--user", "restart", unit], timeout=15.0)
        else:
            rc, out, err = run_cmd(["pkexec", "systemctl", "restart", unit], timeout=60.0)
        if rc != 0:
            if rc in (126, 127):
                return {"ok": False, "error": "denied", "detail": "Authentication canceled"}
            return {"ok": False, "error": "restart_failed", "detail": (err or out).strip() or f"exit {rc}"}
        return {"ok": True, "unit": unit}

    def view_pacnew_diff(self, path: str) -> dict[str, Any]:
        norm = self._validate_pacnew_path(path)
        kind = "pacnew" if norm.endswith(".pacnew") else "pacsave"
        target = norm[: -len("." + kind)]
        if not self._has_meld:
            return {"ok": False, "error": "missing_meld", "detail": "Meld is not installed"}
        args = ["meld", target, norm] if os.path.exists(target) else ["meld", norm]
        try:
            subprocess.Popen(args, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, start_new_session=True)
            return {"ok": True}
        except OSError as exc:
            return {"ok": False, "error": "spawn_failed", "detail": str(exc)}

    def merge_pacnew_terminal(self, path: str = "") -> dict[str, Any]:
        if path:
            norm = self._validate_pacnew_path(path)
            kind = "pacnew" if norm.endswith(".pacnew") else "pacsave"
            target = norm[: -len("." + kind)]
            q_target = shlex.quote(target)
            q_norm = shlex.quote(norm)
            if self._has_meld:
                cmd = f"sudo -E meld {q_target} {q_norm}"
            else:
                cmd = f"sudo vimdiff {q_target} {q_norm}"
            return self._spawn_terminal_cmd(f"Merge {os.path.basename(norm)}", cmd)
        diffprog = "meld" if self._has_meld else "diff"
        return self._spawn_terminal_cmd("Pacdiff Resolver", f"sudo -E DIFFPROG={diffprog} pacdiff")

    def delete_pacnew(self, path: str) -> dict[str, Any]:
        norm = self._validate_pacnew_path(path)
        rc, out, err = run_cmd(["pkexec", "rm", "-f", norm], timeout=60.0)
        if rc != 0:
            if rc in (126, 127):
                return {"ok": False, "error": "denied", "detail": "Authentication canceled"}
            return {"ok": False, "error": "delete_failed", "detail": (err or out).strip() or f"exit {rc}"}
        return {"ok": True, "deleted": norm}

    def launch_update_terminal(self, use_aur: bool = False) -> dict[str, Any]:
        if use_aur and self._has_paru:
            return self._spawn_terminal_cmd("CachyOS System Update (paru)", "paru -Syu")
        return self._spawn_terminal_cmd("CachyOS System Update (pacman)", "sudo pacman -Syu")

    def remove_orphans(self) -> dict[str, Any]:
        _, orph_out, _ = run_cmd(["pacman", "-Qdtq"], timeout=2.0)
        orphans = [l.strip() for l in orph_out.splitlines() if l.strip()]
        if not orphans:
            return {"ok": True, "removed": 0}
        rc, out, err = run_cmd(["pkexec", "pacman", "-Rns", "--noconfirm"] + orphans, timeout=120.0)
        if rc != 0:
            if rc in (126, 127):
                return {"ok": False, "error": "denied", "detail": "Authentication canceled"}
            return {"ok": False, "error": "orphan_failed", "detail": (err or out).strip() or f"exit {rc}"}
        return {"ok": True, "removed": len(orphans)}


class CleanerManager:
    """Scans safe cleanup targets, estimates reclaimable space, and executes confirmed cleanups."""

    LUCID_REGEN_DIRS = ("wallpaper-fit", "wallpaper-thumbs", "live-frames", "art")

    def __init__(self) -> None:
        self._home = os.path.expanduser("~")
        self._has_paccache = shutil.which("paccache") is not None
        self._has_xdg_open = shutil.which("xdg-open") is not None

    @staticmethod
    def _path_size(path: str) -> int | None:
        try:
            if os.path.isfile(path) or os.path.islink(path):
                return os.lstat(path).st_size
            total = 0
            stack = [path]
            while stack:
                with os.scandir(stack.pop()) as entries:
                    for entry in entries:
                        if entry.is_symlink() or entry.is_file(follow_symlinks=False):
                            total += entry.stat(follow_symlinks=False).st_size
                        elif entry.is_dir(follow_symlinks=False):
                            stack.append(entry.path)
            return total
        except FileNotFoundError:
            return 0 if not os.path.lexists(path) else None
        except OSError:
            return None

    @staticmethod
    def _parse_human_size(text: str) -> int:
        m = re.search(r"([0-9]+(?:\.[0-9]+)?)\s*([KMGTP]?i?B|[KMGTP])\b", text, re.IGNORECASE)
        if not m:
            return 0
        val = float(m.group(1))
        unit = m.group(2).upper().rstrip("B").rstrip("I")
        mult = {"": 1, "K": 1024, "M": 1024**2, "G": 1024**3, "T": 1024**4, "P": 1024**5}.get(unit, 1)
        return int(val * mult)

    def _find_backup_clutter(self) -> list[str]:
        patterns = [
            os.path.join(self._home, ".config", "*.backup-*"),
            os.path.join(self._home, ".config", "*.bak*"),
            os.path.join(self._home, ".config", "hypr", "*.bak*"),
            os.path.join(self._home, ".bashrc.backup-*"),
            os.path.join(self._home, ".zshrc.backup-*"),
        ]
        paths: list[str] = []
        seen: set[str] = set()
        for pat in patterns:
            for p in sorted(glob.glob(pat)):
                norm = os.path.normpath(p)
                if norm not in seen and norm.startswith(self._home + os.sep):
                    seen.add(norm)
                    paths.append(norm)
        return paths

    def _scan_pacman_cache(self) -> dict[str, Any]:
        pkg_dir = "/var/cache/pacman/pkg"
        total_b = self._path_size(pkg_dir)
        reclaim_b = None
        candidates = None
        if self._has_paccache:
            rc, out, _ = run_cmd(["env", "LC_ALL=C", "paccache", "-dk2"], timeout=5.0)
            if rc == 0:
                if "no candidate packages" in out:
                    candidates, reclaim_b = 0, 0
                else:
                    count = re.search(r"(\d+)\s+candidates?", out)
                    saved = re.search(r"disk space saved:\s*([^)]+)\)", out)
                    if count:
                        candidates = int(count.group(1))
                    if saved:
                        reclaim_b = self._parse_human_size(saved.group(1))
        return {
            "id": "pacman_cache", "title": "Pacman package cache",
            "subtitle": "Keep the two most recent versions of each package",
            "icon": "inventory_2", "needsRoot": True, "bytes": total_b,
            "reclaimableBytes": reclaim_b, "count": candidates, "risk": "safe",
            "canClean": bool(candidates and candidates > 0),
            "details": [pkg_dir, "paccache -rk2"],
        }

    def _scan_paru_cache(self) -> dict[str, Any]:
        clone_dir = os.path.join(self._home, ".cache", "paru", "clone")
        entries = []
        total_b = 0
        if os.path.isdir(clone_dir):
            for name in sorted(os.listdir(clone_dir)):
                full = os.path.join(clone_dir, name)
                sz = self._path_size(full)
                total_b = total_b + sz if total_b is not None and sz is not None else None
                entries.append(f"paru/clone/{name}")
        return {
            "id": "paru_cache",
            "title": "AUR build cache (paru)",
            "subtitle": "Cached source copies and build files can be recreated",
            "icon": "build",
            "needsRoot": False,
            "bytes": total_b,
            "reclaimableBytes": total_b,
            "count": len(entries),
            "risk": "safe",
            "details": entries,
        }

    def _scan_journal(self) -> dict[str, Any]:
        rc, out, _ = run_cmd(["journalctl", "--disk-usage"], timeout=3.0)
        total_b = self._parse_human_size(out) if rc == 0 else 0
        return {
            "id": "journal_logs", "title": "System logs",
            "subtitle": "Remove archived logs older than 14 days",
            "icon": "description", "needsRoot": True,
            "bytes": total_b if rc == 0 and out.strip() else None,
            "reclaimableBytes": None, "count": None, "risk": "safe",
            "canClean": rc == 0 and total_b > 0,
            "details": ["journalctl --vacuum-time=14d"],
        }

    def _scan_lucid_cache(self) -> dict[str, Any]:
        base = os.path.join(self._home, ".cache", "lucid")
        total_b = self._path_size(base)
        reclaim_b = 0
        details: list[str] = []
        for sub in self.LUCID_REGEN_DIRS:
            full = os.path.join(base, sub)
            if os.path.isdir(full):
                sz = self._path_size(full)
                if sz is None or sz > 0:
                    reclaim_b = reclaim_b + sz if reclaim_b is not None and sz is not None else None
                    details.append(f"~/.cache/lucid/{sub}")
        return {
            "id": "lucid_cache",
            "title": "Lucid image cache",
            "subtitle": "Remove cached images that can be recreated",
            "icon": "photo_library",
            "needsRoot": False,
            "bytes": total_b,
            "reclaimableBytes": reclaim_b,
            "count": len(details),
            "risk": "safe",
            "details": details,
        }

    def _scan_config_backups(self) -> dict[str, Any]:
        paths = self._find_backup_clutter()
        total_b = 0
        details: list[str] = []
        for p in paths:
            sz = self._path_size(p)
            total_b = total_b + sz if total_b is not None and sz is not None else None
            rel = p.replace(self._home, "~", 1)
            details.append(rel)
        return {
            "id": "config_backups",
            "title": "Old configuration backups",
            "subtitle": "Review each backup before removing it",
            "icon": "history",
            "needsRoot": False,
            "bytes": total_b,
            "reclaimableBytes": total_b,
            "count": len(paths),
            "risk": "review",
            "details": details,
        }

    def _scan_trash(self) -> dict[str, Any]:
        trash_files = os.path.join(self._home, ".local", "share", "Trash", "files")
        total_b = self._path_size(trash_files)
        count = 0
        if os.path.isdir(trash_files):
            try:
                count = len(os.listdir(trash_files))
            except OSError:
                count = 0
        return {
            "id": "trash",
            "title": "Trash",
            "subtitle": "Permanently delete files in Trash",
            "icon": "delete_sweep",
            "needsRoot": False,
            "bytes": total_b,
            "reclaimableBytes": total_b,
            "count": count,
            "risk": "review",
            "details": [trash_files, os.path.join(os.path.dirname(trash_files), "info")] if count > 0 else [],
        }

    def _top_home_dirs(self) -> list[dict[str, Any]]:
        candidates: list[str] = []
        try:
            for entry in os.scandir(self._home):
                if entry.is_dir(follow_symlinks=False):
                    candidates.append(entry.path)
        except OSError:
            return []

        if not candidates:
            return []

        # Fast single du invocation for immediate subdirectories of $HOME
        rc, out, _ = run_cmd(["du", "-sb", "--"] + candidates, timeout=6.0)
        rows: list[tuple[int, str]] = []
        if out:
            for line in out.splitlines():
                parts = line.split("\t", 1)
                if len(parts) == 2 and parts[0].isdigit():
                    rows.append((int(parts[0]), parts[1]))
        rows.sort(key=lambda x: -x[0])
        top = rows[:8]
        total_home = sum(b for b, _ in rows) or 1
        return [
            {
                "name": os.path.basename(p),
                "path": p,
                "bytes": b,
                "pct": round((b / total_home) * 100.0, 1),
            }
            for b, p in top
            if b > 0
        ]

    def collect_overview(self) -> dict[str, Any]:
        st = shutil.disk_usage("/")
        items = [
            self._scan_pacman_cache(),
            self._scan_lucid_cache(),
            self._scan_config_backups(),
            self._scan_journal(),
            self._scan_paru_cache(),
            self._scan_trash(),
        ]
        reclaim_total = sum(i["reclaimableBytes"] or 0 for i in items)
        reclaim_partial = any(i["reclaimableBytes"] is None for i in items)
        return {
            "ev": "cleaner",
            "ts": int(time.time()),
            "disk": {
                "totalBytes": st.total,
                "usedBytes": st.used,
                "freeBytes": st.free,
                "usedPct": round((st.used / st.total) * 100.0, 1) if st.total > 0 else 0.0,
            },
            "items": items,
            "totalReclaimableBytes": reclaim_total,
            "reclaimablePartial": reclaim_partial,
            "topHomeDirs": self._top_home_dirs(),
        }

    @staticmethod
    def _clear_dir_contents(dir_path: str) -> list[str]:
        errors = []
        if os.path.islink(dir_path):
            return [f"Folder is a symbolic link: {dir_path}"]
        try:
            with os.scandir(dir_path) as entries:
                for entry in entries:
                    try:
                        if entry.is_dir(follow_symlinks=False):
                            shutil.rmtree(entry.path)
                        else:
                            os.unlink(entry.path)
                    except OSError as exc:
                        errors.append(str(exc))
        except FileNotFoundError:
            pass
        except OSError as exc:
            errors.append(str(exc))
        return errors

    def clean_items(self, ids: list[str], expected_backups: list[str] | None = None) -> dict[str, Any]:
        allowed = {"pacman_cache", "paru_cache", "journal_logs", "lucid_cache", "config_backups", "trash"}
        chosen = list(dict.fromkeys(i for i in ids if i in allowed))
        if not chosen:
            return {"ok": False, "detail": "Select at least one category to clean"}

        local_dirs = {
            "lucid_cache": [os.path.join(self._home, ".cache", "lucid", sub) for sub in self.LUCID_REGEN_DIRS],
            "paru_cache": [os.path.join(self._home, ".cache", "paru", "clone")],
            "trash": [os.path.join(self._home, ".local", "share", "Trash", sub) for sub in ("files", "info")],
        }
        backups = self._find_backup_clutter() if "config_backups" in chosen else []
        if "config_backups" in chosen:
            current = [p.replace(self._home, "~", 1) for p in backups]
            if current != expected_backups:
                detail = "The backup list has changed. Refresh and review the files again."
                return {"ok": False, "detail": detail, "results": [
                    {"id": key, "ok": False, "detail": detail if key == "config_backups" else "Not run"}
                    for key in chosen
                ]}

        root_paths = {
            "pacman_cache": ["/var/cache/pacman/pkg"],
            "journal_logs": ["/var/log/journal", "/run/log/journal"],
        }
        probe_dirs = {}
        probe_failed = False
        for key in chosen:
            paths = backups if key == "config_backups" else local_dirs.get(key, root_paths.get(key, []))
            for path in paths:
                # Measure on a directory that survives cleanup, once per filesystem.
                probe = os.path.dirname(path) if key == "config_backups" else path
                while probe != "/" and not os.path.isdir(probe):
                    probe = os.path.dirname(probe)
                try:
                    device = os.stat(probe).st_dev
                    if device not in probe_dirs:
                        probe_dirs[device] = (probe, shutil.disk_usage(probe).free)
                except OSError:
                    probe_failed = True

        outcomes: dict[str, list[str]] = {}
        root_tasks = []
        if "pacman_cache" in chosen:
            if self._has_paccache:
                root_tasks.append(("pacman_cache", "paccache -rk2"))
            else:
                outcomes["pacman_cache"] = ["paccache is unavailable"]
        if "journal_logs" in chosen:
            root_tasks.append(("journal_logs", "journalctl --vacuum-time=14d"))

        if root_tasks:
            # All commands and marker names come from the fixed list above.
            script = "\n".join(f'{cmd} 1>&2; printf "LUCID_CLEAN {key} %s\\n" "$?"'
                               for key, cmd in root_tasks)
            rc, out, err = run_cmd(["pkexec", "sh", "-c", script], timeout=120.0)
            codes = dict(re.findall(r"^LUCID_CLEAN (\w+) (\d+)$", out, re.M))
            for key, _ in root_tasks:
                code = codes.get(key)
                if code == "0":
                    outcomes[key] = []
                elif code is not None:
                    outcomes[key] = [f"Command failed (exit {code})."]
                else:
                    outcomes[key] = ["Administrator authentication canceled" if rc in (126, 127) else
                                     (err.strip() or "Cleanup status unavailable")[-600:]]
            if rc in (126, 127) and not codes:
                for key in chosen:
                    outcomes.setdefault(key, ["Skipped because authentication was canceled"])

        for key in chosen:
            if key in outcomes:
                continue
            errors = []
            if key == "config_backups":
                for path in backups:
                    try:
                        if os.path.isdir(path) and not os.path.islink(path):
                            shutil.rmtree(path)
                        else:
                            os.unlink(path)
                    except OSError as exc:
                        errors.append(str(exc))
            else:
                for path in local_dirs.get(key, []):
                    errors.extend(self._clear_dir_contents(path))
            outcomes[key] = errors

        deltas = []
        for probe, before in probe_dirs.values():
            try:
                deltas.append(shutil.disk_usage(probe).free - before)
            except OSError:
                continue
        results = [{"id": key, "ok": not outcomes[key], "detail": "\n".join(outcomes[key][:6])}
                   for key in chosen]
        return {"ok": all(result["ok"] for result in results), "results": results,
                "freedBytes": max(0, sum(deltas)) if deltas else None,
                "measurementPartial": probe_failed or len(deltas) != len(probe_dirs)}

    def open_path(self, path: str) -> dict[str, Any]:
        norm = os.path.normpath(path or "")
        if not norm.startswith(self._home) or not os.path.exists(norm):
            return {"ok": False, "error": "invalid", "detail": "Folder not found"}
        lumen = os.path.join(self._home, ".config", "quickshell", "lucidlumen", "lumen")
        if os.path.isfile(lumen) and os.access(lumen, os.X_OK):
            cmd = [lumen, norm]
        elif self._has_xdg_open:
            cmd = ["xdg-open", norm]
        else:
            return {"ok": False, "error": "missing", "detail": "File manager unavailable"}
        try:
            subprocess.Popen(cmd, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, start_new_session=True)
            return {"ok": True}
        except OSError as exc:
            return {"ok": False, "error": "spawn_failed", "detail": str(exc)}


class CareDaemon:
    def __init__(self) -> None:
        self.collector = TelemetryCollector()
        self.btrfs = BtrfsManager()
        self.system = SystemManager()
        self.cleaner = CleanerManager()
        self.default_app_changes = care_apps.DefaultAppChanges()
        self.app_quitter = app_memory.ProcessQuit()
        self.active = False
        self._stop = threading.Event()
        self._wake = threading.Event()
        self._last_health_ts = 0.0
        self._force_health = False

    def start_poller(self) -> None:
        t = threading.Thread(target=self._poll_loop, daemon=True)
        t.start()

    def set_active(self, active: bool) -> None:
        self.active = active
        if active:
            self._wake.set()

    def trigger_refresh(self, include_health: bool = True) -> None:
        if include_health:
            self._force_health = True
        self._wake.set()

    def _poll_loop(self) -> None:
        # Warm up CPU delta baseline once
        self.collector._cpu_usage_pct()

        while not self._stop.is_set():
            if not self.active:
                self._wake.wait(timeout=5.0)
                self._wake.clear()
                continue

            try:
                emit(self.collector.collect_telemetry())
                now = time.monotonic()
                if self._force_health or (now - self._last_health_ts) >= 60.0:
                    self._force_health = False
                    self._last_health_ts = now
                    emit(self.collector.collect_health_summary())
            except Exception as exc:
                sys.stderr.write(f"poll error: {exc}\n")
                sys.stderr.flush()

            self._wake.wait(timeout=2.0)
            self._wake.clear()

    def handle(self, req: dict[str, Any]) -> dict[str, Any]:
        op = req.get("op", "")
        req_id = req.get("id")

        if op == "ping":
            return {
                "id": req_id,
                "ok": True,
                "host": platform.node(),
                "kernel": platform.release(),
                "stage": 6,
                "version": "1.1.0",
                "ts": int(time.time()),
            }

        if op == "set_active":
            act = bool(req.get("active", False))
            self.set_active(act)
            return {"id": req_id, "ok": True, "active": act}

        if op == "refresh_overview":
            self.trigger_refresh(include_health=True)
            return {"id": req_id, "ok": True}

        if op == "health_summary":
            data = self.collector.collect_health_summary()
            data["id"] = req_id
            data["ok"] = True
            return data

        if op == "btrfs_overview":
            cfg = str(req.get("config", "root"))
            self._run_async(req_id, lambda: self._op_btrfs_overview(cfg))
            return None

        if op == "snapper_list_auth":
            cfg = str(req.get("config", "root"))
            self._run_async(req_id, lambda: self._op_snapper_list_auth(cfg))
            return None

        if op == "snapper_grant_access":
            cfg = str(req.get("config", "root"))
            self._run_async(req_id, lambda: self._op_snapper_grant_access(cfg))
            return None

        if op == "snapper_create":
            cfg = str(req.get("config", "root"))
            desc = str(req.get("description", ""))
            cleanup = str(req.get("cleanup", "number"))
            self._run_async(req_id, lambda: self._op_snapper_create(cfg, desc, cleanup))
            return None

        if op == "snapper_delete":
            cfg = str(req.get("config", "root"))
            num = int(req.get("number", 0))
            post = int(req["post"]) if "post" in req else None
            self._run_async(req_id, lambda: self._op_snapper_delete(cfg, num, post))
            return None

        if op == "snapper_changes":
            cfg = str(req.get("config", "root"))
            pre, post = int(req.get("pre", 0)), int(req.get("post", 0))
            self._run_async(req_id, lambda: self.btrfs.snapshot_changes(cfg, pre, post))
            return None

        if op == "limine_sync":
            cfg = str(req.get("config", "root"))
            self._run_async(req_id, lambda: self._op_limine_sync(cfg))
            return None

        if op == "system_overview":
            self._run_async(req_id, self._op_system_overview)
            return None

        if op == "apps_overview":
            self._run_async(req_id, self._op_apps_overview)
            return None

        if op == "apps_memory":
            self._run_async(req_id, app_memory.running_apps)
            return None

        if op == "apps_memory_quit":
            program = str(req.get("program", ""))
            self._run_async(req_id, lambda: self.app_quitter.request(program, req.get("targets")))
            return None

        if op == "apps_memory_force_quit":
            token = str(req.get("token", ""))
            self._run_async(req_id, lambda: self.app_quitter.force(token))
            return None

        if op == "apps_defaults":
            self._run_async(req_id, care_apps.default_apps)
            return None

        if op == "apps_set_defaults":
            desktop_id = str(req.get("desktop", ""))
            self._run_async(req_id, lambda: self.default_app_changes.apply(req.get("changes"), desktop_id))
            return None

        if op == "apps_undo_defaults":
            token = str(req.get("token", ""))
            self._run_async(req_id, lambda: self.default_app_changes.undo(token))
            return None

        if op == "apps_uninstall_preview":
            item_id = str(req.get("package", ""))
            source = str(req.get("source", ""))
            scope = str(req.get("scope", ""))
            self._run_async(req_id, lambda: care_apps.uninstall_preview(item_id, source, scope))
            return None

        if op == "apps_uninstall":
            item_id = str(req.get("package", ""))
            source = str(req.get("source", ""))
            scope = str(req.get("scope", ""))
            token = str(req.get("token", ""))
            self._run_async(req_id, lambda: self._op_apps_uninstall(item_id, source, scope, token))
            return None

        if op == "check_updates":
            self._run_async(req_id, self._op_check_updates)
            return None

        if op == "restart_unit":
            unit = str(req.get("unit", ""))
            scope = str(req.get("scope", "system"))
            self._run_async(req_id, lambda: self._op_restart_unit(unit, scope))
            return None

        if op == "view_pacnew_diff":
            path = str(req.get("path", ""))
            self._run_async(req_id, lambda: self.system.view_pacnew_diff(path))
            return None

        if op == "merge_pacnew_terminal":
            path = str(req.get("path", ""))
            self._run_async(req_id, lambda: self.system.merge_pacnew_terminal(path))
            return None

        if op == "delete_pacnew":
            path = str(req.get("path", ""))
            self._run_async(req_id, lambda: self._op_delete_pacnew(path))
            return None

        if op == "launch_update_terminal":
            use_aur = bool(req.get("useAur", False))
            self._run_async(req_id, lambda: self.system.launch_update_terminal(use_aur))
            return None

        if op == "remove_orphans":
            self._run_async(req_id, self._op_remove_orphans)
            return None

        if op == "set_scheduler":
            sched = str(req.get("sched", "default"))
            mode = str(req.get("mode", "auto"))
            self._run_async(req_id, lambda: self._op_set_scheduler(sched, mode))
            return None

        if op == "cleaner_overview":
            self._run_async(req_id, self._op_cleaner_overview)
            return None

        if op == "clean_items":
            ids = req.get("ids", [])
            if not isinstance(ids, list):
                ids = []
            backups = req.get("expectedBackups")
            if not isinstance(backups, list) or not all(isinstance(path, str) for path in backups):
                backups = None
            self._run_async(req_id, lambda: self._op_clean_items([str(x) for x in ids], backups))
            return None

        if op == "open_path":
            path = str(req.get("path", ""))
            self._run_async(req_id, lambda: self.cleaner.open_path(path))
            return None

        return {"id": req_id, "ok": False, "error": f"unknown op: {op}"}

    def _run_async(self, req_id: Any, fn: Any) -> None:
        def worker() -> None:
            try:
                res = fn()
            except Exception as exc:
                res = {"ok": False, "error": "exception", "detail": str(exc)}
            res["id"] = req_id
            emit(res)

        threading.Thread(target=worker, daemon=True).start()

    def _op_btrfs_overview(self, cfg: str) -> dict[str, Any]:
        data = self.btrfs.collect_overview(cfg)
        emit(data)
        return {"ok": True}

    def _op_snapper_list_auth(self, cfg: str) -> dict[str, Any]:
        res = self.btrfs.list_snapshots_pkexec(cfg)
        if res.get("ok"):
            emit(self.btrfs.collect_overview(cfg))
        return res

    def _op_snapper_grant_access(self, cfg: str) -> dict[str, Any]:
        res = self.btrfs.grant_wheel_access(cfg)
        if res.get("ok"):
            emit(self.btrfs.collect_overview(cfg))
        return res

    def _op_snapper_create(self, cfg: str, desc: str, cleanup: str) -> dict[str, Any]:
        res = self.btrfs.create_snapshot(cfg, desc, cleanup)
        if res.get("ok"):
            emit(self.btrfs.collect_overview(cfg))
        return res

    def _op_snapper_delete(self, cfg: str, num: int, post: int | None = None) -> dict[str, Any]:
        res = self.btrfs.delete_snapshot(cfg, num, post)
        if res.get("ok") or res.get("deletedNumbers"):
            emit(self.btrfs.collect_overview(cfg))
        return res

    def _op_limine_sync(self, cfg: str = "root") -> dict[str, Any]:
        res = self.btrfs.run_limine_sync()
        if res.get("ok"):
            emit(self.btrfs.collect_overview(cfg))
        return res

    def _op_system_overview(self) -> dict[str, Any]:
        emit(self.system.collect_overview())
        return {"ok": True}

    def _op_apps_overview(self) -> dict[str, Any]:
        data = care_apps.overview()
        emit(data)
        return {"ok": True, "count": len(data["items"])}

    def _op_apps_uninstall(self, item_id: str, source: str, scope: str, token: str) -> dict[str, Any]:
        result = care_apps.uninstall(item_id, source, scope, token)
        if result.get("ok") or result.get("changed"):
            emit(care_apps.overview())
        return result

    def _op_check_updates(self) -> dict[str, Any]:
        res = self.system.check_updates()
        emit(self.system.collect_overview())
        return res

    def _op_restart_unit(self, unit: str, scope: str) -> dict[str, Any]:
        res = self.system.restart_unit(unit, scope)
        if res.get("ok"):
            emit(self.system.collect_overview())
            emit(self.collector.collect_health_summary())
        return res

    def _op_delete_pacnew(self, path: str) -> dict[str, Any]:
        res = self.system.delete_pacnew(path)
        if res.get("ok"):
            emit(self.system.collect_overview())
            emit(self.collector.collect_health_summary())
        return res

    def _op_remove_orphans(self) -> dict[str, Any]:
        res = self.system.remove_orphans()
        if res.get("ok"):
            emit(self.system.collect_overview())
            emit(self.collector.collect_health_summary())
        return res

    def _op_set_scheduler(self, sched: str, mode: str) -> dict[str, Any]:
        res = self.system.set_scheduler(sched, mode)
        if res.get("ok"):
            emit(self.system.collect_overview())
            emit(self.collector.collect_health_summary())
        return res

    def _op_cleaner_overview(self) -> dict[str, Any]:
        emit(self.cleaner.collect_overview())
        return {"ok": True}

    def _op_clean_items(self, ids: list[str], backups: list[str] | None = None) -> dict[str, Any]:
        res = self.cleaner.clean_items(ids, backups)
        if res.get("ok") or res.get("results"):
            emit(self.cleaner.collect_overview())
        return res

    def run(self) -> int:
        self.start_poller()
        emit({
            "ev": "ready",
            "pid": os.getpid(),
            "host": platform.node(),
            "kernel": platform.release(),
            "version": "1.1.0",
        })

        for raw in sys.stdin:
            line = raw.strip()
            if not line:
                continue
            try:
                req = json.loads(line)
            except json.JSONDecodeError as exc:
                emit({"ok": False, "error": f"bad json: {exc}"})
                continue
            reply = self.handle(req)
            if reply is not None:
                emit(reply)

        self._stop.set()
        self._wake.set()
        return 0


def run_oneshot_check(notify: bool = False) -> int:
    """Lightweight one-shot system health check without starting the daemon."""
    health = TelemetryCollector.collect_health_summary()
    level = health.get("level", "healthy")
    issues = health.get("issues", [])

    if notify and level != "healthy" and shutil.which("notify-send"):
        urgency = "critical" if level == "critical" else "normal"
        title = "LucidCare: Attention needed" if level == "attention" else "LucidCare: Failed systemd units"
        body = " • ".join(issues) if issues else "Check the System tab in LucidCare."
        icon_path = os.path.join(os.path.dirname(os.path.abspath(__file__)), "care.svg")
        cmd = ["notify-send", "-a", "LucidCare", "-u", urgency]
        if os.path.isfile(icon_path):
            cmd.extend(["-i", icon_path])
        cmd.extend([title, body])
        run_cmd(cmd, timeout=3.0)

    sys.stdout.write(json.dumps(health, indent=2) + "\n")
    return 0 if level == "healthy" else 1


if __name__ == "__main__":
    if "--check" in sys.argv:
        raise SystemExit(run_oneshot_check(notify="--notify" in sys.argv))
    raise SystemExit(CareDaemon().run())
