import QtQuick
import QtQuick.Controls as Controls
import qs
import qs.lucidui
import "../components"
import "../components/BtrfsSnapshots.js" as Snapshots

// Tab 2: Btrfs Storage, Subvolumes, Limine-Snapper Sync, and Snapper Snapshot Manager.
Item {
    id: page

    required property var app
    required property var win
    property bool shown: false

    property bool _loadedOnce: false
    property string searchQuery: ""
    property var pendingDelete: null
    property var menuMembers: []
    property var unlocked: ({})
    property bool allocationOpen: false
    property bool subvolumesOpen: false
    property string syncState: ""
    property real manualSyncTime: 0
    readonly property real lastSyncTime: Math.max(manualSyncTime, b && b.lastLimineSync || 0)

    onShownChanged: {
        if (!shown) {
            unlocked = {};
            snapshotMenu.opened = false;
        } else if (!_loadedOnce) {
            _loadedOnce = true;
            app.refreshBtrfs();
        }
    }

    Connections {
        target: page.app
        function onBtrfsConfigChanged() {
            page.unlocked = {};
            snapshotMenu.opened = false;
        }
    }

    function canDelete(members) {
        return !app.btrfsBusy && members.length > 0 && members.every(s =>
            s.number > 0 && !s.active && !s.default && (!s.important || unlocked[s.number]));
    }

    function askDelete(members) {
        if (!canDelete(members))
            return;
        pendingDelete = { config: app.btrfsConfig, members: members };
        showDialog(members.length === 2 ? "Hapus kedua snapshot?" : "Hapus snapshot?",
                   members.map(s => "#" + s.number + " · " + (s.date || "Tanggal tidak tersedia") +
                       "\n" + (s.description || "(tanpa deskripsi)")).join("\n\n") +
                   "\n\nPenghapusan ini permanen.", true);
    }

    function confirmDelete() {
        const request = pendingDelete;
        pendingDelete = null;
        if (!request || request.config !== app.btrfsConfig)
            return;
        const current = request.members.map(s => allSnaps.find(item =>
            item.number === s.number && item.date === s.date && item.description === s.description));
        if (current.some(s => !s) || !canDelete(current)) {
            win.toast("Snapshot berubah atau terkunci. Segarkan daftar dan tinjau ulang.");
            return;
        }
        const keys = Object.assign({}, unlocked);
        current.forEach(s => delete keys[s.number]);
        unlocked = keys;
        const args = { config: request.config, number: current[0].number };
        if (current.length === 2)
            args.post = current[1].number;
        runOp("snapper_delete", args, current.length === 2 ? "Kedua snapshot dihapus" :
              "Snapshot #" + args.number + " dihapus");
    }

    function showDialog(title, message, danger) {
        snapshotDialog.title = title;
        snapshotDialog.message = message;
        snapshotDialog.danger = danger;
        snapshotDialog.open();
    }

    function showChanges(members) {
        const title = "Perubahan #" + members[0].number + " → #" + members[1].number;
        app.btrfsBusy = true;
        showDialog(title, "Membaca daftar perubahan…", false);
        app.call("snapper_changes", { config: app.btrfsConfig, pre: members[0].number, post: members[1].number }, res => {
            app.btrfsBusy = false;
            if (!snapshotDialog.opened || snapshotDialog.title !== title)
                return;
            snapshotDialog.message = res && res.ok
                ? (res.count ? res.lines.join("\n") + (res.count > res.lines.length
                    ? "\n\nMenampilkan " + res.lines.length + " dari " + res.count + " perubahan." : "") : "Tidak ada file yang berubah.")
                : (res && res.detail || "Daftar perubahan tidak dapat dibaca.");
        });
    }

    function syncLimine() {
        if (app.btrfsBusy)
            return;
        syncState = "Sinkronisasi berlangsung…";
        app.btrfsBusy = true;
        app.call("limine_sync", { config: app.btrfsConfig }, res => {
            app.btrfsBusy = false;
            if (res && res.ok) {
                manualSyncTime = Date.now() / 1000;
                syncState = "Sinkronisasi berhasil";
            } else {
                syncState = "Sinkronisasi gagal";
                win.toast(res && (res.detail || res.error) || syncState);
            }
        });
    }

    readonly property var b: page.app.btrfs
    readonly property var alloc: b ? b.allocation : null
    readonly property var svcs: b ? b.services : null
    readonly property var subvols: (b && b.subvolumes) ? b.subvolumes : []
    readonly property var allSnaps: (b && b.snapshots) ? b.snapshots : []
    readonly property var filteredSnaps: {
        const q = page.searchQuery.trim().toLowerCase();
        return Snapshots.groups(page.allSnaps).filter(group => !q || group.some(s =>
            [s.number, s.description, Snapshots.title(s.description), s.date, s.type,
             Snapshots.relativeDate(s.date, new Date())].join(" ").toLowerCase().includes(q)));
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

                        Button {
                            text: "Rincian alokasi"
                            icon: page.allocationOpen ? "expand_less" : "expand_more"
                            size: "xs"
                            variant: "outlined"
                            activeFocusOnTab: true
                            onClicked: page.allocationOpen = !page.allocationOpen
                            Keys.onReturnPressed: clicked()
                            Keys.onSpacePressed: clicked()
                        }

                        // Btrfs profiles (Data / Metadata / System)
                        Flow {
                            width: parent.width
                            spacing: Theme.dp(6)

                            Repeater {
                                model: (page.allocationOpen && alloc && alloc.profiles) ? alloc.profiles : []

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
                                text: "Sinkronkan Limine"
                                disabled: page.app.btrfsBusy
                                onClicked: page.syncLimine()
                                activeFocusOnTab: !disabled
                                Keys.onReturnPressed: clicked()
                                Keys.onSpacePressed: clicked()
                            }
                        }

                        LText {
                            width: parent.width
                            wrapMode: Text.WordWrap
                            role: "bodySmall"
                            color: Theme.subtext
                            text: (page.syncState ? page.syncState + " · " : "") +
                                  (page.lastSyncTime ? "Terakhir: " + Qt.formatDateTime(new Date(page.lastSyncTime * 1000), "dd MMM yyyy HH:mm") :
                                   "Waktu sinkron terakhir tidak tersedia")
                        }
                        Flow {
                            width: parent.width
                            spacing: Theme.dp(8)

                            Repeater {
                                model: svcs ? [
                                    { label: "limine-snapper-sync", help: "Memperbarui entri snapshot di menu boot Limine.", info: svcs.limineSync },
                                    { label: "snapper-timeline", help: "Membuat snapshot secara berkala.", info: svcs.timeline },
                                    { label: "snapper-cleanup", help: "Membersihkan snapshot sesuai aturan retensi Snapper.", info: svcs.cleanup },
                                    { label: "snapper-boot", help: "Membuat snapshot root saat sistem dinyalakan.", info: svcs.boot }
                                ] : []

                                Rectangle {
                                    HoverHandler { id: serviceHover }
                                    Controls.ToolTip.visible: serviceHover.hovered
                                    Controls.ToolTip.text: modelData.help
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
                                            text: modelData.label + ": " + (modelData.info ? (parent.parent.ok ? "aktif" : "nonaktif") : "tidak tersedia")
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

                    Button {
                        text: "Subvolume Btrfs (" + page.subvols.length + ")"
                        icon: page.subvolumesOpen ? "expand_less" : "expand_more"
                        variant: "outlined"
                        size: "s"
                        activeFocusOnTab: true
                        onClicked: page.subvolumesOpen = !page.subvolumesOpen
                        Keys.onReturnPressed: clicked()
                        Keys.onSpacePressed: clicked()
                    }

                    Flow {
                        width: parent.width
                        spacing: Theme.dp(8)

                        Repeater {
                            model: page.subvolumesOpen ? page.subvols : []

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
                                activeFocusOnTab: !disabled
                                Keys.onReturnPressed: clicked()
                                Keys.onSpacePressed: clicked()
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
                        visible: page.allSnaps.length > 0
                        width: parent.width
                        variant: "search"
                        placeholder: "Cari nomor, tanggal, deskripsi, atau perintah…"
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
                                required property var modelData
                                width: parent.width
                                members: modelData
                                unlocked: page.unlocked
                                busy: page.app.btrfsBusy
                                onDeleteRequested: members => page.askDelete(members)
                                onMenuRequested: (anchor, members) => {
                                    page.menuMembers = members;
                                    const options = [];
                                    if (members.length === 2 && !page.app.btrfsBusy)
                                        options.push({ key: "changes", label: "Lihat perubahan" });
                                    if (members.some(s => s.important && !page.unlocked[s.number] && !s.active && !s.default))
                                        options.push({ key: "unlock", label: "Buka kunci hapus" });
                                    if (page.canDelete(members))
                                        options.push({ key: "delete", label: members.length === 2 ? "Hapus keduanya" : "Hapus snapshot", danger: true });
                                    options.push({ key: "recover", label: "Cara memulihkan" });
                                    snapshotMenu.showAt(anchor, options);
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

    CareMenu {
        id: snapshotMenu
        onPicked: key => {
            const members = page.menuMembers;
            if (key === "delete") {
                page.askDelete(members);
            } else if (key === "unlock") {
                const keys = Object.assign({}, page.unlocked);
                members.filter(s => s.important && !s.active && !s.default).forEach(s => keys[s.number] = true);
                page.unlocked = keys;
                page.win.toast("Kunci hapus dibuka untuk snapshot ini.");
            } else if (key === "changes") {
                page.showChanges(members);
            } else if (key === "recover") {
                page.showDialog("Cara memulihkan",
                    "1. Jika entri belum muncul, sinkronkan Limine.\n" +
                    "2. Nyalakan ulang komputer dan buka daftar snapshot di menu boot Limine.\n" +
                    "3. Pilih nomor atau tanggal snapshot yang ingin Anda periksa, lalu tekan Enter.\n\n" +
                    "Boot ke snapshot untuk memeriksa sistem atau menyalin file. Untuk kembali, pilih entri sistem biasa pada boot berikutnya.",
                    false);
            }
        }
    }

    Controls.Dialog {
        id: snapshotDialog
        property string message: ""
        property bool danger: false
        modal: true
        focus: true
        anchors.centerIn: parent
        width: Math.min(page.width - Theme.dp(40), Theme.dp(550))
        padding: Theme.dp(16)
        closePolicy: Controls.Popup.CloseOnEscape
        onClosed: page.pendingDelete = null
        onOpened: closeButton.forceActiveFocus()
        background: Rectangle {
            color: Theme.surfaceHigh
            radius: Theme.shapeLg
            border.color: snapshotDialog.danger ? Theme.error : Theme.outline
        }
        header: LText {
            padding: Theme.dp(16)
            role: "titleMedium"
            text: snapshotDialog.title
        }
        contentItem: Controls.ScrollView {
            implicitHeight: Math.min(messageArea.implicitHeight, Math.max(Theme.dp(90), page.height - Theme.dp(175)))
            contentWidth: availableWidth
            Controls.TextArea {
                id: messageArea
                readOnly: true
                selectByMouse: true
                wrapMode: TextEdit.Wrap
                textFormat: TextEdit.PlainText
                text: snapshotDialog.message
                color: Theme.text
                background: null
            }
        }
        footer: Item {
            implicitHeight: Theme.dp(54)
            Row {
                anchors.right: parent.right
                anchors.rightMargin: Theme.dp(16)
                anchors.verticalCenter: parent.verticalCenter
                spacing: Theme.dp(8)
                Button {
                    id: closeButton
                    text: snapshotDialog.danger ? "Batal" : "Tutup"
                    variant: "outlined"
                    activeFocusOnTab: true
                    onClicked: snapshotDialog.close()
                    Keys.onReturnPressed: clicked()
                    Keys.onSpacePressed: clicked()
                }
                Button {
                    visible: snapshotDialog.danger
                    text: page.pendingDelete && page.pendingDelete.members.length === 2 ? "Hapus keduanya" : "Hapus permanen"
                    icon: "delete"
                    danger: true
                    activeFocusOnTab: visible
                    onClicked: {
                        page.confirmDelete();
                        snapshotDialog.close();
                    }
                    Keys.onReturnPressed: clicked()
                    Keys.onSpacePressed: clicked()
                }
            }
        }
    }
}
