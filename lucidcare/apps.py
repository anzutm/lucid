"""Installed application and package history readers for LucidCare."""

from __future__ import annotations

import configparser
from datetime import datetime
import hashlib
import json
import os
from pathlib import Path
import platform
import re
import shlex
import shutil
import subprocess
import tempfile
import threading
import uuid
from typing import Any


def command(args: list[str], timeout: int = 30) -> str:
    try:
        result = subprocess.run(args, capture_output=True, text=True, timeout=timeout, check=False)
        return result.stdout if result.returncode == 0 else ""
    except (OSError, subprocess.TimeoutExpired):
        return ""


def size_bytes(label: str) -> int:
    match = re.match(r"\s*([\d.,]+)\s*([KMGT]?i?B)\b", label, re.I)
    if not match:
        return 0
    amount = float(match.group(1).replace(",", "."))
    unit = match.group(2).upper()
    factor = 1024 if "I" in unit else 1000
    power = {"B": 0, "K": 1, "M": 2, "G": 3, "T": 4}[unit[0] if len(unit) > 1 else "B"]
    return round(amount * factor ** power)


def desktop_entries(include_no_display: bool = False) -> tuple[dict[str, dict[str, str]], dict[str, dict[str, str]]]:
    by_path: dict[str, dict[str, str]] = {}
    by_id: dict[str, dict[str, str]] = {}
    roots = [Path("/usr/share/applications"), Path("/usr/local/share/applications")]
    home = Path.home()
    roots += [home / ".local/share/applications", home / ".local/share/flatpak/exports/share/applications",
              Path("/var/lib/flatpak/exports/share/applications")]
    for root in roots:
        if not root.is_dir():
            continue
        for path in root.rglob("*.desktop"):
            try:
                parser = configparser.ConfigParser(interpolation=None, strict=False)
                parser.optionxform = str
                parser.read(path, encoding="utf-8")
                entry = parser["Desktop Entry"]
                if (entry.get("Type") != "Application" or
                        (not include_no_display and entry.get("NoDisplay", "").lower() == "true")):
                    continue
                item = {"name": entry.get("Name", path.stem), "icon": entry.get("Icon", ""),
                        "desktop": str(path), "exec": entry.get("Exec", ""),
                        "description": entry.get("Comment", "")}
                by_path[str(path)] = item
                by_id[path.stem] = item
                if entry.get("X-Flatpak"):
                    by_id[entry["X-Flatpak"]] = item
            except (OSError, UnicodeError, configparser.Error, KeyError):
                continue
    return by_path, by_id


def launcher_binary(command_line: str) -> Path | None:
    try:
        tokens = shlex.split(command_line)
    except ValueError:
        return None
    if not tokens:
        return None
    if Path(tokens[0]).name == "env":
        tokens = tokens[1:]
        while tokens and re.fullmatch(r"[A-Za-z_][A-Za-z_0-9]*=.*", tokens[0]):
            tokens = tokens[1:]
    if not tokens or tokens[0].startswith("%"):
        return None
    candidate = tokens[0] if "/" in tokens[0] else shutil.which(tokens[0])
    if not candidate:
        return None
    path = Path(candidate).expanduser().resolve()
    return path if path.is_file() else None


def architecture_warning(path: Path) -> str:
    try:
        with path.open("rb") as stream:
            header = stream.read(20)
    except OSError:
        return ""
    if len(header) < 20 or not header.startswith(b"\x7fELF"):
        return ""
    machine = int.from_bytes(header[18:20], "little" if header[5] == 1 else "big")
    host = platform.machine().lower()
    expected = {"x86_64": 62, "aarch64": 183}.get(host)
    actual = {62: "x86_64", 183: "AArch64"}.get(machine, "")
    if expected and actual and machine != expected:
        return f"This {actual} binary may not run on your {host} computer."
    return ""


def local_icon(icon: str) -> str:
    if Path(icon).is_file():
        return icon
    if not re.fullmatch(r"[A-Za-z0-9_.-]+", icon):
        return icon
    root = Path.home() / ".local/share/icons/hicolor"
    for extension in ("png", "svg"):
        for path in root.glob(f"*/apps/{icon}.{extension}"):
            if path.is_file():
                return str(path)
    return icon


