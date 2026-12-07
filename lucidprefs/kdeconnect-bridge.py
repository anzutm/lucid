#!/usr/bin/env python3
"""Long-lived KDE Connect bridge for LucidShell.

Speaks JSON lines. Every change on the KDE Connect D-Bus service pushes a
fresh snapshot on stdout; commands arrive one JSON object per line on stdin.
Nothing here blocks the shell: every call is made off the QML thread and a
dead or missing daemon degrades to an empty snapshot instead of an error.
"""

import json
import os
import re
import subprocess
import sys
import tempfile
import threading
import time
import urllib.parse

import gi

gi.require_version("Gio", "2.0")
from gi.repository import Gio, GLib  # noqa: E402

JOB_SERVER_XML = """
<node>
  <interface name="org.kde.kuiserver">
    <property name="requiresJobTracker" type="b" access="read"/>
    <method name="requiresJobTracker">
      <arg name="requires" type="b" direction="out"/>
    </method>
    <signal name="requiresJobTrackerChanged">
      <arg name="requires" type="b"/>
    </signal>
  </interface>
  <interface name="org.kde.JobViewServerV2">
    <method name="requestView">
      <arg name="desktopEntry" type="s" direction="in"/>
      <arg name="capabilities" type="i" direction="in"/>
      <arg name="hints" type="a{sv}" direction="in"/>
      <arg name="trackerPath" type="o" direction="out"/>
    </method>
  </interface>
  <interface name="org.kde.JobViewServer">
    <method name="requestView">
      <arg name="appName" type="s" direction="in"/>
      <arg name="appIconName" type="s" direction="in"/>
      <arg name="capabilities" type="i" direction="in"/>
      <arg name="trackerPath" type="o" direction="out"/>
    </method>
  </interface>
</node>
"""

JOB_VIEW_XML = """
<node>
  <interface name="org.kde.JobViewV3">
    <method name="update">
      <arg name="properties" type="a{sv}" direction="in"/>
    </method>
    <method name="terminate">
      <arg name="errorCode" type="u" direction="in"/>
      <arg name="errorMessage" type="s" direction="in"/>
      <arg name="hints" type="a{sv}" direction="in"/>
    </method>
    <signal name="suspendRequested"/>
    <signal name="resumeRequested"/>
    <signal name="cancelRequested"/>
  </interface>
  <interface name="org.kde.JobViewV2">
    <method name="terminate">
      <arg name="errorMessage" type="s" direction="in"/>
    </method>
    <method name="setSuspended">
      <arg name="suspended" type="b" direction="in"/>
    </method>
    <method name="setTotalAmount">
      <arg name="amount" type="t" direction="in"/>
      <arg name="unit" type="s" direction="in"/>
    </method>
    <method name="setProcessedAmount">
      <arg name="amount" type="t" direction="in"/>
      <arg name="unit" type="s" direction="in"/>
    </method>
    <method name="setPercent">
      <arg name="percent" type="u" direction="in"/>
    </method>
    <method name="setSpeed">
      <arg name="bytesPerSecond" type="t" direction="in"/>
    </method>
    <method name="setElapsedTime">
      <arg name="elapsedTime" type="t" direction="in"/>
    </method>
    <method name="setInfoMessage">
      <arg name="message" type="s" direction="in"/>
    </method>
    <method name="setDescriptionField">
      <arg name="number" type="u" direction="in"/>
      <arg name="name" type="s" direction="in"/>
      <arg name="value" type="s" direction="in"/>
      <arg name="res" type="b" direction="out"/>
    </method>
    <method name="clearDescriptionField">
      <arg name="number" type="u" direction="in"/>
    </method>
    <method name="setDestUrl">
      <arg name="destUrl" type="v" direction="in"/>
    </method>
    <method name="setError">
      <arg name="errorCode" type="u" direction="in"/>
    </method>
    <signal name="suspendRequested"/>
    <signal name="resumeRequested"/>
    <signal name="cancelRequested"/>
  </interface>
</node>
"""


