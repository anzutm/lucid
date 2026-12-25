#!/usr/bin/env python3
"""Extract files passed by the desktop MIME handler, then open their results."""

import contextlib
import importlib.util
import io
import os
from pathlib import Path
import shutil
import subprocess
import sys

HERE = Path(__file__).resolve().parent
spec = importlib.util.spec_from_file_location("lumen_desktop", HERE.parent / "luciddesktop/desktop-icons.py")
desktop = importlib.util.module_from_spec(spec)
spec.loader.exec_module(desktop)


def main(paths):
    folders = []
    failed = False
    for argument in paths:
        archive = Path(argument).expanduser().resolve()
        output = io.StringIO()
        try:
            if not archive.is_file() or not archive.name.lower().endswith(desktop.ARCHIVES):
                raise ValueError("not a supported archive")
            with contextlib.redirect_stdout(output):
                desktop.extract(str(archive))
        except (SystemExit, OSError, ValueError) as exc:
            message = f"Could not extract {archive.name}: {exc}"
            print(message, file=sys.stderr)
            notifier = shutil.which("notify-send")
            if notifier:
                subprocess.run([notifier, "Lumen", message], check=False)
            failed = True
            continue
        result = archive.parent / output.getvalue().removesuffix("\n")
        folder = result if result.is_dir() and not result.is_symlink() else archive.parent
        # Lumen exchanges paths as lines. A file result is shown by opening its parent.
        folders.append(str(folder) if "\n" not in str(folder) else folder.as_uri())
    if folders:
        command = [str(HERE / "lumen"), *dict.fromkeys(folders)]
        status = subprocess.run(command, check=False).returncode
        return status or int(failed)
    return 1


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