def manual_removable(desktop: Path, binary: Path) -> bool:
    """Only standalone user installs have a predictable set of removable files."""
    home = Path.home()
    if (desktop.parent != home / ".local/share/applications" or
            desktop.is_symlink() or not desktop.is_file() or
            binary.is_symlink() or not binary.is_file()):
        return False
    return ((binary.parent == home / ".local/bin" and binary.name == desktop.stem) or
            (binary.parent == home / "Applications" and binary.suffix.lower() == ".appimage"))


def launcher_created_at(path: Path) -> int | None:
    # Linux's Python stat_result may omit birth time even when statx provides it.
    value = command(["stat", "--format=%W", "--", str(path)], timeout=2).strip()
    return int(value) if value.isdecimal() and int(value) > 0 else None


def manual_apps(paths: dict[str, dict[str, str]], known: list[dict[str, Any]]) -> list[dict[str, Any]]:
    local_dir = Path.home() / ".local/share/applications"
    known_ids = {item["id"].casefold() for item in known}
    known_ids.update(Path(item["desktop"]).stem.casefold() for item in known if item.get("desktop"))
    result = []
    for filename, entry in paths.items():
        desktop = Path(filename)
        if desktop.parent != local_dir or desktop.stem.casefold() in known_ids:
            continue
        binary = launcher_binary(entry.get("exec", ""))
        if not binary:
            continue
        # User launchers may override package launchers. Skip binaries owned by pacman.
        if not binary.is_relative_to(Path.home()) and command(["pacman", "-Qoq", str(binary)]).strip():
            continue
        try:
            size = binary.stat().st_size
        except OSError:
            continue
        created = launcher_created_at(desktop)
        size_label = f"{size / 1024 ** 2:.1f} MiB" if size >= 1024 ** 2 else f"{size / 1024:.0f} KiB"
        result.append({"id": desktop.stem, "name": entry["name"], "version": "",
                       "source": "Manual", "scope": "user", "origin": "Local launcher",
                       "size": size_label, "sizeBytes": size,
                       "description": entry.get("description", ""), "installDate": "",
                       "installedAt": created, "launcherCreatedAt": created,
                       "icon": local_icon(entry["icon"]), "desktop": filename, "gui": True,
                       "manualPath": str(binary), "warning": architecture_warning(binary),
                       "removable": manual_removable(desktop, binary)})
    return result


def package_info() -> list[dict[str, Any]]:
    blocks = command(["pacman", "-Qei"]).split("\n\n")
    foreign = set(command(["pacman", "-Qmq"]).splitlines())
    packages = []
    for block in blocks:
        fields = dict(re.findall(r"^([^:\n]+?)\s+: (.*)$", block, re.M))
        name = fields.get("Name", "")
        if name:
            size = fields.get("Installed Size", "")
            packages.append({"id": name, "name": name, "version": fields.get("Version", ""),
                             "source": "AUR/Foreign" if name in foreign else "Repo",
                             "size": size, "sizeBytes": size_bytes(size),
                             "description": fields.get("Description", ""),
                             "installDate": fields.get("Install Date", ""),
                             "origin": fields.get("Installed From", ""),
                             "icon": "", "desktop": "", "gui": False, "scope": "system"})
    return packages


def installed() -> list[dict[str, Any]]:
    paths, ids = desktop_entries()
    packages = package_info()
    names = {p["id"] for p in packages}
    by_package = {p["id"]: p for p in packages}
    # One ownership scan associates .desktop launchers with explicit pacman packages.
    listing = command(["pacman", "-Ql", *names], timeout=45) if names else ""
    for line in listing.splitlines():
        owner, sep, path = line.partition(" ")
        if not sep or not path.endswith(".desktop") or path not in paths or owner not in names:
            continue
        item = by_package.get(owner)
        if item and not item["gui"]:
            item.update(paths[path])
            item["gui"] = True
    raw = command(["flatpak", "list", "--app",
                   "--columns=application,name,version,installation,size,origin"], timeout=30)
    for line in raw.splitlines():
        cols = line.split("\t")
        if len(cols) < 5 or not cols[0].strip():
            continue
        app_id = cols[0].strip()
        desktop = ids.get(app_id, {})
        packages.append({"id": app_id, "name": desktop.get("name", cols[1] or app_id),
                         "version": cols[2], "source": "Flatpak", "size": cols[4],
                         "sizeBytes": size_bytes(cols[4]), "installDate": "",
                         "scope": cols[3], "origin": cols[5] if len(cols) > 5 else "",
                         "description": "", "icon": desktop.get("icon", ""),
                         "desktop": desktop.get("desktop", ""), "gui": True})
    packages.extend(manual_apps(paths, packages))
    return sorted(packages, key=lambda p: p["name"].casefold())


