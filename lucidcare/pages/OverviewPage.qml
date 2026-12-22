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
            return "Tidak tersedia";
        return (bytes / (1024 * 1024 * 1024)).toFixed(1) + " GiB";
    }

    function fmtMiBOrGiB(bytes) {
        if (typeof bytes !== "number" || bytes < 0)
            return "Tidak tersedia";
        const gib = bytes / (1024 * 1024 * 1024);
        if (gib >= 1.0)
            return gib.toFixed(2) + " GiB";
        return Math.round(bytes / (1024 * 1024)) + " MiB";
    }

    function fmtUptime(sec) {
        if (!sec || sec < 0)
            return "Tidak tersedia";
        const d = Math.floor(sec / 86400);
        const h = Math.floor((sec % 86400) / 3600);
        const m = Math.floor((sec % 3600) / 60);
        if (d > 0)
            return d + "h " + h + "j " + m + "m";
        if (h > 0)
            return h + " jam " + m + " mnt";
        return m + " menit";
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
            return "Memuat status sistem…";
        if (hlth.level === "critical")
            return "Perlu tindakan segera";
        if (hlth.level === "attention")
            return "Ada hal yang perlu diperiksa";
        return "Sistem CachyOS Sehat";
    }

    readonly property var power: tel ? tel.power : null
    readonly property bool batteryReadable: !!(power && power.batteryPresent && power.capacity >= 0)
    readonly property string schedulerName: hlth && hlth.scheduler ? hlth.scheduler.scxOps || "" : ""
    readonly property string wifiText: "Wi-Fi: " + (tel && tel.temps && typeof tel.temps.wifi === "number"
                                                     ? tel.temps.wifi.toFixed(0) + "°C" : "tidak tersedia")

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
                            text: "Waktu aktif: " + (tel ? page.fmtUptime(tel.uptimeSec) : "tidak tersedia")
                        }
                        LText {
                            role: "bodyMedium"
                            tabular: true
                            text: "Beban: " + (tel && tel.loadAvg ? tel.loadAvg.map(v => v.toFixed(2)).join(" / ") : "tidak tersedia")
                            HoverHandler { id: loadHover }
                            Controls.ToolTip.visible: loadHover.hovered
                            Controls.ToolTip.text: "rata-rata 1 / 5 / 15 menit"
                        }
                    }
                    Flow {
                        width: parent.width
                        spacing: Theme.dp(8)
                        StatusChip {
                            text: "Systemd: " + (hlth ? hlth.failedCount + " gagal" : "tidak tersedia")
                            icon: "check_circle"
                            destination: hlth && hlth.failedCount > 0 ? "system" : ""
                        }
                        StatusChip {
                            text: ".pacnew: " + (hlth ? hlth.pacnewCount : "tidak tersedia")
                            icon: "description"
                            destination: hlth && hlth.pacnewCount > 0 ? "system" : ""
                        }
                        StatusChip {
                            visible: !!hlth && hlth.orphanCount > 0
                            text: (hlth ? hlth.orphanCount : "") + " paket tanpa pemakai"
                            destination: "system"
                        }
                        StatusChip {
                            icon: "tune"
                            tooltip: page.schedulerName
                            text: SchedulerNames.label(page.schedulerName ||
                                (hlth && hlth.scheduler && hlth.scheduler.scxState === "disabled" ? "bawaan" : ""))
                        }
                        StatusChip {
                            icon: "hard_drive"
                            text: "Limine Snapper: " + (!hlth ? "tidak tersedia" : hlth.limineSnapperEnabled ? "aktif" : "nonaktif")
                        }
                        StatusChip {
                            visible: !page.batteryReadable
                            text: page.power && page.power.acOnline ? "Daya AC" : "Daya tidak tersedia"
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
                    title: "Prosesor (CPU)"
                    badgeText: typeof tel?.cpu?.tempC === "number" ? tel.cpu.tempC.toFixed(1) + "°C" : "Suhu tidak tersedia"
                    badgeColor: (tel && tel.cpu && typeof tel.temps?.cpuLimitC === "number" && tel.cpu.tempC >= tel.temps.cpuLimitC) ? Theme.alpha(Theme.error, 0.2) : Theme.secondaryContainer
                    badgeFg: (tel && tel.cpu && typeof tel.temps?.cpuLimitC === "number" && tel.cpu.tempC >= tel.temps.cpuLimitC) ? Theme.error : Theme.fgSecondaryContainer
                    valueText: (tel && tel.cpu) ? (tel.cpu.usagePct.toFixed(1) + "%") : "Tidak tersedia"
                    subValueText: (tel && tel.cpu) ? ((tel.cpu.freqMhz > 0 ? tel.cpu.freqMhz + " MHz" : "Frekuensi tidak tersedia") + " · " + tel.cpu.cores + " thread") : ""
                    progress: (tel && tel.cpu) ? (tel.cpu.usagePct / 100.0) : 0
                    footerText: (tel && tel.cpu) ? tel.cpu.model : "Data prosesor tidak tersedia"
                }

                // RAM & Zram Card
                MetricCard {
                    width: metricGrid.cardW
                    iconName: "memory"
                    title: "Memori & Zram"
                    badgeText: (tel && tel.memory && tel.memory.zram && tel.memory.zram.present && tel.memory.zram.ratio > 0)
                               ? ("zram " + tel.memory.zram.ratio.toFixed(1) + "x")
                               : ((tel && tel.memory && tel.memory.zram && tel.memory.zram.present) ? "zram aktif" : "")
                    valueText: (tel && tel.memory) ? page.fmtGiB(tel.memory.usedBytes) : "Tidak tersedia"
                    subValueText: (tel && tel.memory) ? ("/ " + page.fmtGiB(tel.memory.totalBytes) + " (" + tel.memory.usedPct.toFixed(0) + "%)") : ""
                    progress: (tel && tel.memory) ? (tel.memory.usedPct / 100.0) : 0
                    footerText: {
                        if (!tel || !tel.memory)
                            return "Data memori tidak tersedia";
                        const z = tel.memory.zram;
                        if (z && z.present)
                            return "Zram (" + z.algo + "): " + page.fmtMiBOrGiB(z.comprBytes) + " fisik ← " + page.fmtMiBOrGiB(z.dataBytes) + " data";
                        return "Swap terpakai: " + page.fmtMiBOrGiB(tel.memory.swapUsedBytes);
                    }
                }

                // Storage Root Card
                MetricCard {
                    width: metricGrid.cardW
                    iconName: "hard_drive"
                    title: "Penyimpanan (/ Btrfs)"
                    badgeText: typeof tel?.temps?.nvme === "number" ? "NVMe " + tel.temps.nvme.toFixed(0) + "°C" : "Suhu tidak tersedia"
                    valueText: (tel && tel.disk) ? page.fmtGiB(tel.disk.usedBytes) : "Tidak tersedia"
                    subValueText: (tel && tel.disk) ? ("/ " + page.fmtGiB(tel.disk.totalBytes) + " (" + tel.disk.usedPct.toFixed(0) + "%)") : ""
                    progress: (tel && tel.disk) ? (tel.disk.usedPct / 100.0) : 0
                    footerText: (tel && tel.disk) ? ("Tersisa " + page.fmtGiB(tel.disk.freeBytes) + " di partisi root") : ""
                }

                // Power & Thermals Card
                MetricCard {
                    width: metricGrid.cardW
                    iconName: "battery_charging_full"
                    visible: page.batteryReadable
                    title: "Daya & Sensor"
                    badgeText: page.power && page.power.acOnline ? "Daya AC" : ""
                    valueText: page.batteryReadable ? page.power.capacity + "%" : "Tidak tersedia"
                    subValueText: typeof page.power?.watts === "number" ? page.power.watts.toFixed(1) + " W" : "Daya tidak tersedia"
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
                            text: "Grafik 60 detik terakhir"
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
                            modeA: "Suhu"
                            modeB: "Pemakaian"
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
                            title: "GPU NVIDIA"
                            modeA: "Suhu"
                            modeB: "Daya"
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
