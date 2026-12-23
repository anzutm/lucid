import QtQuick
import Quickshell
import qs
import qs.lucidui
import "../components"

Item {
    id: page
    required property var app
    required property var win
    property bool shown: false
    property bool loaded: false
    property string viewMode: "installed"
    readonly property bool historyMode: viewMode === "history"
    property bool guiOnly: true
    property bool busy: false
    property bool removing: false
    property string query: ""
    property string sourceFilter: "All"
    property string actionFilter: "All"
    property string sortMode: "name"
    property var menuItem: null
    property var selected: null
    property var pendingRemove: null
    readonly property var catalog: app.apps || ({items: [], history: []})
    readonly property var filtered: {
        const q = query.trim().toLowerCase();
        if (historyMode)
            return (catalog.history || []).filter(it =>
                (actionFilter === "All" || it.action === actionFilter) &&
                (!q || (it.name + " " + it.detail + " " + it.source).toLowerCase().includes(q)));
        const items = (catalog.items || []).filter(it =>
            (sourceFilter === "All" || it.source === sourceFilter) &&
            (!guiOnly || it.gui) &&
            (!q || (it.name + " " + it.id + " " + it.description).toLowerCase().includes(q)));
        if (sortMode === "sizeDesc")
            items.sort((a, b) => (b.sizeBytes || 0) - (a.sizeBytes || 0) || a.name.localeCompare(b.name));
        else if (sortMode === "sizeAsc")
            items.sort((a, b) => (a.sizeBytes || 0) - (b.sizeBytes || 0) || a.name.localeCompare(b.name));
        else if (sortMode === "recent")
            items.sort((a, b) => (b.installedAt || 0) - (a.installedAt || 0) || a.name.localeCompare(b.name));
        else if (sortMode === "nameDesc")
            items.sort((a, b) => b.name.localeCompare(a.name));
        return items;
    }
    function sourceLabel(source) {
        return source === "AUR/Foreign" ? "AUR" : source;
    }
    function formatSize(item) {
        const bytes = item.sizeBytes || 0;
        if (!bytes) return "";
        if (bytes >= 1073741824) return (bytes / 1073741824).toFixed(1) + " GiB";
        if (bytes >= 1048576) return (bytes / 1048576).toFixed(1) + " MiB";
        return Math.max(1, Math.round(bytes / 1024)) + " KiB";
    }
    function refreshCurrent() {
        if (viewMode === "startup") startupView.refresh();
        else if (viewMode === "defaults") defaultsView.refresh();
        else if (viewMode === "memory") memoryView.refresh();
        else refresh();
    }
    function previewRemove(item) {
        removing = true;
        app.call("apps_uninstall_preview", {
            package: item.id, source: item.source, scope: item.scope
        }, res => {
            removing = false;
            if (!res || !res.ok) {
                win.toast((res && (res.detail || res.error)) || "Could not check package details");
                return;
            }
            pendingRemove = Object.assign({}, item, { token: res.token });
            const manual = item.source === "Manual";
            removeDialog.show({
                title: "Uninstall " + item.name + "?",
                message: manual ?
                         "Files to move to Trash:\n• " + res.targets.join("\n• ") +
                         "\n\nSettings and sign-in data are kept." :
                         "Packages to remove:\n• " + res.targets.join("\n• ") +
                         "\n\nThe system may ask for your password.",
                confirmText: manual ? "Move to Trash" : "Uninstall package",
                confirmIcon: "delete", danger: true
            });
        });
    }
    onCatalogChanged: {
        if (selected) {
            const updated = (catalog.items || []).find(it => it.id === selected.id && it.scope === selected.scope);
            selected = updated || null;
        }
    }

    function refresh() {
        busy = true;
        app.call("apps_overview", {}, res => {
            busy = false;
            if (!res || !res.ok)
                win.toast((res && (res.detail || res.error)) || "Could not load apps");
        });
    }
    onShownChanged: if (shown && app && !loaded) { loaded = true; refresh(); }
    Component.onCompleted: if (shown && app && !loaded) { loaded = true; refresh(); }

    ButtonGroup {
        id: tabs
        anchors.top: parent.top
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.margins: Theme.dp(20)
        size: "s"
        equalWidth: false
        options: [
            { key: "installed", label: "Installed" },
            { key: "startup", label: "Startup" },
            { key: "defaults", label: "Default Apps" },
            { key: "memory", label: "Memory" },
            { key: "history", label: "History" }
        ]
        current: page.viewMode
        function select(key) {
            page.viewMode = key;
            page.selected = null;
        }
        function move(delta) {
            const i = options.findIndex(option => option.key === current);
            select(options[(i + delta + options.length) % options.length].key);
        }
        onPicked: key => select(key)
        activeFocusOnTab: true
        Keys.onLeftPressed: move(-1)
        Keys.onRightPressed: move(1)
    }

    StartupPage {
        id: startupView
        anchors.top: tabs.bottom
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        visible: page.viewMode === "startup"
        app: page.app
        win: page.win
    }

    DefaultAppsPage {
        id: defaultsView
        anchors.top: tabs.bottom
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        visible: page.viewMode === "defaults"
        active: visible && page.shown
        app: page.app
        win: page.win
    }

    AppMemoryPage {
        id: memoryView
        anchors.top: tabs.bottom
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        visible: page.viewMode === "memory"
        active: visible && page.shown
        app: page.app
    }

    Connections {
        target: page.app
        function onRefreshRequested(key) { if (key === "apps" && page.shown) page.refreshCurrent(); }
    }

    Column {
        anchors.top: tabs.bottom
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.margins: Theme.dp(20)
        spacing: Theme.dp(12)
        visible: page.viewMode === "installed" || page.historyMode

        Item {
            width: parent.width
            height: Theme.dp(4)
            LinearProgress { anchors.fill: parent; visible: page.busy; thickness: Theme.dp(3); value: 0.55; wavy: true }
        }

        TextField {
            width: parent.width
            variant: "search"
            placeholder: page.historyMode ? "Search history…" : "Search apps or packages…"
            onTextChanged: page.query = text
        }

        Row {
            width: parent.width
            spacing: Theme.dp(7)
            Repeater {
                model: page.historyMode ? ["All", "installed", "removed", "upgraded"] :
                       ["All", "Repo", "AUR/Foreign", "Flatpak", "Manual"]
                Chip {
                    required property string modelData
                    kind: "filter"
                    text: modelData === "installed" ? "Installed" :
                          modelData === "removed" ? "Removed" :
                          modelData === "upgraded" ? "Updated" : page.sourceLabel(modelData)
                    selected: (page.historyMode ? page.actionFilter : page.sourceFilter) === modelData
                    onClicked: {
                        if (page.historyMode) page.actionFilter = modelData;
                        else page.sourceFilter = modelData;
                    }
                    activeFocusOnTab: true
                    Keys.onReturnPressed: clicked()
                    Keys.onSpacePressed: clicked()
                }
            }
            Button {
                visible: !page.historyMode
                text: page.guiOnly ? "GUI apps only" : "All packages"
                icon: page.guiOnly ? "desktop_windows" : "inventory_2"
                size: "xs"
                variant: "outlined"
                onClicked: page.guiOnly = !page.guiOnly
            }
        }

        Row {
            width: parent.width
            height: Theme.dp(30)
            spacing: Theme.dp(8)
            LText {
                anchors.verticalCenter: parent.verticalCenter
                role: "labelMedium"
                color: Theme.subtext
                text: page.busy ? "" : page.filtered.length + (page.historyMode ? " events" : " apps / packages")
            }
            Button {
                visible: !page.historyMode
                id: sortButton
                text: page.sortMode === "recent" ? "Sort: Recently installed" :
                      "Sort: " + (page.sortMode.startsWith("size") ? "Size " : "Name ") +
                      (page.sortMode.endsWith("Desc") ? "↓" : "↑")
                icon: "sort"
                size: "xs"
                variant: "outlined"
                onClicked: sortMenu.showAt(sortButton, [
                    { key: "name", label: "Name A–Z", selected: page.sortMode === "name" },
                    { key: "nameDesc", label: "Name Z–A", selected: page.sortMode === "nameDesc" },
                    { key: "sizeDesc", label: "Largest first", selected: page.sortMode === "sizeDesc" },
                    { key: "sizeAsc", label: "Smallest first", selected: page.sortMode === "sizeAsc" },
                    { key: "recent", label: "Recently installed", selected: page.sortMode === "recent" }
                ])
                activeFocusOnTab: true
                Keys.onReturnPressed: clicked()
                Keys.onSpacePressed: clicked()
            }
        }

        ListView {
            id: list
            width: parent.width
            height: Math.max(0, parent.height - y)
            clip: true
            spacing: Theme.dp(7)
            model: page.filtered
            delegate: Rectangle {
                id: row
                required property var modelData
                width: list.width
                height: page.historyMode ? Theme.dp(65) : Theme.dp(77)
                radius: Theme.shapeLg
                color: Theme.surfaceLow
                border.width: 1
                border.color: Theme.outline
                readonly property var item: modelData

                Image {
                    id: appIcon
                    visible: !page.historyMode && row.item.icon !== ""
                    anchors.left: parent.left
                    anchors.leftMargin: Theme.dp(14)
                    anchors.verticalCenter: parent.verticalCenter
                    width: Theme.dp(36)
                    height: width
                    fillMode: Image.PreserveAspectFit
                    source: row.item.icon ? (row.item.icon.startsWith("/") ? "file://" + row.item.icon : Quickshell.iconPath(row.item.icon)) : ""
                }
                Icon {
                    visible: !appIcon.visible || appIcon.status === Image.Error
                    anchors.centerIn: appIcon
                    name: page.historyMode ? "history" : "apps"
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
                    LText {
                        width: parent.width
                        role: "titleSmall"
                        elide: Text.ElideRight
                        text: row.item.name
                    }
                    LText {
                        width: parent.width
                        role: "bodySmall"
                        color: Theme.subtext
                        elide: Text.ElideRight
                        text: page.historyMode ?
                              (row.item.time + "  ·  " + ({installed:"Installed",removed:"Removed",upgraded:"Updated"}[row.item.action] || row.item.action) + "  ·  " + page.sourceLabel(row.item.source) + "  ·  " + row.item.detail) :
                              (row.item.id + (row.item.version ? "  ·  " + row.item.version : "") + "  ·  " + page.sourceLabel(row.item.source) +
                               (row.item.source === "Flatpak" ? " (" + row.item.scope + ")" : "") +
                               (page.formatSize(row.item) ? "  ·  " + page.formatSize(row.item) : "") +
                               (row.item.warning ? "  ·  ⚠ Architecture mismatch" : ""))
                    }
                }
                Row {
                    id: buttons
                    anchors.right: parent.right
                    anchors.rightMargin: Theme.dp(12)
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: Theme.dp(6)
                    Button {
                        visible: !page.historyMode
                        text: "Details"
                        size: "xs"
                        variant: "tonal"
                        onClicked: page.selected = row.item
                    }
                    IconButton {
                        id: moreButton
                        visible: !page.historyMode
                        icon: "more_vert"
                        tooltip: "Actions for " + row.item.name
                        size: "xs"
                        disabled: page.removing
                        onClicked: {
                            page.menuItem = row.item;
                            rowMenu.showAt(moreButton, row.item.source === "Manual" && !row.item.removable ?
                                [{ key: "location", label: "Open location" }] :
                                [{ key: "remove", label: "Uninstall app", danger: true }]);
                        }
                        activeFocusOnTab: true
                        Keys.onReturnPressed: clicked()
                        Keys.onSpacePressed: clicked()
                    }
                }
            }
            footer: Item {
                width: list.width
                height: page.filtered.length === 0 ? Theme.dp(68) : 0
                LText {
                    anchors.centerIn: parent
                    visible: parent.height > 0
                    role: "bodyMedium"
                    color: Theme.subtext
                    text: page.busy ? "" : "No results"
                }
            }
        }
    }

    CareMenu {
        id: sortMenu
        onPicked: key => page.sortMode = key
    }
    CareMenu {
        id: rowMenu
        onPicked: key => {
            const item = page.menuItem;
            if (!item) return;
            if (key === "remove") page.previewRemove(item);
            else if (key === "location") page.app.call("open_path", { path: item.manualPath }, res => {
                if (!res || !res.ok)
                    page.win.toast((res && (res.detail || res.error)) || "Could not open location");
            });
            page.menuItem = null;
        }
    }

    Rectangle {
        visible: page.selected !== null && page.viewMode === "installed"
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.margins: Theme.dp(20)
        height: Theme.dp(page.selected && page.selected.source === "Manual" ? 250 : 210)
        radius: Theme.shapeLg
        color: Theme.surfaceHigh
        border.width: 1
        border.color: Theme.outline
        Column {
            anchors.fill: parent
            anchors.margins: Theme.dp(16)
            spacing: Theme.dp(5)
            LText { role: "titleMedium"; text: page.selected ? page.selected.name : "" }
            LText { role: "bodySmall"; text: page.selected ? page.selected.id + (page.selected.version ? "  ·  Version " + page.selected.version : "") + (page.formatSize(page.selected) ? "  ·  " + page.formatSize(page.selected) : "") : "" }
            LText { role: "bodySmall"; text: page.selected ? "Source  " + page.sourceLabel(page.selected.source) + "  ·  " + (page.selected.origin || page.selected.scope) : "" }
            LText {
                role: "bodySmall"
                visible: !!page.selected?.launcherCreatedAt
                text: visible ? "Launcher created (estimated install date): " +
                    Qt.formatDateTime(new Date(page.selected.launcherCreatedAt * 1000), "yyyy-MM-dd HH:mm") : ""
            }
            LText { role: "bodySmall"; text: page.selected && page.selected.installDate ? "Installed  " + page.selected.installDate : ""; visible: text !== "" }
            LText { role: "bodySmall"; text: page.selected ? page.selected.description : ""; width: parent.width; elide: Text.ElideRight; visible: text !== "" }
            LText { role: "bodySmall"; text: page.selected && page.selected.desktop ? "Launcher  " + page.selected.desktop : ""; width: parent.width; elide: Text.ElideMiddle; visible: text !== "" }
            LText { role: "bodySmall"; text: page.selected && page.selected.manualPath ? "Program  " + page.selected.manualPath : ""; width: parent.width; elide: Text.ElideMiddle; visible: text !== "" }
            LText { role: "bodySmall"; text: page.selected && page.selected.warning ? page.selected.warning : ""; width: parent.width; wrapMode: Text.WordWrap; color: Theme.error; visible: text !== "" }
            Button { text: "Close"; size: "xs"; variant: "tonal"; onClicked: page.selected = null }
        }
    }

    ConfirmActionDialog {
        id: removeDialog
        onCancelled: page.pendingRemove = null
        onConfirmed: {
            const item = page.pendingRemove;
            if (!item) return;
            page.removing = true;
            page.app.call("apps_uninstall", {
                package: item.id, source: item.source, scope: item.scope, token: item.token
            }, res => {
                page.removing = false;
                if (res && res.ok)
                    page.win.toast(item.name + " removed");
                else
                    page.win.toast((res && (res.detail || res.error)) || "Removal failed");
            });
            page.pendingRemove = null;
        }
    }
}