PACMAN_EVENT = re.compile(
    r"^\[([^]]+)\] \[ALPM\] (installed|removed|upgraded) ([^ ]+) \((.+)\)$")


def history() -> list[dict[str, str]]:
    rows = []
    try:
        with open("/var/log/pacman.log", encoding="utf-8", errors="replace") as stream:
            for line in stream:
                match = PACMAN_EVENT.match(line.strip())
                if match:
                    when, action, name, detail = match.groups()
                    rows.append({"time": when, "action": action, "name": name,
                                 "detail": detail, "source": "Pacman"})
    except OSError:
        pass
    for scope in ("--system", "--user"):
        raw = command(["flatpak", "history", scope, "--reverse",
                       "--columns=time,change,application,ref,installation"], timeout=20)
        for line in raw.splitlines():
            parts = line.split("\t")
            if len(parts) < 3 or not parts[2].strip():
                continue
            change = parts[1].lower()
            action = ("removed" if "uninstall" in change else
                      "installed" if "install" in change else
                      "upgraded" if "update" in change else "")
            installation = parts[4].strip() if len(parts) > 4 else ""
            if action:
                rows.append({"time": parts[0], "action": action, "name": parts[2],
                             "detail": parts[3] if len(parts) > 3 else "",
                             "source": "Flatpak", "scope": installation or scope[2:]})
    def timestamp(row: dict[str, str]) -> float:
        try:
            return datetime.fromisoformat(row["time"].replace("Z", "+00:00")).timestamp()
        except ValueError:
            return 0.0
    return sorted(rows, key=timestamp, reverse=True)


def overview() -> dict[str, Any]:
    events = history()
    packages = installed()
    install_events = {}
    for event in events:
        if event["action"] not in ("installed", "removed"):
            continue
        if event["source"] == "Flatpak" and event.get("detail", "").startswith("runtime/"):
            continue
        install_events.setdefault((event["source"], event.get("scope", "system"), event["name"]), event)
    for item in packages:
        source = "Pacman" if item["source"] in ("Repo", "AUR/Foreign") else item["source"]
        event = install_events.get((source, item["scope"], item["id"]))
        if event and event["action"] == "installed":
            try:
                item["installedAt"] = datetime.fromisoformat(event["time"].replace("Z", "+00:00")).timestamp()
            except ValueError:
                continue
    return {"ev": "apps", "items": packages, "history": events}


def pacman_removal_error(output: str, item_id: str) -> str:
    blockers = re.findall(r"removing \S+ breaks dependency '[^']+' required by (\S+)", output)
    if blockers:
        return f"{item_id} is required by {', '.join(dict.fromkeys(blockers))}. Removal canceled."
    return output.strip() or "Could not check what would be removed."


