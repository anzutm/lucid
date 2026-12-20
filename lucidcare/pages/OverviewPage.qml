import QtQuick
import qs
import qs.lucidui
import "../components"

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
        if (!bytes || bytes <= 0)
            return "0.0 GiB";
        return (bytes / (1024 * 1024 * 1024)).toFixed(1) + " GiB";
    }

    function fmtMiBOrGiB(bytes) {
        if (!bytes || bytes <= 0)
            return "0 MiB";
        const gib = bytes / (1024 * 1024 * 1024);
        if (gib >= 1.0)
            return gib.toFixed(2) + " GiB";
        return Math.round(bytes / (1024 * 1024)) + " MiB";
    }

    function fmtUptime(sec) {
        if (!sec || sec < 0)
            return "—";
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
            return "Memuat status kesehatan sistem...";
        if (hlth.level === "critical")
            return "Perlu Tindakan Segera";
        if (hlth.level === "attention")
            return "Sistem Sehat • Ada Item Perhatian";
        return "Sistem CachyOS Sehat";
    }

    readonly property string healthSubtitle: {
        if (!hlth)
            return "Menunggu ringkasan dari cared.py";
        if (hlth.issues && hlth.issues.length > 0)
            return hlth.issues.join("  •  ");
        return "0 unit systemd gagal, 0 file .pacnew, 0 paket orphan.";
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

                    Item {
                        width: parent.width
                        height: Theme.dp(40)

                        Row {
                            anchors.left: parent.left
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: Theme.dp(12)

                            Rectangle {
                                width: Theme.dp(40)
                                height: Theme.dp(40)
                                radius: Theme.rad(12)
                                color: Theme.alpha(page.healthColor, 0.18)

                                Icon {
                                    anchors.centerIn: parent
                                    name: !hlth ? "sync"
                                          : (hlth.level === "critical" ? "error"
                                          : (hlth.level === "attention" ? "warning" : "check_circle"))
                                    size: Theme.dp(22)
                                    fill: 1
                                    color: page.healthColor
                                }
                            }

                            Column {
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: Theme.dp(2)

                                LText {
                                    role: "titleMedium"
                                    weight: 630
                                    text: page.healthTitle
                                }

                                LText {
                                    role: "bodySmall"
                                    color: Theme.subtext
                                    text: page.healthSubtitle
                                }
                            }
                        }

                        Column {
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: Theme.dp(2)

                            LText {
                                anchors.right: parent.right
                                role: "labelMedium"
                                tabular: true
                                text: tel ? ("Uptime " + page.fmtUptime(tel.uptimeSec)) : "—"
                            }

                            LText {
                                anchors.right: parent.right
                                role: "labelSmall"
                                color: Theme.subtext
                                tabular: true
                                text: tel && tel.loadAvg
                                      ? ("Load " + tel.loadAvg[0].toFixed(2) + " / " + tel.loadAvg[1].toFixed(2) + " / " + tel.loadAvg[2].toFixed(2))
                                      : ""
                            }
                        }
                    }

                    // Quick status chips (clickable shortcuts to System / Btrfs tabs)
                    Flow {
                        width: parent.width
                        spacing: Theme.dp(8)

                        Chip {
                            kind: "assist"
                            icon: (hlth && hlth.failedCount > 0) ? "error" : "check_circle"
                            selected: hlth && hlth.failedCount > 0
                            text: hlth ? ("Systemd: " + hlth.failedCount + " gagal") : "Systemd..."
                            onClicked: page.win.go("system")
                        }

                        Chip {
                            kind: "assist"
                            icon: (hlth && hlth.pacnewCount > 0) ? "warning" : "check_circle"
                            selected: hlth && hlth.pacnewCount > 0
                            text: hlth ? (".pacnew: " + hlth.pacnewCount) : ".pacnew..."
                            onClicked: page.win.go("system")
                        }

                        Chip {
                            kind: "assist"
                            icon: "tune"
                            selected: hlth && hlth.scheduler && (hlth.scheduler.scxState === "enabled" || hlth.scheduler.ananicyActive)
                            text: {
                                if (!hlth || !hlth.scheduler)
                                    return "Scheduler...";
                                if (hlth.scheduler.scxState === "enabled")
                                    return "scx: " + (hlth.scheduler.scxOps || "active");
                                return hlth.scheduler.ananicyActive ? "ananicy-cpp aktif" : "Scheduler default";
                            }
                            onClicked: page.win.go("system")
                        }

                        Chip {
                            kind: "assist"
                            icon: "hard_drive"
                            selected: hlth && hlth.limineSnapperEnabled
                            text: (hlth && hlth.limineSnapperEnabled) ? "Limine Snapper: aktif" : "Limine Snapper: nonaktif"
                            onClicked: page.win.go("btrfs")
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
                    badgeText: (tel && tel.cpu && tel.cpu.tempC !== null) ? (tel.cpu.tempC.toFixed(1) + "°C") : ""
                    badgeColor: (tel && tel.cpu && tel.cpu.tempC >= 80) ? Theme.alpha(Theme.error, 0.2) : Theme.secondaryContainer
                    badgeFg: (tel && tel.cpu && tel.cpu.tempC >= 80) ? Theme.error : Theme.fgSecondaryContainer
                    valueText: (tel && tel.cpu) ? (tel.cpu.usagePct.toFixed(1) + "%") : "—"
                    subValueText: (tel && tel.cpu) ? (tel.cpu.freqMhz + " MHz • " + tel.cpu.cores + " threads") : ""
                    progress: (tel && tel.cpu) ? (tel.cpu.usagePct / 100.0) : 0
                    footerText: (tel && tel.cpu) ? tel.cpu.model : "Membaca /proc/stat..."
                }

                // RAM & Zram Card
                MetricCard {
                    width: metricGrid.cardW
                    iconName: "memory"
                    title: "Memori & Zram"
                    badgeText: (tel && tel.memory && tel.memory.zram && tel.memory.zram.present && tel.memory.zram.ratio > 0)
                               ? ("zram " + tel.memory.zram.ratio.toFixed(1) + "x")
                               : ((tel && tel.memory && tel.memory.zram && tel.memory.zram.present) ? "zram aktif" : "")
                    valueText: (tel && tel.memory) ? page.fmtGiB(tel.memory.usedBytes) : "—"
                    subValueText: (tel && tel.memory) ? ("/ " + page.fmtGiB(tel.memory.totalBytes) + " (" + tel.memory.usedPct.toFixed(0) + "%)") : ""
                    progress: (tel && tel.memory) ? (tel.memory.usedPct / 100.0) : 0
                    footerText: {
                        if (!tel || !tel.memory)
                            return "Membaca /proc/meminfo...";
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
                    badgeText: (tel && tel.temps && tel.temps.nvme !== null) ? ("NVMe " + tel.temps.nvme.toFixed(0) + "°C") : ""
                    valueText: (tel && tel.disk) ? page.fmtGiB(tel.disk.usedBytes) : "—"
                    subValueText: (tel && tel.disk) ? ("/ " + page.fmtGiB(tel.disk.totalBytes) + " (" + tel.disk.usedPct.toFixed(0) + "%)") : ""
                    progress: (tel && tel.disk) ? (tel.disk.usedPct / 100.0) : 0
                    footerText: (tel && tel.disk) ? ("Tersisa " + page.fmtGiB(tel.disk.freeBytes) + " di partisi root") : ""
                }

                // Power & Thermals Card
                MetricCard {
                    width: metricGrid.cardW
                    iconName: "battery_charging_full"
                    title: "Daya & Sensor"
                    badgeText: (tel && tel.power) ? tel.power.status : ""
                    badgeColor: (tel && tel.power && tel.power.acOnline) ? Theme.alpha(Theme.success, 0.2) : Theme.secondaryContainer
                    badgeFg: (tel && tel.power && tel.power.acOnline) ? Theme.success : Theme.fgSecondaryContainer
                    valueText: {
                        if (!tel || !tel.power)
                            return "—";
                        if (tel.power.batteryPresent && tel.power.capacity >= 0)
                            return tel.power.capacity + "%";
                        return tel.power.acOnline ? "AC Online" : "Unknown";
                    }
                    subValueText: {
                        if (!tel || !tel.power)
                            return "";
                        if (tel.power.watts !== null && tel.power.watts !== undefined)
                            return tel.power.watts.toFixed(1) + " W";
                        return tel.power.batteryPresent ? tel.power.status : "Tanpa pembacaan baterai";
                    }
                    progress: (tel && tel.power && tel.power.batteryPresent && tel.power.capacity >= 0)
                              ? (tel.power.capacity / 100.0)
                              : -1
                    footerText: {
                        if (!tel || !tel.temps)
                            return "";
                        const parts = [];
                        if (tel.temps.cpu !== null)
                            parts.push("CPU " + tel.temps.cpu.toFixed(0) + "°C");
                        if (tel.temps.nvme !== null)
                            parts.push("NVMe " + tel.temps.nvme.toFixed(0) + "°C");
                        if (tel.temps.wifi !== null)
                            parts.push("Wi-Fi " + tel.temps.wifi.toFixed(0) + "°C");
                        return parts.length > 0 ? ("Sensor: " + parts.join(" • ")) : "Sensor suhu tidak tersedia";
                    }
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
                            text: "Grafik Live (60 Detik Terakhir)"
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
                            modeB: "Load"
                            activeMode: page.cpuChartMode
                            onModePicked: (idx) => page.cpuChartMode = idx
                            unit: page.cpuChartMode === 0 ? "°C" : "%"
                            fixedMin: page.cpuChartMode === 0 ? NaN : 0
                            fixedMax: page.cpuChartMode === 0 ? NaN : 100
                            lineColor: page.cpuChartMode === 0 ? Theme.warning : Theme.primary
                            values: hist ? (page.cpuChartMode === 0 ? hist.cpuTemp : hist.cpuPct) : []
                        }

                        SparklineChart {
                            width: chartGrid.cw
                            title: "NVIDIA GPU"
                            modeA: "Suhu"
                            modeB: "Daya"
                            activeMode: page.gpuChartMode
                            onModePicked: (idx) => page.gpuChartMode = idx
                            unit: page.gpuChartMode === 0 ? "°C" : " W"
                            fixedMin: page.gpuChartMode === 0 ? NaN : 0
                            fixedMax: NaN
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
