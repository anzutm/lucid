import QtQuick
import QtQuick.Controls as Controls
import qs
import qs.lucidui
import "../components"
import "../components/SchedulerNames.js" as SchedulerNames

// Tab 1: Live System Health Summary, Hardware Metrics (CPU/RAM/Zram/Disk/Power), and Hybrid GPU Monitor.
Item {
    id: page

    required property var app
    required property var win
    property bool shown: false
    property int cpuChartMode: 0 // 0 = Temp °C, 1 = Usage %
    property int gpuChartMode: 0 // 0 = Temp °C, 1 = Power W

    readonly property var tel: page.app.telemetry
    readonly property var hist: (tel && tel.history) ? tel.history : null
    readonly property var hlth: page.app.health

    function fmtGiB(bytes) {
        if (typeof bytes !== "number" || bytes < 0)
            return "Unavailable";
        return (bytes / (1024 * 1024 * 1024)).toFixed(1) + " GiB";
    }

    function fmtMiBOrGiB(bytes) {
        if (typeof bytes !== "number" || bytes < 0)
            return "Unavailable";
        const gib = bytes / (1024 * 1024 * 1024);
        if (gib >= 1.0)
            return gib.toFixed(2) + " GiB";
        return Math.round(bytes / (1024 * 1024)) + " MiB";
    }

    function fmtUptime(sec) {
        if (!sec || sec < 0)
            return "Unavailable";
        const d = Math.floor(sec / 86400);
        const h = Math.floor((sec % 86400) / 3600);
        const m = Math.floor((sec % 3600) / 60);
        if (d > 0)
            return d + "d " + h + "h " + m + "m";
        if (h > 0)
            return h + " hr " + m + " min";
        return m + " min";
    }

    readonly property color healthColor: {
        if (!hlth)
            return Theme.primary;
        if (hlth.level === "critical")
            return Theme.error;
        if (hlth.level === "attention")
            return Theme.warning;
        return Theme.success;
    }

    readonly property string healthTitle: {
        if (!hlth)
            return "Loading system status…";
        if (hlth.level === "critical")
            return "Immediate action needed";
        if (hlth.level === "attention")
            return "Some items need attention";
        return "CachyOS is healthy";
    }

    readonly property var power: tel ? tel.power : null
    readonly property bool batteryReadable: !!(power && power.batteryPresent && power.capacity >= 0)
    readonly property string schedulerName: hlth && hlth.scheduler ? hlth.scheduler.scxOps || "" : ""
    readonly property string wifiText: "Wi-Fi: " + (tel && tel.temps && typeof tel.temps.wifi === "number"
                                                     ? tel.temps.wifi.toFixed(0) + "°C" : "unavailable")

    component StatusChip: Item {
        id: status
        property string text
        property string icon
        property string tooltip
        property string destination
        implicitWidth: destination ? action.implicitWidth : info.implicitWidth
        implicitHeight: info.implicitHeight

        Chip {
            id: info
            visible: !status.destination
            text: status.text
            icon: status.icon
            kind: "assist"
            HoverHandler { id: hover }
            Controls.ToolTip.visible: hover.hovered && status.tooltip !== ""
            Controls.ToolTip.text: status.tooltip
        }
        Button {
            id: action
            visible: !!status.destination
            size: "xs"
            variant: "tonal"
            text: status.text
            icon: "arrow_forward"
            activeFocusOnTab: visible
            onClicked: page.win.go(status.destination)
            Keys.onReturnPressed: clicked()
            Keys.onSpacePressed: clicked()
        }
    }

    Flickable {
        id: flick

        anchors.fill: parent
        contentWidth: width
        contentHeight: mainCol.implicitHeight + Theme.dp(40)
        clip: true
        boundsBehavior: Flickable.StopAtBounds

        Column {
            id: mainCol

            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: Theme.dp(20)
            spacing: Theme.dp(14)

            // ---- 1. Health Banner Card
            Rectangle {
                width: parent.width
                height: bannerCol.implicitHeight + Theme.dp(32)
                radius: Theme.shapeLg
                color: Theme.surfaceLow
                border.width: 1
                border.color: Theme.alpha(page.healthColor, 0.45)

                Column {
                    id: bannerCol

                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.margins: Theme.dp(16)
                    spacing: Theme.dp(12)

                    Row {
                        spacing: Theme.dp(10)
                        Icon { name: "monitor_heart"; size: Theme.dp(22); color: page.healthColor }
                        LText { role: "titleMedium"; text: page.healthTitle }
                    }
                    Flow {
                        width: parent.width
                        spacing: Theme.dp(10)
                        LText {
                            role: "bodyMedium"
                            text: "Uptime: " + (tel ? page.fmtUptime(tel.uptimeSec) : "unavailable")
                        }
                        LText {
                            role: "bodyMedium"
                            tabular: true
                            text: "Load: " + (tel && tel.loadAvg ? tel.loadAvg.map(v => v.toFixed(2)).join(" / ") : "unavailable")
                            HoverHandler { id: loadHover }
                            Controls.ToolTip.visible: loadHover.hovered
                            Controls.ToolTip.text: "1-, 5-, and 15-minute averages"
                        }
                    }
                    Flow {
                        width: parent.width
                        spacing: Theme.dp(8)
                        StatusChip {
                            text: "Systemd: " + (hlth ? hlth.failedCount + " failed" : "unavailable")
                            icon: "check_circle"
                            destination: hlth && hlth.failedCount > 0 ? "system" : ""
                        }
                        StatusChip {
                            text: ".pacnew: " + (hlth ? hlth.pacnewCount : "unavailable")
                            icon: "description"
                            destination: hlth && hlth.pacnewCount > 0 ? "system" : ""
                        }
                        StatusChip {
                            visible: !!hlth && hlth.orphanCount > 0
                            text: (hlth ? hlth.orphanCount : "") + " orphaned packages"
                            destination: "system"
                        }
                        StatusChip {
                            icon: "tune"
                            tooltip: page.schedulerName
                            text: SchedulerNames.label(page.schedulerName ||
                                (hlth && hlth.scheduler && hlth.scheduler.scxState === "disabled" ? "default" : ""))
                        }
                        StatusChip {
                            icon: "hard_drive"
                            text: "Limine Snapper: " + (!hlth ? "unavailable" : hlth.limineSnapperEnabled ? "active" : "inactive")
                        }
                        StatusChip {
                            visible: !page.batteryReadable
                            text: page.power && page.power.acOnline ? "AC power" : "Power reading unavailable"
                            icon: "power"
                        }
                        StatusChip {
                            visible: !page.batteryReadable
                            text: page.wifiText
                            icon: "wifi"
                        }
                    }
                }
            }

            // ---- 2. Hardware 2x2 Metrics Grid
            Grid {
                id: metricGrid

                width: parent.width
                columns: width >= Theme.dp(820) ? 2 : 1
                columnSpacing: Theme.dp(14)
                rowSpacing: Theme.dp(14)

                readonly property real cardW: columns === 2 ? (width - columnSpacing) / 2 : width

                // CPU Card
                MetricCard {
                    width: metricGrid.cardW
                    iconName: "speed"
                    title: "Processor (CPU)"
                    badgeText: typeof tel?.cpu?.tempC === "number" ? tel.cpu.tempC.toFixed(1) + "°C" : "Temperature unavailable"
                    badgeColor: (tel && tel.cpu && typeof tel.temps?.cpuLimitC === "number" && tel.cpu.tempC >= tel.temps.cpuLimitC) ? Theme.alpha(Theme.error, 0.2) : Theme.secondaryContainer
                    badgeFg: (tel && tel.cpu && typeof tel.temps?.cpuLimitC === "number" && tel.cpu.tempC >= tel.temps.cpuLimitC) ? Theme.error : Theme.fgSecondaryContainer
                    valueText: (tel && tel.cpu) ? (tel.cpu.usagePct.toFixed(1) + "%") : "Unavailable"
                    subValueText: (tel && tel.cpu) ? ((tel.cpu.freqMhz > 0 ? tel.cpu.freqMhz + " MHz" : "Frequency unavailable") + " · " + tel.cpu.cores + (tel.cpu.cores === 1 ? " thread" : " threads")) : ""
                    progress: (tel && tel.cpu) ? (tel.cpu.usagePct / 100.0) : 0
                    footerText: (tel && tel.cpu) ? tel.cpu.model : "CPU data unavailable"
                }

                // RAM & Zram Card
                MetricCard {
                    width: metricGrid.cardW
                    iconName: "memory"
                    title: "Memory and Zram"
                    badgeText: (tel && tel.memory && tel.memory.zram && tel.memory.zram.present && tel.memory.zram.ratio > 0)
                               ? ("zram " + tel.memory.zram.ratio.toFixed(1) + "x")
                               : ((tel && tel.memory && tel.memory.zram && tel.memory.zram.present) ? "zram active" : "")
                    valueText: (tel && tel.memory) ? page.fmtGiB(tel.memory.usedBytes) : "Unavailable"
                    subValueText: (tel && tel.memory) ? ("/ " + page.fmtGiB(tel.memory.totalBytes) + " (" + tel.memory.usedPct.toFixed(0) + "%)") : ""
                    progress: (tel && tel.memory) ? (tel.memory.usedPct / 100.0) : 0
                    footerText: {
                        if (!tel || !tel.memory)
                            return "Memory data unavailable";
                        const z = tel.memory.zram;
                        if (z && z.present)
                            return "Zram (" + z.algo + "): " + page.fmtMiBOrGiB(z.comprBytes) + " physical ← " + page.fmtMiBOrGiB(z.dataBytes) + " data";
                        return "Swap used: " + page.fmtMiBOrGiB(tel.memory.swapUsedBytes);
                    }
                }

                // Storage Root Card
                MetricCard {
                    width: metricGrid.cardW
                    iconName: "hard_drive"
                    title: "Storage (/ on Btrfs)"
                    badgeText: typeof tel?.temps?.nvme === "number" ? "NVMe " + tel.temps.nvme.toFixed(0) + "°C" : "Temperature unavailable"
                    valueText: (tel && tel.disk) ? page.fmtGiB(tel.disk.usedBytes) : "Unavailable"
                    subValueText: (tel && tel.disk) ? ("/ " + page.fmtGiB(tel.disk.totalBytes) + " (" + tel.disk.usedPct.toFixed(0) + "%)") : ""
                    progress: (tel && tel.disk) ? (tel.disk.usedPct / 100.0) : 0
                    footerText: (tel && tel.disk) ? ("Free: " + page.fmtGiB(tel.disk.freeBytes) + " on the root partition") : ""
                }

                // Power & Thermals Card
                MetricCard {
                    width: metricGrid.cardW
                    iconName: "battery_charging_full"
                    visible: page.batteryReadable
                    title: "Power and sensors"
                    badgeText: page.power && page.power.acOnline ? "AC power" : ""
                    valueText: page.batteryReadable ? page.power.capacity + "%" : "Unavailable"
                    subValueText: typeof page.power?.watts === "number" ? page.power.watts.toFixed(1) + " W" : "Power reading unavailable"
                    progress: page.batteryReadable ? page.power.capacity / 100 : -1
                    footerText: page.wifiText
                }
            }

            // ---- 3. Live 60-Second Sparkline Charts (CPU & GPU)
            Rectangle {
                width: parent.width
                height: chartCol.implicitHeight + Theme.dp(32)
                radius: Theme.shapeLg
                color: Theme.surfaceLow
                border.width: 1
                border.color: Theme.outline

                Column {
                    id: chartCol

                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.margins: Theme.dp(16)
                    spacing: Theme.dp(12)

                    Row {
                        spacing: Theme.dp(8)

                        Icon {
                            anchors.verticalCenter: parent.verticalCenter
                            name: "monitor_heart"
                            size: Theme.dp(18)
                            color: Theme.primary
                        }

                        LText {
                            anchors.verticalCenter: parent.verticalCenter
                            role: "titleSmall"
                            weight: 620
                            text: "Last 60 seconds"
                        }
                    }

                    Grid {
                        id: chartGrid

                        width: parent.width
                        columns: width >= Theme.dp(760) ? 2 : 1
                        columnSpacing: Theme.dp(12)
                        rowSpacing: Theme.dp(12)

                        readonly property real cw: columns === 2 ? (width - columnSpacing) / 2 : width

                        SparklineChart {
                            width: chartGrid.cw
                            title: "CPU"
                            modeA: "Temperature"
                            modeB: "Usage"
                            activeMode: page.cpuChartMode
                            onModePicked: (idx) => page.cpuChartMode = idx
                            unit: page.cpuChartMode === 0 ? "°C" : "%"
                            fixedMin: page.cpuChartMode === 0 ? 30 : 0
                            fixedMax: 100
                            thermalLimit: page.cpuChartMode === 0 ? tel?.temps?.cpuLimitC ?? null : null
                            lineColor: page.cpuChartMode === 0 ? Theme.warning : Theme.primary
                            values: hist ? (page.cpuChartMode === 0 ? hist.cpuTemp : hist.cpuPct) : []
                        }

                        SparklineChart {
                            width: chartGrid.cw
                            title: "NVIDIA GPU"
                            modeA: "Temperature"
                            modeB: "Power"
                            activeMode: page.gpuChartMode
                            onModePicked: (idx) => page.gpuChartMode = idx
                            unit: page.gpuChartMode === 0 ? "°C" : " W"
                            fixedMin: page.gpuChartMode === 0 ? 30 : 0
                            fixedMax: page.gpuChartMode === 0 ? 100 : NaN
                            thermalLimit: page.gpuChartMode === 0 ? tel?.dgpu?.thermalLimitC ?? null : null
                            lineColor: page.gpuChartMode === 0 ? Theme.tertiary : Theme.success
                            values: hist ? (page.gpuChartMode === 0 ? hist.gpuTemp : hist.gpuWatts) : []
                        }
                    }
                }
            }

            // ---- 4. Hybrid GPU Panel
            GpuPanel {
                width: parent.width
                igpu: tel ? tel.igpu : null
                dgpu: tel ? tel.dgpu : null
            }
        }
    }
}