def manual_uninstall_targets(current: dict[str, Any], items: list[dict[str, Any]]) -> list[Path]:
    home = Path.home()
    desktop = Path(current["desktop"])
    binary = Path(current["manualPath"])
    if not manual_removable(desktop, binary):
        return []
    if any(item is not current and item.get("manualPath") == str(binary) for item in items):
        return []
    paths, _ = desktop_entries()
    if any(filename != str(desktop) and launcher_binary(entry.get("exec", "")) == binary
           for filename, entry in paths.items()):
        return []
    if command(["pacman", "-Qoq", str(desktop)]).strip() or command(
            ["pacman", "-Qoq", str(binary)]).strip():
        return []

    # Move the launcher last, so a failed transfer leaves the app visible for retry.
    targets: list[Path] = []
    icon_name = current.get("icon", "")
    icon_shared = any(filename != str(desktop) and local_icon(entry.get("icon", "")) == icon_name
                      for filename, entry in paths.items())
    if icon_name and not icon_shared:
        if re.fullmatch(r"[A-Za-z0-9_.-]+", icon_name):
            targets.extend((home / ".local/share/icons/hicolor").glob(
                f"*/apps/{icon_name}.png"))
            targets.extend((home / ".local/share/icons/hicolor").glob(
                f"*/apps/{icon_name}.svg"))
        elif (Path(icon_name).parent.parent.parent == home / ".local/share/icons/hicolor" and
              Path(icon_name).parent.name == "apps" and Path(icon_name).stem == desktop.stem):
            targets.append(Path(icon_name))
        elif Path(icon_name) == home / ".local/share/cachyos-pi/appimage-icons" / f"{desktop.stem}.png":
            targets.append(Path(icon_name))

    if binary.parent == home / ".local/bin":
        record = home / ".local/share" / desktop.stem / "install-path"
        try:
            if record.read_text(encoding="utf-8").strip() == str(binary):
                targets.append(record)
        except OSError:
            pass
    targets.extend([binary, desktop])
    def local_file(path: Path) -> bool:
        try:
            return path.is_file() and path.resolve() == path
        except (OSError, RuntimeError):
            return False

    if not local_file(binary) or not local_file(desktop):
        return []
    return [path for path in targets if local_file(path)]


def uninstall_preview(item_id: str, source: str, scope: str) -> dict[str, Any]:
    items = installed()
    current = next((p for p in items if p["id"] == item_id and
                    p["source"] == source and p["scope"] == scope), None)
    if current is None or source not in ("Repo", "AUR/Foreign", "Flatpak", "Manual"):
        return {"ok": False, "detail": "The application is no longer available. Refresh the list."}
    if source == "Manual":
        files = manual_uninstall_targets(current, items)
        if not files:
            return {"ok": False, "detail": "This manual installation cannot be removed safely by LucidCare."}
        targets = [str(path) for path in files]
        try:
            stats = [(path.stat().st_ino, path.stat().st_size, path.stat().st_mtime_ns)
                     for path in files]
        except OSError:
            return {"ok": False, "detail": "Installation files have changed. Refresh the list."}
        identity = [item_id, source, scope, targets, stats]
    elif source == "Flatpak":
        targets = [item_id + " (" + scope + ")"]
    else:
        try:
            # Pacman rejects --nosave together with --print. Only backup handling differs.
            result = subprocess.run(["pacman", "-Rs", "--print", "--print-format", "%n", item_id],
                                    capture_output=True, text=True, timeout=15, check=False)
        except (OSError, subprocess.TimeoutExpired) as exc:
            return {"ok": False, "detail": str(exc)}
        if result.returncode != 0:
            return {"ok": False, "detail": pacman_removal_error(result.stdout + result.stderr, item_id)}
        targets = result.stdout.splitlines()
    if not targets:
        return {"ok": False, "detail": "Nothing is scheduled for removal. Refresh the list."}
    if source != "Manual":
        identity = [item_id, source, scope, current["version"], targets]
    token = hashlib.sha256(json.dumps(identity, ensure_ascii=False).encode()).hexdigest()
    return {"ok": True, "targets": targets, "token": token}


def uninstall(item_id: str, source: str, scope: str, token: str) -> dict[str, Any]:
    preview = uninstall_preview(item_id, source, scope)
    if not preview.get("ok"):
        return preview
    if token != preview["token"]:
        return {"ok": False, "detail": "The file list has changed. Review it before removing anything."}
    if source == "Manual":
        moved = []
        for path in preview["targets"]:
            try:
                result = subprocess.run(["gio", "trash", "--", path], capture_output=True,
                                        text=True, timeout=30, check=False)
            except (OSError, subprocess.TimeoutExpired) as exc:
                return {"ok": False, "detail": str(exc), "changed": bool(moved)}
            if result.returncode != 0:
                return {"ok": False, "detail": result.stderr.strip() or
                        "Could not move files to Trash.", "changed": bool(moved)}
            moved.append(path)
        return {"ok": True, "removed": moved}
    if source == "Flatpak":
        option = "--user" if scope == "user" else (
            "--system" if scope == "system" else "--installation=" + scope)
        command_line = ["flatpak", "uninstall", "--assumeyes", option, item_id]
        if scope != "user":
            command_line.insert(0, "pkexec")
    else:
        command_line = ["pkexec", "pacman", "-Rns", "--noconfirm", item_id]
    try:
        result = subprocess.run(command_line, capture_output=True, text=True, timeout=300, check=False)
    except (OSError, subprocess.TimeoutExpired) as exc:
        return {"ok": False, "detail": str(exc)}
    if result.returncode != 0:
        detail = (result.stderr or result.stdout).strip().splitlines()
        return {"ok": False, "detail": detail[-1] if detail else "Authentication was canceled or removal failed."}
    return {"ok": True, "removed": preview["targets"]}


