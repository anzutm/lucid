import QtQuick
import qs
import qs.lucidui

// Interactive CachyOS sched_ext (scxctl) CPU scheduler switcher card.
Rectangle {
    id: card

    property var scheduler: null
    property bool busy: false

    signal switchRequested(string sched, string mode)

    readonly property bool scxEnabled: !!(scheduler && scheduler.scxState === "enabled")
    readonly property string activeSched: {
        if (!scxEnabled)
            return "default";
        if (scheduler && scheduler.scxName)
            return scheduler.scxName;
        // Fallback from /sys/kernel/sched_ext/root/ops (e.g. "lavd_1.0...")
        const ops = (scheduler && scheduler.scxOps) ? String(scheduler.scxOps).toLowerCase() : "";
        if (ops.indexOf("lavd") >= 0) return "lavd";
        if (ops.indexOf("bpfland") >= 0) return "bpfland";
        if (ops.indexOf("flash") >= 0) return "flash";
        if (ops.indexOf("rusty") >= 0) return "rusty";
        return ops || "default";
    }
    readonly property string activeMode: (scheduler && scheduler.scxMode) ? scheduler.scxMode : "auto"
    readonly property bool hasScxctl: !!(scheduler && scheduler.hasScxctl)

    readonly property var presets: [
        { key: "default", label: "EEVDF (Default)", desc: "Standar kernel CachyOS", modes: false },
        { key: "lavd",    label: "scx_lavd",        desc: "Gaming & responsif tinggi", modes: true },
        { key: "bpfland", label: "scx_bpfland",     desc: "Desktop & multitasking", modes: true },
        { key: "flash",   label: "scx_flash",       desc: "Low-latency & snappy", modes: true },
        { key: "rusty",   label: "scx_rusty",       desc: "Seimbang multi-core", modes: false }
    ]

    readonly property var modeOptions: [
        { key: "auto",       label: "Auto" },
        { key: "gaming",     label: "Gaming" },
        { key: "lowlatency", label: "LowLatency" },
        { key: "powersave",  label: "PowerSave" }
    ]

    readonly property bool activeSupportsModes: {
        for (let i = 0; i < presets.length; i++) {
            if (presets[i].key === card.activeSched)
                return !!presets[i].modes;
        }
        return false;
    }

    implicitHeight: col.implicitHeight + Theme.dp(36)
    radius: Theme.shapeLg
    color: Theme.surfaceLow
    border.width: 1
    border.color: card.scxEnabled ? Theme.alpha(Theme.success, 0.45) : Theme.outline

    Column {
        id: col

        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.margins: Theme.dp(18)
        spacing: Theme.dp(12)

        // Header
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
                    color: card.scxEnabled ? Theme.alpha(Theme.success, 0.18) : Theme.primaryContainer

                    Icon {
                        anchors.centerIn: parent
                        name: "tune"
                        size: Theme.dp(18)
                        fill: 1
                        color: card.scxEnabled ? Theme.success : Theme.fgPrimaryContainer
                    }
                }

                Column {
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: Theme.dp(1)

                    LText {
                        role: "titleMedium"
                        weight: 620
                        text: "Switcher CPU Scheduler (CachyOS sched_ext)"
                    }

                    LText {
                        role: "labelSmall"
                        color: Theme.subtext
                        text: card.hasScxctl
                              ? "Ganti scheduler live via scx_loader (Polkit auth_admin_keep)"
                              : "scxctl tidak terpasang di sistem"
                    }
                }
            }

            Row {
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                spacing: Theme.dp(8)

                LoadingIndicator {
                    visible: card.busy
                    anchors.verticalCenter: parent.verticalCenter
                    width: Theme.dp(26)
                    height: Theme.dp(26)
                }

                Rectangle {
                    anchors.verticalCenter: parent.verticalCenter
                    height: Theme.dp(24)
                    width: actLbl.implicitWidth + Theme.dp(14)
                    radius: Theme.pill(height)
                    color: card.scxEnabled ? Theme.alpha(Theme.success, 0.2) : Theme.secondaryContainer

                    LText {
                        id: actLbl

                        anchors.centerIn: parent
                        role: "labelSmall"
                        weight: 650
                        color: card.scxEnabled ? Theme.success : Theme.fgSecondaryContainer
                        text: card.scxEnabled
                              ? ("scx_" + card.activeSched + (card.activeSupportsModes ? (" • " + card.activeMode) : ""))
                              : "EEVDF (Default)"
                    }
                }
            }
        }

        // Scheduler preset cards
        Flow {
            width: parent.width
            spacing: Theme.dp(8)

            Repeater {
                model: card.presets

                Rectangle {
                    id: tile

                    required property var modelData

                    readonly property bool selected: card.activeSched === modelData.key

                    height: Theme.dp(54)
                    width: Math.max(Theme.dp(156), tileCol.implicitWidth + Theme.dp(26))
                    radius: Theme.shapeMd
                    color: tile.selected ? Theme.primaryContainer : Theme.surfaceContainer
                    border.width: tile.selected ? 1.5 : 0
                    border.color: Theme.primary
                    opacity: card.busy || !card.hasScxctl ? 0.6 : 1.0

                    Column {
                        id: tileCol

                        anchors.left: parent.left
                        anchors.leftMargin: Theme.dp(12)
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: Theme.dp(2)

                        Row {
                            spacing: Theme.dp(6)

                            Icon {
                                visible: tile.selected
                                anchors.verticalCenter: parent.verticalCenter
                                name: "check_circle"
                                size: Theme.dp(14)
                                color: Theme.fgPrimaryContainer
                            }

                            LText {
                                anchors.verticalCenter: parent.verticalCenter
                                role: "labelLarge"
                                weight: 640
                                color: tile.selected ? Theme.fgPrimaryContainer : Theme.text
                                text: modelData.label
                            }
                        }

                        LText {
                            role: "labelSmall"
                            color: tile.selected
                                   ? Theme.alpha(Theme.fgPrimaryContainer, 0.8)
                                   : Theme.subtext
                            text: modelData.desc
                        }
                    }

                    MouseArea {
                        anchors.fill: parent
                        enabled: card.hasScxctl && !card.busy
                        cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                        onClicked: {
                            if (modelData.key === card.activeSched)
                                return;
                            const nextMode = modelData.modes ? (card.activeMode || "auto") : "auto";
                            card.switchRequested(modelData.key, nextMode);
                        }
                    }
                }
            }
        }

        // Mode selector chips when an scx scheduler supporting modes is active
        Row {
            visible: card.scxEnabled && card.activeSupportsModes
            width: parent.width
            spacing: Theme.dp(8)

            LText {
                anchors.verticalCenter: parent.verticalCenter
                role: "labelMedium"
                color: Theme.subtext
                text: "Mode profil:"
            }

            Repeater {
                model: card.modeOptions

                Chip {
                    required property var modelData

                    kind: "filter"
                    selected: card.activeMode === modelData.key
                    disabled: card.busy
                    text: modelData.label
                    onClicked: {
                        if (card.activeMode !== modelData.key)
                            card.switchRequested(card.activeSched, modelData.key);
                    }
                }
            }
        }
    }
}
