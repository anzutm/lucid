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
                page.win.toast((res && (res.detail || res.error)) || "Operation failed");
        });
    }

    function switchScheduler(sched, mode) {
        if (app.systemBusy)
            return;
        app.systemBusy = true;
        schedulerState = "running";
        schedulerDetail = "Switching scheduler…";
        app.call("set_scheduler", { sched: sched, mode: mode }, res => {
            app.systemBusy = false;
            schedulerState = res && res.ok ? "success" : "failed";
            const target = sched === "default" ? "EEVDF (default)" :
                           SchedulerNames.key(page.sched?.scxOps) === sched ? page.sched.scxOps : sched;
            schedulerDetail = res && res.ok ? "Switch succeeded · " + SchedulerNames.label(target) :
                "Switch failed · " + (res && (res.detail || res.error) || "Status unavailable");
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
                page.win.toast(c > 0 ? (c + " packages ready to update") : "Repository packages are up to date");
            } else {
                page.win.toast((res && (res.detail || res.error)) || "Could not check for updates");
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
                                    text: "Package updates"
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
                                    text: page.app.checkingUpdates ? "Checking…" : "Check for updates"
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
                            text: !sys ? "Data unavailable" :
                                  page.app.checkingUpdates ? "Checking for updates…" :
                                  !updates || !updates.checked ? "No update check yet" :
                                  updates.error ? "Check failed · " + updates.error :
                                  updates.count + " repository packages ready to update"
                        }
                        LText {
                            visible: !!updates?.checkedAt
                            role: "bodySmall"
                            color: Theme.subtext
                            text: updates?.checkedAt ? "Last checked: " +
                                  Qt.formatDateTime(new Date(updates.checkedAt * 1000), "yyyy-MM-dd HH:mm") : ""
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
                                text: "Update packages"
                                onClicked: page.runOp("launch_update_terminal", { useAur: false }, "Opening a terminal for sudo pacman -Syu")
                            }

                            Button {
                                visible: !!(tools && tools.hasParu && updates && updates.checked && !updates.error)
                                variant: "outlined"
                                size: "xs"
                                icon: "terminal"
                                text: "Update including AUR"
                                onClicked: page.runOp("launch_update_terminal", { useAur: true }, "Opening a terminal for paru -Syu")
                            }

                            Button {
                                visible: !!(updates && updates.items && updates.items.length > 0)
                                variant: "text"
                                size: "xs"
                                text: page.showUpdateList ? "Hide list" : ("Show list (" + (updates && updates.items ? updates.items.length : 0) + ")")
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
                            text: "Show more packages"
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
                                    text: "Failed systemd units"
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
                                    text: page.failedUnits.length + " failed units"
                                }
                            }
                        }

                        LText {
                            visible: page.failedUnits.length === 0
                            width: parent.width
                            role: "bodySmall"
                            color: Theme.subtext
                            text: "No failed system or user systemd units."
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
                                            "Unit " + modelData.unit + " restarted"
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
                    LText { role: "titleSmall"; text: "All clear" }
                    LText { role: "bodySmall"; color: Theme.subtext; text: "Units, configuration files, and orphaned packages" }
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
                    LText { role: "titleSmall"; text: page.orphans.length + " orphaned packages" }
                    LText {
                        width: parent.width
                        wrapMode: Text.Wrap
                        role: "bodyMedium"
                        text: page.orphans.join(", ")
                    }
                    Button {
                        text: "Remove orphaned packages"
                        variant: "outlined"
                        size: "xs"
                        danger: true
                        icon: "delete"
                        disabled: page.app.systemBusy
                        onClicked: page.runOp("remove_orphans", {}, r => r.removed + " packages removed")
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
                                    text: "Pending .pacnew and .pacsave files (" + page.pacnewList.length + ")"
                                }

                                LText {
                                    role: "labelSmall"
                                    color: Theme.subtext
                                    text: page.pacnewList.length > 0
                                          ? "Compare the configuration in Meld, then merge or remove the .pacnew file"
                                          : "No pending .pacnew files in /etc"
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
                            text: "Interactive pacdiff"
                            disabled: page.app.systemBusy
                            onClicked: page.runOp("merge_pacnew_terminal", { path: "" }, "Opening pacdiff in a terminal")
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
                                onViewDiff: (it) => page.runOp("view_pacnew_diff", { path: it.path }, "Opening comparison for " + it.name + " in Meld")
                                onMergeTerminal: (it) => page.runOp("merge_pacnew_terminal", { path: it.path }, "Opening a merge terminal for " + it.name)
                                onDeleteRequested: (it) => {
                                    page._pendingDeletePacnew = it;
                                    confirmPacnewDlg.show({
                                        title: "Remove " + it.name + "." + it.kind + "?",
                                        message: "File " + it.path + " will be permanently removed. Review or merge any changes you need into " + it.target + ".",
                                        confirmText: "Remove file",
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
            page.runOp("delete_pacnew", { path: p }, "Removed " + p);
        }
        onCancelled: page._pendingDeletePacnew = null
    }
}
