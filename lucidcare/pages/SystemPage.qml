import QtQuick
import qs
import qs.lucidui
import "../components"

// Tab 3: Systemd Failed Units, Scheduler Info, Packages/Orphans, .pacnew Resolver, and Journal Errors.
Item {
    id: page

    required property var app
    required property var win
    property bool shown: false

    property bool _loadedOnce: false
    property bool showUpdateList: false
    property var _pendingDeletePacnew: null

    readonly property var sys: page.app.system
    readonly property var failedUnits: (sys && sys.failedUnits) ? sys.failedUnits : []
    readonly property var pacnewList: (sys && sys.pacnew) ? sys.pacnew : []
    readonly property var orphans: (sys && sys.orphans) ? sys.orphans : []
    readonly property var updates: (sys && sys.updates) ? sys.updates : null
    readonly property var sched: (sys && sys.scheduler) ? sys.scheduler : null
    readonly property var tools: (sys && sys.tools) ? sys.tools : null

    function runOp(op, args, okMsg) {
        if (page.app.systemBusy)
            return;
        page.app.systemBusy = true;
        page.app.call(op, args || {}, (res) => {
            page.app.systemBusy = false;
            if (res && res.ok)
                page.win.toast(typeof okMsg === "function" ? okMsg(res) : okMsg);
            else
                page.win.toast((res && (res.detail || res.error)) || "Operasi gagal");
        });
    }

    function triggerUpdateCheck() {
        if (page.app.checkingUpdates)
            return;
        page.app.checkingUpdates = true;
        page.app.call("check_updates", {}, (res) => {
            page.app.checkingUpdates = false;
            if (res && res.ok) {
                const c = res.count || 0;
                page.win.toast(c > 0 ? (c + " paket siap diupdate") : "Sistem sudah paling baru!");
            } else {
                page.win.toast((res && (res.detail || res.error)) || "Gagal cek update");
            }
        });
    }

    onShownChanged: {
        if (page.shown && !page._loadedOnce) {
            page._loadedOnce = true;
            page.app.refreshSystem();
        }
    }

    Component.onCompleted: {
        if (page.shown && !page._loadedOnce) {
            page._loadedOnce = true;
            page.app.refreshSystem();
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

            // ---- 1. Top 2-column Grid: Packages/Updates + Systemd/Scheduler
            Grid {
                id: topGrid

                width: parent.width
                columns: width >= Theme.dp(820) ? 2 : 1
                columnSpacing: Theme.dp(14)
                rowSpacing: Theme.dp(14)

                readonly property real colW: columns === 2 ? (width - columnSpacing) / 2 : width

                // Left Card: Packages, Updates & Orphans
                Rectangle {
                    width: topGrid.colW
                    height: Math.max(pkgCol.implicitHeight, sysdCol.implicitHeight) + Theme.dp(32)
                    radius: Theme.shapeLg
                    color: Theme.surfaceLow
                    border.width: 1
                    border.color: Theme.outline

                    Column {
                        id: pkgCol

                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.top: parent.top
                        anchors.margins: Theme.dp(16)
                        spacing: Theme.dp(12)

                        Item {
                            width: parent.width
                            height: Theme.dp(32)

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
                                        name: "inventory_2"
                                        size: Theme.dp(17)
                                        fill: 1
                                        color: Theme.fgPrimaryContainer
                                    }
                                }

                                LText {
                                    anchors.verticalCenter: parent.verticalCenter
                                    role: "titleSmall"
                                    weight: 620
                                    text: "Paket CachyOS & Update"
                                }
                            }

                            Row {
                                anchors.right: parent.right
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: Theme.dp(6)

                                LoadingIndicator {
                                    visible: page.app.checkingUpdates
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: Theme.dp(24)
                                    height: Theme.dp(24)
                                }

                                Button {
                                    anchors.verticalCenter: parent.verticalCenter
                                    variant: "tonal"
                                    size: "xs"
                                    icon: "refresh"
                                    text: page.app.checkingUpdates ? "Mengecek..." : "Cek Update"
                                    disabled: page.app.checkingUpdates
                                    onClicked: page.triggerUpdateCheck()
                                }
                            }
                        }

                        Row {
                            spacing: Theme.dp(10)

                            LText {
                                anchors.baseline: updSub.baseline
                                role: "headlineSmall"
                                weight: 650
                                tabular: true
                                text: updates && updates.checked ? String(updates.count) : "—"
                            }

                            LText {
                                id: updSub

                                role: "bodySmall"
                                color: Theme.subtext
                                text: {
                                    if (page.app.checkingUpdates)
                                        return "Menjalankan checkupdates...";
                                    if (!updates || !updates.checked)
                                        return "Klik Cek Update untuk memeriksa repo";
                                    if (updates.error)
                                        return updates.error;
                                    return updates.count > 0 ? "paket repo menunggu update" : "semua paket sudah terbaru";
                                }
                            }
                        }

                        // Action buttons for update + orphans
                        Flow {
                            width: parent.width
                            spacing: Theme.dp(8)

                            Button {
                                variant: "filled"
                                size: "xs"
                                icon: "download"
                                text: "Update (pacman)"
                                onClicked: page.runOp("launch_update_terminal", { useAur: false }, "Membuka terminal untuk sudo pacman -Syu")
                            }

                            Button {
                                visible: !!(tools && tools.hasParu)
                                variant: "outlined"
                                size: "xs"
                                icon: "terminal"
                                text: "Update + AUR (paru)"
                                onClicked: page.runOp("launch_update_terminal", { useAur: true }, "Membuka terminal untuk paru -Syu")
                            }

                            Button {
                                visible: !!(updates && updates.items && updates.items.length > 0)
                                variant: "text"
                                size: "xs"
                                text: page.showUpdateList ? "Tutup daftar" : ("Lihat daftar (" + (updates && updates.items ? updates.items.length : 0) + ")")
                                onClicked: page.showUpdateList = !page.showUpdateList
                            }
                        }

                        // Optional expandable pending updates preview
                        Column {
                            visible: page.showUpdateList && updates && updates.items && updates.items.length > 0
                            width: parent.width
                            spacing: Theme.dp(4)

                            Repeater {
                                model: (updates && updates.items) ? updates.items.slice(0, 12) : []

                                Rectangle {
                                    width: pkgCol.width
                                    height: Theme.dp(26)
                                    radius: Theme.rad(6)
                                    color: Theme.surfaceContainer

                                    LText {
                                        anchors.left: parent.left
                                        anchors.leftMargin: Theme.dp(10)
                                        anchors.verticalCenter: parent.verticalCenter
                                        role: "labelMedium"
                                        weight: 600
                                        text: modelData.name
                                    }

                                    LText {
                                        anchors.right: parent.right
                                        anchors.rightMargin: Theme.dp(10)
                                        anchors.verticalCenter: parent.verticalCenter
                                        role: "labelSmall"
                                        tabular: true
                                        color: Theme.subtext
                                        text: modelData.oldVer + " → " + modelData.newVer
                                    }
                                }
                            }
                        }

                        Divider {
                            width: parent.width
                        }

                        // Orphans strip
                        Item {
                            width: parent.width
                            height: Theme.dp(30)

                            Row {
                                anchors.left: parent.left
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: Theme.dp(8)

                                Icon {
                                    anchors.verticalCenter: parent.verticalCenter
                                    name: page.orphans.length > 0 ? "warning" : "check_circle"
                                    size: Theme.dp(17)
                                    color: page.orphans.length > 0 ? Theme.warning : Theme.success
                                }

                                LText {
                                    anchors.verticalCenter: parent.verticalCenter
                                    role: "bodySmall"
                                    text: page.orphans.length > 0
                                          ? (page.orphans.length + " paket orphan: " + page.orphans.slice(0, 4).join(", "))
                                          : "0 paket orphan (bersih)"
                                }
                            }

                            Button {
                                visible: page.orphans.length > 0
                                anchors.right: parent.right
                                anchors.verticalCenter: parent.verticalCenter
                                variant: "tonal"
                                size: "xs"
                                danger: true
                                icon: "delete"
                                text: "Hapus Orphan"
                                disabled: page.app.systemBusy
                                onClicked: page.runOp("remove_orphans", {}, (r) => r.removed + " paket orphan dihapus")
                            }
                        }
                    }
                }

                // Right Card: Systemd Failed Units & Scheduler
                Rectangle {
                    width: topGrid.colW
                    height: Math.max(pkgCol.implicitHeight, sysdCol.implicitHeight) + Theme.dp(32)
                    radius: Theme.shapeLg
                    color: Theme.surfaceLow
                    border.width: 1
                    border.color: Theme.outline

                    Column {
                        id: sysdCol

                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.top: parent.top
                        anchors.margins: Theme.dp(16)
                        spacing: Theme.dp(12)

                        Item {
                            width: parent.width
                            height: Theme.dp(32)

                            Row {
                                anchors.left: parent.left
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: Theme.dp(10)

                                Rectangle {
                                    width: Theme.dp(30)
                                    height: Theme.dp(30)
                                    radius: Theme.rad(10)
                                    color: page.failedUnits.length > 0
                                           ? Theme.errorContainer
                                           : Theme.alpha(Theme.success, 0.18)

                                    Icon {
                                        anchors.centerIn: parent
                                        name: page.failedUnits.length > 0 ? "error" : "shield"
                                        size: Theme.dp(17)
                                        fill: 1
                                        color: page.failedUnits.length > 0 ? Theme.fgErrorContainer : Theme.success
                                    }
                                }

                                LText {
                                    anchors.verticalCenter: parent.verticalCenter
                                    role: "titleSmall"
                                    weight: 620
                                    text: "Unit Systemd & Scheduler"
                                }
                            }

                            Rectangle {
                                anchors.right: parent.right
                                anchors.verticalCenter: parent.verticalCenter
                                height: Theme.dp(24)
                                width: failLbl.implicitWidth + Theme.dp(14)
                                radius: Theme.pill(height)
                                color: page.failedUnits.length > 0
                                       ? Theme.alpha(Theme.error, 0.2)
                                       : Theme.alpha(Theme.success, 0.18)

                                LText {
                                    id: failLbl

                                    anchors.centerIn: parent
                                    role: "labelSmall"
                                    weight: 650
                                    tabular: true
                                    color: page.failedUnits.length > 0 ? Theme.error : Theme.success
                                    text: page.failedUnits.length + " unit gagal"
                                }
                            }
                        }

                        LText {
                            visible: page.failedUnits.length === 0
                            width: parent.width
                            role: "bodySmall"
                            color: Theme.subtext
                            text: "Semua service systemd (system & user) berjalan normal tanpa unit yang gagal."
                        }

                        // Failed units list with per-unit restart
                        Column {
                            visible: page.failedUnits.length > 0
                            width: parent.width
                            spacing: Theme.dp(6)

                            Repeater {
                                model: page.failedUnits

                                Rectangle {
                                    width: sysdCol.width
                                    height: Theme.dp(42)
                                    radius: Theme.shapeSm
                                    color: Theme.surfaceContainer

                                    Column {
                                        anchors.left: parent.left
                                        anchors.leftMargin: Theme.dp(10)
                                        anchors.right: restartBtn.left
                                        anchors.rightMargin: Theme.dp(8)
                                        anchors.verticalCenter: parent.verticalCenter

                                        LText {
                                            role: "labelMedium"
                                            weight: 600
                                            elide: Text.ElideRight
                                            width: parent.width
                                            text: modelData.unit + " (" + modelData.scope + ")"
                                        }

                                        LText {
                                            role: "labelSmall"
                                            color: Theme.subtext
                                            elide: Text.ElideRight
                                            width: parent.width
                                            text: modelData.description || "failed"
                                        }
                                    }

                                    Button {
                                        id: restartBtn

                                        anchors.right: parent.right
                                        anchors.rightMargin: Theme.dp(8)
                                        anchors.verticalCenter: parent.verticalCenter
                                        variant: "tonal"
                                        size: "xs"
                                        icon: "restart_alt"
                                        text: "Restart"
                                        disabled: page.app.systemBusy
                                        onClicked: page.runOp(
                                            "restart_unit",
                                            { unit: modelData.unit, scope: modelData.scope },
                                            "Unit " + modelData.unit + " berhasil direstart"
                                        )
                                    }
                                }
                            }
                        }

                        Divider {
                            width: parent.width
                        }

                        // Scheduler pills
                        Flow {
                            width: parent.width
                            spacing: Theme.dp(8)

                            Rectangle {
                                height: Theme.dp(28)
                                width: scxRow.implicitWidth + Theme.dp(16)
                                radius: Theme.pill(height)
                                color: (sched && sched.scxState === "enabled")
                                       ? Theme.alpha(Theme.success, 0.18)
                                       : Theme.surfaceContainer

                                Row {
                                    id: scxRow

                                    anchors.centerIn: parent
                                    spacing: Theme.dp(6)

                                    Icon {
                                        anchors.verticalCenter: parent.verticalCenter
                                        name: "tune"
                                        size: Theme.dp(15)
                                        color: (sched && sched.scxState === "enabled") ? Theme.success : Theme.subtext
                                    }

                                    LText {
                                        anchors.verticalCenter: parent.verticalCenter
                                        role: "labelMedium"
                                        text: (sched && sched.scxState === "enabled")
                                              ? ("sched_ext: " + (sched.scxOps || "aktif"))
                                              : "sched_ext: nonaktif (EEVDF)"
                                    }
                                }
                            }

                            Rectangle {
                                height: Theme.dp(28)
                                width: anRow.implicitWidth + Theme.dp(16)
                                radius: Theme.pill(height)
                                color: (sched && sched.ananicyActive)
                                       ? Theme.alpha(Theme.success, 0.18)
                                       : Theme.surfaceContainer

                                Row {
                                    id: anRow

                                    anchors.centerIn: parent
                                    spacing: Theme.dp(6)

                                    Icon {
                                        anchors.verticalCenter: parent.verticalCenter
                                        name: (sched && sched.ananicyActive) ? "check_circle" : "info"
                                        size: Theme.dp(15)
                                        color: (sched && sched.ananicyActive) ? Theme.success : Theme.subtext
                                    }

                                    LText {
                                        anchors.verticalCenter: parent.verticalCenter
                                        role: "labelMedium"
                                        text: (sched && sched.ananicyActive) ? "ananicy-cpp: aktif" : "ananicy-cpp: nonaktif"
                                    }
                                }
                            }
                        }
                    }
                }
            }

            // ---- 2. Interactive CachyOS sched_ext Switcher
            SchedulerCard {
                width: parent.width
                scheduler: sched
                busy: page.app.systemBusy
                onSwitchRequested: (sc, md) => {
                    page.runOp(
                        "set_scheduler",
                        { sched: sc, mode: md },
                        (r) => r.sched === "default"
                               ? "Scheduler dikembalikan ke EEVDF (Default)"
                               : ("Scheduler aktif: scx_" + r.sched + " (" + r.mode + ")")
                    );
                }
            }

            // ---- 3. .pacnew / .pacsave Resolver Card
            Rectangle {
                width: parent.width
                height: pacCol.implicitHeight + Theme.dp(36)
                radius: Theme.shapeLg
                color: Theme.surfaceLow
                border.width: 1
                border.color: page.pacnewList.length > 0 ? Theme.alpha(Theme.warning, 0.45) : Theme.outline

                Column {
                    id: pacCol

                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.margins: Theme.dp(18)
                    spacing: Theme.dp(12)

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
                                color: page.pacnewList.length > 0
                                       ? Theme.alpha(Theme.warning, 0.2)
                                       : Theme.alpha(Theme.success, 0.18)

                                Icon {
                                    anchors.centerIn: parent
                                    name: page.pacnewList.length > 0 ? "build" : "check_circle"
                                    size: Theme.dp(18)
                                    fill: 1
                                    color: page.pacnewList.length > 0 ? Theme.warning : Theme.success
                                }
                            }

                            Column {
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: Theme.dp(1)

                                LText {
                                    role: "titleMedium"
                                    weight: 620
                                    text: "Resolver .pacnew & .pacsave (" + page.pacnewList.length + ")"
                                }

                                LText {
                                    role: "labelSmall"
                                    color: Theme.subtext
                                    text: page.pacnewList.length > 0
                                          ? "Bandingkan perubahan konfigurasi baru di Meld, lalu merge atau hapus file .pacnew"
                                          : "Semua konfigurasi /etc sinkron — tidak ada file .pacnew tertinggal"
                                }
                            }
                        }

                        Button {
                            visible: page.pacnewList.length > 0
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            variant: "filled"
                            size: "s"
                            icon: "terminal"
                            text: "Pacdiff Interaktif"
                            disabled: page.app.systemBusy
                            onClicked: page.runOp("merge_pacnew_terminal", { path: "" }, "Membuka pacdiff di terminal")
                        }
                    }

                    Column {
                        visible: page.pacnewList.length > 0
                        width: parent.width
                        spacing: Theme.dp(8)

                        Repeater {
                            model: page.pacnewList

                            PacnewRow {
                                required property var modelData

                                width: parent.width
                                item: modelData
                                hasMeld: !!(tools && tools.hasMeld)
                                busy: page.app.systemBusy
                                onViewDiff: (it) => page.runOp("view_pacnew_diff", { path: it.path }, "Membuka diff " + it.name + " di Meld")
                                onMergeTerminal: (it) => page.runOp("merge_pacnew_terminal", { path: it.path }, "Membuka terminal merge untuk " + it.name)
                                onDeleteRequested: (it) => {
                                    page._pendingDeletePacnew = it;
                                    confirmPacnewDlg.show({
                                        title: "Hapus " + it.name + "." + it.kind + "?",
                                        message: "File " + it.path + " akan dihapus permanen. Pastikan perubahan yang diperlukan sudah kamu review atau gabungkan ke " + it.target + ".",
                                        confirmText: "Hapus File",
                                        confirmIcon: "delete_forever",
                                        danger: true
                                    });
                                }
                            }
                        }
                    }
                }
            }

            // ---- 3. Grouped Journal Errors Card
            JournalSummaryCard {
                width: parent.width
                journal: sys ? sys.journal : null
            }
        }
    }

    ConfirmActionDialog {
        id: confirmPacnewDlg

        onConfirmed: {
            if (!page._pendingDeletePacnew)
                return;
            const p = page._pendingDeletePacnew.path;
            page._pendingDeletePacnew = null;
            page.runOp("delete_pacnew", { path: p }, "Berhasil menghapus " + p);
        }
        onCancelled: page._pendingDeletePacnew = null
    }
}
