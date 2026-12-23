# LucidCare

LucidCare brings hardware monitoring, Snapper snapshot management, system maintenance, storage cleanup, and app management into one Quickshell window for CachyOS, Hyprland, and Lucid. It uses Lucid's Material 3 Expressive components and theme.

## Features

1. **Overview** (`overview`). See system health, CPU usage and temperature, memory and Zram, root filesystem usage, NVMe temperature, power, and available sensor readings. The hybrid graphics panel lists Intel Iris Xe clock speeds and NVIDIA usage, power, temperature, VRAM, and active processes when available. It avoids polling NVIDIA while the GPU is suspended in D3cold.
2. **Btrfs** (`btrfs`). View allocations, mounted subvolumes, Snapper snapshots, and Limine sync status. Search snapshots, inspect pre/post changes, and follow the Limine recovery guide. Creating or removing snapshots requires administrator authentication. Important snapshots must be unlocked before removal. If Snapper restricts read access, load snapshots once as administrator or grant read access to the wheel group with `ALLOW_GROUPS=wheel` and `SYNC_ACL=yes`.
3. **System** (`system`). Review failed system and user systemd units, restart units, check pending repository updates with `checkupdates`, and launch updates in a terminal with `pacman -Syu` or `paru -Syu`. Review orphaned packages and `.pacnew` or `.pacsave` files. Compare files in Meld, merge them in a terminal, or run interactive `pacdiff`. The scheduler picker shows the schedulers reported by `scx_loader`. The boot log groups repeated errors and can hide ACPI patterns.
4. **Cleaner** (`cleaner`). Review Pacman and paru caches, regenerable Lucid image caches, old configuration backups, system logs, and Trash. LucidCare shows the selected targets before cleanup and reports the result for each category. Cleanup uses `paccache -rk2` and `journalctl --vacuum-time=14d` for the categories that require administrator access. The folder list shows the largest immediate subfolders of your home directory.
5. **Apps** (`apps`).
   - **Installed** lists explicitly installed Pacman packages, Flatpak apps, and local programs with launchers in `~/.local/share/applications`. Search, filter by source or GUI support, and sort by name, size, or recent installation. For manual apps, the launcher creation date is an estimate when available. Foreign packages appear under **AUR**, which also includes locally built packages that Pacman classifies as foreign.
   - Package details show the source, description, launcher, and installation date when available. Review the removal preview before uninstalling. For supported manual installs, LucidCare moves the launcher, program, and associated icon to Trash. Other manual launchers offer **Open location**. A warning appears when a binary's architecture differs from the host's.
   - **Startup** shares the app list and XDG autostart settings with Lucid Settings. Add, enable, disable, or remove startup entries. Changes take effect at the next sign-in.
   - **Default Apps** shows the handlers that GIO reports for common file types and links. Change a single type or apply an app across supported types in a category. Unsupported types are skipped and listed. **Undo** restores the previous user associations if they have not changed since the last operation.
   - **Memory** groups your running programs into **Apps** with mapped Hyprland windows, **Background**, and protected **System** processes. Sort each group by name, process count, or memory. Program memory uses proportional set size (PSS) to divide shared memory among the processes that use it. Open a row to inspect its processes and redacted commands. Use the row menu to request Quit. Force quit is offered only if a process survives the first request.
   - **History** shows install, removal, and upgrade events from `/var/log/pacman.log` and `flatpak history`, sorted by time.

## Run LucidCare

Open **LucidCare** from the launcher or use the `lucidcare` command. In a source checkout, the launcher script is `./lucidcare/care`.

```bash
lucidcare                   # Open Overview
lucidcare btrfs             # Open Btrfs
lucidcare system            # Open System
lucidcare cleaner           # Open Cleaner
lucidcare apps              # Open Apps
lucidcare --check           # Print a one-shot health report as JSON
lucidcare --check --notify  # Send a desktop notification if an issue is found
lucidcare --dev overview    # Run with hot reload and terminal logs
lucidcare --install         # Install or refresh the desktop entry
lucidcare --quit            # Stop the running instance
```

## Keyboard shortcuts

| Shortcut | Action |
| --- | --- |
| `Ctrl+1` through `Ctrl+5` | Open Overview, Btrfs, System, Cleaner, or Apps |
| `Ctrl+Tab` / `Ctrl+Shift+Tab` | Move to the next or previous tab |
| `F5` / `Ctrl+R` | Refresh the active page |
| `Ctrl+W` / `Ctrl+Q` | Close the window. The instance exits after five minutes of inactivity. |
| `Esc` | Close the active dialog |

## Architecture

- [`care.qml`](../care.qml) is the Quickshell entry point, linked at `~/.config/quickshell/care.qml`.
- [`care`](care) opens the single-instance window through IPC and installs `~/.local/share/applications/lucid.care.desktop`.
- [`CareApp.qml`](CareApp.qml) manages requests, state, and idle shutdown. [`CareWindow.qml`](CareWindow.qml) hosts the pages in a native Lucid window.
- [`cared.py`](cared.py) provides the Python JSON-lines backend. [`apps.py`](apps.py) handles the package inventory, history, and default app associations.
- [`app_memory.py`](app_memory.py) reads PSS from Linux and uses PID file descriptors to revalidate targets before signaling them.
- [`pages/`](pages/) contains the five pages and the Apps subtabs. [`components/`](components/) contains reusable controls and cards.
- [`PLAN.md`](PLAN.md) records the development plan.

The optional Hyprland rule `float-lucid-care` in `~/.config/hypr/modules/user.lua` can float and center the `lucid.care` window.

## Tests

```bash
bash -n lucidcare/care
python3 -m py_compile lucidcare/apps.py lucidcare/app_memory.py lucidcare/cared.py
python3 -m unittest discover -s lucidcare/tests -v
```