class JobTrackerServer:
    """Implements org.kde.kuiserver (JobViewServerV2/V3) so KDE Connect transfers
    render natively inside Lucid instead of popping up a QtWidgets progress dialog.
    """

    def __init__(self, bus):
        self.bus = bus
        self._next_id = 1
        self._jobs = {}  # path -> dict
        self._regs = {}  # path -> [reg_id, ...]
        self._emit_pending = None
        self._server_info = Gio.DBusNodeInfo.new_for_xml(JOB_SERVER_XML)
        self._view_info = Gio.DBusNodeInfo.new_for_xml(JOB_VIEW_XML)
        self._own_ids = []

    def start(self):
        for iface in self._server_info.interfaces:
            try:
                self.bus.register_object(
                    "/JobViewServer", iface, self._on_server_call, self._on_server_get_prop, None
                )
            except GLib.Error:
                pass
        for name in ("org.kde.kuiserver", "org.kde.JobViewServer"):
            try:
                oid = Gio.bus_own_name_on_connection(
                    self.bus, name, Gio.BusNameOwnerFlags.NONE, None, None
                )
                self._own_ids.append(oid)
            except GLib.Error:
                pass
        # Notify any listening KDynamicJobTracker that we handle job progress
        try:
            self.bus.emit_signal(
                None, "/JobViewServer", "org.kde.kuiserver",
                "requiresJobTrackerChanged", GLib.Variant("(b)", (False,))
            )
        except GLib.Error:
            pass
        # Auto-clean jobs if their owning D-Bus sender exits unexpectedly
        self.bus.signal_subscribe(
            "org.freedesktop.DBus",
            "org.freedesktop.DBus",
            "NameOwnerChanged",
            "/org/freedesktop/DBus",
            None,
            Gio.DBusSignalFlags.NONE,
            self._on_name_owner_changed,
        )

    def _on_name_owner_changed(self, _conn, _sender, _path, _iface, _sig, params):
        name, _old, new = params.unpack()
        if new:
            return
        dead = [p for p, j in self._jobs.items() if j.get("_sender") == name]
        for p in dead:
            self._finish_job(p, 0, "")

    def _schedule_emit(self):
        if self._emit_pending is not None:
            return
        self._emit_pending = GLib.timeout_add(80, self._flush_jobs)

    def _flush_jobs(self):
        self._emit_pending = None
        out = []
        for j in self._jobs.values():
            out.append({k: v for k, v in j.items() if not k.startswith("_")})
        emit({"t": "jobs", "jobs": out})
        return False

    @staticmethod
    def _extract_filename(j):
        for key in ("value1", "value2", "destUrl"):
            raw = str(j.get(key) or "").strip()
            if not raw or raw.endswith("/"):
                continue
            cleaned = urllib.parse.unquote(re.sub(r"^file://", "", raw))
            if os.path.isdir(cleaned):
                continue
            base = os.path.basename(cleaned.rstrip("/"))
            if base:
                return base
        return j.get("infoMessage") or j.get("title") or ""

    @staticmethod
    def _on_server_get_prop(_conn, _sender, _obj_path, iface_name, prop_name):
        if iface_name == "org.kde.kuiserver" and prop_name == "requiresJobTracker":
            return GLib.Variant("b", False)
        return None

    def _on_server_call(self, _conn, sender, _obj_path, iface_name, method_name, params, invocation):
        if iface_name == "org.kde.kuiserver" and method_name == "requiresJobTracker":
            invocation.return_value(GLib.Variant("(b)", (False,)))
            return
        if method_name != "requestView":
            invocation.return_value(None)
            return

        args = params.unpack()
        if len(args) == 3 and isinstance(args[2], dict):
            app_name = str(args[0] or "kdeconnect")
            caps = int(args[1] or 0)
        else:
            app_name = str(args[0] or "kdeconnect")
            caps = int(args[2] or 0) if len(args) >= 3 else 0

        jid = self._next_id
        self._next_id += 1
        path = f"/JobViewServer/JobView_{jid}"

        job = {
            "_sender": sender,
            "id": jid,
            "path": path,
            "app": app_name,
            "title": "",
            "infoMessage": "",
            "label1": "",
            "value1": "",
            "label2": "",
            "value2": "",
            "fileName": "",
            "percent": 0,
            "processedBytes": 0,
            "totalBytes": 0,
            "speed": 0,
            "destUrl": "",
            "canCancel": bool(caps & 1),
            "suspended": False,
            "startedAt": int(time.time() * 1000),
        }
        self._jobs[path] = job

        regs = []
        for iface in self._view_info.interfaces:
            try:
                rid = self.bus.register_object(path, iface, self._on_view_call, None, None)
                regs.append(rid)
            except GLib.Error:
                pass
        self._regs[path] = regs

        invocation.return_value(GLib.Variant("(o)", (path,)))
        self._schedule_emit()

    def _on_view_call(self, _conn, _sender, obj_path, iface_name, method_name, params, invocation):
        job = self._jobs.get(obj_path)
        if job is None:
            if method_name == "setDescriptionField":
                invocation.return_value(GLib.Variant("(b)", (False,)))
            else:
                invocation.return_value(None)
            return

        args = params.unpack()
        if method_name == "update" and args and isinstance(args[0], dict):
            props = args[0]
            mapping = {
                "title": "title",
                "infoMessage": "infoMessage",
                "descriptionLabel1": "label1",
                "descriptionValue1": "value1",
                "descriptionLabel2": "label2",
                "descriptionValue2": "value2",
                "destUrl": "destUrl",
                "percent": "percent",
                "processedBytes": "processedBytes",
                "totalBytes": "totalBytes",
                "speed": "speed",
                "suspended": "suspended",
            }
            for src_k, dst_k in mapping.items():
                if src_k in props:
                    val = props[src_k]
                    job[dst_k] = val
            if job.get("totalBytes", 0) > 0 and job.get("processedBytes", 0) > 0 and job.get("percent", 0) == 0:
                job["percent"] = min(100, int(job["processedBytes"] * 100 / job["totalBytes"]))
            job["fileName"] = self._extract_filename(job)
            invocation.return_value(None)
            self._schedule_emit()
            return

        if method_name == "terminate":
            if iface_name == "org.kde.JobViewV3" and len(args) >= 2:
                err_code = int(args[0] or 0)
                err_msg = str(args[1] or "")
            else:
                err_msg = str(args[0] or "") if args else ""
                err_code = 1 if err_msg else 0
            invocation.return_value(None)
            self._finish_job(obj_path, err_code, err_msg)
            return

        # Classic JobViewV2 methods
        if method_name == "setPercent" and args:
            job["percent"] = int(args[0])
        elif method_name == "setTotalAmount" and len(args) >= 2 and args[1] == "bytes":
            job["totalBytes"] = int(args[0])
        elif method_name == "setProcessedAmount" and len(args) >= 2 and args[1] == "bytes":
            job["processedBytes"] = int(args[0])
        elif method_name == "setSpeed" and args:
            job["speed"] = int(args[0])
        elif method_name == "setInfoMessage" and args:
            job["infoMessage"] = str(args[0])
        elif method_name == "setSuspended" and args:
            job["suspended"] = bool(args[0])
        elif method_name == "setDestUrl" and args:
            job["destUrl"] = str(args[0])
        elif method_name == "setDescriptionField" and len(args) >= 3:
            num = int(args[0])
            if num == 0:
                job["label1"] = str(args[1])
                job["value1"] = str(args[2])
            elif num == 1:
                job["label2"] = str(args[1])
                job["value2"] = str(args[2])
            job["fileName"] = self._extract_filename(job)
            invocation.return_value(GLib.Variant("(b)", (True,)))
            self._schedule_emit()
            return
        elif method_name == "clearDescriptionField" and args:
            num = int(args[0])
            if num == 0:
                job["label1"] = ""
                job["value1"] = ""
            elif num == 1:
                job["label2"] = ""
                job["value2"] = ""

        job["fileName"] = self._extract_filename(job)
        invocation.return_value(None)
        self._schedule_emit()

    def _finish_job(self, path, err_code, err_msg):
        job = self._jobs.pop(path, None)
        for rid in self._regs.pop(path, []):
            try:
                self.bus.unregister_object(rid)
            except GLib.Error:
                pass
        if job is not None:
            emit({
                "t": "job_done",
                "fileName": job.get("fileName", ""),
                "title": job.get("title", ""),
                "errorCode": err_code,
                "errorMessage": err_msg,
                "destUrl": job.get("destUrl", ""),
            })
        self._flush_jobs()

    def cancel_job(self, path):
        if path not in self._jobs:
            return
        for iface in ("org.kde.JobViewV3", "org.kde.JobViewV2"):
            try:
                self.bus.emit_signal(None, path, iface, "cancelRequested", None)
            except GLib.Error:
                pass

