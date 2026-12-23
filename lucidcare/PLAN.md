# LucidCare development plan

LucidCare is a Quickshell module built alongside Lucid Print and Lumen. The entry point is `care.qml`, linked at `~/.config/quickshell/care.qml`. The `lucidcare/` module is linked at `~/.config/quickshell/lucidcare`. QML uses Lucid's `Theme` and Material 3 Expressive components. The window uses the Wayland app ID `lucid.care`.

## Stage 1: Foundation and desktop shell

Set up the entry point, launcher, and application icon. Use Quickshell IPC to focus the existing instance and open a requested page. Have `CareApp.qml` manage the daemon and idle exit. Use a native Lucid window with page navigation, refresh, and notifications in `CareWindow.qml`.

**Acceptance:** The launcher opens or focuses LucidCare, and navigation works without QML errors.

## Stage 2: Telemetry and Overview

Expose telemetry through the daemon's JSON-lines request and event stream. Collect CPU usage and temperatures, memory and Zram, uptime, disk usage, and battery state. Show Intel GPU clocks and NVIDIA temperature, usage, power, VRAM, and processes when available. Skip NVIDIA polling while the device is in D3cold. Add system health, live graphs, and the active scheduler.

**Acceptance:** CPU, memory, and GPU readings agree with system tools where available. Polling pauses when the window closes.

## Stage 3: Btrfs and Snapper

Read Btrfs allocations, mounted subvolumes, Snapper configurations, and snapshot metadata. Show the status of Limine sync, timeline, cleanup, and boot services. Support authorized snapshot listing, creation, removal, and Limine sync. Group Snapper pre/post pairs, show what changed, and provide instructions for opening a snapshot through Limine.

**Acceptance:** Snapshot information matches Snapper. Removal requires confirmation, and important snapshots require an explicit unlock.

## Stage 4: System health and maintenance

List failed system and user systemd units and provide restart actions. Group boot errors and make repeated ACPI patterns optional. Check updates with `checkupdates`, show pending packages, and open system updates in a terminal. List orphaned packages and find `.pacnew` or `.pacsave` files. Offer comparisons in Meld and merge tools in a terminal. Read the active scheduler and the available options from `scx_loader`.

**Acceptance:** Update checks and error summaries are readable. Configuration comparisons open the correct files. Scheduler switching is available for schedulers controlled by `scx_loader`.

## Stage 5: Storage analysis and cleanup

Scan package caches, Lucid image caches, old configuration backups, journal storage, and Trash. Show reclaimable space where it can be estimated and list the largest immediate subfolders in the home directory. Preview targets and require confirmation before cleanup. Report the outcome for each category and measure the change in free space.

**Acceptance:** The preview lists the intended targets, risky categories are excluded from safe selection, and results distinguish failures from completed actions.

## Stage 6: Desktop integration and polish

Install `lucid.care.desktop` so LucidCare can be launched from Lucid Lens or pinned to the dock. Provide an optional Hyprland window rule. Support one-shot health reports and notifications, keyboard navigation and refresh, and automatic idle exit. Document launch options, shortcuts, and project layout.

**Acceptance:** LucidCare opens from the launcher, refreshes the active page, and exits when idle.

## Apps: Inventory, startup, and default associations

1. Combine Pacman, Flatpak, and manual installations in the app inventory. Provide filtering, sorting, package details, removal previews, and history.
2. Share the `Startup` and `Prefs` singletons with Lucid Settings. List Hyprland login apps and XDG autostart entries with their status. Support adding, toggling, and removing startup entries. Use `startuptool.py` for user XDG configuration.
3. List common GIO file and link associations. Let the user select an app for one type or apply it to the supported types in a group. Report skipped types and offer undo for the latest change.

**Acceptance:** Startup entries remain shared with Lucid Settings. Test default app changes in an isolated configuration profile, and test destructive actions with fixtures.
