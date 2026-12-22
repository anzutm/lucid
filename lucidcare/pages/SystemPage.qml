import QtQuick
import qs
import qs.lucidui
import "../components"
import "../components/SchedulerNames.js" as SchedulerNames

// Tab 3: Systemd Failed Units, Scheduler Info, Packages/Orphans, .pacnew Resolver, and Journal Errors.
Item {
    id: page

    required property var app
    required property var win
    property bool shown: false

    property bool _loadedOnce: false
    property bool showUpdateList: true
    property int updateLimit: 12
    property string schedulerState: ""
    property string schedulerDetail: ""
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

    function switchScheduler(sched, mode) {
        if (app.systemBusy)
            return;
        app.systemBusy = true;
        schedulerState = "running";
        schedulerDetail = "Mengganti scheduler…";
        app.call("set_scheduler", { sched: sched, mode: mode }, res => {
            app.systemBusy = false;
            schedulerState = res && res.ok ? "success" : "failed";
            const target = sched === "default" ? "EEVDF (bawaan)" :
                           SchedulerNames.key(page.sched?.scxOps) === sched ? page.sched.scxOps : sched;
            schedulerDetail = res && res.ok ? "Penggantian berhasil · " + SchedulerNames.label(target) :
                "Penggantian gagal · " + (res && (res.detail || res.error) || "Status tidak tersedia");
        });
    }

    function triggerUpdateCheck() {
        if (page.app.checkingUpdates)
            return;
        page.app.checkingUpdates = true;
        page.updateLimit = 12;
        page.app.call("check_updates", {}, (res) => {
            page.app.checkingUpdates = false;
            if (res && res.ok) {
                const c = res.count || 0;
                page.win.toast(c > 0 ? (c + " paket siap diperbarui") : "Paket repositori sudah mutakhir");
            } else {
                page.win.toast((res && (res.detail || res.error)) || "Gagal memeriksa pembaruan");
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
                columns: width >= Theme.dp(820) && page.failedUnits.length > 0 ? 2 : 1
                columnSpacing: Theme.dp(14)
                rowSpacing: Theme.dp(14)

                readonly property real colW: columns === 2 ? (width - columnSpacing) / 2 : width

                // Left Card: Packages, Updates & Orphans
                Rectangle {
                    width: topGrid.colW
                    height: pkgCol.implicitHeight + Theme.dp(32)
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
                                    text: "Pembaruan paket"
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
                                    variant: "outlined"
                                    size: "xs"
                                    icon: "refresh"
                                    text: page.app.checkingUpdates ? "Mengecek..." : "Cek Update"
                                    disabled: page.app.checkingUpdates || !(tools && tools.hasCheckupdates)
                                    activeFocusOnTab: !disabled
                                    onClicked: page.triggerUpdateCheck()
                                    Keys.onReturnPressed: clicked()
                                    Keys.onSpacePressed: clicked()
                                }
                            }
                        }

                        LText {
                            width: parent.width
                            wrapMode: Text.WordWrap
                            role: "bodyMedium"
                            text: !sys ? "Data tidak tersedia" :
                                  page.app.checkingUpdates ? "Sedang memeriksa pembaruan…" :
                                  !updates || !updates.checked ? "Belum pernah dicek" :
                                  updates.error ? "Pemeriksaan gagal · " + updates.error :
                                  updates.count + " paket repositori siap diperbarui"
                        }
                        LText {
                            visible: !!updates?.checkedAt
                            role: "bodySmall"
                            color: Theme.subtext
                            text: updates?.checkedAt ? "Terakhir dicek: " +
                                  Qt.formatDateTime(new Date(updates.checkedAt * 1000), "dd MMM yyyy HH:mm") : ""
                        }

                        // Action buttons for update + orphans
                        Flow {
                            width: parent.width
                            spacing: Theme.dp(8)

                            Button {
                                visible: !!(updates && updates.checked && !updates.error && updates.count > 0)
                                variant: "filled"
                                size: "xs"
                                icon: "download"
                                text: "Perbarui paket"
                                onClicked: page.runOp("launch_update_terminal", { useAur: false }, "Membuka terminal untuk sudo pacman -Syu")
                            }

                            Button {
                                visible: !!(tools && tools.hasParu && updates && updates.checked && !updates.error)
                                variant: "outlined"
                                size: "xs"
                                icon: "terminal"
                                text: "Perbarui juga AUR"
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
                            visible: page.showUpdateList && (updates?.items?.length || 0) > 0
                            width: parent.width
                            spacing: Theme.dp(4)

                            Repeater {
                                model: page.showUpdateList && updates?.items ? updates.items.slice(0, page.updateLimit) : []

                                Rectangle {
                                    width: pkgCol.width
                                    height: Theme.dp(26)
                                    radius: Theme.rad(6)
                                    color: Theme.surfaceContainer

                                    LText {
                                        anchors.left: parent.left
                                        anchors.leftMargin: Theme.dp(10)
                                        anchors.right: upgradeVersion.left
                                        anchors.rightMargin: Theme.dp(8)
                                        anchors.verticalCenter: parent.verticalCenter
                                        role: "labelMedium"
                                        weight: 600
                                        elide: Text.ElideRight
                                        text: modelData.name
                                    }

                                    LText {
                                        id: upgradeVersion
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

                        Button {
                            visible: page.showUpdateList && (updates?.items?.length || 0) > page.updateLimit
                            text: "Tampilkan lebih banyak paket"
                            size: "xs"
                            variant: "outlined"
                            activeFocusOnTab: visible
                            onClicked: page.updateLimit += 20
                            Keys.onReturnPressed: clicked()
                            Keys.onSpacePressed: clicked()
                        }
                    }
                }

                // Failed units are only shown when there is something to resolve.
                Rectangle {
                    visible: page.failedUnits.length > 0
                    width: topGrid.colW
                    height: sysdCol.implicitHeight + Theme.dp(32)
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
                                    text: "Unit systemd gagal"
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

                    }
                }
            }

            // ---- 2. Interactive CachyOS sched_ext Switcher
            SchedulerCard {
                width: parent.width
                scheduler: sched
                busy: page.app.systemBusy
                changeState: page.schedulerState
                changeDetail: page.schedulerDetail
                onSwitchRequested: (sc, md) => page.switchScheduler(sc, md)
            }

            Rectangle {
                visible: !!sys && !page.failedUnits.length && !page.pacnewList.length && !page.orphans.length
                width: parent.width
                height: Theme.dp(60)
                color: Theme.surfaceLow
                radius: Theme.shapeLg
                border.color: Theme.outline
                Row {
                    anchors.left: parent.left
                    anchors.leftMargin: Theme.dp(16)
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: Theme.dp(10)
                    Icon { name: "check_circle"; size: Theme.dp(20); color: Theme.success }
                    LText { role: "titleSmall"; text: "Semua beres" }
                    LText { role: "bodySmall"; color: Theme.subtext; text: "Unit, berkas konfigurasi, dan paket tanpa pemakai" }
                }
            }

            Rectangle {
                visible: page.orphans.length > 0
                width: parent.width
                height: orphanCol.implicitHeight + Theme.dp(32)
                color: Theme.surfaceLow
                radius: Theme.shapeLg
                border.color: Theme.outline
                Column {
                    id: orphanCol
                    x: Theme.dp(16)
                    y: Theme.dp(16)
                    width: parent.width - Theme.dp(32)
                    spacing: Theme.dp(8)
                    LText { role: "titleSmall"; text: page.orphans.length + " paket tanpa pemakai" }
                    LText {
                        width: parent.width
                        wrapMode: Text.Wrap
                        role: "bodyMedium"
                        text: page.orphans.join(", ")
                    }
                    Button {
                        text: "Hapus paket tanpa pemakai"
                        variant: "outlined"
                        size: "xs"
                        danger: true
                        icon: "delete"
                        disabled: page.app.systemBusy
                        onClicked: page.runOp("remove_orphans", {}, r => r.removed + " paket dihapus")
                    }
                }
            }

            // ---- 3. .pacnew / .pacsave Resolver Card
            Rectangle {
                visible: page.pacnewList.length > 0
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
