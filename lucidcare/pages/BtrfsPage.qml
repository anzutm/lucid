import QtQuick
import qs
import qs.lucidui
import "../components"

// Tab 2: Btrfs Storage, Subvolumes, Limine-Snapper Sync, and Snapper Snapshot Manager.
Item {
    id: page

    required property var app
    required property var win
    property bool shown: false

    property bool _loadedOnce: false
    property string searchQuery: ""
    property var _pendingDeleteSnap: null

    readonly property var b: page.app.btrfs
    readonly property var alloc: b ? b.allocation : null
    readonly property var svcs: b ? b.services : null
    readonly property var subvols: (b && b.subvolumes) ? b.subvolumes : []
    readonly property var allSnaps: (b && b.snapshots) ? b.snapshots : []
    readonly property var filteredSnaps: {
        const q = page.searchQuery.trim().toLowerCase();
        if (!q)
            return page.allSnaps;
        return page.allSnaps.filter((s) => {
            return String(s.number).indexOf(q) >= 0
                || (s.description || "").toLowerCase().indexOf(q) >= 0
                || (s.date || "").toLowerCase().indexOf(q) >= 0
                || (s.type || "").toLowerCase().indexOf(q) >= 0;
        });
    }

    function fmtGiB(bytes) {
        if (!bytes || bytes <= 0)
            return "0.0 GiB";
        return (bytes / (1024 * 1024 * 1024)).toFixed(1) + " GiB";
    }

    function runOp(op, args, okMsg) {
        if (page.app.btrfsBusy)
            return;
        page.app.btrfsBusy = true;
        page.app.call(op, args, (res) => {
            page.app.btrfsBusy = false;
            if (res && res.ok) {
                page.win.toast(typeof okMsg === "function" ? okMsg(res) : okMsg);
            } else {
                const detail = (res && (res.detail || res.error)) || "Operasi gagal";
                page.win.toast(detail);
            }
        });
    }

    onShownChanged: {
        if (page.shown && !page._loadedOnce) {
            page._loadedOnce = true;
            page.app.refreshBtrfs();
        }
    }

    Component.onCompleted: {
        if (page.shown && !page._loadedOnce) {
            page._loadedOnce = true;
            page.app.refreshBtrfs();
        }
    }

    Flickable {
        anchors.fill: parent
        contentWidth: width
        contentHeight: mainCol.implicitHeight + Theme.dp(40)
        clip: true
        boundsBehavior: Flickable.StopAtBounds

        Column {
            id: mainCol

            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: Theme.dp(20)
            spacing: Theme.dp(14)

            // ---- 1. Top Grid: Btrfs Allocation + Snapper/Limine Services
            Grid {
                id: topGrid

                width: parent.width
                columns: width >= Theme.dp(820) ? 2 : 1
                columnSpacing: Theme.dp(14)
                rowSpacing: Theme.dp(14)

                readonly property real colW: columns === 2 ? (width - columnSpacing) / 2 : width

                // Left Card: Btrfs Storage & Subvolumes
                Rectangle {
                    width: topGrid.colW
                    height: Math.max(storageCol.implicitHeight, svcCol.implicitHeight) + Theme.dp(32)
                    radius: Theme.shapeLg
                    color: Theme.surfaceLow
                    border.width: 1
                    border.color: Theme.outline

                    Column {
                        id: storageCol

                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.top: parent.top
                        anchors.margins: Theme.dp(16)
                        spacing: Theme.dp(10)

                        Item {
                            width: parent.width
                            height: Theme.dp(30)

                            Row {
                                anchors.left: parent.left
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: Theme.dp(10)

                                Rectangle {
                                    width: Theme.dp(30)
                                    height: Theme.dp(30)
                                    radius: Theme.rad(10)
                                    color: Theme.primaryContainer

                                    Icon {
                                        anchors.centerIn: parent
                                        name: "hard_drive"
                                        size: Theme.dp(17)
                                        fill: 1
                                        color: Theme.fgPrimaryContainer
                                    }
                                }

                                LText {
                                    anchors.verticalCenter: parent.verticalCenter
                                    role: "titleSmall"
                                    weight: 620
                                    text: "Kapasitas & Alokasi Btrfs (/)"
                                }
                            }

                            LText {
                                anchors.right: parent.right
                                anchors.verticalCenter: parent.verticalCenter
                                role: "labelLarge"
                                weight: 650
                                tabular: true
                                text: alloc ? (alloc.usedPct.toFixed(0) + "%") : "—"
                            }
                        }

                        Row {
                            spacing: Theme.dp(8)

                            LText {
                                anchors.baseline: freeLbl.baseline
                                role: "headlineSmall"
                                weight: 650
                                tabular: true
                                text: alloc ? page.fmtGiB(alloc.usedBytes) : "—"
                            }

                            LText {
                                id: freeLbl

                                role: "bodySmall"
                                color: Theme.subtext
                                tabular: true
                                text: alloc ? ("/ " + page.fmtGiB(alloc.totalBytes) + " • sisa " + page.fmtGiB(alloc.freeBytes)) : "Membaca btrfs df..."
                            }
                        }

                        LinearProgress {
                            width: parent.width
                            height: Theme.dp(8)
                            thickness: Theme.dp(6)
                            value: alloc ? (alloc.usedPct / 100.0) : 0
                            color: (alloc && alloc.usedPct >= 85) ? Theme.warning : Theme.primary
                            trackColor: Theme.surfaceHighest
                        }

                        // Btrfs profiles (Data / Metadata / System)
                        Flow {
                            width: parent.width
                            spacing: Theme.dp(6)

                            Repeater {
                                model: (alloc && alloc.profiles) ? alloc.profiles : []

                                Rectangle {
                                    height: Theme.dp(24)
                                    width: profTxt.implicitWidth + Theme.dp(14)
                                    radius: Theme.rad(8)
                                    color: Theme.surfaceContainer

                                    LText {
                                        id: profTxt

                                        anchors.centerIn: parent
                                        role: "labelSmall"
                                        tabular: true
                                        color: Theme.subtext
                                        text: modelData.kind + " (" + modelData.profile + "): " + modelData.used + " / " + modelData.total
                                    }
                                }
                            }
                        }
                    }
                }

                // Right Card: Limine Sync & Snapper Timers
                Rectangle {
                    width: topGrid.colW
                    height: Math.max(storageCol.implicitHeight, svcCol.implicitHeight) + Theme.dp(32)
                    radius: Theme.shapeLg
                    color: Theme.surfaceLow
                    border.width: 1
                    border.color: Theme.outline

                    Column {
                        id: svcCol

                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.top: parent.top
                        anchors.margins: Theme.dp(16)
                        spacing: Theme.dp(12)

                        Item {
                            width: parent.width
                            height: Theme.dp(30)

                            Row {
                                anchors.left: parent.left
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: Theme.dp(10)

                                Rectangle {
                                    width: Theme.dp(30)
                                    height: Theme.dp(30)
                                    radius: Theme.rad(10)
                                    color: Theme.secondaryContainer

                                    Icon {
                                        anchors.centerIn: parent
                                        name: "sync"
                                        size: Theme.dp(17)
                                        fill: 1
                                        color: Theme.fgSecondaryContainer
                                    }
                                }

                                LText {
                                    anchors.verticalCenter: parent.verticalCenter
                                    role: "titleSmall"
                                    weight: 620
                                    text: "Otomatisasi Snapper & Limine"
                                }
                            }

                            Button {
                                visible: !!(b && b.hasLimineSync)
                                anchors.right: parent.right
                                anchors.verticalCenter: parent.verticalCenter
                                variant: "tonal"
                                size: "xs"
                                icon: "sync"
                                text: "Sync Limine"
                                disabled: page.app.btrfsBusy
                                onClicked: page.runOp("limine_sync", {}, "Limine bootloader berhasil disinkronkan")
                            }
                        }

                        Flow {
                            width: parent.width
                            spacing: Theme.dp(8)

                            Repeater {
                                model: svcs ? [
                                    { label: "limine-snapper-sync", info: svcs.limineSync },
                                    { label: "snapper-timeline", info: svcs.timeline },
                                    { label: "snapper-cleanup", info: svcs.cleanup },
                                    { label: "snapper-boot", info: svcs.boot }
                                ] : []

                                Rectangle {
                                    readonly property bool ok: !!(modelData.info && (modelData.info.active || modelData.info.enabled))

                                    height: Theme.dp(28)
                                    width: svcRow.implicitWidth + Theme.dp(16)
                                    radius: Theme.pill(height)
                                    color: ok ? Theme.alpha(Theme.success, 0.16) : Theme.surfaceContainer

                                    Row {
                                        id: svcRow

                                        anchors.centerIn: parent
                                        spacing: Theme.dp(6)

                                        Icon {
                                            anchors.verticalCenter: parent.verticalCenter
                                            name: parent.parent.ok ? "check_circle" : "schedule"
                                            size: Theme.dp(15)
                                            color: parent.parent.ok ? Theme.success : Theme.subtext
                                        }

                                        LText {
                                            anchors.verticalCenter: parent.verticalCenter
                                            role: "labelMedium"
                                            color: parent.parent.ok ? Theme.text : Theme.subtext
                                            text: modelData.label + ": " + (modelData.info ? modelData.info.enabledText : "—")
                                        }
                                    }
                                }
                            }
                        }

                        LText {
                            width: parent.width
                            role: "bodySmall"
                            color: Theme.subtext
                            wrapMode: Text.WordWrap
                            text: "Setiap snapshot baru pada konfigurasi root akan otomatis ikut terdaftar di menu boot Limine saat limine-snapper-sync aktif."
                        }
                    }
                }
            }

            // ---- 2. Mounted Btrfs Subvolumes Strip
            Rectangle {
                visible: page.subvols.length > 0
                width: parent.width
                height: subCol.implicitHeight + Theme.dp(28)
                radius: Theme.shapeLg
                color: Theme.surfaceLow
                border.width: 1
                border.color: Theme.outline

                Column {
                    id: subCol

                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.margins: Theme.dp(14)
                    spacing: Theme.dp(10)

                    Row {
                        spacing: Theme.dp(8)

                        Icon {
                            anchors.verticalCenter: parent.verticalCenter
                            name: "layers"
                            size: Theme.dp(18)
                            color: Theme.primary
                        }

                        LText {
                            anchors.verticalCenter: parent.verticalCenter
                            role: "labelLarge"
                            weight: 600
                            text: "Subvolume Btrfs Terpasang (" + page.subvols.length + ")"
                        }
                    }

                    Flow {
                        width: parent.width
                        spacing: Theme.dp(8)

                        Repeater {
                            model: page.subvols

                            Rectangle {
                                height: Theme.dp(28)
                                width: svRow.implicitWidth + Theme.dp(16)
                                radius: Theme.rad(8)
                                color: Theme.surfaceContainer

                                Row {
                                    id: svRow

                                    anchors.centerIn: parent
                                    spacing: Theme.dp(6)

                                    LText {
                                        role: "labelMedium"
                                        weight: 620
                                        color: Theme.primary
                                        text: modelData.subvolume
                                    }

                                    LText {
                                        role: "labelSmall"
                                        color: Theme.subtext
                                        text: "→ " + modelData.target + " (" + modelData.compress + ")"
                                    }
                                }
                            }
                        }
                    }
                }
            }

            // ---- 3. Snapper Snapshots Section
            Rectangle {
                width: parent.width
                height: snapCol.implicitHeight + Theme.dp(36)
                radius: Theme.shapeLg
                color: Theme.surfaceLow
                border.width: 1
                border.color: Theme.outline

                Column {
                    id: snapCol

                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.margins: Theme.dp(18)
                    spacing: Theme.dp(14)

                    // Header row
                    Item {
                        width: parent.width
                        height: Theme.dp(36)

                        Row {
                            anchors.left: parent.left
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: Theme.dp(10)

                            Rectangle {
                                width: Theme.dp(32)
                                height: Theme.dp(32)
                                radius: Theme.rad(10)
                                color: Theme.primaryContainer

                                Icon {
                                    anchors.centerIn: parent
                                    name: "history"
                                    size: Theme.dp(18)
                                    fill: 1
                                    color: Theme.fgPrimaryContainer
                                }
                            }

                            Column {
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: Theme.dp(1)

                                LText {
                                    role: "titleMedium"
                                    weight: 620
                                    text: "Snapshot Snapper (" + (page.app.btrfsConfig || "root") + ")"
                                }

                                LText {
                                    role: "labelSmall"
                                    color: Theme.subtext
                                    tabular: true
                                    text: page.allSnaps.length > 0
                                          ? (page.allSnaps.length + " snapshot tersedia • diurutkan terbaru")
                                          : (b && b.needsAuth ? "Perlu izin baca /.snapshots" : "Belum ada snapshot")
                                }
                            }
                        }

                        Row {
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: Theme.dp(8)

                            LoadingIndicator {
                                visible: page.app.btrfsBusy
                                anchors.verticalCenter: parent.verticalCenter
                                width: Theme.dp(28)
                                height: Theme.dp(28)
                            }

                            Button {
                                visible: !!(b && b.needsAuth && page.allSnaps.length > 0)
                                anchors.verticalCenter: parent.verticalCenter
                                variant: "outlined"
                                size: "s"
                                icon: "refresh"
                                text: "Muat Ulang (pkexec)"
                                disabled: page.app.btrfsBusy
                                onClicked: page.runOp("snapper_list_auth", { config: page.app.btrfsConfig }, (r) => "Berhasil memuat " + r.count + " snapshot")
                            }

                            Button {
                                anchors.verticalCenter: parent.verticalCenter
                                variant: "filled"
                                size: "s"
                                icon: "add"
                                text: "Snapshot Baru"
                                disabled: page.app.btrfsBusy || !(b && b.hasSnapper)
                                onClicked: createDlg.show()
                            }
                        }
                    }

                    // Permission notice when Snapper blocks unprivileged reads
                    Rectangle {
                        visible: !!(b && b.needsAuth)
                        width: parent.width
                        height: authCol.implicitHeight + Theme.dp(28)
                        radius: Theme.shapeMd
                        color: Theme.surfaceContainer
                        border.width: 1
                        border.color: Theme.alpha(Theme.primary, 0.35)

                        Column {
                            id: authCol

                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.top: parent.top
                            anchors.margins: Theme.dp(14)
                            spacing: Theme.dp(10)

                            Row {
                                spacing: Theme.dp(10)

                                Icon {
                                    anchors.verticalCenter: parent.verticalCenter
                                    name: "lock"
                                    size: Theme.dp(20)
                                    color: Theme.primary
                                }

                                LText {
                                    anchors.verticalCenter: parent.verticalCenter
                                    role: "titleSmall"
                                    weight: 600
                                    text: page.allSnaps.length === 0
                                          ? "Daftar snapshot memerlukan izin baca Snapper"
                                          : "Tip: Aktifkan baca otomatis tanpa password"
                                }
                            }

                            LText {
                                width: parent.width
                                role: "bodySmall"
                                color: Theme.subtext
                                wrapMode: Text.WordWrap
                                text: "Secara default CachyOS membatasi direktori /.snapshots hanya untuk root. Kamu bisa memuat daftar sekali lewat pkexec, atau izinkan grup wheel (ALLOW_GROUPS=wheel SYNC_ACL=yes) sekali saja agar LucidCare bisa menampilkan snapshot secara instan setiap saat."
                            }

                            Flow {
                                width: parent.width
                                spacing: Theme.dp(8)

                                Button {
                                    visible: page.allSnaps.length === 0
                                    variant: "tonal"
                                    size: "s"
                                    icon: "key"
                                    text: "Muat Snapshot (pkexec)"
                                    disabled: page.app.btrfsBusy
                                    onClicked: page.runOp("snapper_list_auth", { config: page.app.btrfsConfig }, (r) => "Berhasil memuat " + r.count + " snapshot")
                                }

                                Button {
                                    variant: "filled"
                                    size: "s"
                                    icon: "lock_open"
                                    text: "Izinkan Akses Tanpa Password (1x)"
                                    disabled: page.app.btrfsBusy
                                    onClicked: page.runOp("snapper_grant_access", { config: page.app.btrfsConfig }, "Akses baca Snapper untuk grup wheel berhasil diaktifkan!")
                                }
                            }
                        }
                    }

                    // Search bar when snapshot list is populated
                    TextField {
                        visible: page.allSnaps.length > 4
                        width: parent.width
                        variant: "search"
                        placeholder: "Cari nomor, tanggal, atau deskripsi snapshot..."
                        text: page.searchQuery
                        onTextChanged: page.searchQuery = text
                    }

                    // Snapshot list
                    Column {
                        visible: page.filteredSnaps.length > 0
                        width: parent.width
                        spacing: Theme.dp(8)

                        Repeater {
                            model: page.filteredSnaps

                            SnapshotRow {
                                width: parent.width
                                snapshot: modelData
                                busy: page.app.btrfsBusy
                                onDeleteRequested: (snap) => {
                                    page._pendingDeleteSnap = snap;
                                    confirmDlg.show({
                                        title: "Hapus Snapshot #" + snap.number + "?",
                                        message: "Snapshot \"" + (snap.description || "(tanpa deskripsi)") + "\" (" + (snap.date || "") + ") akan dihapus permanen dari subvolume Btrfs.",
                                        confirmText: "Hapus Permanen",
                                        confirmIcon: "delete_forever",
                                        danger: true
                                    });
                                }
                            }
                        }
                    }

                    // Empty search state
                    LText {
                        visible: page.allSnaps.length > 0 && page.filteredSnaps.length === 0
                        role: "bodyMedium"
                        color: Theme.subtext
                        text: "Tidak ada snapshot yang cocok dengan \"" + page.searchQuery + "\"."
                    }
                }
            }
        }
    }

    CreateSnapshotDialog {
        id: createDlg

        configName: page.app.btrfsConfig || "root"
        busy: page.app.btrfsBusy
        onSubmitted: (desc, cleanup) => {
            page.runOp(
                "snapper_create",
                { config: page.app.btrfsConfig, description: desc, cleanup: cleanup },
                (r) => "Snapshot #" + (r.number || "?") + " berhasil dibuat!"
            );
        }
    }

    ConfirmActionDialog {
        id: confirmDlg

        onConfirmed: {
            if (!page._pendingDeleteSnap)
                return;
            const num = page._pendingDeleteSnap.number;
            page._pendingDeleteSnap = null;
            page.runOp(
                "snapper_delete",
                { config: page.app.btrfsConfig, number: num },
                "Snapshot #" + num + " berhasil dihapus"
            );
        }
        onCancelled: page._pendingDeleteSnap = null
    }
}