SERVICE = "org.kde.kdeconnect"
DAEMON_PATH = "/modules/kdeconnect"
DAEMON_IFACE = "org.kde.kdeconnect.daemon"
DEVICE_IFACE = "org.kde.kdeconnect.device"
PROPS_IFACE = "org.freedesktop.DBus.Properties"
TIMEOUT = 4000

# plugin node name -> the bits of it worth showing
PLUGIN_IFACE = "org.kde.kdeconnect.device.%s"
CONFIG_IFACE = "org.kde.kdeconnect.config"


def default_download_dir():
    path = GLib.get_user_special_dir(GLib.UserDirectory.DIRECTORY_DOWNLOAD)
    if path:
        return os.path.normpath(path)
    return os.path.normpath(os.path.expanduser("~/Downloads"))


def safe_dev_id(dev_id):
    return bool(dev_id) and dev_id not in (".", "..") and os.path.basename(dev_id) == dev_id


def share_config_path(dev_id):
    cfg_root = GLib.get_user_config_dir() or os.path.expanduser("~/.config")
    return os.path.join(cfg_root, "kdeconnect", dev_id, "kdeconnect_share", "config")


def normalize_path(raw, dev_name=""):
    text = (raw or "").strip()
    if not text:
        return ""
    if text.startswith("file://"):
        text = urllib.parse.unquote(text[7:])
    if dev_name and "%1" in text:
        text = text.replace("%1", dev_name)
    text = os.path.expanduser(os.path.expandvars(text))
    return os.path.normpath(text) if text else ""


def read_share_dest(dev_id, dev_name="", dbus_dest=""):
    raw = ""
    if safe_dev_id(dev_id):
        cfg = share_config_path(dev_id)
        try:
            with open(cfg, "r", encoding="utf-8", errors="replace") as fh:
                in_general = False
                for line in fh:
                    stripped = line.strip()
                    if not stripped or stripped.startswith(("#", ";")):
                        continue
                    if stripped.startswith("[") and stripped.endswith("]"):
                        in_general = stripped == "[General]"
                        continue
                    if not in_general or "=" not in stripped:
                        continue
                    key, val = stripped.split("=", 1)
                    key = key.strip()
                    if key in ("incoming_path", "incoming_path[$e]"):
                        raw = val.strip()
                        break
        except OSError:
            pass
    default_dir = default_download_dir()
    if raw:
        dest = normalize_path(raw, dev_name) or default_dir
        custom = os.path.normpath(dest) != default_dir or "%1" in raw
        return {"dest": dest, "raw": raw, "custom": custom}
    if dbus_dest:
        dest = normalize_path(dbus_dest, dev_name) or default_dir
        return {"dest": dest, "raw": dbus_dest, "custom": os.path.normpath(dest) != default_dir}
    return {"dest": default_dir, "raw": "", "custom": False}


