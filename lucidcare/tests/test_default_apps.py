"""Exercise the GIO transaction wrapper without writing live associations."""

from pathlib import Path
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import apps


class DefaultAppsTests(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.path = Path(directory.name) / "mimeapps.list"
        config = patch.dict("os.environ", {"XDG_CONFIG_HOME": directory.name})
        config.start()
        self.addCleanup(config.stop)
        self.batch = apps.DefaultAppChanges()
        self.old = b"[Default Applications]\nvideo/mp4=vlc.desktop;\n"
        self.path.write_bytes(self.old)
        self.request = [
            {"mime": "video/mp4", "previous": "vlc.desktop"},
            {"mime": "video/webm", "previous": "vlc.desktop"},
        ]

    def test_skip_unsupported_and_undo_preserves_exact_file(self):
        def set_handler(mime, desktop, previous):
            self.path.write_bytes(self.old.replace(b"vlc.desktop", b"mpv.desktop"))
            return {"ok": True}

        with patch.object(apps, "mime_handlers", side_effect=[
            ("vlc.desktop", ["vlc.desktop", "mpv.desktop"]), ("vlc.desktop", ["vlc.desktop"])
        ]), patch.object(apps, "set_default_app", side_effect=set_handler) as apply:
            result = self.batch.apply(self.request, "mpv.desktop")

        self.assertEqual(result["changed"], ["video/mp4"])
        self.assertEqual(result["skipped"], ["video/webm"])
        apply.assert_called_once_with("video/mp4", "mpv.desktop", "vlc.desktop")
        self.assertTrue(self.batch.undo(result["token"])["ok"])
        self.assertEqual(self.path.read_bytes(), self.old)

    def test_failure_after_a_write_restores_original(self):
        def set_handler(mime, desktop, previous):
            if mime == "video/webm":
                return {"ok": False, "detail": "mock failure"}
            self.path.write_bytes(b"mock new associations")
            return {"ok": True}

        with patch.object(apps, "mime_handlers", return_value=("vlc.desktop", ["vlc.desktop", "mpv.desktop"])), \
                patch.object(apps, "set_default_app", side_effect=set_handler):
            self.assertFalse(self.batch.apply(self.request, "mpv.desktop")["ok"])

        self.assertEqual(self.path.read_bytes(), self.old)

    def test_undo_refuses_newer_external_edits(self):
        self.batch.undo_record = ("token", self.path, self.old, b"expected")
        self.path.write_bytes(b"newer")
        self.assertFalse(self.batch.undo("token")["ok"])
        self.assertEqual(self.path.read_bytes(), b"newer")

    def test_mime_parser_deduplicates_registered_and_recommended_apps(self):
        output = ('Default application for “video/mp4”: vlc.desktop\n'
                  'Registered applications:\n\tvlc.desktop\n\tmpv.desktop\n'
                  'Recommended applications:\n\tmpv.desktop\n')
        with patch.object(apps, "gio_mime", return_value=subprocess.CompletedProcess([], 0, output, "")):
            self.assertEqual(apps.mime_handlers("video/mp4"), ("vlc.desktop", ["vlc.desktop", "mpv.desktop"]))
