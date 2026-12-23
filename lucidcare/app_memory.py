"""Read per-user program memory and send guarded signals to confirmed processes."""

from pathlib import Path
import json
import os
import re
import secrets
import select
import shlex
import signal
import subprocess
import threading
import time
from typing import Any


PROTECTED = {
    "systemd", "systemd-logind", "dbus-daemon", "dbus-broker", "dbus-broker-launch",
    "hyprland", "hyprpaper", "hypridle", "hyprlock", "hyprpolkitagent", "quickshell", "qs",
    "gnome-shell", "kwin_wayland", "kwin_x11", "plasmashell", "sway", "swaybg", "waybar",
    "niri", "river", "xfwm4", "xfce4-session", "xwayland", "xorg", "uwsm", "sddm",
    "pipewire", "pipewire-pulse", "wireplumber", "pulseaudio", "gnome-keyring-daemon",
    "xdg-desktop-portal", "polkit-gnome-authentication-agent-1", "lxqt-policykit-agent",
}
SENSITIVE = re.compile(r"pass(?:word|wd|phrase)?|token|secret|credential|auth(?:orization)?|"
                       r"cookie|api[-_]?key|private[-_]?key|session[-_]?key|access[-_]?key",
                       re.I)
SECRET_SEGMENT = re.compile(r"(?i)\b(?:bearer|basic)\s+\S+|\beyJ[\w-]+\.[\w-]+\.[\w-]+")
# URLs can carry credentials in user info, paths, queries, or fragments.
URL = re.compile(r"\b[a-zA-Z][a-zA-Z0-9+.-]*://[^\s]+")


def safe_command(args: list[str]) -> str:
    safe = []
    redact_next = False
    for arg in args:
        if redact_next:
            safe.append("[redacted]")
            redact_next = False
            continue
        arg = URL.sub("[URL redacted]", SECRET_SEGMENT.sub("[redacted]", arg))
        option, sep, _ = arg.partition("=")
        if ((sep or option.startswith("-")) and SENSITIVE.search(option)) or option in {"-H", "--header", "--user", "-u", "-p"}:
            safe.append(option + ("=[redacted]" if sep else ""))
            redact_next = not sep
            continue
        if option.startswith(("-H", "-u", "-p")) and not option.startswith("--") and len(option) > 2:
            safe.append(option[:2] + "[redacted]")
            continue
        if arg == "--":
            safe.append(arg)
            redact_next = True
            continue
        if arg in ("-c", "--command", "--eval", "-e", "--execute"):
            # An embedded script may contain credentials in arbitrary syntax.
            safe.extend([arg, "[arguments redacted]"])
            break
        if arg.lower() in ("bearer", "basic") or (not sep and SENSITIVE.fullmatch(arg)):
            safe.append(arg)
            redact_next = True
            continue
        if arg.startswith("@") or (len(arg) >= 28 and re.fullmatch(r"[A-Za-z0-9_+/=-]+", arg)):
            safe.append("[redacted]")
            continue
        safe.append(arg)
    return shlex.join(safe)


def process_role(args: list[str], name: str, executable_name: str = "") -> str:
    if executable_name == "rustc":
        for index, arg in enumerate(args[1:], start=1):
            if arg == "--crate-name" and index + 1 < len(args):
                crate = args[index + 1]
            elif arg.startswith("--crate-name="):
                crate = arg.partition("=")[2]
            else:
                continue
            if re.fullmatch(r"[A-Za-z_][A-Za-z0-9_]*", crate) and "[redacted]" not in safe_command([crate]):
                return f"rustc · {crate}"
    if "--extension-process" in args and "--type=renderer" in args:
        return "Extension renderer"
    roles = {
        "renderer": "Renderer", "gpu-process": "GPU process", "utility": "Utility process",
        "zygote": "Process launcher", "crashpad-handler": "Crash reporter",
    }
    for arg in args[1:]:
        if arg.startswith("--type=") and arg[7:] in roles:
            return roles[arg[7:]]
    if "-contentproc" in args and args:
        firefox_roles = {"tab": "Web content", "gpu": "GPU process", "socket": "Network process",
                         "rdd": "Media decoder", "utility": "Utility process"}
        if args[-1] in firefox_roles:
            return firefox_roles[args[-1]]
    return name


def read_identity(process: Path) -> tuple[str, int]:
    # The comm field in /proc/PID/stat is delimited by parentheses and can contain spaces.
    tail = (process / "stat").read_text(errors="replace").rsplit(")", 1)[-1].split()
    return tail[19], int(tail[1])