def write_share_dest(dev_id, path):
    if not safe_dev_id(dev_id):
        return False
    cleaned = (path or "").strip()
    if cleaned.startswith("file://"):
        cleaned = urllib.parse.unquote(cleaned[7:])
    if cleaned:
        cleaned = os.path.normpath(os.path.expanduser(cleaned))
    if cleaned == default_download_dir():
        cleaned = ""

    cfg = share_config_path(dev_id)
    lines = []
    try:
        with open(cfg, "r", encoding="utf-8", errors="replace") as fh:
            lines = fh.readlines()
    except FileNotFoundError:
        if not cleaned:
            return True
    except OSError as e:
        emit({"t": "error", "msg": "could not read share config (%s)" % e})
        return False

    out = []
    in_general = False
    saw_general = False
    wrote_key = False
    for line in lines:
        stripped = line.strip()
        if stripped.startswith("[") and stripped.endswith("]"):
            if in_general and cleaned and not wrote_key:
                out.append("incoming_path=%s\n" % cleaned)
                wrote_key = True
            in_general = stripped == "[General]"
            if in_general:
                saw_general = True
            out.append(line)
            continue
        if in_general and "=" in stripped and not stripped.startswith(("#", ";")):
            key = stripped.split("=", 1)[0].strip()
            if key in ("incoming_path", "incoming_path[$e]"):
                if cleaned and not wrote_key:
                    out.append("incoming_path=%s\n" % cleaned)
                    wrote_key = True
                continue
        out.append(line)

    if cleaned and not wrote_key:
        if not saw_general:
            if out and not out[-1].endswith("\n"):
                out[-1] += "\n"
            if out and out[-1].strip():
                out.append("\n")
            out.append("[General]\n")
        out.append("incoming_path=%s\n" % cleaned)

    parent = os.path.dirname(cfg)
    try:
        os.makedirs(parent, exist_ok=True)
        fd, tmp = tempfile.mkstemp(prefix=".config.", dir=parent)
        try:
            with os.fdopen(fd, "w", encoding="utf-8") as fh:
                fh.writelines(out)
            os.replace(tmp, cfg)
        except Exception:
            try:
                os.unlink(tmp)
            except OSError:
                pass
            raise
    except OSError as e:
        emit({"t": "error", "msg": "could not write share config (%s)" % e})
        return False
    return True


def emit(obj):
    try:
        sys.stdout.write(json.dumps(obj) + "\n")
        sys.stdout.flush()
    except (BrokenPipeError, ValueError):
        raise SystemExit(0)


