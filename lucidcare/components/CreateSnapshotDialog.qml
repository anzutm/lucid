import QtQuick
import qs
import qs.lucidui

// Modal dialog to create a new manual Snapper snapshot.
FocusScope {
    id: dlg

    property bool open: false
    property string configName: "root"
    property bool busy: false
    property string cleanupAlgo: "number"

    signal submitted(string description, string cleanup)
    signal cancelled()

    visible: open
    anchors.fill: parent
    z: 300
    Keys.onEscapePressed: hide()

    function show() {
        descField.text = "";
        dlg.cleanupAlgo = "number";
        dlg.open = true;
        descField.input.forceActiveFocus();
    }

    function hide() {
        dlg.open = false;
        dlg.cancelled();
    }

    function submit() {
        const d = descField.text.trim();
        if (!d || dlg.busy)
            return;
        dlg.open = false;
        dlg.submitted(d, dlg.cleanupAlgo);
    }

    // Scrim
    Rectangle {
        anchors.fill: parent
        color: Theme.alpha("#000000", 0.48)

        MouseArea {
            anchors.fill: parent
            onClicked: dlg.hide()
        }
    }

    // Dialog card
    Rectangle {
        anchors.centerIn: parent
        width: Math.min(parent.width - Theme.dp(48), Theme.dp(460))
        height: bodyCol.implicitHeight + Theme.dp(44)
        radius: Theme.shapeXl
        color: Theme.surfaceHigh
        border.width: 1
        border.color: Theme.outline

        // Absorb clicks inside card
        MouseArea {
            anchors.fill: parent
        }

        Column {
            id: bodyCol

            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: Theme.dp(22)
            spacing: Theme.dp(16)

            Row {
                spacing: Theme.dp(12)

                Rectangle {
                    width: Theme.dp(38)
                    height: Theme.dp(38)
                    radius: Theme.rad(12)
                    color: Theme.primaryContainer

                    Icon {
                        anchors.centerIn: parent
                        name: "history"
                        size: Theme.dp(20)
                        fill: 1
                        color: Theme.fgPrimaryContainer
                    }
                }

                Column {
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: Theme.dp(2)

                    LText {
                        role: "titleMedium"
                        weight: 630
                        text: "Buat Snapshot Btrfs Baru"
                    }

                    LText {
                        role: "bodySmall"
                        color: Theme.subtext
                        text: "Konfigurasi Snapper: " + dlg.configName + " (butuh autentikasi pkexec)"
                    }
                }
            }

            TextField {
                id: descField

                width: parent.width
                variant: "outlined"
                label: "Deskripsi snapshot"
                placeholder: "mis. Sebelum update kernel / edit Hyprland"
                onAccepted: dlg.submit()
                onEscaped: dlg.hide()
            }

            Column {
                width: parent.width
                spacing: Theme.dp(8)

                LText {
                    role: "labelMedium"
                    color: Theme.subtext
                    text: "Algoritma pembersihan otomatis (cleanup):"
                }

                Row {
                    spacing: Theme.dp(8)

                    Chip {
                        kind: "filter"
                        selected: dlg.cleanupAlgo === "number"
                        text: "number (rekomendasi)"
                        activeFocusOnTab: true
                        Keys.onReturnPressed: clicked()
                        Keys.onSpacePressed: clicked()
                        onClicked: dlg.cleanupAlgo = "number"
                    }

                    Chip {
                        kind: "filter"
                        selected: dlg.cleanupAlgo === "timeline"
                        text: "timeline"
                        activeFocusOnTab: true
                        Keys.onReturnPressed: clicked()
                        Keys.onSpacePressed: clicked()
                        onClicked: dlg.cleanupAlgo = "timeline"
                    }

                    Chip {
                        kind: "filter"
                        selected: dlg.cleanupAlgo === ""
                        text: "permanen"
                        activeFocusOnTab: true
                        Keys.onReturnPressed: clicked()
                        Keys.onSpacePressed: clicked()
                        onClicked: dlg.cleanupAlgo = ""
                    }
                }
            }

            Row {
                anchors.right: parent.right
                spacing: Theme.dp(10)

                Button {
                    variant: "text"
                    size: "s"
                    text: "Batal"
                    activeFocusOnTab: true
                    Keys.onReturnPressed: clicked()
                    Keys.onSpacePressed: clicked()
                    onClicked: dlg.hide()
                }

                Button {
                    variant: "filled"
                    size: "s"
                    icon: "add"
                    text: "Buat Snapshot"
                    disabled: descField.text.trim().length === 0 || dlg.busy
                    activeFocusOnTab: !disabled
                    Keys.onReturnPressed: clicked()
                    Keys.onSpacePressed: clicked()
                    onClicked: dlg.submit()
                }
            }
        }
    }
}