# Use separate MIME types even when they look similar in the UI. Selecting an
# MP4 handler must not silently change MKV, or HTTPS change HTTP.
DEFAULT_TYPES = (
    ("video/mp4", "MP4 video", ".mp4"),
    ("video/x-matroska", "Matroska video", ".mkv"),
    ("video/webm", "WebM video", ".webm"),
    ("audio/mpeg", "MP3 audio", ".mp3"),
    ("audio/flac", "FLAC audio", ".flac"),
    ("audio/x-wav", "WAV audio", ".wav"),
    ("image/jpeg", "JPEG image", ".jpg, .jpeg"),
    ("image/png", "PNG image", ".png"),
    ("image/webp", "WebP image", ".webp"),
    ("image/svg+xml", "SVG image", ".svg"),
    ("application/pdf", "PDF document", ".pdf"),
    ("text/plain", "Plain text", ".txt"),
    ("application/zip", "ZIP archive", ".zip"),
    ("application/vnd.rar", "RAR archive", ".rar"),
    ("application/x-7z-compressed", "7z archive", ".7z"),
    ("application/gzip", "gzip archive", ".gz"),
    ("text/html", "HTML file", ".html"),
    ("x-scheme-handler/http", "HTTP links", "http://"),
    ("x-scheme-handler/https", "HTTPS links", "https://"),
    ("x-scheme-handler/mailto", "Email links", "mailto:"),
    ("inode/directory", "Folder", ""),
)
DEFAULT_MIMES = {row[0] for row in DEFAULT_TYPES}


def gio_mime(mime: str, desktop_id: str = "") -> subprocess.CompletedProcess[str]:
    args = ["gio", "mime", mime]
    if desktop_id:
        args.append(desktop_id)
    return subprocess.run(args, capture_output=True, text=True, timeout=5,
                          env={**os.environ, "LC_ALL": "C"}, check=False)


def mime_handlers(mime: str) -> tuple[str, list[str]]:
    result = gio_mime(mime)
    if result.returncode != 0:
        raise RuntimeError(result.stderr.strip() or f"Could not read associations for {mime}")
    active = ""
    candidates: list[str] = []
    for line in result.stdout.splitlines():
        if line.startswith("Default application for "):
            active = line.rsplit(": ", 1)[-1].strip()
            candidates.append(active)
        elif line[:1].isspace() and line.strip().endswith(".desktop"):
            candidates.append(line.strip())
    return active, list(dict.fromkeys(candidates))


def default_apps() -> dict[str, Any]:
    _, desktop_ids = desktop_entries(include_no_display=True)
    rows = []
    try:
        for mime, label, extensions in DEFAULT_TYPES:
            active, candidates = mime_handlers(mime)
            choices = []
            for desktop_id in candidates:
                metadata = desktop_ids.get(desktop_id.removesuffix(".desktop"), {})
                choices.append({"id": desktop_id, "name": metadata.get("name", desktop_id),
                                "icon": local_icon(metadata.get("icon", ""))})
            rows.append({"mime": mime, "label": label, "extensions": extensions,
                         "active": active, "choices": choices})
    except (OSError, RuntimeError, subprocess.TimeoutExpired) as exc:
        return {"ok": False, "detail": str(exc)}
    return {"ok": True, "items": rows}