class Bridge:
    def __init__(self):
        self.bus = Gio.bus_get_sync(Gio.BusType.SESSION, None)
        self.present = False
        self.pending = None
        self.subs = []
        self.last = None

    # ---------------------------------------------------------------- d-bus

    def call_at(self, dest, path, iface, method, args=None, reply=None):
        return self.bus.call_sync(dest, path, iface, method, args, reply,
                                  Gio.DBusCallFlags.NONE, TIMEOUT, None)

    def call(self, path, iface, method, args=None, reply=None):
        return self.call_at(SERVICE, path, iface, method, args, reply)

    def try_call(self, path, iface, method, args=None, reply=None):
        try:
            return self.call(path, iface, method, args, reply)
        except GLib.Error:
            return None

    def get_all(self, path, iface):
        r = self.try_call(path, PROPS_IFACE, "GetAll",
                          GLib.Variant("(s)", (iface,)),
                          GLib.VariantType("(a{sv})"))
        return r.unpack()[0] if r else {}

    def set_prop(self, path, iface, name, variant):
        return self.try_call(path, PROPS_IFACE, "Set",
                             GLib.Variant("(ssv)", (iface, name, variant)))

    # kdeconnect's numeric properties are int on some builds and qint64 on
    # others, and a mismatched signature is simply refused, so try both
    def set_number(self, path, iface, name, value):
        for code in ("x", "i", "u", "d"):
            if self.set_prop(path, iface, name, GLib.Variant(code, value)) is not None:
                return True
        return False

    def call_number(self, path, iface, method, prefix, value):
        for code in ("i", "x", "u", "d"):
            args = GLib.Variant("(%s%s)" % (prefix, code),
                                tuple(list(prefix and [value[0]] or []) + [value[-1]]))
            if self.try_call(path, iface, method, args) is not None:
                return True
        return False

    def children(self, path):
        r = self.try_call(path, "org.freedesktop.DBus.Introspectable", "Introspect")
        if not r:
            return []
        xml = r.unpack()[0]
        # only direct children, and only the <node name=".."/> stubs
        return re.findall(r'<node name="([^"/]+)"\s*/>', xml)

    def device_path(self, dev_id):
        return "%s/devices/%s" % (DAEMON_PATH, dev_id)

    # ------------------------------------------------------------- snapshot

    def plugin_state(self, base, nodes):
        out = {}
        if "battery" in nodes:
            p = self.get_all(base + "/battery", PLUGIN_IFACE % "battery")
            if p:
                out["battery"] = {
                    "charge": p.get("charge", -1),
                    "charging": bool(p.get("isCharging", False)),
                }
        if "connectivity_report" in nodes:
            p = self.get_all(base + "/connectivity_report",
                             PLUGIN_IFACE % "connectivity_report")
            if p:
                out["signal"] = {
                    "type": p.get("cellularNetworkType", ""),
                    "strength": p.get("cellularNetworkStrength", -1),
                }
        if "lockdevice" in nodes:
            p = self.get_all(base + "/lockdevice", PLUGIN_IFACE % "lockdevice")
            if p:
                out["locked"] = bool(p.get("isLocked", False))
        if "sftp" in nodes:
            r = self.try_call(base + "/sftp", PLUGIN_IFACE % "sftp", "isMounted",
                              None, GLib.VariantType("(b)"))
            mounted = bool(r.unpack()[0]) if r else False
            point = ""
            if mounted:
                m = self.try_call(base + "/sftp", PLUGIN_IFACE % "sftp",
                                  "mountPoint", None, GLib.VariantType("(s)"))
                point = m.unpack()[0] if m else ""
            out["sftp"] = {"mounted": mounted, "point": point}
        if "remotecommands" in nodes:
            p = self.get_all(base + "/remotecommands",
                             PLUGIN_IFACE % "remotecommands")
            raw = p.get("commands", "")
            try:
                parsed = json.loads(raw) if raw else {}
            except ValueError:
                parsed = {}
            out["commands"] = [
                {"key": k, "name": v.get("name", k), "cmd": v.get("command", "")}
                for k, v in parsed.items()
            ]
        if "share" in nodes:
            p = self.get_all(base + "/share", PLUGIN_IFACE % "share")
            out["share"] = {"dest": p.get("destUrl", "")}
        if "mprisremote" in nodes:
            p = self.get_all(base + "/mprisremote", PLUGIN_IFACE % "mprisremote")
            if p:
                out["mpris"] = {
                    "player": p.get("player", ""),
                    "players": list(p.get("playerList", [])),
                    "playing": bool(p.get("isPlaying", False)),
                    "title": p.get("title", ""),
                    "artist": p.get("artist", ""),
                    "album": p.get("album", ""),
                    "length": int(p.get("length", 0) or 0),
                    "position": int(p.get("position", 0) or 0),
                    "volume": int(p.get("volume", -1) or -1),
                    "canSeek": bool(p.get("canSeek", False)),
                    "art": p.get("albumArtUrl", "") or p.get("localAlbumArtUrl", ""),
                }
        if "remotesystemvolume" in nodes:
            r = self.try_call(base + "/remotesystemvolume",
                              PLUGIN_IFACE % "remotesystemvolume", "sinks",
                              None, GLib.VariantType("(s)"))
            try:
                out["sinks"] = json.loads(r.unpack()[0]) if r else []
            except ValueError:
                out["sinks"] = []
        if "remotekeyboard" in nodes:
            p = self.get_all(base + "/remotekeyboard",
                             PLUGIN_IFACE % "remotekeyboard")
            out["keyboard"] = bool(p.get("remoteState", False))
        if "notifications" in nodes:
            out["notifications"] = self.notifications(base)
        return out

    def notifications(self, base):
        r = self.try_call(base + "/notifications",
                          PLUGIN_IFACE % "notifications", "activeNotifications",
                          None, GLib.VariantType("(as)"))
        if not r:
            return []
        out = []
        iface = PLUGIN_IFACE % "notifications" + ".notification"
        for nid in r.unpack()[0]:
            p = self.get_all(base + "/notifications/" + nid, iface)
            if not p:
                continue
            out.append({
                "id": nid,
                "app": p.get("appName", ""),
                "title": p.get("title", ""),
                "text": p.get("text", ""),
                "ticker": p.get("ticker", ""),
                "icon": p.get("iconPath", "") if p.get("hasIcon", False) else "",
                "dismissable": bool(p.get("dismissable", False)),
                "replyId": p.get("replyId", ""),
                "silent": bool(p.get("silent", False)),
            })
        return out

    def snapshot(self):
        if not self.present:
            return {"t": "state", "running": False, "devices": [],
                    "selfId": "", "selfName": "", "backends": [], "requests": [],
                    "defaultDest": default_download_dir()}

        r = self.try_call(DAEMON_PATH, DAEMON_IFACE, "devices", None,
                          GLib.VariantType("(as)"))
        ids = r.unpack()[0] if r else []

        devices = []
        for dev_id in ids:
            base = self.device_path(dev_id)
            p = self.get_all(base, DEVICE_IFACE)
            if not p:
                continue
            reachable = bool(p.get("isReachable", False))
            nodes = self.children(base) if reachable else []
            loaded = self.try_call(base, DEVICE_IFACE, "loadedPlugins", None,
                                   GLib.VariantType("(as)"))
            dev = {
                "id": dev_id,
                "name": p.get("name", dev_id),
                "type": p.get("type", "unknown"),
                "reachable": reachable,
                "paired": bool(p.get("isPaired", False)),
                "pairRequested": bool(p.get("isPairRequested", False)),
                "pairRequestedByPeer": bool(p.get("isPairRequestedByPeer", False)),
                "pairState": p.get("pairState", 0),
                "key": p.get("verificationKey", ""),
                "addresses": list(p.get("reachableAddresses", [])),
                "links": list(p.get("activeProviderNames", [])),
                "supported": sorted(p.get("supportedPlugins", [])),
                "loaded": sorted(loaded.unpack()[0]) if loaded else [],
                "plugins": nodes,
            }
            dev.update(self.plugin_state(base, nodes))
            if dev["paired"] or "share" in dev:
                dbus_dest = dev.get("share", {}).get("dest", "")
                dev["share"] = read_share_dest(dev_id, dev["name"], dbus_dest)
            devices.append(dev)

        devices.sort(key=lambda d: (not d["reachable"], not d["paired"],
                                    d["name"].lower()))

        name = self.try_call(DAEMON_PATH, DAEMON_IFACE, "announcedName", None,
                             GLib.VariantType("(s)"))
        self_id = self.try_call(DAEMON_PATH, DAEMON_IFACE, "selfId", None,
                                GLib.VariantType("(s)"))
        daemon = self.get_all(DAEMON_PATH, DAEMON_IFACE)
        lp = self.try_call(DAEMON_PATH, DAEMON_IFACE, "linkProviders", None,
                           GLib.VariantType("(as)"))
        backends = []
        for entry in (lp.unpack()[0] if lp else []):
            bits = entry.split("|")
            if len(bits) >= 3:
                backends.append({"name": bits[0], "enabled": bits[2] == "enabled"})

        return {
            "t": "state",
            "running": True,
            "selfId": self_id.unpack()[0] if self_id else "",
            "selfName": name.unpack()[0] if name else "",
            "backends": backends,
            "requests": list(daemon.get("pairingRequests", []) or []),
            "defaultDest": default_download_dir(),
            "devices": devices,
        }

    def push(self):
        self.pending = None
        try:
            snap = self.snapshot()
        except GLib.Error as e:
            emit({"t": "error", "msg": str(e)})
            return False
        line = json.dumps(snap)
        if line != self.last:
            self.last = line
            sys.stdout.write(line + "\n")
            sys.stdout.flush()
        return False

    def schedule(self, delay=180):
        if self.pending is not None:
            GLib.source_remove(self.pending)
        self.pending = GLib.timeout_add(delay, self.push)

    # ------------------------------------------------------------- watching

    def on_signal(self, *_a):
        self.schedule()

    def watch(self):
        # one net cast: anything the service says is a reason to re-read it
        for iface in (DAEMON_IFACE, PROPS_IFACE, None):
            self.subs.append(self.bus.signal_subscribe(
                SERVICE, iface, None, None, None,
                Gio.DBusSignalFlags.NONE, self.on_signal))
        # pick up plugin config edits from kdeconnect-settings / other clients
        self.subs.append(self.bus.signal_subscribe(
            None, CONFIG_IFACE, "configChanged", None, None,
            Gio.DBusSignalFlags.NONE, self.on_signal))

        def appeared(_c, _n, _owner):
            self.present = True
            self.schedule(60)

        def vanished(_c, _n):
            self.present = False
            self.schedule(60)

        Gio.bus_watch_name_on_connection(
            self.bus, SERVICE, Gio.BusNameWatcherFlags.AUTO_START,
            appeared, vanished)

    # ------------------------------------------------------------- commands

    # ------------------------------------------------------------ file picker

    def pick_files(self, dev_id, title):
        """Open the desktop's own file chooser, then hand the picks to the phone."""
        token = "lucid%d" % (GLib.get_monotonic_time() % 100000)
        who = self.bus.get_unique_name()[1:].replace(".", "_")
        path = "/org/freedesktop/portal/desktop/request/%s/%s" % (who, token)

        def responded(_c, _s, _p, _i, _sig, params):
            self.bus.signal_unsubscribe(sub)
            code, results = params.unpack()
            if code != 0:
                return
            uris = results.get("uris", [])
            if uris:
                self.try_call(self.device_path(dev_id) + "/share",
                              PLUGIN_IFACE % "share", "shareUrls",
                              GLib.Variant("(as)", (uris,)))
                emit({"t": "sent", "id": dev_id, "count": len(uris)})

        sub = self.bus.signal_subscribe(
            "org.freedesktop.portal.Desktop", "org.freedesktop.portal.Request",
            "Response", path, None, Gio.DBusSignalFlags.NONE, responded)

        opts = {
            "handle_token": GLib.Variant("s", token),
            "multiple": GLib.Variant("b", True),
            "modal": GLib.Variant("b", False),
        }
        try:
            self.call_at("org.freedesktop.portal.Desktop",
                         "/org/freedesktop/portal/desktop",
                         "org.freedesktop.portal.FileChooser", "OpenFile",
                         GLib.Variant("(ssa{sv})", ("", title, opts)),
                         GLib.VariantType("(o)"))
        except GLib.Error as e:
            self.bus.signal_unsubscribe(sub)
            emit({"t": "error", "msg": "no file chooser is available (%s)" % e.message})

    def notify_share_config(self, dev_id):
        safe_seg = re.sub(r"[^A-Za-z0-9_]", "_", dev_id)
        for obj_path in (
            "/kdeconnect/%s/kdeconnect_share" % safe_seg,
            "/modules/kdeconnect/devices/%s/kdeconnect_share" % safe_seg,
        ):
            try:
                self.bus.emit_signal(None, obj_path, CONFIG_IFACE, "configChanged", None)
            except GLib.Error:
                pass

    def paired_ids(self):
        r = self.try_call(DAEMON_PATH, DAEMON_IFACE, "devices", None,
                          GLib.VariantType("(as)"))
        ids = r.unpack()[0] if r else []
        out = []
        for did in ids:
            p = self.get_all(self.device_path(did), DEVICE_IFACE)
            if p and p.get("isPaired", False):
                out.append(did)
        return out

    def set_dest(self, dev_id, path):
        targets = [dev_id] if dev_id else self.paired_ids()
        changed = False
        for did in targets:
            if write_share_dest(did, path):
                self.notify_share_config(did)
                changed = True
        if changed:
            self.schedule(20)

    def open_dest(self, dev_id):
        dest = default_download_dir()
        if dev_id:
            dev_name = ""
            dbus_dest = ""
            base = self.device_path(dev_id)
            p = self.get_all(base, DEVICE_IFACE)
            if p:
                dev_name = p.get("name", "")
            sp = self.get_all(base + "/share", PLUGIN_IFACE % "share")
            if sp:
                dbus_dest = sp.get("destUrl", "")
            dest = read_share_dest(dev_id, dev_name, dbus_dest)["dest"]
        try:
            os.makedirs(dest, exist_ok=True)
            subprocess.Popen(
                ["xdg-open", dest],
                stdin=subprocess.DEVNULL,
                stdout=subprocess.DEVNULL,
                stderr=subprocess.DEVNULL,
                start_new_session=True,
            )
        except OSError as e:
            emit({"t": "error", "msg": "could not open folder (%s)" % e})

    def handle(self, msg):
        c = msg.get("c", "")
        dev_id = msg.get("id", "")
        base = self.device_path(dev_id) if dev_id else ""
        s = lambda v: GLib.Variant("(s)", (v,))  # noqa: E731

        if c == "refresh":
            self.schedule(10)
        elif c == "rescan":
            self.try_call(DAEMON_PATH, DAEMON_IFACE, "forceOnNetworkChange")
            self.schedule(700)
        elif c == "pair":
            self.try_call(base, DEVICE_IFACE, "requestPairing")
        elif c == "unpair":
            self.try_call(base, DEVICE_IFACE, "unpair")
        elif c == "accept":
            self.try_call(base, DEVICE_IFACE, "acceptPairing")
        elif c == "cancel":
            self.try_call(base, DEVICE_IFACE, "cancelPairing")
        elif c == "ring":
            self.try_call(base + "/findmyphone", PLUGIN_IFACE % "findmyphone", "ring")
        elif c == "ping":
            text = msg.get("text", "")
            if text:
                self.try_call(base + "/ping", PLUGIN_IFACE % "ping", "sendPing", s(text))
            else:
                self.try_call(base + "/ping", PLUGIN_IFACE % "ping", "sendPing")
        elif c == "clipboard":
            self.try_call(base + "/clipboard", PLUGIN_IFACE % "clipboard",
                          "sendClipboard")
        elif c == "sharetext":
            self.try_call(base + "/share", PLUGIN_IFACE % "share", "shareText",
                          s(msg.get("text", "")))
        elif c == "shareurl":
            self.try_call(base + "/share", PLUGIN_IFACE % "share", "shareUrl",
                          s(msg.get("url", "")))
        elif c == "lock":
            self.set_prop(base + "/lockdevice", PLUGIN_IFACE % "lockdevice",
                          "isLocked", GLib.Variant("b", bool(msg.get("v", True))))
        elif c == "mount":
            self.try_call(base + "/sftp", PLUGIN_IFACE % "sftp", "mount")
            self.schedule(1500)
        elif c == "unmount":
            self.try_call(base + "/sftp", PLUGIN_IFACE % "sftp", "unmount")
            self.schedule(700)
        elif c == "browse":
            self.try_call(base + "/sftp", PLUGIN_IFACE % "sftp", "startBrowsing")
        elif c == "plugin":
            self.try_call(base, DEVICE_IFACE, "setPluginEnabled",
                          GLib.Variant("(sb)", (msg.get("name", ""),
                                                bool(msg.get("v", True)))))
            self.schedule(400)
        elif c == "runcmd":
            self.try_call(base + "/remotecommands", PLUGIN_IFACE % "remotecommands",
                          "triggerCommand", s(msg.get("key", "")))
        elif c == "sms":
            self.try_call(base + "/sms", PLUGIN_IFACE % "sms", "launchApp")
        elif c == "setname":
            self.try_call(DAEMON_PATH, DAEMON_IFACE, "setAnnouncedName",
                          s(msg.get("name", "")))
            self.schedule(300)
        elif c == "pickfiles":
            self.pick_files(dev_id, msg.get("title", "Send to your device"))
        elif c == "sharefiles":
            self.try_call(base + "/share", PLUGIN_IFACE % "share", "shareUrls",
                          GLib.Variant("(as)", (msg.get("uris", []),)))
        elif c == "opendest":
            self.open_dest(dev_id)
        elif c == "setdest":
            self.set_dest(dev_id, msg.get("path", ""))
        elif c == "mpris":
            mp = base + "/mprisremote"
            iface = PLUGIN_IFACE % "mprisremote"
            act = msg.get("action", "")
            if act == "player":
                self.set_prop(mp, iface, "player",
                              GLib.Variant("s", msg.get("name", "")))
            elif act == "volume":
                self.set_number(mp, iface, "volume", int(msg.get("v", 0)))
            elif act == "position":
                self.set_number(mp, iface, "position", int(msg.get("v", 0)))
            elif act == "seek":
                self.call_number(mp, iface, "seek", "", (int(msg.get("v", 0)),))
            elif act == "refresh":
                self.try_call(mp, iface, "requestPlayerList")
            else:
                self.try_call(mp, iface, "sendAction", s(act))
            self.schedule(500)
        elif c == "sinkvolume":
            self.call_number(base + "/remotesystemvolume",
                             PLUGIN_IFACE % "remotesystemvolume", "sendVolume",
                             "s", (msg.get("name", ""), int(msg.get("v", 0))))
            self.schedule(500)
        elif c == "sinkmute":
            self.try_call(base + "/remotesystemvolume",
                          PLUGIN_IFACE % "remotesystemvolume", "sendMuted",
                          GLib.Variant("(sb)", (msg.get("name", ""),
                                                bool(msg.get("v", False)))))
            self.schedule(500)
        elif c == "dismiss":
            self.try_call(base + "/notifications/" + msg.get("nid", ""),
                          PLUGIN_IFACE % "notifications" + ".notification",
                          "dismiss")
            self.schedule(300)
        elif c == "notifreply":
            self.try_call(base + "/notifications/" + msg.get("nid", ""),
                          PLUGIN_IFACE % "notifications" + ".notification",
                          "sendReply", s(msg.get("text", "")))
        elif c == "cursor":
            self.try_call(base + "/remotecontrol", PLUGIN_IFACE % "remotecontrol",
                          "moveCursor",
                          GLib.Variant("((ii))", ((int(msg.get("dx", 0)),
                                                   int(msg.get("dy", 0))),)))
        elif c == "click":
            self.try_call(base + "/remotecontrol", PLUGIN_IFACE % "remotecontrol",
                          "sendCommand",
                          GLib.Variant("(sb)", (msg.get("name", "singleclick"),
                                                True)))
        elif c == "key":
            self.try_call(base + "/remotekeyboard",
                          PLUGIN_IFACE % "remotekeyboard", "sendKeyPress",
                          GLib.Variant("(sibbbb)", (msg.get("text", ""),
                                                    int(msg.get("special", 0)),
                                                    bool(msg.get("shift", False)),
                                                    bool(msg.get("ctrl", False)),
                                                    bool(msg.get("alt", False)),
                                                    True)))
        elif c == "backend":
            self.try_call(DAEMON_PATH, DAEMON_IFACE, "setLinkProviderState",
                          GLib.Variant("(sb)", (msg.get("name", ""),
                                                bool(msg.get("v", True)))))
            self.schedule(400)
        elif c == "canceljob":
            job_tracker.cancel_job(msg.get("path", ""))
        return False

    def reader(self):
        for line in sys.stdin:
            line = line.strip()
            if not line:
                continue
            try:
                msg = json.loads(line)
            except ValueError:
                continue
            GLib.idle_add(self.handle, msg)
        GLib.idle_add(lambda: loop.quit())


bridge = Bridge()
job_tracker = JobTrackerServer(bridge.bus)
job_tracker.start()
loop = GLib.MainLoop()
bridge.watch()
threading.Thread(target=bridge.reader, daemon=True).start()
bridge.schedule(40)
try:
    loop.run()
except KeyboardInterrupt:
    pass
