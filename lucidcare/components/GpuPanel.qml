import QtQuick
import qs
import qs.lucidui

// Hybrid GPU monitor panel (Intel Iris Xe iGPU + NVIDIA dGPU with active process list).
Rectangle {
    id: panel

    property var igpu: null
    property var dgpu: null

    readonly property bool hasVram: dgpuAwake && dgpu.vramTotalMb > 0 && typeof dgpu.vramUsedMb === "number"
    readonly property bool dgpuPresent: !!(dgpu && dgpu.present)
    readonly property bool dgpuAwake: !!(dgpu && dgpu.awake)
    readonly property bool dgpuHighPower: dgpuAwake && (dgpu.pstate === "P0" || dgpu.pstate === "P1" || dgpu.pstate === "P2")
    readonly property var dgpuProcs: (dgpu && dgpu.processes) ? dgpu.processes : []

    readonly property color stateBg: {
        if (!dgpuPresent)
            return Theme.surfaceHigh;
        if (!dgpuAwake)
            return Theme.alpha(Theme.success, 0.2);
        if (dgpuHighPower)
            return Theme.alpha(Theme.warning, 0.22);
        return Theme.secondaryContainer;
    }
    readonly property color stateFg: {
        if (!dgpuPresent)
            return Theme.subtext;
        if (!dgpuAwake)
            return Theme.success;
        if (dgpuHighPower)
            return Theme.warning;
        return Theme.fgSecondaryContainer;
    }
    readonly property string stateLabel: {
        if (!dgpuPresent)
            return "Discrete GPU not detected";
        if (!dgpuAwake)
            return "Power saving";
        const w = (dgpu.watts !== null && dgpu.watts !== undefined) ? (" • " + dgpu.watts.toFixed(1) + " W") : "";
        return (dgpu.pstate || "Active") + w;
    }

    implicitHeight: content.implicitHeight + Theme.dp(36)
    radius: Theme.shapeLg
    color: Theme.surfaceLow
    border.width: 1
    border.color: Theme.outline

    Column {
        id: content

        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.margins: Theme.dp(18)
        spacing: Theme.dp(14)

        // Header
        Item {
            width: parent.width
            height: Theme.dp(32)

            Row {
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                spacing: Theme.dp(10)

                Rectangle {
                    width: Theme.dp(32)
                    height: Theme.dp(32)
                    radius: Theme.rad(10)
                    color: Theme.primaryContainer

                    Icon {
                        anchors.centerIn: parent
                        name: "developer_board"
                        size: Theme.dp(18)
                        fill: 1
                        color: Theme.fgPrimaryContainer
                    }
                }

                Column {
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: Theme.dp(1)

                    LText {
                        role: "titleMedium"
                        weight: 620
                        text: "Hybrid graphics"
                    }

                    LText {
                        role: "labelSmall"
                        color: Theme.subtext
                        text: dgpuAwake && dgpu.driver
                              ? ("NVIDIA driver " + dgpu.driver + " • Runtime PM: " + (dgpu.runtimeStatus || "active"))
                              : "Intel Iris Xe and NVIDIA"
                    }
                }
            }

            Rectangle {
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                height: Theme.dp(26)
                width: stateRow.implicitWidth + Theme.dp(18)
                radius: Theme.pill(height)
                color: panel.stateBg

                Row {
                    id: stateRow

                    anchors.centerIn: parent
                    spacing: Theme.dp(6)

                    Icon {
                        anchors.verticalCenter: parent.verticalCenter
                        name: !panel.dgpuAwake ? "check_circle" : (panel.dgpuHighPower ? "bolt" : "info")
                        size: Theme.dp(15)
                        color: panel.stateFg
                    }

                    LText {
                        anchors.verticalCenter: parent.verticalCenter
                        role: "labelMedium"
                        weight: 600
                        tabular: true
                        color: panel.stateFg
                        text: panel.stateLabel
                    }
                }
            }
        }

        // Two-column iGPU & dGPU metrics
        Grid {
            width: parent.width
            columns: width >= Theme.dp(680) ? 2 : 1
            columnSpacing: Theme.dp(12)
            rowSpacing: Theme.dp(12)
            readonly property real cardWidth: columns === 2 ? (width - columnSpacing) / 2 : width

            // Intel iGPU sub-card
            Rectangle {
                width: parent.cardWidth
                height: igpuCol.implicitHeight + Theme.dp(24)
                radius: Theme.shapeMd
                color: Theme.surfaceContainer

                Column {
                    id: igpuCol

                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.margins: Theme.dp(12)
                    spacing: Theme.dp(8)

                    Row {
                        width: parent.width
                        spacing: Theme.dp(6)

                        LText {
                            role: "titleSmall"
                            weight: 600
                            text: (igpu && igpu.present) ? igpu.name : "Integrated GPU"
                        }
                    }

                    LText {
                        width: parent.width
                        wrapMode: Text.WordWrap
                        role: "bodyMedium"
                        tabular: true
                        text: igpu && igpu.present && igpu.curMhz > 0
                              ? "Frequency: " + igpu.curMhz + " MHz" +
                                (igpu.maxMhz > 0 ? " · Maximum " + igpu.maxMhz + " MHz" : "")
                              : "Frequency unavailable"
                    }
                }
            }

            // NVIDIA dGPU sub-card
            Rectangle {
                width: parent.cardWidth
                height: dgpuCol.implicitHeight + Theme.dp(24)
                radius: Theme.shapeMd
                color: Theme.surfaceContainer

                Column {
                    id: dgpuCol

                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.margins: Theme.dp(12)
                    spacing: Theme.dp(8)

                    LText {
                        width: parent.width
                        role: "titleSmall"
                        elide: Text.ElideRight
                        text: dgpu && dgpu.name ? dgpu.name : "NVIDIA GPU"
                    }
                    LText {
                        width: parent.width
                        wrapMode: Text.WordWrap
                        role: "bodyMedium"
                        text: "GPU usage: " + (panel.dgpuAwake && typeof dgpu.utilPct === "number"
                              ? dgpu.utilPct + "%" : "unavailable")
                    }
                    LText {
                        role: "bodyMedium"
                        text: "VRAM: " + (panel.hasVram ? dgpu.vramUsedMb + " / " + dgpu.vramTotalMb + " MiB" : "unavailable")
                    }
                    LinearProgress {
                        visible: panel.hasVram
                        width: parent.width
                        height: Theme.dp(6)
                        thickness: Theme.dp(5)
                        value: panel.hasVram ? dgpu.vramUsedMb / dgpu.vramTotalMb : 0
                        color: panel.dgpuHighPower ? Theme.warning : Theme.primary
                        trackColor: Theme.surfaceHighest
                    }
                }
            }
        }

        Divider {
            width: parent.width
        }

        // Active dGPU processes section
        Column {
            width: parent.width
            spacing: Theme.dp(8)

            Item {
                width: parent.width
                height: Theme.dp(20)

                LText {
                    anchors.left: parent.left
                    anchors.verticalCenter: parent.verticalCenter
                    role: "labelLarge"
                    weight: 600
                    text: "Active processes on the NVIDIA GPU (" + panel.dgpuProcs.length + ")"
                }

                LText {
                    visible: parent.width >= Theme.dp(650) && panel.dgpuHighPower && panel.dgpuProcs.length > 0
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    role: "labelSmall"
                    color: Theme.warning
                    text: "These processes keep the discrete GPU awake"
                }
            }

            LText {
                width: parent.width
                wrapMode: Text.WordWrap
                visible: panel.dgpuProcs.length === 0
                role: "bodySmall"
                color: Theme.subtext
                text: panel.dgpuAwake
                      ? "No applications are reported as using VRAM. An external monitor may keep the discrete GPU active."
                      : "No active processes. The discrete GPU is in power-saving mode."
            }

            Repeater {
                model: panel.dgpuProcs

                Rectangle {
                    width: content.width
                    height: Theme.dp(38)
                    radius: Theme.shapeSm
                    color: Theme.surfaceContainer

                    Row {
                        anchors.left: parent.left
                        anchors.leftMargin: Theme.dp(12)
                        anchors.right: processStats.left
                        anchors.rightMargin: Theme.dp(12)
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: Theme.dp(10)

                        Icon {
                            id: processIcon
                            anchors.verticalCenter: parent.verticalCenter
                            name: "terminal"
                            size: Theme.dp(16)
                            color: Theme.primary
                        }

                        LText {
                            anchors.verticalCenter: parent.verticalCenter
                            role: "bodyMedium"
                            weight: 560
                            width: Math.min(implicitWidth, Math.max(0, parent.width - processIcon.width - processPid.width - parent.spacing * 2))
                            elide: Text.ElideRight
                            text: modelData.name || "Process"
                        }

                        LText {
                            anchors.verticalCenter: parent.verticalCenter
                            role: "labelSmall"
                            tabular: true
                            color: Theme.subtext
                            id: processPid
                            text: "PID " + modelData.pid
                        }
                    }

                    Row {
                        id: processStats
                        anchors.right: parent.right
                        anchors.rightMargin: Theme.dp(12)
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: Theme.dp(12)

                        Rectangle {
                            anchors.verticalCenter: parent.verticalCenter
                            height: Theme.dp(20)
                            width: typeLbl.implicitWidth + Theme.dp(12)
                            radius: Theme.pill(height)
                            color: Theme.secondaryContainer

                            LText {
                                id: typeLbl

                                anchors.centerIn: parent
                                role: "labelSmall"
                                color: Theme.fgSecondaryContainer
                                text: modelData.type || "GPU"
                            }
                        }

                        LText {
                            anchors.verticalCenter: parent.verticalCenter
                            role: "labelMedium"
                            tabular: true
                            color: Theme.subtext
                            text: typeof modelData.smPct === "number" ? "SM " + modelData.smPct + "%" : "SM usage unavailable"
                        }

                        LText {
                            anchors.verticalCenter: parent.verticalCenter
                            role: "labelMedium"
                            weight: 600
                            tabular: true
                            width: Math.max(Theme.dp(74), implicitWidth)
                            horizontalAlignment: Text.AlignRight
                            text: (modelData.vramMb || 0) > 0 ? (modelData.vramMb + " MiB") : "Unavailable"
                        }
                    }
                }
            }
        }
    }
}
