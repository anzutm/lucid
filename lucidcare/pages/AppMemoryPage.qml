import QtQuick
import QtQuick.Controls as Controls
import QtQuick.Layouts
import Quickshell
import qs
import qs.lucidui
import "../components"
import "../components/CleanerFormat.js" as Format

Item {
    id: page

    required property var app
    property bool active: false
    property bool busy: false
    property bool loaded: false
    property bool quitting: false
    property int unavailable: 0
    property var memory: null
    property var rows: []
    property var pendingRows: null
    property string query: ""
    property string selected: ""
    property bool showAll: false
    property string error: ""
    property string notice: ""
    property var offer: null
    property var action: null
    property var menuAnchor: null
    property var collapsed: ({})
    property string sortKey: "bytes"
    property bool descending: true
    readonly property int countWidth: Theme.dp(82)
    readonly property int memoryWidth: Theme.dp(110)
    readonly property int actionWidth: Theme.dp(30)
    readonly property int cellSpacing: Theme.dp(8)
    readonly property int rowInset: Theme.dp(10)

    readonly property bool holdRows: !!selected || listHover.hovered || list.moving || list.activeFocus ||
                                     menu.opened || confirm.open || quitting
    readonly property var matches: {
        const term = query.trim().toLowerCase();
        return rows.filter(row => [row.name, displayName(row)].some(name => name.toLowerCase().includes(term)) ||
            row.processes.some(process => String(process.pid).includes(term)));
    }

    readonly property real peakBytes: rows.reduce((peak, row) => Math.max(peak, row.bytes), 1)
    readonly property var tableRows: {
        const sections = ["Apps", "Background", "System", "Window status unavailable"];
        const result = [];
        for (const section of sections) {
            const programs = matches.filter(row => sectionFor(row) === section);
            if (!programs.length)
                continue;
            programs.sort((a, b) => page.comparePrograms(a, b));
            const bytes = rows.filter(row => sectionFor(row) === section)
                              .reduce((total, row) => total + row.bytes, 0);
            result.push({section: section, bytes: bytes});
            if (!collapsed[section]) {
                for (const row of programs)
                    result.push({section: section, program: row});
            }
        }
        return result;
    }

    function comparePrograms(a, b) {
        const byName = displayName(a).localeCompare(displayName(b));
        const delta = sortKey === "name" ? byName : sortKey === "count" ?
            a.processes.length - b.processes.length : a.bytes - b.bytes;
        return (descending ? -delta : delta) || byName || a.id.localeCompare(b.id);
    }

    function changeSort(key) {
        descending = sortKey === key ? !descending : key !== "name";
        sortKey = key;
    }

    function sectionFor(row) { return row.section || "Window status unavailable"; }

    function toggleSection(section) {
        const next = Object.assign({}, collapsed);
        next[section] = !next[section];
        if (next[section] && rows.some(row => sectionFor(row) === section && row.id === selected)) {
            selected = "";
            showAll = false;
        }
        collapsed = next;
        Qt.callLater(() => {
            const index = tableRows.findIndex(entry => entry.section === section && !entry.program);
            if (index >= 0)
                list.itemAtIndex(index)?.item?.forceActiveFocus();
        });
    }

    function quitReason(targets) {
        const blocked = targets.find(process => !process.canQuit);
        return blocked ? (blocked.quitReason || "Quit is unavailable for this process.") : "";
    }

    function desktopEntry(row) {
        return (row.windowClass ? DesktopEntries.byId(row.windowClass) || DesktopEntries.heuristicLookup(row.windowClass) : null) ||
            DesktopEntries.byId(row.name) || DesktopEntries.byId(row.name.replace(/-bin$/, "")) ||
            DesktopEntries.heuristicLookup(row.name.replace(/-bin$/, ""));
    }
    function displayName(row) { return desktopEntry(row)?.name || row.name; }

    function applyRows(items) {
        const offset = list.contentY - list.originY;
        rows = items;
        if (offset > 0) {
            Qt.callLater(() => {
                if (!list.moving && !holdRows)
                    list.contentY = list.originY + Math.min(offset, Math.max(0, list.contentHeight - list.height));
            });
        }
    }

    onHoldRowsChanged: {
        if (!holdRows && pendingRows !== null) {
            const items = pendingRows;
            pendingRows = null;
            applyRows(items);
        }
    }

    function refresh() {
        if (!active || busy || !app)
            return;
        busy = true;
        app.call("apps_memory", {}, result => {
            busy = false;
            error = result?.ok ? "" : result?.detail || "Could not read application memory";
            if (!result?.ok)
                return;
            memory = result.memory;
            unavailable = result.unavailable;
            if (loaded && holdRows)
                pendingRows = result.items;
            else
                applyRows(result.items);
            loaded = true;
        });
    }

    function toggle(row) {
        selected = selected === row.id ? "" : row.id;
        showAll = false;
    }

    function openMenu(anchor, row, targets) {
        if (quitting || !targets.length || targets.some(process => !process.canQuit))
            return;
        menuAnchor = anchor;
        action = {name: displayName(row), program: row.program || row.id, targets: targets, force: false};
        menu.showAt(anchor, [{key: "quit", label: "Quit", danger: true}]);
    }

    function confirmQuit(request) {
        action = request;
        const count = request.force ? request.remaining : request.targets.length;
        const processes = count + (count === 1 ? " process" : " processes");
        confirm.show({
            title: request.force ? "Force quit program?" : "Quit program?",
            message: request.name + " · " + processes +
                     (request.force ? "\nThese processes did not stop after Quit." : "") +
                     "\nUnsaved work may be lost.",
            confirmText: request.force ? "Force quit" : "Quit",
            confirmIcon: "close",
            danger: true
        });
    }

    function sendQuit() {
        const request = action;
        if (quitting || !request)
            return;
        quitting = true;
        notice = "";
        offer = null;
        const params = request.force ? {token: request.token} : {
            program: request.program,
            targets: request.targets.map(process => ({pid: process.pid, started: process.started}))
        };
        app.call(request.force ? "apps_memory_force_quit" : "apps_memory_quit", params, result => {
            if (result?.ok && result.token) {
                offer = {name: request.name, token: result.token, remaining: result.remaining, force: true};
                offerExpiry.restart();
                notice = request.name + ": " + result.remaining +
                         (result.remaining === 1 ? " process is" : " processes are") + " still running.";
            } else {
                notice = result?.ok ? request.name + ": selected processes stopped." : result?.detail || "Could not quit.";
            }
            action = null;
            quitting = false;
            refresh();
        });
    }

    onActiveChanged: if (active) refresh()
    Component.onCompleted: if (active) refresh()

    Timer {
        interval: 5000
        repeat: true
        running: page.active
        onTriggered: page.refresh()
    }

    Timer {
        id: offerExpiry
        interval: 60000
        onTriggered: page.offer = null
    }

    component ProgramIcon: Item {
        property string iconName: ""
        implicitWidth: Theme.dp(28)
        implicitHeight: Theme.dp(28)
        Image {
            id: appIcon
            anchors.fill: parent
            fillMode: Image.PreserveAspectFit
            visible: status === Image.Ready
            source: !parent.iconName ? "" : parent.iconName.startsWith("/") ? "file://" + parent.iconName :
                    parent.iconName.includes("://") ? parent.iconName : Quickshell.iconPath(parent.iconName, true)
        }
        Icon {
            anchors.centerIn: parent
            visible: !appIcon.visible
            name: "memory"
            color: Theme.primary
            size: Theme.dp(20)
        }
    }

    component MenuTrigger: IconButton {
        id: trigger
        property string lockedReason: ""
        icon: lockedReason ? "lock" : "more_vert"
        size: "xs"
        disabled: !!lockedReason || page.quitting
        activeFocusOnTab: !!lockedReason || !disabled
        tintOverride: lockedReason ? Theme.subtext : "transparent"
        Accessible.role: Accessible.Button
        Accessible.name: lockedReason ? "Quit unavailable" : "Actions"
        Accessible.description: lockedReason
        Accessible.onPressAction: if (!disabled) clicked()
        Keys.onReturnPressed: if (!disabled) clicked()
        Keys.onSpacePressed: if (!disabled) clicked()
        onRightClicked: if (!disabled) clicked()

        Rectangle {
            anchors.fill: parent
            visible: trigger.activeFocus
            color: "transparent"
            radius: Theme.shapeSm
            border.color: Theme.primary
        }
        HoverHandler { id: actionsHover }
        Controls.ToolTip {
            parent: trigger
            visible: !menu.opened && !confirm.open &&
                     (actionsHover.hovered || (trigger.activeFocus && !!trigger.lockedReason))
            delay: 450
            text: trigger.lockedReason || trigger.tooltip
        }
    }

    component SortButton: Button {
        required property string sortColumn
        required property string label
        readonly property bool sorted: page.sortKey === sortColumn
        text: label + (sorted ? (page.descending ? " ↓" : " ↑") : "")
        variant: "text"
        size: "xs"
        activeFocusOnTab: true
        Accessible.name: label + (sorted ? (page.descending ? ", descending" : ", ascending") : "")
        onClicked: page.changeSort(sortColumn)
        Keys.onReturnPressed: clicked()
        Keys.onSpacePressed: clicked()
    }

    component MemoryCell: Rectangle {
        required property real bytes
        property bool heat: true
        implicitWidth: page.memoryWidth
        implicitHeight: Theme.dp(27)
        Layout.minimumWidth: page.memoryWidth
        Layout.maximumWidth: page.memoryWidth
        radius: Theme.shapeSm
        color: heat && bytes > 0 ? Theme.alpha(Theme.primary, 0.04 + 0.18 * Math.min(1, bytes / page.peakBytes)) : "transparent"

        LText {
            anchors.right: parent.right
            anchors.rightMargin: page.rowInset
            anchors.verticalCenter: parent.verticalCenter
            role: "labelMedium"
            tabular: true
            text: Format.size(parent.bytes)
        }
    }

    Column {
        anchors.fill: parent
        anchors.margins: Theme.dp(20)
        spacing: Theme.dp(8)

        RowLayout {
            width: parent.width
            LText {
                Layout.fillWidth: true
                elide: Text.ElideRight
                role: "titleMedium"
                text: "RAM used: " + Format.size(page.memory?.usedBytes) + " of " + Format.size(page.memory?.totalBytes)
                HoverHandler { id: ramHover }
                Controls.ToolTip.visible: ramHover.hovered
                Controls.ToolTip.text: "RAM used is system-wide. The table shows processes for your user. Its proportional set size (PSS) values split shared memory."
            }
            LText {
                visible: page.loaded && page.holdRows
                role: "labelMedium"
                color: Theme.subtext
                text: "Order paused"
            }
        }

        LinearProgress {
            width: parent.width
            height: Theme.dp(4)
            thickness: height
            visible: page.memory?.usedBytes != null && page.memory?.totalBytes > 0
            value: visible ? Math.max(0, Math.min(1, page.memory.usedBytes / page.memory.totalBytes)) : 0
            color: Theme.primary
            trackColor: Theme.surfaceHighest
        }

        TextField {
            width: parent.width
            variant: "search"
            placeholder: "Search programs or process IDs…"
            onTextChanged: page.query = text
        }

        LText {
            visible: !!text
            role: "bodySmall"
            color: page.error ? Theme.error : Theme.subtext
            text: page.error || (!page.loaded ? "Reading memory…" :
                  page.unavailable ? "Memory unavailable for " + page.unavailable + (page.unavailable === 1 ? " process" : " processes") : "")
            HoverHandler { id: missingHover }
            Controls.ToolTip.visible: missingHover.hovered && !page.error && page.unavailable > 0
            Controls.ToolTip.text: "Linux may restrict access to a process's memory data, or the process may exit during collection."
        }

        RowLayout {
            width: parent.width
            visible: !!page.notice || page.quitting
            LText {
                Layout.fillWidth: true
                wrapMode: Text.WordWrap
                textFormat: Text.PlainText
                role: "bodySmall"
                text: page.quitting ? "Waiting for processes to stop…" : page.notice
            }
            Button {
                visible: !!page.offer
                text: "Force quit…"
                size: "xs"
                danger: true
                variant: "outlined"
                activeFocusOnTab: visible
                onClicked: if (page.offer) page.confirmQuit(page.offer)
                Keys.onReturnPressed: clicked()
                Keys.onSpacePressed: clicked()
            }
        }

        Item {
            width: parent.width
            height: header.implicitHeight
            RowLayout {
                id: header
                anchors.fill: parent
                anchors.leftMargin: page.rowInset
                anchors.rightMargin: page.rowInset
                spacing: page.cellSpacing
                Item {
                    Layout.fillWidth: true
                    implicitHeight: nameSort.implicitHeight
                    SortButton { id: nameSort; sortColumn: "name"; label: "Name" }
                }
                SortButton {
                    Layout.minimumWidth: page.countWidth
                    Layout.maximumWidth: page.countWidth
                    sortColumn: "count"
                    label: "Processes"
                }
                SortButton {
                    Layout.minimumWidth: page.memoryWidth
                    Layout.maximumWidth: page.memoryWidth
                    sortColumn: "bytes"
                    label: "Memory"
                }
                Item { Layout.preferredWidth: page.actionWidth }
            }
        }

        ListView {
            id: list
            width: parent.width
            height: Math.max(0, parent.height - y)
            clip: true
            spacing: Theme.dp(2)
            model: page.tableRows
            keyNavigationEnabled: false
            HoverHandler { id: listHover }

            delegate: Loader {
                required property var modelData
                readonly property var entry: modelData
                width: list.width
                sourceComponent: entry.program ? programRow : sectionRow

                Component {
                    id: sectionRow
                    Rectangle {
                        id: group
                        readonly property bool expanded: !page.collapsed[entry.section]
                        implicitHeight: Theme.dp(34)
                        radius: Theme.shapeSm
                        color: Theme.surfaceHigh
                        border.color: activeFocus ? Theme.primary : "transparent"
                        activeFocusOnTab: true
                        Accessible.role: Accessible.Button
                        Accessible.name: entry.section + ", " + Format.size(entry.bytes) +
                                         (expanded ? ", expanded" : ", collapsed")
                        Accessible.onPressAction: page.toggleSection(entry.section)
                        Keys.onReturnPressed: page.toggleSection(entry.section)
                        Keys.onSpacePressed: page.toggleSection(entry.section)
                        TapHandler { onTapped: { group.forceActiveFocus(); page.toggleSection(entry.section); } }

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: page.rowInset
                            anchors.rightMargin: page.rowInset
                            spacing: page.cellSpacing
                            Icon {
                                name: group.expanded ? "expand_less" : "expand_more"
                                color: Theme.primary
                                size: Theme.dp(16)
                            }
                            LText { Layout.fillWidth: true; role: "titleSmall"; text: entry.section }
                            MemoryCell { bytes: entry.bytes; heat: false }
                            Item { Layout.preferredWidth: page.actionWidth }
                        }
                    }
                }

                Component {
                    id: programRow
                    Column {
                        id: program
                        readonly property var dataRow: entry.program
                        readonly property bool expanded: page.selected === dataRow.id
                        spacing: Theme.dp(2)

                        Rectangle {
                            id: programLine
                            width: parent.width
                            height: Theme.dp(34)
                            radius: Theme.shapeSm
                            color: program.expanded || programHover.hovered ? Theme.surfaceHigh : Theme.surfaceContainer
                            border.color: activeFocus ? Theme.primary : "transparent"
                            activeFocusOnTab: true
                            Accessible.role: Accessible.Button
                            Accessible.name: (program.expanded ? "Hide details for " : "Show details for ") +
                                             page.displayName(program.dataRow) + ", " + program.dataRow.processes.length +
                                             " processes, " + Format.size(program.dataRow.bytes)
                            Accessible.onPressAction: page.toggle(program.dataRow)
                            Keys.onReturnPressed: page.toggle(program.dataRow)
                            Keys.onSpacePressed: page.toggle(program.dataRow)
                            Keys.onPressed: event => {
                                if (event.key === Qt.Key_Menu) {
                                    page.openMenu(programMenu, program.dataRow, program.dataRow.processes);
                                    event.accepted = true;
                                }
                            }
                            HoverHandler { id: programHover }

                            TapHandler {
                                onTapped: (point) => {
                                    if (point.position.x >= programMenu.x + programCells.x)
                                        return;
                                    programLine.forceActiveFocus();
                                    page.toggle(program.dataRow);
                                }
                            }
                            TapHandler {
                                acceptedButtons: Qt.RightButton
                                onTapped: page.openMenu(programMenu, program.dataRow, program.dataRow.processes)
                            }

                            RowLayout {
                                id: programCells
                                anchors.fill: parent
                                anchors.leftMargin: page.rowInset
                                anchors.rightMargin: page.rowInset
                                spacing: page.cellSpacing
                                Icon {
                                    name: program.expanded ? "expand_less" : "expand_more"
                                    size: Theme.dp(15)
                                    color: Theme.subtext
                                }
                                ProgramIcon { iconName: page.desktopEntry(program.dataRow)?.icon || "" }
                                LText {
                                    Layout.fillWidth: true
                                    elide: Text.ElideRight
                                    role: "bodyMedium"
                                    text: page.displayName(program.dataRow)
                                    textFormat: Text.PlainText
                                }
                                LText {
                                    Layout.minimumWidth: page.countWidth
                                    Layout.maximumWidth: page.countWidth
                                    horizontalAlignment: Text.AlignRight
                                    rightPadding: page.rowInset
                                    role: "bodySmall"
                                    tabular: true
                                    text: program.dataRow.processes.length
                                }
                                MemoryCell { bytes: program.dataRow.bytes }
                                MenuTrigger {
                                    id: programMenu
                                    lockedReason: page.quitReason(program.dataRow.processes)
                                    tooltip: "Program actions"
                                    onClicked: page.openMenu(programMenu, program.dataRow, program.dataRow.processes)
                                }
                            }
                        }

                        LText {
                            visible: program.expanded && program.dataRow.processes.length === 1
                            width: Math.max(0, parent.width - Theme.dp(56))
                            x: Theme.dp(46)
                            wrapMode: Text.Wrap
                            textFormat: Text.PlainText
                            role: "bodySmall"
                            color: Theme.subtext
                            text: visible ? "PID " + program.dataRow.processes[0].pid + "\n" +
                                  (program.dataRow.processes[0].command || "Command unavailable") : ""
                        }

                        Repeater {
                            model: !program.expanded || program.dataRow.processes.length <= 1 ? [] :
                                   page.showAll ? program.dataRow.processes : program.dataRow.processes.slice(0, 5)
                            delegate: Item {
                                id: processRow
                                required property var modelData
                                width: program.width
                                height: Theme.dp(30)
                                activeFocusOnTab: true
                                Accessible.name: processRow.modelData.name + ", PID " + processRow.modelData.pid +
                                                 ", " + Format.size(processRow.modelData.bytes)
                                Accessible.description: processRow.modelData.command || "Command unavailable"
                                Keys.onPressed: event => {
                                    if (event.key === Qt.Key_Menu || event.key === Qt.Key_Return || event.key === Qt.Key_Space) {
                                        page.openMenu(processMenu, program.dataRow, [processRow.modelData]);
                                        event.accepted = true;
                                    }
                                }
                                Rectangle {
                                    anchors.fill: parent
                                    radius: Theme.shapeSm
                                    color: "transparent"
                                    border.color: processRow.activeFocus ? Theme.primary : "transparent"
                                }
                                TapHandler {
                                    acceptedButtons: Qt.RightButton
                                    onTapped: page.openMenu(processMenu, program.dataRow, [processRow.modelData])
                                }
                                RowLayout {
                                    anchors.fill: parent
                                    anchors.leftMargin: Theme.dp(46)
                                    anchors.rightMargin: page.rowInset
                                    spacing: page.cellSpacing

                                    LText {
                                        Layout.fillWidth: true
                                        elide: Text.ElideRight
                                        textFormat: Text.PlainText
                                        role: "bodySmall"
                                        text: processRow.modelData.name
                                        HoverHandler { id: processHover }
                                        Controls.ToolTip {
                                            visible: (processHover.hovered || processRow.activeFocus) && !menu.opened && !confirm.open
                                            delay: 550
                                            contentItem: LText {
                                                width: Math.min(implicitWidth, Theme.dp(480))
                                                wrapMode: Text.Wrap
                                                textFormat: Text.PlainText
                                                role: "bodySmall"
                                                text: processRow.modelData.command || "Command unavailable"
                                            }
                                        }
                                    }
                                    LText {
                                        Layout.minimumWidth: page.countWidth
                                        Layout.maximumWidth: page.countWidth
                                        horizontalAlignment: Text.AlignRight
                                        rightPadding: page.rowInset
                                        role: "bodySmall"
                                        tabular: true
                                        color: Theme.subtext
                                        text: "PID " + processRow.modelData.pid
                                    }
                                    MemoryCell { bytes: processRow.modelData.bytes }
                                    MenuTrigger {
                                        id: processMenu
                                        lockedReason: page.quitReason([processRow.modelData])
                                        tooltip: "Process actions"
                                        onClicked: page.openMenu(processMenu, program.dataRow, [processRow.modelData])
                                    }
                                }
                            }
                        }

                        Button {
                            x: Theme.dp(46)
                            visible: program.expanded && program.dataRow.processes.length > 5
                            text: page.showAll ? "Show top 5" : "Show all " + program.dataRow.processes.length
                            size: "xs"
                            variant: "outlined"
                            activeFocusOnTab: visible
                            onClicked: page.showAll = !page.showAll
                            Keys.onReturnPressed: clicked()
                            Keys.onSpacePressed: clicked()
                        }
                    }
                }
            }

            footer: LText {
                visible: page.loaded && !page.matches.length
                width: list.width
                horizontalAlignment: Text.AlignHCenter
                role: "bodyMedium"
                text: "No matching programs"
            }
        }
    }

    CareMenu {
        id: menu
        onOpenedChanged: if (!opened) Qt.callLater(() => {
            if (!confirm.open && page.menuAnchor)
                page.menuAnchor.forceActiveFocus();
        })
        onPicked: key => { if (key === "quit" && page.action) page.confirmQuit(page.action); }
    }

    ConfirmActionDialog {
        id: confirm
        onConfirmed: page.sendQuit()
        onCancelled: page.action = null
    }
}
