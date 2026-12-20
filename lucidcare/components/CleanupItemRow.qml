import QtQuick
import qs
import qs.lucidui

// Selectable cleanup category row with preview details and reclaimable size badge.
Rectangle {
    id: row

    property var item: ({})
    property bool checked: false
    property bool busy: false
    property bool expanded: false

    signal toggled(string itemId)

    readonly property real reclaimBytes: (item && item.reclaimableBytes) ? item.reclaimableBytes : 0
    readonly property real totalBytes: (item && item.bytes) ? item.bytes : 0
    readonly property var detailList: (item && item.details) ? item.details : []
    readonly property bool hasActionable: reclaimBytes > 0 || totalBytes > 0

    function fmtSize(b) {
        if (!b || b <= 0)
            return "0 B";
        const gib = b / (1024 * 1024 * 1024);
        if (gib >= 1.0)
            return gib.toFixed(2) + " GiB";
        const mib = b / (1024 * 1024);
        if (mib >= 1.0)
            return mib.toFixed(1) + " MiB";
        const kib = b / 1024;
        if (kib >= 1.0)
            return kib.toFixed(0) + " KiB";
        return b + " B";
    }

    implicitHeight: innerCol.implicitHeight + Theme.dp(24)
    radius: Theme.shapeMd
    color: row.checked ? Theme.alpha(Theme.primaryContainer, 0.55) : Theme.surfaceContainer
    border.width: 1
    border.color: row.checked ? Theme.primary : "transparent"

    Column {
        id: innerCol

        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.margins: Theme.dp(12)
        spacing: Theme.dp(8)

        Item {
            width: parent.width
            height: Math.max(Theme.dp(40), infoCol.implicitHeight)

            MouseArea {
                anchors.fill: parent
                cursorShape: row.hasActionable && !row.busy ? Qt.PointingHandCursor : Qt.ArrowCursor
                onClicked: {
                    if (row.hasActionable && !row.busy && row.item && row.item.id)
                        row.toggled(row.item.id);
                }
            }

            // Left: checkbox + icon
            Row {
                id: leftGroup

                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                spacing: Theme.dp(10)

                Rectangle {
                    anchors.verticalCenter: parent.verticalCenter
                    width: Theme.dp(22)
                    height: Theme.dp(22)
                    radius: Theme.rad(6)
                    color: row.checked ? Theme.primary : "transparent"
                    border.width: row.checked ? 0 : 2
                    border.color: row.hasActionable ? Theme.outlineStrong : Theme.outline
                    opacity: row.hasActionable ? 1.0 : 0.45

                    Icon {
                        visible: row.checked
                        anchors.centerIn: parent
                        name: "check"
                        size: Theme.dp(15)
                        color: Theme.fgPrimary
                    }
                }

                Rectangle {
                    anchors.verticalCenter: parent.verticalCenter
                    width: Theme.dp(34)
                    height: Theme.dp(34)
                    radius: Theme.rad(10)
                    color: (row.item && row.item.risk === "review")
                           ? Theme.alpha(Theme.warning, 0.2)
                           : Theme.secondaryContainer

                    Icon {
                        anchors.centerIn: parent
                        name: (row.item && row.item.icon) ? row.item.icon : "delete_sweep"
                        size: Theme.dp(18)
                        fill: 1
                        color: (row.item && row.item.risk === "review")
                               ? Theme.warning
                               : Theme.fgSecondaryContainer
                    }
                }
            }

            // Center: title + tags + subtitle
            Column {
                id: infoCol

                anchors.left: leftGroup.right
                anchors.leftMargin: Theme.dp(12)
                anchors.right: sizeCol.left
                anchors.rightMargin: Theme.dp(12)
                anchors.verticalCenter: parent.verticalCenter
                spacing: Theme.dp(3)

                Row {
                    width: parent.width
                    spacing: Theme.dp(6)

                    LText {
                        anchors.verticalCenter: parent.verticalCenter
                        role: "bodyMedium"
                        weight: 620
                        text: (row.item && row.item.title) ? row.item.title : ""
                    }

                    Rectangle {
                        visible: !!(row.item && row.item.needsRoot)
                        anchors.verticalCenter: parent.verticalCenter
                        height: Theme.dp(18)
                        width: rootLbl.implicitWidth + Theme.dp(10)
                        radius: Theme.pill(height)
                        color: Theme.surfaceHighest

                        LText {
                            id: rootLbl

                            anchors.centerIn: parent
                            role: "labelSmall"
                            color: Theme.subtext
                            text: "pkexec"
                        }
                    }

                    Rectangle {
                        visible: !!(row.item && row.item.risk === "review")
                        anchors.verticalCenter: parent.verticalCenter
                        height: Theme.dp(18)
                        width: revLbl.implicitWidth + Theme.dp(10)
                        radius: Theme.pill(height)
                        color: Theme.alpha(Theme.warning, 0.2)

                        LText {
                            id: revLbl

                            anchors.centerIn: parent
                            role: "labelSmall"
                            weight: 600
                            color: Theme.warning
                            text: "review"
                        }
                    }
                }

                LText {
                    width: parent.width
                    role: "bodySmall"
                    color: Theme.subtext
                    wrapMode: Text.WordWrap
                    text: (row.item && row.item.subtitle) ? row.item.subtitle : ""
                }
            }

            // Right: reclaimable size + preview toggle
            Column {
                id: sizeCol

                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                spacing: Theme.dp(2)

                LText {
                    anchors.right: parent.right
                    role: "titleSmall"
                    weight: 700
                    tabular: true
                    color: row.reclaimBytes > 0 ? Theme.primary : Theme.subtext
                    text: row.reclaimBytes > 0 ? row.fmtSize(row.reclaimBytes) : row.fmtSize(row.totalBytes)
                }

                LText {
                    anchors.right: parent.right
                    role: "labelSmall"
                    tabular: true
                    color: Theme.subtext
                    text: row.reclaimBytes > 0
                          ? (row.item && row.item.count > 0 ? (row.item.count + " item") : "estimasi hemat")
                          : (row.totalBytes > 0 ? "total terpakai" : "bersih")
                }
            }
        }

        // Expandable preview list of files/folders
        Item {
            visible: row.detailList.length > 0
            width: parent.width
            height: row.expanded ? (previewFlow.implicitHeight + Theme.dp(24)) : Theme.dp(22)

            LText {
                id: toggleLbl

                anchors.left: parent.left
                anchors.leftMargin: Theme.dp(76)
                anchors.top: parent.top
                role: "labelSmall"
                weight: 600
                color: Theme.primary
                text: row.expanded
                      ? "Sembunyikan rincian (" + row.detailList.length + ")"
                      : "Lihat rincian target (" + row.detailList.length + ")"

                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: row.expanded = !row.expanded
                }
            }

            Flow {
                id: previewFlow

                visible: row.expanded
                anchors.left: parent.left
                anchors.leftMargin: Theme.dp(76)
                anchors.right: parent.right
                anchors.top: toggleLbl.bottom
                anchors.topMargin: Theme.dp(6)
                spacing: Theme.dp(6)

                Repeater {
                    model: row.detailList

                    Rectangle {
                        height: Theme.dp(22)
                        width: Math.min(previewFlow.width, detTxt.implicitWidth + Theme.dp(12))
                        radius: Theme.rad(6)
                        color: Theme.surfaceHighest

                        LText {
                            id: detTxt

                            anchors.centerIn: parent
                            width: Math.min(implicitWidth, parent.width - Theme.dp(10))
                            role: "labelSmall"
                            elide: Text.ElideMiddle
                            color: Theme.subtext
                            text: modelData
                        }
                    }
                }
            }
        }
    }
}
