"""Verify PSS grouping and user scope with a fake proc filesystem."""

from pathlib import Path
import os
import signal
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from app_memory import ProcessQuit, mapped_windows, process_role, protected, read_identity, running_apps, safe_command


class AppMemoryTests(unittest.TestCase):
    def test_groups_processes_and_uses_pss_not_rss(self):
        with tempfile.TemporaryDirectory() as tmp:
            proc = Path(tmp)
            for pid, uid, exe, pss in (
                (100, 1000, "/opt/browser", 50),
                (101, 1000, "/opt/browser", 25),
                (102, 1000, "/other/browser", 60),
                (103, 1001, "/opt/browser", 500),
                (104, 1000, "/opt/unknown", None),
            ):
                entry = proc / str(pid)
                entry.mkdir()
                (entry / "status").write_text(f"Uid:\t{uid}\t{uid}\nVmRSS:\t500 kB\n")
                (entry / "exe").symlink_to(exe)
                (entry / "smaps_rollup").write_text("" if pss is None else f"Rss: 500 kB\nPss: {pss} kB\n")
            result = running_apps(proc, uid=1000)
            self.assertEqual([item["bytes"] for item in result["items"]], [75 * 1024, 60 * 1024])
            self.assertEqual([item["pid"] for item in result["items"][0]["processes"]], [100, 101])
            self.assertEqual(result["unavailable"], 1)

    def test_display_command_redacts_credentials_without_guessing_roles(self):
        args = ["browser", "--type=renderer", "--token=alpha", "--password", "beta",
                "https://user:password@example.org/?token=gamma", "--extension-process",
                "--header=X-API-Key: delta", "-pomega"]
        text = safe_command(args)
        for secret in ("alpha", "beta", "gamma", "user:password", "delta", "omega"):
            self.assertNotIn(secret, text)
        self.assertIn("--type=renderer", text)
        self.assertEqual(process_role(args, "browser"), "Extension renderer")
        self.assertEqual(process_role(["browser", "site"], "browser"), "browser")

    def test_window_data_requires_a_mapped_client_with_a_pid(self):
        clients = '[{"pid":45,"initialClass":"editor","mapped":true},' \
                  '{"pid":46,"class":"editor","mapped":false},{"pid":-1,"mapped":true}]'
        with patch("app_memory.subprocess.run", return_value=subprocess.CompletedProcess([], 0, clients)):
            self.assertEqual(mapped_windows(), {45: "editor"})
        with patch("app_memory.subprocess.run", side_effect=FileNotFoundError):
            self.assertIsNone(mapped_windows())

    @patch("app_memory.ancestry", return_value=set())
    def test_window_groups_and_protected_python_are_independent(self, _ancestry):
        with tempfile.TemporaryDirectory() as tmp:
            proc = Path(tmp)
            for pid, args in [(100, b"python3.14\0cared.py\0"),
                              (101, b"python3.14\0editor.py\0"),
                              (102, b"python3.14\0worker.py\0"),
                              (103, b"daemon\0")]:
                entry = proc / str(pid)
                entry.mkdir()
                (entry / "status").write_text("Uid:\t1000\nVmRSS:\t500 kB\n")
                executable = "/bin/daemon" if pid == 103 else "/bin/python3.14"
                (entry / "exe").symlink_to(executable)
                (entry / "smaps_rollup").write_text("Pss: 20 kB\n")
                (entry / "cmdline").write_bytes(args)
                (entry / "stat").write_text(f"{pid} (test) S " + "1 " * 19)

            rows = {row["section"]: row for row in running_apps(proc, uid=1000, windows={101: "editor"})["items"]}
            self.assertEqual(set(rows), {"Apps", "Background", "System"})
            self.assertEqual(rows["Apps"]["windowClass"], "editor")
            self.assertEqual(rows["Apps"]["bytes"], 40 * 1024)
            self.assertEqual(rows["Apps"]["program"], rows["System"]["program"])
            self.assertNotEqual(rows["Apps"]["id"], rows["System"]["id"])
            self.assertEqual([process["pid"] for process in rows["Apps"]["processes"]], [101, 102])
            if hasattr(os, "pidfd_open") and hasattr(signal, "pidfd_send_signal"):
                self.assertTrue(all(process["canQuit"] for process in rows["Apps"]["processes"]))
            self.assertFalse(rows["System"]["processes"][0]["canQuit"])
            self.assertTrue(rows["System"]["processes"][0]["quitReason"])

    def test_rustc_distinguishes_verified_crate_names(self):
        self.assertEqual(process_role(["rustc", "--crate-name", "serde"], "rustc", "rustc"), "rustc · serde")
        self.assertEqual(process_role(["rustc", "--crate-name=lib_core"], "rustc", "rustc"), "rustc · lib_core")
        self.assertEqual(process_role(["rustc", "quoted.rs"], "rustc", "rustc"), "rustc")
        self.assertEqual(process_role(["tool", "--crate-name=serde"], "tool", "tool"), "tool")

    def test_desktop_and_lucidcare_are_protected(self):
        self.assertTrue(protected(45, "/usr/bin/Hyprland", ["Hyprland"], set()))
        self.assertTrue(protected(46, "/usr/bin/qs", ["qs"], set()))
        self.assertTrue(protected(47, "/usr/bin/python3", ["python3", "/mock/lucidcare/cared.py"], set()))
        self.assertTrue(protected(48, "/usr/bin/parent", ["parent"], {48}))
        self.assertFalse(protected(49, "/usr/bin/browser", ["browser"], set()))

    @unittest.skipUnless(hasattr(os, "pidfd_open") and hasattr(signal, "pidfd_send_signal"),
                         "pidfd signaling is required")
    def test_quit_then_force_only_for_a_confirmed_survivor(self):
        quitter = ProcessQuit(wait_seconds=0.15)
        program = 'import signal,time; signal.signal(signal.SIGTERM, signal.SIG_IGN); print("ready", flush=True); time.sleep(20)'
        with subprocess.Popen([sys.executable, "-c", program], stdout=subprocess.PIPE, text=True) as child:
            try:
                self.assertEqual(child.stdout.readline().strip(), "ready")
                path = Path("/proc") / str(child.pid)
                started, _ = read_identity(path)
                executable = os.readlink(path / "exe")
                invalid = quitter.request(executable, [{"pid": child.pid, "started": "1"}])
                self.assertFalse(invalid["ok"])
                self.assertEqual(child.poll(), None)
                self.assertFalse(quitter.force("invalid")["ok"])
                response = quitter.request(executable, [{"pid": child.pid, "started": started}])
                self.assertEqual(response["remaining"], 1)
                self.assertIsNone(child.poll())
                self.assertTrue(quitter.force(response["token"])["ok"])
                self.assertEqual(child.wait(timeout=3), -signal.SIGKILL)
                self.assertFalse(quitter.force(response["token"])["ok"])
            finally:
                if child.poll() is None:
                    child.kill()

    @unittest.skipUnless(hasattr(os, "pidfd_open") and hasattr(signal, "pidfd_send_signal"),
                         "pidfd signaling is required")
    def test_normal_quit_uses_sigterm_and_does_not_offer_force(self):
        quitter = ProcessQuit(wait_seconds=0.5)
        with subprocess.Popen(["sleep", "20"]) as child:
            try:
                path = Path("/proc") / str(child.pid)
                started, _ = read_identity(path)
                result = quitter.request(os.readlink(path / "exe"), [{"pid": child.pid, "started": started}])
                self.assertTrue(result["ok"])
                self.assertNotIn("token", result)
                self.assertEqual(child.wait(timeout=3), -signal.SIGTERM)
            finally:
                if child.poll() is None:
                    child.kill()
