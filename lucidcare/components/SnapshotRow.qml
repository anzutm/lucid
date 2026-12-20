import QtQuick
import qs
import qs.lucidui

// Single row representing a Snapper Btrfs snapshot.
Rectangle {
    id: row

    property var snapshot: ({})
    property bool busy: false

    signal deleteRequested(var snapshot)

    readonly property string snapType: snapshot.type || "single"
    readonly property color typeBg: {
        if (snapType === "pre")
            return Theme.alpha(Theme.warning, 0.2);
        if (snapType === "post")
            return Theme.alpha(Theme.success, 0.2);
        return Theme.secondaryContainer;
    }
    readonly property color typeFg: {
        if (snapType === "pre")
            return Theme.warning;
        if (snapType === "post")
            return Theme.success;
        return Theme.fgSecondaryContainer;
    }

    implicitHeight: Math.max(Theme.dp(58), infoCol.implicitHeight + Theme.dp(20))
    radius: Theme.shapeMd
    color: Theme.surfaceContainer

    // Left: Snapshot number pill
    Rectangle {
        id: numPill

        anchors.left: parent.left
        anchors.leftMargin: Theme.dp(12)
        anchors.verticalCenter: parent.verticalCenter
        width: Math.max(Theme.dp(50), numLbl.implicitWidth + Theme.dp(16))
        height: Theme.dp(32)
        radius: Theme.rad(10)
        color: Theme.primaryContainer

        LText {
            id: numLbl

            anchors.centerIn: parent
            role: "labelLarge"
            weight: 700
            tabular: true
            color: Theme.fgPrimaryContainer
            text: "#" + row.snapshot.number
        }
    }

    // Center: Description + metadata
    Column {
        id: infoCol

        anchors.left: numPill.right
        anchors.leftMargin: Theme.dp(12)
        anchors.right: rightBox.left
        anchors.rightMargin: Theme.dp(12)
        anchors.verticalCenter: parent.verticalCenter
        spacing: Theme.dp(3)

        Row {
            width: parent.width
            spacing: Theme.dp(8)

            LText {
                anchors.verticalCenter: parent.verticalCenter
                role: "bodyMedium"
                weight: 600
                elide: Text.ElideRight
                width: Math.min(implicitWidth, parent.width - Theme.dp(130))
                text: row.snapshot.description || "(tanpa deskripsi)"
            }

            Rectangle {
                anchors.verticalCenter: parent.verticalCenter
                height: Theme.dp(20)
                width: typeText.implicitWidth + Theme.dp(12)
                radius: Theme.pill(height)
                color: row.typeBg

                LText {
                    id: typeText

                    anchors.centerIn: parent
                    role: "labelSmall"
                    weight: 600
                    color: row.typeFg
                    text: row.snapType + (row.snapshot.preNumber ? (" #" + row.snapshot.preNumber) : "")
                }
            }

            Rectangle {
                visible: !!row.snapshot.important
                anchors.verticalCenter: parent.verticalCenter
                height: Theme.dp(20)
                width: impText.implicitWidth + Theme.dp(12)
                radius: Theme.pill(height)
                color: Theme.alpha(Theme.primary, 0.2)

                LText {
                    id: impText

                    anchors.centerIn: parent
                    role: "labelSmall"
                    weight: 600
                    color: Theme.primary
                    text: "penting"
                }
            }
        }

        LText {
            width: parent.width
            role: "bodySmall"
            color: Theme.subtext
            tabular: true
            elide: Text.ElideRight
            text: {
                const parts = [];
                if (row.snapshot.date)
                    parts.push(row.snapshot.date);
                if (row.snapshot.cleanup)
                    parts.push("cleanup: " + row.snapshot.cleanup);
                if (row.snapshot.user)
                    parts.push("user: " + row.snapshot.user);
                return parts.join("  •  ");
            }
        }
    }

    // Right: Delete action
    Row {
        id: rightBox

        anchors.right: parent.right
        anchors.rightMargin: Theme.dp(10)
        anchors.verticalCenter: parent.verticalCenter
        spacing: Theme.dp(6)

        IconButton {
            anchors.verticalCenter: parent.verticalCenter
            variant: "standard"
            size: "s"
            icon: "delete"
            disabled: row.busy || !!row.snapshot.active || !!row.snapshot.default
            tintOverride: Theme.error
            tooltip: (row.snapshot.active || row.snapshot.default)
                     ? "Snapshot aktif tidak dapat dihapus"
                     : ("Hapus snapshot #" + row.snapshot.number)
            onClicked: row.deleteRequested(row.snapshot)
        }
    }
}
