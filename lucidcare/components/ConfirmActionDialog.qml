import QtQuick
import qs
import qs.lucidui

// Reusable confirmation modal dialog for destructive/privileged operations.
FocusScope {
    id: dlg

    property bool open: false
    property string title: "Konfirmasi"
    property string message: ""
    property string confirmText: "Lanjutkan"
    property string confirmIcon: "check_circle"
    property bool danger: false

    signal confirmed()
    signal cancelled()

    visible: open
    anchors.fill: parent
    z: 310

    function show(opts) {
        if (opts) {
            dlg.title = opts.title || "Konfirmasi";
            dlg.message = opts.message || "";
            dlg.confirmText = opts.confirmText || "Lanjutkan";
            dlg.confirmIcon = opts.confirmIcon || "check_circle";
            dlg.danger = !!opts.danger;
        }
        dlg.open = true;
        cancelButton.forceActiveFocus();
    }

    function hide() {
        dlg.open = false;
        dlg.cancelled();
    }

    Keys.onEscapePressed: hide()

    Rectangle {
        anchors.fill: parent
        color: Theme.alpha("#000000", 0.48)

        MouseArea {
            anchors.fill: parent
            onClicked: dlg.hide()
        }
    }

    Rectangle {
        anchors.centerIn: parent
        width: Math.min(parent.width - Theme.dp(48), Theme.dp(430))
        height: col.implicitHeight + Theme.dp(44)
        radius: Theme.shapeXl
        color: Theme.surfaceHigh
        border.width: 1
        border.color: dlg.danger ? Theme.alpha(Theme.error, 0.5) : Theme.outline

        MouseArea {
            anchors.fill: parent
        }

        Column {
            id: col

            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: Theme.dp(22)
            spacing: Theme.dp(14)

            Row {
                spacing: Theme.dp(12)

                Rectangle {
                    width: Theme.dp(36)
                    height: Theme.dp(36)
                    radius: Theme.rad(10)
                    color: dlg.danger ? Theme.errorContainer : Theme.primaryContainer

                    Icon {
                        anchors.centerIn: parent
                        name: dlg.danger ? "warning" : "info"
                        size: Theme.dp(20)
                        fill: 1
                        color: dlg.danger ? Theme.fgErrorContainer : Theme.fgPrimaryContainer
                    }
                }

                LText {
                    anchors.verticalCenter: parent.verticalCenter
                    role: "titleMedium"
                    weight: 630
                    text: dlg.title
                }
            }

            Flickable {
                width: parent.width
                height: Math.min(messageText.implicitHeight, Theme.dp(220))
                contentWidth: width
                contentHeight: messageText.implicitHeight
                clip: true
                boundsBehavior: Flickable.StopAtBounds

                LText {
                    id: messageText
                    width: parent.width
                    role: "bodyMedium"
                    color: Theme.subtext
                    wrapMode: Text.WordWrap
                    textFormat: Text.PlainText
                    text: dlg.message
                }
            }

            Row {
                anchors.right: parent.right
                spacing: Theme.dp(10)

                Button {
                    id: cancelButton
                    activeFocusOnTab: true
                    Keys.onReturnPressed: clicked()
                    Keys.onSpacePressed: clicked()
                    variant: "text"
                    size: "s"
                    text: "Batal"
                    onClicked: dlg.hide()
                }

                Button {
                    activeFocusOnTab: true
                    Keys.onReturnPressed: clicked()
                    Keys.onSpacePressed: clicked()
                    variant: "filled"
                    size: "s"
                    danger: dlg.danger
                    icon: dlg.confirmIcon
                    text: dlg.confirmText
                    onClicked: {
                        dlg.open = false;
                        dlg.confirmed();
                    }
                }
            }
        }
    }
}
