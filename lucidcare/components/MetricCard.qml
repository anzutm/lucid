import QtQuick
import qs
import qs.lucidui

// Reusable hardware telemetry card in Lucid's Material 3 Expressive surface style.
Rectangle {
    id: card

    property string iconName: "memory"
    property string title: ""
    property string badgeText: ""
    property color badgeColor: Theme.secondaryContainer
    property color badgeFg: Theme.fgSecondaryContainer
    property string valueText: "—"
    property string subValueText: ""
    property real progress: -1 // 0..1; negative hides progress bar
    property color progressColor: {
        if (card.progress >= 0.9)
            return Theme.error;
        if (card.progress >= 0.75)
            return Theme.warning;
        return Theme.primary;
    }
    property string footerText: ""

    implicitHeight: col.implicitHeight + Theme.dp(32)
    radius: Theme.shapeLg
    color: Theme.surfaceLow
    border.width: 1
    border.color: Theme.outline

    Column {
        id: col

        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.margins: Theme.dp(16)
        spacing: Theme.dp(10)

        // Header row: icon + title + optional badge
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
                        name: card.iconName
                        size: Theme.dp(17)
                        fill: 1
                        color: Theme.fgPrimaryContainer
                    }
                }

                LText {
                    anchors.verticalCenter: parent.verticalCenter
                    role: "titleSmall"
                    weight: 600
                    text: card.title
                }
            }

            Rectangle {
                visible: card.badgeText !== ""
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                height: Theme.dp(22)
                width: badgeLbl.implicitWidth + Theme.dp(14)
                radius: Theme.pill(height)
                color: card.badgeColor

                LText {
                    id: badgeLbl

                    anchors.centerIn: parent
                    role: "labelSmall"
                    tabular: true
                    weight: 600
                    color: card.badgeFg
                    text: card.badgeText
                }
            }
        }

        // Value + unit row
        Row {
            width: parent.width
            spacing: Theme.dp(8)

            LText {
                anchors.baseline: subVal.baseline
                role: "headlineSmall"
                weight: 650
                tabular: true
                text: card.valueText
            }

            LText {
                id: subVal

                role: "bodySmall"
                color: Theme.subtext
                tabular: true
                elide: Text.ElideRight
                width: Math.max(0, parent.width - Theme.dp(120))
                text: card.subValueText
            }
        }

        // Progress bar
        LinearProgress {
            visible: card.progress >= 0
            width: parent.width
            height: Theme.dp(8)
            thickness: Theme.dp(6)
            value: Math.max(0, Math.min(1, card.progress))
            color: card.progressColor
            trackColor: Theme.surfaceHighest
        }

        // Footer detail
        LText {
            visible: card.footerText !== ""
            width: parent.width
            role: "bodySmall"
            color: Theme.subtext
            tabular: true
            elide: Text.ElideRight
            text: card.footerText
        }
    }
}
