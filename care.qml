//@ pragma Env QSG_DISTANCEFIELD_ANTIALIASING=gray
// LucidCare: CachyOS, Btrfs & Hybrid GPU maintenance hub for Lucid.
// Runs as its own Quickshell instance beside the shell, started by lucidcare/care.
import QtQuick
import Quickshell
import qs.lucidcare

ShellRoot {
    // Keep the window alive unless CARE_DEV=1 is set for hot-reload during development.
    settings.watchFiles: Quickshell.env("CARE_DEV") === "1"

    CareApp {
    }
}
