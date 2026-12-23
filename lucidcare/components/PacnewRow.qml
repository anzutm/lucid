import QtQuick
import qs
import qs.lucidui

// Row representing a /etc/*.pacnew or *.pacsave config file with diff/merge/delete actions.
Rectangle {
    id: row

    property var item: ({})
    property bool hasMeld: true
    property bool busy: false

    signal viewDiff(var item)
    signal mergeTerminal(var item)
    signal deleteRequested(var item)

    implicitHeight: Math.max(Theme.dp(60), infoCol.implicitHeight + Theme.dp(20))
    radius: Theme.shapeMd
    color: Theme.surfaceContainer

    // Left icon badge
    Rectangle {
        id: badge

        anchors.left: parent.left
        anchors.leftMargin: Theme.dp(12)
        anchors.verticalCenter: parent.verticalCenter
        width: Theme.dp(34)
        height: Theme.dp(34)
        radius: Theme.rad(10)
        color: Theme.alpha(Theme.warning, 0.2)

        Icon {
            anchors.centerIn: parent
            name: "description"
            size: Theme.dp(18)
            fill: 1
            color: Theme.warning
        }
    }

    // Center info
    Column {
        id: infoCol

        anchors.left: badge.right
        anchors.leftMargin: Theme.dp(12)
        anchors.right: actionsRow.left
        anchors.rightMargin: Theme.dp(12)
        anchors.verticalCenter: parent.verticalCenter
        spacing: Theme.dp(3)

        Row {
            width: parent.width
            spacing: Theme.dp(8)

            LText {
                anchors.verticalCenter: parent.verticalCenter
                role: "bodyMedium"
                weight: 620
                elide: Text.ElideRight
                width: Math.min(implicitWidth, parent.width - Theme.dp(150))
                text: row.item.name || row.item.path
            }

            Rectangle {
                anchors.verticalCenter: parent.verticalCenter
                height: Theme.dp(20)
                width: kindLbl.implicitWidth + Theme.dp(10)
                radius: Theme.pill(height)
                color: Theme.alpha(Theme.warning, 0.2)

                LText {
                    id: kindLbl

                    anchors.centerIn: parent
                    role: "labelSmall"
                    weight: 600
                    color: Theme.warning
                    text: "." + (row.item.kind || "pacnew")
                }
            }

            Rectangle {
                visible: !!row.item.diffReadable
                anchors.verticalCenter: parent.verticalCenter
                height: Theme.dp(20)
                width: diffLbl.implicitWidth + Theme.dp(10)
                radius: Theme.pill(height)
                color: Theme.secondaryContainer

                LText {
                    id: diffLbl

                    anchors.centerIn: parent
                    role: "labelSmall"
                    tabular: true
                    color: Theme.fgSecondaryContainer
                    text: "+" + (row.item.addedLines || 0) + " / -" + (row.item.removedLines || 0)
                }
            }
        }

        LText {
            width: parent.width
            role: "bodySmall"
            color: Theme.subtext
            tabular: true
            elide: Text.ElideMiddle
            text: row.item.path + (row.item.mtime ? ("  •  " + row.item.mtime) : "")
        }
    }

    // Right actions
    Row {
        id: actionsRow

        anchors.right: parent.right
        anchors.rightMargin: Theme.dp(10)
        anchors.verticalCenter: parent.verticalCenter
        spacing: Theme.dp(6)

        Button {
            visible: row.hasMeld
            anchors.verticalCenter: parent.verticalCenter
            variant: "tonal"
            size: "xs"
            icon: "open_in_new"
            text: "Diff"
            disabled: row.busy
            onClicked: row.viewDiff(row.item)
        }

        Button {
            anchors.verticalCenter: parent.verticalCenter
            variant: "outlined"
            size: "xs"
            icon: "terminal"
            text: "Merge"
            disabled: row.busy
            onClicked: row.mergeTerminal(row.item)
        }

        IconButton {
            anchors.verticalCenter: parent.verticalCenter
            variant: "standard"
            size: "s"
            icon: "delete"
            disabled: row.busy
            tintOverride: Theme.error
            tooltip: "Remove " + row.item.path
            onClicked: row.deleteRequested(row.item)
        }
    }
}
