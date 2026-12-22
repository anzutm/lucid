import QtQuick
import qs
import qs.lucidui

// Grouped journalctl boot error summary card with optional ACPI BIOS noise filter.
Rectangle {
    id: card

    property var journal: null
    property bool hideAcpiNoise: true
    property int groupLimit: 20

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

        Row {
            spacing: Theme.dp(10)
            Icon {
                name: card.visibleGroups.length ? "warning" : "receipt_long"
                size: Theme.dp(22)
                color: card.visibleGroups.length ? Theme.error : Theme.subtext
            }
            Column {
                spacing: Theme.dp(3)
                LText { role: "titleMedium"; text: "Kesalahan saat boot" }
                LText {
                    role: "bodySmall"
                    color: Theme.subtext
                    text: !journal || journal.available === false ? "Log tidak tersedia" :
                          (journal.limitReached ? "1200+" : journal.total) + " entri · " + journal.uniqueCount + " pola unik"
                }
            }
        }

        Row {
            visible: card.acpiGroupCount > 0
            spacing: Theme.dp(10)
            Switch {
                checked: card.hideAcpiNoise
                activeFocusOnTab: true
                Accessible.role: Accessible.CheckBox
                Accessible.name: "Sembunyikan pola ACPI"
                Accessible.checked: checked
                onToggled: value => {
                    card.hideAcpiNoise = value;
                    card.groupLimit = 20;
                }
                Keys.onReturnPressed: toggled(!checked)
                Keys.onSpacePressed: toggled(!checked)
            }
            LText {
                anchors.verticalCenter: parent.verticalCenter
                role: "bodyMedium"
                text: card.acpiGroupCount + (card.hideAcpiNoise ? " pola ACPI disembunyikan" : " pola ACPI ditampilkan")
            }
        }

        LText {
            visible: !!journal && journal.available !== false && card.visibleGroups.length === 0
            role: "bodyMedium"
            color: Theme.subtext
            text: card.allGroups.length ? "Tidak ada pola lain dalam hasil ini." : "Tidak ada kesalahan boot yang tercatat."
        }

        Column {
            visible: card.visibleGroups.length > 0
            width: parent.width
            spacing: Theme.dp(6)

            Repeater {
                model: card.visibleGroups.slice(0, card.groupLimit)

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
        Button {
            visible: card.groupLimit < card.visibleGroups.length
            text: "Tampilkan lebih banyak (" + card.groupLimit + "/" + card.visibleGroups.length + ")"
            variant: "outlined"
            size: "xs"
            activeFocusOnTab: visible
            onClicked: card.groupLimit += 20
            Keys.onReturnPressed: clicked()
            Keys.onSpacePressed: clicked()
        }
    }
}