def ancestry(proc: Path) -> set[int]:
    pid = os.getpid()
    ancestors = set()
    while pid > 0 and pid not in ancestors:
        ancestors.add(pid)
        try:
            _, pid = read_identity(proc / str(pid))
        except (OSError, IndexError, ValueError):
            break
    return ancestors


def cmdline(process: Path) -> list[str]:
    return process.joinpath("cmdline").read_bytes().rstrip(b"\0").decode(errors="replace").split("\0")


def protected(pid: int, executable: str, args: list[str], ancestors: set[int]) -> bool:
    names = {Path(executable.removesuffix(" (deleted)")).name.lower()}
    if args and args[0]:
        names.add(Path(args[0]).name.lower())
    return (pid in ancestors or bool(names & PROTECTED) or
            any(name.startswith(("xdg-desktop-portal-", "hyprpolkitagent")) for name in names) or
            any(Path(arg).name in {"cared.py", "care.qml"} for arg in args))


def uid_matches(status: str, owner: int) -> bool:
    match = re.search(r"^Uid:\s+(\d+)", status, re.M)
    return bool(match and int(match[1]) == owner)


def memory_summary(proc: Path) -> dict[str, int | None]:
    try:
        info = (proc / "meminfo").read_text()
    except OSError:
        return {"usedBytes": None, "totalBytes": None}
    values = {name: int(kb) * 1024 for name, kb in re.findall(r"^(MemTotal|MemAvailable):\s+(\d+) kB", info, re.M)}
    total, available = values.get("MemTotal"), values.get("MemAvailable")
    used = max(0, total - available) if total is not None and available is not None else None
    return {"usedBytes": used, "totalBytes": total}


def mapped_windows() -> dict[int, str] | None:
    try:
        result = subprocess.run(["hyprctl", "-j", "clients"], capture_output=True,
                                text=True, timeout=2, check=True)
        clients = json.loads(result.stdout)
    except (OSError, ValueError, subprocess.SubprocessError):
        return None
    if not isinstance(clients, list):
        return None
    return {
        client["pid"]: str(client.get("initialClass") or client.get("class") or "")
        for client in clients
        if isinstance(client, dict) and client.get("mapped") is True
        and type(client.get("pid")) is int and client["pid"] > 0
    }


def running_apps(proc: Path = Path("/proc"), uid: int | None = None,
                 windows: dict[int, str] | None = None) -> dict[str, Any]:
    owner = os.getuid() if uid is None else uid
    ancestors = ancestry(proc)
    signaling = hasattr(os, "pidfd_open") and hasattr(signal, "pidfd_send_signal")
    if windows is None and proc == Path("/proc"):
        windows = mapped_windows()
    groups: dict[tuple[str, bool], dict[str, Any]] = {}
    unavailable = 0
    for process in proc.iterdir():
        if not process.name.isascii() or not process.name.isdecimal():
            continue
        pid = int(process.name)
        try:
            status = (process / "status").read_text(errors="replace")
            if not uid_matches(status, owner) or "VmRSS:" not in status:
                continue
        except OSError:
            continue

        try:
            sampled_start, _ = read_identity(process)
        except (OSError, IndexError, ValueError):
            sampled_start = ""
        try:
            executable = os.readlink(process / "exe")
            rollup = (process / "smaps_rollup").read_text(errors="replace")
            pss = re.search(r"^Pss:\s+(\d+)\s+kB", rollup, re.M)
            if pss is None:
                unavailable += 1
                continue
        except (FileNotFoundError, ProcessLookupError):
            continue
        except OSError:
            unavailable += 1
            continue

        name = Path(executable).name.removesuffix(" (deleted)")
        memory = int(pss[1]) * 1024
        args, started, identity_verified = [], "", False
        try:
            args = cmdline(process)
            started, _ = read_identity(process)
            # Skip identities which changed during collection.
            if (sampled_start and sampled_start != started) or os.readlink(process / "exe") != executable:
                continue
            identity_verified = bool(sampled_start and started and args and args[0])
        except (OSError, IndexError, ValueError):
            pass
        process_name = re.search(r"^Name:\s*(.+)", status, re.M)
        is_protected = protected(pid, executable, args, ancestors)
        reason = ""
        if is_protected:
            reason = "This process is required by the desktop session or LucidCare."
        elif not identity_verified:
            reason = "The process identity could not be verified."
        elif not signaling:
            reason = "Safe process signaling is unavailable on this system."
        section = "System" if is_protected else "Background" if windows is not None else "Window status unavailable"
        app = groups.setdefault((executable, is_protected), {
            "id": f"{'system' if is_protected else 'program'}:{executable}",
            "program": executable, "name": name, "section": section, "windowClass": "",
            "bytes": 0, "processes": [],
        })
        if not is_protected and windows is not None and pid in windows:
            app["section"] = "Apps"
            if not app["windowClass"]:
                app["windowClass"] = windows[pid]
        app["bytes"] += memory
        app["processes"].append({
            "pid": pid, "started": started, "bytes": memory,
            "name": process_role(args, process_name[1] if process_name else name, name),
            "command": safe_command(args) if args and args[0] else "",
            "canQuit": not reason, "quitReason": reason,
        })

    rows = sorted(groups.values(), key=lambda app: (-app["bytes"], app["name"].casefold(), app["id"]))
    for row in rows:
        row["processes"].sort(key=lambda process: (-process["bytes"], process["pid"]))
        if len(row["processes"]) == 1 and row["name"] == "rustc":
            row["name"] = row["processes"][0]["name"]
    return {"ok": True, "items": rows, "unavailable": unavailable, "memory": memory_summary(proc)}


