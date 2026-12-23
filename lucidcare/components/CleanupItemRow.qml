import QtQuick
import QtQuick.Controls as Controls
import qs
import qs.lucidui
import "CleanerFormat.js" as Format

Rectangle {
    id: row
    required property var item
    property bool checked: false
    property bool busy: false
    property bool expanded: false
    signal toggled(string itemId)

    readonly property bool selectable: !busy && Format.actionable(item)
    readonly property var details: item.details || []

    function toggle() {
        if (selectable)
            toggled(item.id);
    }

    implicitHeight: content.implicitHeight + Theme.dp(24)
    radius: Theme.shapeMd
    color: row.checked ? Theme.alpha(Theme.primaryContainer, 0.55) : Theme.surfaceContainer
    border.width: 1
    border.color: row.checked || selection.activeFocus ? Theme.primary : "transparent"

    Column {
        id: content
        x: Theme.dp(12)
        y: Theme.dp(12)
        width: parent.width - Theme.dp(24)
        spacing: Theme.dp(8)

        Item {
            id: selection
            width: parent.width
            height: summary.implicitHeight
            activeFocusOnTab: row.selectable
            Accessible.role: Accessible.CheckBox
            Accessible.name: row.item.title
            Accessible.checked: row.checked
            Accessible.onPressAction: row.toggle()
            Accessible.onToggleAction: row.toggle()
            Keys.onSpacePressed: row.toggle()
            Keys.onReturnPressed: row.toggle()

            Rectangle {
                id: checkbox
                anchors.left: parent.left
                anchors.top: parent.top
                width: Theme.dp(22)
                height: width
                radius: Theme.rad(5)
                color: row.checked ? Theme.primary : "transparent"
                border.width: row.checked ? 0 : 1
                border.color: Theme.outlineStrong
                opacity: row.selectable ? 1 : 0.45
                Icon {
                    anchors.centerIn: parent
                    visible: row.checked
                    name: "check"
                    size: Theme.dp(16)
                    color: Theme.fgPrimary
                }
            }

            Column {
                id: summary
                anchors.left: checkbox.right
                anchors.leftMargin: Theme.dp(12)
                anchors.right: parent.right
                spacing: Theme.dp(4)

                Flow {
                    width: parent.width
                    spacing: Theme.dp(8)
                    LText {
                        role: "titleSmall"
                        text: row.item.title
                    }
                    LText {
                        role: "titleSmall"
                        weight: 700
                        color: Theme.primary
                        text: Format.size(row.item.reclaimableBytes)
                    }
                }

                LText {
                    width: parent.width
                    wrapMode: Text.WordWrap
                    role: "bodySmall"
                    color: Theme.subtext
                    text: "Total used: " + Format.size(row.item.bytes) +
                          (typeof row.item.count === "number" ? " · " + row.item.count + " target" : "")
                }
                LText {
                    width: parent.width
                    wrapMode: Text.WordWrap
                    role: "bodySmall"
                    color: Theme.subtext
                    text: row.item.subtitle || ""
                }
                Chip {
                    visible: !!row.item.needsRoot
                    kind: "assist"
                    icon: "lock"
                    text: "Administrator password required"
                }
            }

            MouseArea {
                anchors.fill: parent
                enabled: row.selectable
                cursorShape: Qt.PointingHandCursor
                onClicked: {
                    selection.forceActiveFocus();
                    row.toggle();
                }
            }
        }

        Button {
            visible: row.details.length > 0
            text: row.expanded ? "Hide details" : "Show details"
            icon: row.expanded ? "expand_less" : "expand_more"
            variant: "outlined"
            size: "xs"
            activeFocusOnTab: visible
            onClicked: row.expanded = !row.expanded
            Keys.onReturnPressed: clicked()
            Keys.onSpacePressed: clicked()
        }

        Controls.TextArea {
            visible: row.expanded
            width: parent.width
            readOnly: true
            selectByMouse: true
            wrapMode: TextEdit.Wrap
            textFormat: TextEdit.PlainText
            text: row.expanded ? row.details.join("\n") : ""
            color: Theme.text
            font: detailFont.font
            background: Rectangle { radius: Theme.shapeSm; color: Theme.surfaceHighest }
        }
        LText { id: detailFont; visible: false; role: "bodySmall" }
    }
}