def set_default_app(mime: str, desktop_id: str, previous: str) -> dict[str, Any]:
    if mime not in DEFAULT_MIMES:
        return {"ok": False, "detail": "File type not supported"}
    try:
        active, candidates = mime_handlers(mime)
        if desktop_id not in candidates:
            return {"ok": False, "detail": "This application is not registered for this file type"}
        if active == desktop_id:
            return {"ok": True, "active": active}
        if active != previous:
            return {"ok": False, "detail": "The default app has changed. Refresh the list and review your selection."}
        result = gio_mime(mime, desktop_id)
        if result.returncode != 0:
            return {"ok": False, "detail": result.stderr.strip() or "Could not save the default app"}
        verified, _ = mime_handlers(mime)
        if verified != desktop_id:
            return {"ok": False, "detail": "The desktop still uses another app for this file type"}
        return {"ok": True, "active": verified}
    except (OSError, RuntimeError, subprocess.TimeoutExpired) as exc:
        return {"ok": False, "detail": str(exc)}


class DefaultAppChanges:
    """Apply one confirmed change and retain the exact previous user associations."""

    def __init__(self) -> None:
        self.lock = threading.Lock()
        self.undo_record: tuple[str, Path, bytes | None, bytes | None] | None = None

    @staticmethod
    def read(path: Path) -> bytes | None:
        try:
            return path.read_bytes()
        except FileNotFoundError:
            return None

    @staticmethod
    def restore(path: Path, data: bytes | None) -> None:
        if data is None:
            path.unlink(missing_ok=True)
            return
        with tempfile.NamedTemporaryFile(dir=path.parent, delete=False) as file:
            temp = Path(file.name)
            try:
                file.write(data)
                file.close()
                temp.replace(path)
            finally:
                temp.unlink(missing_ok=True)

    def apply(self, changes: Any, desktop_id: str) -> dict[str, Any]:
        with self.lock:
            if not isinstance(changes, list) or not changes or len(changes) > len(DEFAULT_TYPES):
                return {"ok": False, "detail": "No file types to change"}
            types = {}
            for item in changes:
                if not isinstance(item, dict) or not isinstance(item.get("mime"), str):
                    return {"ok": False, "detail": "Invalid list of file types"}
                mime = item["mime"]
                previous = item.get("previous")
                if mime not in DEFAULT_MIMES or mime in types or not isinstance(previous, str):
                    return {"ok": False, "detail": "Invalid list of file types"}
                types[mime] = previous

            path = Path(os.environ.get("XDG_CONFIG_HOME") or Path.home() / ".config") / "mimeapps.list"
            if path.is_symlink():
                return {"ok": False, "detail": "The user association file is a symbolic link, so changes cannot be undone safely."}
            try:
                skipped = []
                wanted = {}
                for mime, previous in types.items():
                    active, candidates = mime_handlers(mime)
                    if active != previous:
                        return {"ok": False, "detail": "The default app has changed. Refresh the list and review your selection."}
                    if desktop_id not in candidates:
                        skipped.append(mime)
                    elif active != desktop_id:
                        wanted[mime] = previous
                if not wanted:
                    return {"ok": True, "changed": [], "skipped": skipped}
                before = self.read(path)
                for mime, previous in wanted.items():
                    result = set_default_app(mime, desktop_id, previous)
                    if not result["ok"]:
                        if self.read(path) != before:
                            self.restore(path, before)
                        return result
                after = self.read(path)
                token = uuid.uuid4().hex
                self.undo_record = (token, path, before, after)
                return {"ok": True, "token": token, "changed": list(wanted), "skipped": skipped}
            except (OSError, RuntimeError, subprocess.TimeoutExpired) as exc:
                return {"ok": False, "detail": str(exc)}

    def undo(self, token: str) -> dict[str, Any]:
        with self.lock:
            if self.undo_record is None or self.undo_record[0] != token:
                return {"ok": False, "detail": "This change can no longer be undone"}
            _, path, before, after = self.undo_record
            try:
                if path.is_symlink() or self.read(path) != after:
                    return {"ok": False, "detail": "Associations have changed since they were saved. Undo canceled."}
                self.restore(path, before)
                self.undo_record = None
                return {"ok": True}
            except OSError as exc:
                return {"ok": False, "detail": str(exc)}