class ProcessQuit:
    """Signal live, revalidated PIDs, with a short-lived escalation ticket."""

    def __init__(self, wait_seconds: float = 3.0) -> None:
        self.wait_seconds = wait_seconds
        self.lock = threading.Lock()
        self.offer: tuple[str, float, str, list[dict[str, Any]]] | None = None

    @staticmethod
    def open_target(program: str, target: dict[str, Any], ancestors: set[int]) -> int:
        pid = target["pid"]
        process = Path("/proc") / str(pid)
        fd = os.pidfd_open(pid)
        try:
            started, _ = read_identity(process)
            executable = os.readlink(process / "exe")
            args = cmdline(process)
            if started != target["started"] or executable != program:
                raise ValueError(f"Process {pid} has changed. Refresh and try again.")
            if (not uid_matches((process / "status").read_text(errors="replace"), os.getuid()) or
                    not args or not args[0] or protected(pid, executable, args, ancestors)):
                raise ValueError(f"Process {pid} is protected or belongs to another user.")
            return fd
        except BaseException:
            os.close(fd)
            raise

    def request(self, program: str, targets: Any) -> dict[str, Any]:
        with self.lock:
            if (not program or not isinstance(targets, list) or not 1 <= len(targets) <= 2048 or
                    any(not isinstance(p, dict) or type(p.get("pid")) is not int or p["pid"] <= 1 or
                        not isinstance(p.get("started"), str) or not p["started"].isdigit() for p in targets)):
                return {"ok": False, "detail": "Invalid process selection"}
            if len({p["pid"] for p in targets}) != len(targets):
                return {"ok": False, "detail": "Duplicate process selection"}
            self.offer = None
            return self.signal_group(program, targets, signal.SIGTERM)

    def force(self, token: str) -> dict[str, Any]:
        with self.lock:
            offer = self.offer
            if not offer or offer[0] != token or offer[1] < time.monotonic():
                return {"ok": False, "detail": "Force quit has expired. Request Quit again."}
            self.offer = None
            return self.signal_group(offer[2], offer[3], signal.SIGKILL)

    def signal_group(self, program: str, targets: list[dict[str, Any]], sig: int) -> dict[str, Any]:
        if not hasattr(os, "pidfd_open") or not hasattr(signal, "pidfd_send_signal"):
            return {"ok": False, "detail": "Safe process signaling is unavailable on this system."}
        handles = {}
        try:
            ancestors = ancestry(Path("/proc"))
            # Validate every target before signaling any of them.
            for target in targets:
                try:
                    handles[self.open_target(program, target, ancestors)] = target
                except (FileNotFoundError, ProcessLookupError):
                    continue
            pending = {}
            poll = select.poll()
            for fd, target in handles.items():
                try:
                    signal.pidfd_send_signal(fd, sig)
                except ProcessLookupError:
                    continue
                poll.register(fd, select.POLLIN)
                pending[fd] = target
            deadline = time.monotonic() + self.wait_seconds
            while pending and time.monotonic() < deadline:
                for fd, _ in poll.poll(max(1, int((deadline - time.monotonic()) * 1000))):
                    pending.pop(fd, None)
                    poll.unregister(fd)
            survivors = list(pending.values())
            if survivors and sig == signal.SIGTERM:
                token = secrets.token_urlsafe(24)
                self.offer = token, time.monotonic() + 60, program, survivors
                return {"ok": True, "remaining": len(survivors), "token": token}
            return {"ok": not survivors, "remaining": len(survivors),
                    "detail": "Some processes are still running." if survivors else ""}
        except (OSError, ValueError, IndexError, OverflowError) as exc:
            return {"ok": False, "detail": str(exc)}
        finally:
            for fd in handles:
                os.close(fd)
