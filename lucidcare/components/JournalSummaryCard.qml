import QtQuick
import qs
import qs.lucidui

// Grouped journalctl boot error summary card with optional ACPI BIOS noise filter.
Rectangle {
    id: card

    property var journal: null
    property bool hideAcpiNoise: true

    readonly property var allGroups: (journal && journal.groups) ? journal.groups : []
    readonly property int acpiGroupCount: {
        let c = 0;
        for (let i = 0; i < allGroups.length; i++) {
            if (allGroups[i].isAcpi)
                c++;
        }
        return c;
    }
    readonly property var visibleGroups: {
        if (!card.hideAcpiNoise)
            return card.allGroups;
        return card.allGroups.filter((g) => !g.isAcpi);
    }

    implicitHeight: col.implicitHeight + Theme.dp(36)
    radius: Theme.shapeLg
    color: Theme.surfaceLow
    border.width: 1
    border.color: Theme.outline

    Column {
        id: col

        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.margins: Theme.dp(18)
        spacing: Theme.dp(12)

        Item {
            width: parent.width
            height: Theme.dp(34)

            Row {
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                spacing: Theme.dp(10)

                Rectangle {
                    width: Theme.dp(32)
                    height: Theme.dp(32)
                    radius: Theme.rad(10)
                    color: card.visibleGroups.length > 0
                           ? Theme.alpha(Theme.error, 0.18)
                           : Theme.alpha(Theme.success, 0.18)

                    Icon {
                        anchors.centerIn: parent
                        name: card.visibleGroups.length > 0 ? "warning" : "check_circle"
                        size: Theme.dp(18)
                        fill: 1
                        color: card.visibleGroups.length > 0 ? Theme.error : Theme.success
                    }
                }

                Column {
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: Theme.dp(1)

                    LText {
                        role: "titleMedium"
                        weight: 620
                        text: "Ringkasan Error Log Boot (journalctl -b -p err)"
                    }

                    LText {
                        role: "labelSmall"
                        color: Theme.subtext
                        tabular: true
                        text: journal
                              ? (journal.total + " entri diringkas menjadi " + journal.uniqueCount + " pola unik")
                              : "Memuat journal..."
                    }
                }
            }

            Chip {
                visible: card.acpiGroupCount > 0
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                kind: "filter"
                selected: card.hideAcpiNoise
                text: "Sembunyikan noise ACPI (" + card.acpiGroupCount + ")"
                onClicked: card.hideAcpiNoise = !card.hideAcpiNoise
            }
        }

        LText {
            visible: card.visibleGroups.length === 0
            role: "bodyMedium"
            color: Theme.subtext
            text: card.allGroups.length === 0
                  ? "Tidak ada pesan error di journal boot saat ini."
                  : "Tidak ada error non-ACPI yang tercatat (hanya noise ACPI BIOS yang disembunyikan)."
        }

        Column {
            visible: card.visibleGroups.length > 0
            width: parent.width
            spacing: Theme.dp(6)

            Repeater {
                model: card.visibleGroups

                Rectangle {
                    width: col.width
                    height: msgCol.implicitHeight + Theme.dp(18)
                    radius: Theme.shapeSm
                    color: Theme.surfaceContainer

                    Column {
                        id: msgCol

                        anchors.left: parent.left
                        anchors.right: metaBox.left
                        anchors.top: parent.top
                        anchors.margins: Theme.dp(10)
                        spacing: Theme.dp(3)

                        Row {
                            spacing: Theme.dp(6)

                            Rectangle {
                                anchors.verticalCenter: parent.verticalCenter
                                height: Theme.dp(18)
                                width: srcLbl.implicitWidth + Theme.dp(10)
                                radius: Theme.pill(height)
                                color: modelData.isAcpi ? Theme.surfaceHighest : Theme.alpha(Theme.error, 0.18)

                                LText {
                                    id: srcLbl

                                    anchors.centerIn: parent
                                    role: "labelSmall"
                                    weight: 600
                                    color: modelData.isAcpi ? Theme.subtext : Theme.error
                                    text: modelData.source || "system"
                                }
                            }

                            LText {
                                anchors.verticalCenter: parent.verticalCenter
                                role: "labelSmall"
                                tabular: true
                                color: Theme.subtext
                                text: modelData.lastSeen ? ("terakhir " + modelData.lastSeen) : ""
                            }
                        }

                        LText {
                            width: parent.width
                            role: "bodySmall"
                            wrapMode: Text.WrapAnywhere
                            text: modelData.message || ""
                        }
                    }

                    Rectangle {
                        id: metaBox

                        anchors.right: parent.right
                        anchors.rightMargin: Theme.dp(10)
                        anchors.verticalCenter: parent.verticalCenter
                        height: Theme.dp(24)
                        width: Math.max(Theme.dp(42), cntLbl.implicitWidth + Theme.dp(14))
                        radius: Theme.pill(height)
                        color: modelData.count > 10 ? Theme.alpha(Theme.warning, 0.2) : Theme.secondaryContainer

                        LText {
                            id: cntLbl

                            anchors.centerIn: parent
                            role: "labelSmall"
                            weight: 700
                            tabular: true
                            color: modelData.count > 10 ? Theme.warning : Theme.fgSecondaryContainer
                            text: "×" + modelData.count
                        }
                    }
                }
            }
        }
    }
}
