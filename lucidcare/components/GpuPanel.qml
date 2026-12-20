import QtQuick
import qs
import qs.lucidui

// Hybrid GPU monitor panel (Intel Iris Xe iGPU + NVIDIA dGPU with active process list).
Rectangle {
    id: panel

    property var igpu: null
    property var dgpu: null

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
            return "dGPU tidak terdeteksi";
        if (!dgpuAwake)
            return "D3cold • Tidur (0 W)";
        const w = (dgpu.watts !== null && dgpu.watts !== undefined) ? (" • " + dgpu.watts.toFixed(1) + " W") : "";
        return (dgpu.pstate || "Aktif") + w;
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
                        text: "Hybrid Graphics (iGPU + dGPU)"
                    }

                    LText {
                        role: "labelSmall"
                        color: Theme.subtext
                        text: dgpuAwake && dgpu.driver
                              ? ("Driver NVIDIA " + dgpu.driver + " • Runtime PM: " + (dgpu.runtimeStatus || "active"))
                              : "Pantau status Intel Iris Xe & NVIDIA dGPU tanpa membangunkan D3cold"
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
        Row {
            width: parent.width
            spacing: Theme.dp(12)

            // Intel iGPU sub-card
            Rectangle {
                width: (parent.width - Theme.dp(12)) / 2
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
                        role: "bodySmall"
                        color: Theme.subtext
                        tabular: true
                        text: (igpu && igpu.present)
                              ? ("Clock: " + igpu.curMhz + " / " + igpu.maxMhz + " MHz (" + igpu.card + ")")
                              : "Tidak terdeteksi di /sys/class/drm"
                    }

                    LinearProgress {
                        width: parent.width
                        height: Theme.dp(6)
                        thickness: Theme.dp(5)
                        value: (igpu && igpu.present) ? (igpu.freqPct / 100.0) : 0
                        color: Theme.primary
                        trackColor: Theme.surfaceHighest
                    }
                }
            }

            // NVIDIA dGPU sub-card
            Rectangle {
                width: (parent.width - Theme.dp(12)) / 2
                height: Math.max(igpuCol.implicitHeight, dgpuCol.implicitHeight) + Theme.dp(24)
                radius: Theme.shapeMd
                color: Theme.surfaceContainer

                Column {
                    id: dgpuCol

                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.margins: Theme.dp(12)
                    spacing: Theme.dp(8)

                    Item {
                        width: parent.width
                        height: Theme.dp(20)

                        LText {
                            anchors.left: parent.left
                            anchors.verticalCenter: parent.verticalCenter
                            role: "titleSmall"
                            weight: 600
                            elide: Text.ElideRight
                            width: parent.width - Theme.dp(95)
                            text: (dgpu && dgpu.name) ? dgpu.name : "NVIDIA dGPU"
                        }

                        LText {
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            role: "labelMedium"
                            tabular: true
                            color: panel.dgpuAwake ? Theme.text : Theme.subtext
                            text: panel.dgpuAwake
                                  ? ((dgpu.tempC !== null ? (dgpu.tempC.toFixed(0) + "°C") : "—") + " • " + dgpu.utilPct + "%")
                                  : "Idle"
                        }
                    }

                    LText {
                        role: "bodySmall"
                        color: Theme.subtext
                        tabular: true
                        text: panel.dgpuAwake
                              ? ("VRAM: " + dgpu.vramUsedMb + " / " + dgpu.vramTotalMb + " MiB  •  State: " + dgpu.pstate)
                              : "GPU sedang suspend (hemat daya aktif)"
                    }

                    LinearProgress {
                        width: parent.width
                        height: Theme.dp(6)
                        thickness: Theme.dp(5)
                        value: (panel.dgpuAwake && dgpu.vramTotalMb > 0)
                               ? (dgpu.vramUsedMb / dgpu.vramTotalMb)
                               : 0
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
                    text: "Proses Aktif di NVIDIA dGPU (" + panel.dgpuProcs.length + ")"
                }

                LText {
                    visible: panel.dgpuHighPower && panel.dgpuProcs.length > 0
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    role: "labelSmall"
                    color: Theme.warning
                    text: "Proses berikut menahan dGPU tetap terjaga"
                }
            }

            LText {
                visible: panel.dgpuProcs.length === 0
                role: "bodySmall"
                color: Theme.subtext
                text: panel.dgpuAwake
                      ? "Tidak ada aplikasi user yang tercatat memakai VRAM (dGPU mungkin aktif karena output monitor eksternal)."
                      : "Tidak ada proses aktif — dGPU dalam mode hemat daya."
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
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: Theme.dp(10)

                        Icon {
                            anchors.verticalCenter: parent.verticalCenter
                            name: "terminal"
                            size: Theme.dp(16)
                            color: Theme.primary
                        }

                        LText {
                            anchors.verticalCenter: parent.verticalCenter
                            role: "bodyMedium"
                            weight: 560
                            text: modelData.name || "process"
                        }

                        LText {
                            anchors.verticalCenter: parent.verticalCenter
                            role: "labelSmall"
                            tabular: true
                            color: Theme.subtext
                            text: "PID " + modelData.pid
                        }
                    }

                    Row {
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
                            text: "SM " + (modelData.smPct || 0) + "%"
                        }

                        LText {
                            anchors.verticalCenter: parent.verticalCenter
                            role: "labelMedium"
                            weight: 600
                            tabular: true
                            width: Theme.dp(74)
                            horizontalAlignment: Text.AlignRight
                            text: (modelData.vramMb || 0) > 0 ? (modelData.vramMb + " MiB") : "Shared"
                        }
                    }
                }
            }
        }
    }
}
