"""Focused checks for package identity and history classification."""

import io
from pathlib import Path
import sys
import tempfile
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import apps


class AppsTests(unittest.TestCase):
    def test_manual_launcher_and_architecture_warning(self):
        with tempfile.TemporaryDirectory() as folder:
            home = Path(folder)
            launcher = home / ".local/share/applications/rustcord.desktop"
            launcher.parent.mkdir(parents=True)
            launcher.write_text("[Desktop Entry]\n")
            binary = home / ".local/bin/rustcord"
            binary.parent.mkdir(parents=True)
            icon = home / ".local/share/icons/hicolor/256x256/apps/rustcord.png"
            icon.parent.mkdir(parents=True)
            icon.write_bytes(b"png")
            header = bytearray(20)
            header[:6] = b"\x7fELF\x02\x01"
            header[18:20] = (183).to_bytes(2, "little")
            binary.write_bytes(header)
            entry = {"name": "RustCord", "icon": "rustcord", "exec": str(binary),
                     "description": "Discord client"}
            with patch.object(Path, "home", return_value=home), patch.object(
                apps, "command", return_value="1797951640"
            ), patch.object(apps.platform, "machine", return_value="x86_64"):
                found = apps.manual_apps({str(launcher): entry}, [])
                self.assertEqual(len(found), 1)
                self.assertEqual(found[0]["source"], "Manual")
                self.assertEqual(found[0]["installedAt"], 1797951640)
                self.assertEqual(found[0]["icon"], str(icon))
                self.assertTrue(found[0]["removable"])
                self.assertIn("AArch64", found[0]["warning"])
                self.assertEqual(apps.manual_apps({str(launcher): entry},
                                                  [{"id": "rustcord", "desktop": ""}]), [])

    def test_manual_uninstall_previews_owned_files_and_trashes_them(self):
        with tempfile.TemporaryDirectory() as folder:
            home = Path(folder)
            launcher = home / ".local/share/applications/rustcord.desktop"
            binary = home / ".local/bin/rustcord"
            icon = home / ".local/share/icons/hicolor/256x256/apps/rustcord.png"
            record = home / ".local/share/rustcord/install-path"
            for path in (launcher, binary, icon, record):
                path.parent.mkdir(parents=True, exist_ok=True)
            launcher.write_text("[Desktop Entry]\n")
            binary.write_bytes(b"program")
            icon.write_bytes(b"icon")
            record.write_text(str(binary))
            item = dict(id="rustcord", source="Manual", scope="user", version="",
                        desktop=str(launcher), manualPath=str(binary), icon=str(icon))
            calls = []
            def run(args, **kwargs):
                calls.append(args)
                return type("Result", (), {"returncode": 0, "stderr": ""})()
            with patch.object(Path, "home", return_value=home), patch.object(
                apps, "installed", return_value=[item]
            ), patch.object(apps, "command", return_value=""), patch.object(
                apps.subprocess, "run", side_effect=run
            ):
                preview = apps.uninstall_preview("rustcord", "Manual", "user")
                self.assertTrue(preview["ok"])
                self.assertEqual(preview["targets"], list(map(str, (icon, record, binary, launcher))))
                self.assertFalse(apps.uninstall("rustcord", "Manual", "user", "old")["ok"])
                self.assertTrue(apps.uninstall("rustcord", "Manual", "user", preview["token"])["ok"])
            self.assertEqual(calls, [["gio", "trash", "--", str(path)]
                                     for path in (icon, record, binary, launcher)])

    def test_project_launcher_has_no_automatic_uninstall(self):
        with tempfile.TemporaryDirectory() as folder:
            home = Path(folder)
            launcher = home / ".local/share/applications/lucid.care.desktop"
            binary = home / "Documents/Coding Project/lucid/lucidcare/care"
            launcher.parent.mkdir(parents=True)
            binary.parent.mkdir(parents=True)
            launcher.write_text("[Desktop Entry]\n")
            binary.write_text("#!/bin/sh\n")
            with patch.object(Path, "home", return_value=home):
                self.assertFalse(apps.manual_removable(launcher, binary))

    def test_size_units(self):
        self.assertEqual(apps.size_bytes("1.50 MiB"), 1572864)
        self.assertEqual(apps.size_bytes("47.6\u00a0MB"), 47600000)

    def test_flatpak_uninstall_targets_exact_installation(self):
        items = [dict(id="org.example.App", source="Flatpak", scope=scope, version="1.0")
                 for scope in ("user", "system", "work")]
        commands = []
        def run(args, **kwargs):
            commands.append(args)
            return type("Result", (), {"returncode": 0, "stdout": "", "stderr": ""})()
        with patch.object(apps, "installed", return_value=items), patch.object(apps.subprocess, "run", side_effect=run):
            for scope in ("user", "system", "work"):
                preview = apps.uninstall_preview("org.example.App", "Flatpak", scope)
                self.assertTrue(apps.uninstall("org.example.App", "Flatpak", scope, preview["token"])["ok"])
            self.assertFalse(apps.uninstall_preview("org.example.App", "Flatpak", "other")["ok"])
        self.assertEqual(commands, [
            ["flatpak", "uninstall", "--assumeyes", "--user", "org.example.App"],
            ["pkexec", "flatpak", "uninstall", "--assumeyes", "--system", "org.example.App"],
            ["pkexec", "flatpak", "uninstall", "--assumeyes", "--installation=work", "org.example.App"],
        ])

    def test_pacman_preview_and_stale_confirmation(self):
        item = dict(id="example", source="Repo", scope="system", version="1.0")
        commands = []
        def run(args, **kwargs):
            commands.append(args)
            output = "example\nunused-dependency\n" if args[0] == "pacman" else ""
            return type("Result", (), {"returncode": 0, "stdout": output, "stderr": ""})()
        with patch.object(apps, "installed", return_value=[item]), patch.object(apps.subprocess, "run", side_effect=run):
            preview = apps.uninstall_preview("example", "Repo", "system")
            self.assertEqual(preview["targets"], ["example", "unused-dependency"])
            self.assertFalse(apps.uninstall("example", "Repo", "system", "stale")["ok"])
            self.assertTrue(apps.uninstall("example", "Repo", "system", preview["token"])["ok"])
        self.assertEqual(commands[0], ["pacman", "-Rs", "--print", "--print-format", "%n", "example"])
        self.assertEqual(commands[-1], ["pkexec", "pacman", "-Rns", "--noconfirm", "example"])

    def test_pacman_dependency_error_names_blocking_package(self):
        item = dict(id="vim", source="Repo", scope="system", version="9")
        output = ":: removing vim breaks dependency 'vim' required by cachyos-zsh-config\n"
        error = "error: failed to prepare transaction (could not satisfy dependencies)\n"
        def run(args, **kwargs):
            return type("Result", (), {"returncode": 1, "stdout": output, "stderr": error})()
        with patch.object(apps, "installed", return_value=[item]), patch.object(
            apps.subprocess, "run", side_effect=run
        ):
            result = apps.uninstall_preview("vim", "Repo", "system")
        self.assertFalse(result["ok"])
        self.assertIn("cachyos-zsh-config", result["detail"])

    def test_recent_install_keeps_manual_dates_and_flatpak_scopes(self):
        items = [
            {"id": "local", "source": "Manual", "scope": "user", "installedAt": 42},
            {"id": "org.test.App", "source": "Flatpak", "scope": "user"},
            {"id": "org.test.App", "source": "Flatpak", "scope": "system"},
        ]
        events = [
            {"source": "Flatpak", "scope": "system", "name": "org.test.App",
             "action": "removed", "time": "2026-12-23T02:00:00+00:00"},
            {"source": "Flatpak", "scope": "user", "name": "org.test.App",
             "action": "upgraded", "time": "2026-12-23T01:00:00+00:00"},
            {"source": "Flatpak", "scope": "user", "name": "org.test.App",
             "action": "installed", "time": "1970-01-01T00:01:00+00:00"},
            {"source": "Flatpak", "scope": "system", "name": "org.test.App",
             "action": "installed", "time": "1970-01-01T00:00:30+00:00"},
        ]
        with patch.object(apps, "installed", return_value=items), patch.object(apps, "history", return_value=events):
            result = apps.overview()["items"]
        self.assertEqual([item.get("installedAt") for item in result], [42, 60, None])

    def test_flatpak_uninstall_is_removed_and_times_are_normalized(self):
        pacman = "[2026-12-22T23:00:00+0800] [ALPM] installed alpha (1-1)\n"
        flatpak = "2026-12-22T16:00:00Z\tUninstall\torg.example.App\tapp/org.example.App\tuser\n"
        with patch("builtins.open", return_value=io.StringIO(pacman)), patch.object(
            apps, "command", side_effect=lambda args, timeout=30: flatpak if "--user" in args else ""
        ):
            rows = apps.history()
        self.assertEqual([row["action"] for row in rows], ["removed", "installed"])
        self.assertEqual(rows[0]["name"], "org.example.App")


if __name__ == "__main__":
    unittest.main()
