import QtQuick
import Quickshell
import qs
import qs.lucidui
import "../components"

Item {
    id: page
    required property var app
    required property var win
    property bool adding: false
    property string query: ""
    property string sourceFilter: "all"
    property var pendingRemove: null
    property var menuItem: null
    property string rollbackApps: ""
    property string changedApps: ""

    function restoreToggle() {
        if (!rollbackApps) return;
        if (Prefs.startupApps === changedApps)
            Prefs.startupApps = rollbackApps;
        rollbackApps = "";
        changedApps = "";
        win.toast("Could not save startup settings. Check the switch and try again.");
    }

    function refresh() { Startup.refresh(); }

    function iconFor(id, fallback, command) {
        const items = (app.apps && app.apps.items) || [];
        const match = items.find(it => it.id === id ||
            (id && it.desktop && it.desktop.endsWith("/" + id + ".desktop")) ||
            (command && it.manualPath && command.includes(it.manualPath)));
        return match && match.icon ? match.icon : fallback;
    }

    readonly property var rows: {
        const q = query.trim().toLowerCase();
        if (adding)
            return Startup.installedApps().filter(it =>
                !q || (it.name + " " + it.id + " " + it.note).toLowerCase().includes(q));
        const custom = Startup.apps.map((it, index) => ({
            kind: "hypr", index: index, id: it.entry || it.cmd,
            name: it.name || it.cmd, detail: it.cmd,
            icon: page.iconFor(it.entry, Startup.iconOf(it), it.cmd),
            enabled: it.on !== false, installed: true
        }));
        const xdg = Startup.xdgEntries.filter(it => it.applies).map(it => ({
            kind: "xdg", id: it.id, name: it.name,
            detail: it.comment || it.exec, icon: page.iconFor(it.id, it.icon),
            enabled: it.enabled, installed: it.installed
        }));
        return custom.concat(xdg).filter(it =>
            (sourceFilter === "all" || it.kind === sourceFilter) &&
            (!q || (it.name + " " + it.id + " " + it.detail).toLowerCase().includes(q)));
    }

    onVisibleChanged: if (visible) Startup.refresh()
    Connections {
        target: Startup
        function onXdgSetFinished(ok, detail) {
            if (!ok) page.win.toast(detail);
        }
        function onConfigSaved() {
            rollbackTimer.stop();
            page.rollbackApps = "";
            page.changedApps = "";
        }
        function onConfigSaveFailed() {
            rollbackTimer.stop();
            page.restoreToggle();
        }
    }
    Timer {
        id: rollbackTimer
        interval: 3000
        onTriggered: page.restoreToggle()
    }

    Column {
        anchors.fill: parent
        anchors.margins: Theme.dp(20)
        spacing: Theme.dp(12)

        Item {
            width: parent.width
            height: Theme.dp(4)
            LinearProgress { anchors.fill: parent; visible: !Startup.xdgProbed || Startup.xdgBusy; thickness: Theme.dp(3); value: 0.55; wavy: true }
        }

        Button {
            text: page.adding ? "Back to list" : "Add app"
            icon: page.adding ? "arrow_back" : "add"
            size: "s"
            variant: "outlined"
            onClicked: { page.adding = !page.adding; search.text = ""; }
        }

        Row {
            visible: !page.adding
            spacing: Theme.dp(8)
            LText {
                anchors.verticalCenter: parent.verticalCenter
                role: "bodySmall"
                color: Theme.subtext
                text: Startup.xdgBySession ? "Apps that have autostart enabled open when you sign in." :
                      Prefs.startupXdg ? "Apps with autostart enabled will open the next time you sign in." :
                      "Application autostart is off for this session."
            }
            IconButton { icon: "info"; size: "xs"; tooltip: "XDG autostart entries from apps or the system" }
            Button {
                visible: !Startup.xdgBySession
                text: Prefs.startupXdg ? "Turn off autostart" : "Turn on autostart"
                size: "xs"
                variant: "outlined"
                onClicked: Prefs.startupXdg = !Prefs.startupXdg
            }
        }

        TextField {
            id: search
            width: parent.width
            variant: "search"
            placeholder: page.adding ? "Search installed apps to add…" : "Search startup apps…"
            onTextChanged: page.query = text
        }

        Row {
            visible: !page.adding
            spacing: Theme.dp(7)
            Repeater {
                model: [
                    { key: "all", title: "All" },
                    { key: "hypr", title: "Added manually" },
                    { key: "xdg", title: "Managed by apps" }
                ]
                Chip {
                    required property var modelData
                    kind: "filter"
                    text: modelData.title
                    selected: page.sourceFilter === modelData.key
                    onClicked: page.sourceFilter = modelData.key
                    activeFocusOnTab: true
                    Keys.onReturnPressed: clicked()
                    Keys.onSpacePressed: clicked()
                }
            }
        }

        LText {
            height: Theme.dp(20)
            role: "bodySmall"
            color: Theme.subtext
            text: page.adding ? "Choose an app to open when you sign in." :
                  (!Startup.xdgProbed ? "" : page.rows.length + " apps · Changes take effect at the next sign-in")
        }

        ListView {
            id: list
            width: parent.width
            height: Math.max(0, parent.height - y)
            clip: true
            spacing: Theme.dp(7)
            model: page.rows
            delegate: Rectangle {
                id: row
                required property var modelData
                readonly property var item: modelData
                width: list.width
                height: Theme.dp(77)
                radius: Theme.shapeLg
                color: Theme.surfaceLow
                border.width: 1
                border.color: Theme.outline

                Image {
                    id: appIcon
                    anchors.left: parent.left
                    anchors.leftMargin: Theme.dp(14)
                    anchors.verticalCenter: parent.verticalCenter
                    width: Theme.dp(36)
                    height: width
                    fillMode: Image.PreserveAspectFit
                    source: row.item.icon ? (row.item.icon.startsWith("/") ? "file://" + row.item.icon :
                            row.item.icon.includes("://") ? row.item.icon : Quickshell.iconPath(row.item.icon)) : ""
                }
                Icon {
                    anchors.centerIn: appIcon
                    visible: !row.item.icon || appIcon.status === Image.Error
                    name: "apps"
                    size: Theme.dp(25)
                    color: Theme.primary
                }
                Column {
                    anchors.left: appIcon.right
                    anchors.leftMargin: Theme.dp(14)
                    anchors.right: buttons.left
                    anchors.rightMargin: Theme.dp(10)
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: Theme.dp(3)
                    LText { width: parent.width; role: "titleSmall"; elide: Text.ElideRight; text: row.item.name }
                    LText {
                        width: parent.width
                        role: "bodySmall"
                        color: Theme.subtext
                        elide: Text.ElideRight
                        text: page.adding ? (row.item.note || row.item.id) :
                              ((row.item.kind === "hypr" ? "Added in Lucid" : "Managed by the app") +
                               (row.item.installed === false ? " · Program not found" : "") +
                               " · Opens at sign-in when enabled")
                    }
                }
                Row {
                    id: buttons
                    anchors.right: parent.right
                    anchors.rightMargin: Theme.dp(12)
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: Theme.dp(6)
                    Button {
                        visible: page.adding
                        text: "Add"
                        size: "xs"
                        variant: "tonal"
                        onClicked: {
                            Startup.addApp(row.item.id);
                            page.adding = false;
                            search.text = "";
                            page.win.toast(row.item.name + " added to startup");
                        }
                    }
                    Switch {
                        visible: !page.adding
                        anchors.verticalCenter: parent.verticalCenter
                        checked: row.item.enabled
                        disabled: row.item.kind === "xdg" ? (!Startup.xdgStarts || Startup.xdgBusy) : !!page.rollbackApps
                        activeFocusOnTab: !disabled
                        onToggled: value => {
                            if (disabled) return;
                            if (row.item.kind === "hypr") {
                                page.rollbackApps = Prefs.startupApps;
                                Startup.setApp(row.item.index, { on: value });
                                page.changedApps = Prefs.startupApps;
                                rollbackTimer.restart();
                            } else Startup.setXdg(row.item.id, value);
                        }
                        Keys.onSpacePressed: toggled(!checked)
                        Keys.onReturnPressed: toggled(!checked)
                    }
                    IconButton {
                        id: moreButton
                        visible: !page.adding && row.item.kind === "hypr"
                        icon: "more_vert"
                        tooltip: "Actions for " + row.item.name
                        size: "xs"
                        activeFocusOnTab: true
                        onClicked: {
                            page.menuItem = Object.assign({ prefsAtOpen: Prefs.startupApps }, row.item);
                            rowMenu.showAt(moreButton, [{ key: "delete", label: "Remove from startup", danger: true }]);
                        }
                        Keys.onReturnPressed: clicked()
                        Keys.onSpacePressed: clicked()
                    }
                }
            }
        }
    }

    CareMenu {
        id: rowMenu
        onPicked: key => {
            if (key !== "delete" || !page.menuItem) return;
            page.pendingRemove = page.menuItem;
            removeDialog.show({
                title: "Remove from startup?",
                message: page.menuItem.name + " will stop opening at sign-in. The app stays installed.",
                confirmText: "Remove", confirmIcon: "delete", danger: true
            });
            page.menuItem = null;
        }
    }

    ConfirmActionDialog {
        id: removeDialog
        onCancelled: page.pendingRemove = null
        onConfirmed: {
            if (page.pendingRemove && page.pendingRemove.prefsAtOpen === Prefs.startupApps)
                Startup.removeApp(page.pendingRemove.index);
            else if (page.pendingRemove)
                page.win.toast("The startup list has changed. Review it before removing the entry.");
            page.pendingRemove = null;
        }
    }
}
