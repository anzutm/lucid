import QtQuick
import QtQuick.Controls as Controls
import Quickshell
import qs
import qs.lucidui
import qs.luciddocks
import "../components"

Item {
    id: page
    required property var app
    required property var win
    property bool active: false
    property bool busy: false
    property bool changing: false
    property string query: ""
    property string loadError: ""
    property string notice: ""
    property bool noticeError: false
    property string undoToken: ""
    property var entries: []
    property var collapsed: ({})
    property Item hoveredRow: null
    property var selection: []
    property string selectionTitle: ""
    property string selectedId: ""
    property var choices: []

    readonly property string search: query.trim().toLowerCase()
    readonly property var groups: ["Web & email", "Dokumen", "Gambar", "Video", "Audio", "Lainnya"]
        .map(label => {
            const all = entries.filter(it => groupFor(it.mime) === label);
            const shown = all.filter(it => !search ||
                [label, it.label, it.mime, it.extensions, handlerName(it)].join(" ").toLowerCase().includes(search));
            const ids = new Set(all.map(it => it.active));
            return { label: label, all: all, shown: shown,
                     summary: ids.size > 1 ? "Beragam" : all.length ? handlerName(all[0]) : "" };
        }).filter(group => group.shown.length)

    function groupFor(mime) {
        if (mime.startsWith("x-scheme-handler/") || mime === "text/html") return "Web & email";
        if (mime === "application/pdf" || mime.startsWith("text/")) return "Dokumen";
        if (mime.startsWith("image/")) return "Gambar";
        if (mime.startsWith("video/")) return "Video";
        if (mime.startsWith("audio/")) return "Audio";
        return "Lainnya";
    }

    function handler(entry) { return entry.choices.find(it => it.id === entry.active); }
    function handlerName(entry) { return handler(entry)?.name || entry.active || "Belum ditetapkan"; }
    function supported(entry, id) { return entry.choices.some(it => it.id === id); }

    function refresh() {
        if (!app || busy || changing) return;
        busy = true;
        app.call("apps_defaults", {}, res => {
            busy = false;
            loadError = res?.ok ? "" : res?.detail || "Gagal membaca aplikasi bawaan";
            if (res?.ok) entries = res.items || [];
        });
    }

    function openChooser(title, targets) {
        selection = targets;
        selectionTitle = title;
        const appsById = new Map();
        targets.forEach(it => it.choices.forEach(choice => appsById.set(choice.id, choice)));
        choices = Array.from(appsById.values()).sort((a, b) => a.name.localeCompare(b.name));
        selectedId = targets.every(it => it.active === targets[0].active) ? targets[0].active : "";
        chooser.open();
    }

    function save() {
        if (!selectedId || changing) return;
        const targets = selection.slice();
        const desktop = selectedId;
        chooser.close();
        changing = true;
        app.call("apps_set_defaults", {
            desktop: desktop,
            changes: targets.map(it => ({ mime: it.mime, previous: it.active }))
        }, res => {
            changing = false;
            noticeError = !res?.ok;
            if (!res?.ok) {
                notice = res?.detail || "Aplikasi bawaan gagal disimpan";
            } else {
                const changed = res.changed || [];
                const skipped = targets.filter(it => (res.skipped || []).includes(it.mime)).map(it => it.label);
                entries = entries.map(it => changed.includes(it.mime) ? Object.assign({}, it, {active: desktop}) : it);
                if (res.token) undoToken = res.token;
                notice = (changed.length ? changed.length + " jenis diperbarui." : "Tidak ada perubahan.") +
                         (skipped.length ? " Dilewati: " + skipped.join(", ") + "." : "");
            }
            refresh();
        });
    }

    function undo() {
        if (changing || !undoToken) return;
        changing = true;
        app.call("apps_undo_defaults", {token: undoToken}, res => {
            changing = false;
            noticeError = !res?.ok;
            notice = res?.ok ? "Aplikasi bawaan sebelumnya dipulihkan." : res?.detail || "Gagal mengurungkan perubahan";
            if (res?.ok) undoToken = "";
            refresh();
        });
    }

    onActiveChanged: {
        if (active) refresh();
        else hoveredRow = null;
    }
    Component.onCompleted: if (active && !entries.length) refresh()

    component AppIcon: Item {
        property string iconName: ""
        implicitWidth: Theme.dp(26)
        implicitHeight: Theme.dp(26)
        Image {
            id: img
            anchors.fill: parent
            fillMode: Image.PreserveAspectFit
            visible: status === Image.Ready
            source: !parent.iconName ? "" : parent.iconName.startsWith("/") ? "file://" + parent.iconName :
                    parent.iconName.includes("://") ? parent.iconName : Quickshell.iconPath(parent.iconName, true)
        }
        Icon {
            anchors.centerIn: parent
            visible: !img.visible
            name: "apps"
            color: Theme.primary
            size: Theme.dp(20)
        }
    }

    Column {
        anchors.fill: parent
        anchors.margins: Theme.dp(20)
        spacing: Theme.dp(10)

        TextField {
            width: parent.width
            variant: "search"
            placeholder: "Cari format atau nama aplikasi…"
            onTextChanged: page.query = text
        }

        Item {
            width: parent.width
            height: Theme.dp(4)
            LinearProgress {
                anchors.fill: parent
                visible: page.busy || page.changing
                thickness: Theme.dp(3)
                value: 0.55
                wavy: true
            }
        }

        Row {
            visible: !!(page.loadError || page.notice)
            width: parent.width
            spacing: Theme.dp(8)
            LText {
                width: parent.width - (undoButton.visible ? undoButton.implicitWidth + parent.spacing : 0)
                wrapMode: Text.WordWrap
                role: "bodyMedium"
                color: page.loadError || page.noticeError ? Theme.error : Theme.text
                textFormat: Text.PlainText
                text: page.loadError || page.notice
            }
            Button {
                id: undoButton
                visible: !!page.undoToken
                text: "Urungkan"
                icon: "undo"
                size: "xs"
                variant: "outlined"
                disabled: page.busy || page.changing
                activeFocusOnTab: visible && !disabled
                onClicked: page.undo()
                Keys.onReturnPressed: clicked()
                Keys.onSpacePressed: clicked()
            }
        }

        Flickable {
            id: list
            width: parent.width
            height: Math.max(0, parent.height - y)
            clip: true
            contentWidth: width
            contentHeight: sections.implicitHeight
            onContentYChanged: page.hoveredRow = null
            Column {
                id: sections
                width: list.width
                spacing: Theme.dp(8)

                Repeater {
                    model: page.groups
                    delegate: Rectangle {
                        id: section
                        required property var modelData
                        readonly property bool expanded: !!page.search || !page.collapsed[modelData.label]
                        width: sections.width
                        implicitHeight: sectionBody.implicitHeight + Theme.dp(16)
                        color: Theme.surfaceLow
                        radius: Theme.shapeLg

                        Column {
                            id: sectionBody
                            x: Theme.dp(8)
                            y: Theme.dp(8)
                            width: parent.width - Theme.dp(16)
                            spacing: Theme.dp(5)
                            Item {
                                width: parent.width
                                height: Math.max(groupButton.implicitHeight, changeAll.implicitHeight)
                                Button {
                                    id: groupButton
                                    anchors.left: parent.left
                                    icon: section.expanded ? "expand_less" : "expand_more"
                                    text: section.modelData.label + " · " + section.modelData.summary
                                    variant: "text"
                                    size: "s"
                                    activeFocusOnTab: true
                                    onClicked: {
                                        const state = Object.assign({}, page.collapsed);
                                        state[section.modelData.label] = !section.expanded;
                                        page.collapsed = state;
                                    }
                                    Keys.onReturnPressed: clicked()
                                    Keys.onSpacePressed: clicked()
                                }
                                Button {
                                    id: changeAll
                                    anchors.right: parent.right
                                    text: "Ubah semua"
                                    size: "xs"
                                    variant: "outlined"
                                    disabled: page.busy || page.changing ||
                                        !section.modelData.all.some(it => it.choices.length)
                                    activeFocusOnTab: !disabled
                                    onClicked: page.openChooser(section.modelData.label, section.modelData.all)
                                    Keys.onReturnPressed: clicked()
                                    Keys.onSpacePressed: clicked()
                                }
                            }

                            Repeater {
                                model: section.expanded ? section.modelData.shown : []
                                delegate: Rectangle {
                                    id: row
                                    required property var modelData
                                    readonly property string tooltipTitle: modelData.mime
                                    readonly property string tooltipDetail: modelData.active
                                    width: sectionBody.width
                                    height: Theme.dp(58)
                                    color: Theme.surfaceContainer
                                    radius: Theme.shapeMd

                                    AppIcon {
                                        id: icon
                                        anchors.left: parent.left
                                        anchors.leftMargin: Theme.dp(10)
                                        anchors.verticalCenter: parent.verticalCenter
                                        iconName: page.handler(row.modelData)?.icon || ""
                                    }
                                    Column {
                                        anchors.left: icon.right
                                        anchors.leftMargin: Theme.dp(8)
                                        anchors.right: edit.left
                                        anchors.rightMargin: Theme.dp(8)
                                        anchors.verticalCenter: parent.verticalCenter
                                        spacing: Theme.dp(3)
                                        LText {
                                            width: parent.width
                                            elide: Text.ElideRight
                                            role: "titleSmall"
                                            text: row.modelData.label + (row.modelData.extensions ? " · " + row.modelData.extensions : "")
                                        }
                                        LText {
                                            width: parent.width
                                            elide: Text.ElideRight
                                            role: "bodySmall"
                                            color: Theme.subtext
                                            text: page.handlerName(row.modelData)
                                        }
                                    }
                                    Button {
                                        id: edit
                                        anchors.right: parent.right
                                        anchors.rightMargin: Theme.dp(8)
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: "Ubah"
                                        size: "xs"
                                        variant: "outlined"
                                        disabled: page.busy || page.changing ||
                                            !row.modelData.choices.some(it => it.id !== row.modelData.active)
                                        activeFocusOnTab: !disabled
                                        onClicked: page.openChooser(row.modelData.label, [row.modelData])
                                        Keys.onReturnPressed: clicked()
                                        Keys.onSpacePressed: clicked()
                                    }
                                    HoverHandler {
                                        onHoveredChanged: {
                                            if (hovered) page.hoveredRow = row;
                                            else if (page.hoveredRow === row) page.hoveredRow = null;
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
                LText {
                    visible: !page.busy && !page.loadError && !page.groups.length
                    role: "bodyMedium"
                    color: Theme.subtext
                    text: "Tidak ada jenis berkas yang cocok"
                }
            }
        }
    }

    Item {
        id: tooltipAnchor
        anchors.fill: parent
        z: 30
        DockTooltip {
            id: tooltip
            readonly property point rowPoint: page.hoveredRow
                ? page.hoveredRow.mapToItem(tooltipAnchor, Theme.dp(40), 0) : Qt.point(0, 0)
            anchors.horizontalCenter: undefined
            x: Math.min(Math.max(0, rowPoint.x), Math.max(0, page.width - width))
            y: rowPoint.y >= height + gap ? rowPoint.y - height - gap :
               rowPoint.y + (page.hoveredRow?.height || 0) + gap
            open: page.active && !!page.hoveredRow && !chooser.opened
            visible: open
            label: page.hoveredRow?.tooltipTitle || ""
            detail: page.hoveredRow?.tooltipDetail || ""
        }
    }

    Controls.Dialog {
        id: chooser
        modal: true
        dim: true
        focus: true
        anchors.centerIn: parent
        width: Math.min(page.width - Theme.dp(32), Theme.dp(490))
        padding: Theme.dp(14)
        closePolicy: Controls.Popup.CloseOnEscape
        onOpened: {
            const target = radios.itemAt(page.choices.findIndex(choice => choice.id === page.selectedId));
            (target || radios.itemAt(0) || cancelButton).forceActiveFocus();
        }
        Controls.Overlay.modal: Rectangle { color: Theme.alpha("#000000", 0.52) }
        background: Rectangle {
            color: Theme.surfaceHigh
            radius: Theme.shapeLg
            border.color: Theme.outline
        }
        header: LText {
            padding: Theme.dp(14)
            role: "titleMedium"
            text: "Pilih aplikasi · " + page.selectionTitle
        }

        contentItem: Controls.ScrollView {
            implicitHeight: Math.min(options.implicitHeight, Math.max(Theme.dp(70), page.height - Theme.dp(165)))
            contentWidth: availableWidth
            Column {
                id: options
                width: parent.width
                spacing: Theme.dp(5)
                Repeater {
                    id: radios
                    model: page.choices
                    Controls.RadioButton {
                        id: radio
                        required property var modelData
                        readonly property int activeCount: page.selection.filter(it => it.active === modelData.id).length
                        readonly property int coverage: page.selection.filter(it => page.supported(it, modelData.id)).length
                        width: options.width
                        height: Theme.dp(50)
                        text: modelData.name
                        checked: page.selectedId === modelData.id
                        autoExclusive: false
                        onClicked: page.selectedId = modelData.id
                        Keys.onReturnPressed: page.selectedId = modelData.id
                        background: Rectangle {
                            radius: Theme.shapeSm
                            color: radio.checked ? Theme.secondaryContainer : Theme.surfaceContainer
                            border.width: radio.activeFocus ? 1 : 0
                            border.color: Theme.primary
                        }
                        indicator: Icon {
                            x: Theme.dp(8)
                            anchors.verticalCenter: parent.verticalCenter
                            name: radio.checked ? "radio_button_checked" : "radio_button_unchecked"
                            color: radio.checked ? Theme.primary : Theme.subtext
                            size: Theme.dp(18)
                        }
                        contentItem: Row {
                            leftPadding: Theme.dp(30)
                            spacing: Theme.dp(8)
                            AppIcon {
                                anchors.verticalCenter: parent.verticalCenter
                                iconName: radio.modelData.icon || ""
                            }
                            Column {
                                anchors.verticalCenter: parent.verticalCenter
                                LText { role: "titleSmall"; text: radio.text }
                                LText {
                                    visible: !!text
                                    role: "bodySmall"
                                    color: Theme.subtext
                                    text: (radio.activeCount ? "Bawaan saat ini" +
                                        (radio.activeCount < page.selection.length ? " untuk " + radio.activeCount + " jenis" : "") : "") +
                                        (page.selection.length > 1 ? (radio.activeCount ? " · " : "") +
                                        "Mendukung " + radio.coverage + "/" + page.selection.length : "")
                                }
                            }
                        }
                    }
                }
            }
        }

        footer: Column {
            width: chooser.width
            padding: Theme.dp(12)
            spacing: Theme.dp(6)
            LText {
                readonly property var skipped: page.selectedId
                    ? page.selection.filter(it => !page.supported(it, page.selectedId)).map(it => it.label) : []
                visible: skipped.length > 0
                width: parent.width - Theme.dp(24)
                wrapMode: Text.WordWrap
                role: "bodySmall"
                color: Theme.subtext
                text: "Dilewati: " + skipped.join(", ")
            }
            Row {
                spacing: Theme.dp(8)
                Button {
                    id: cancelButton
                    text: "Batal"
                    variant: "outlined"
                    activeFocusOnTab: true
                    onClicked: chooser.close()
                    Keys.onReturnPressed: clicked()
                    Keys.onSpacePressed: clicked()
                }
                Button {
                    text: "Terapkan"
                    disabled: !page.selectedId || page.changing ||
                        !page.selection.some(it => it.active !== page.selectedId && page.supported(it, page.selectedId))
                    activeFocusOnTab: !disabled
                    onClicked: if (!disabled) page.save()
                    Keys.onReturnPressed: clicked()
                    Keys.onSpacePressed: clicked()
                }
            }
        }
    }
}
