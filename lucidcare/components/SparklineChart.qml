import QtQuick
import qs
import qs.lucidui

// Smooth live 60-second sparkline chart with translucent gradient fill and min/max stats.
Rectangle {
    id: chart

    property string title: ""
    property string unit: ""
    property var values: []
    property real fixedMin: NaN
    property real fixedMax: NaN
    property color lineColor: Theme.primary
    property string modeA: ""
    property string modeB: ""
    property int activeMode: 0

    signal modePicked(int idx)

    readonly property var pts: Array.isArray(values) ? values : []
    readonly property real latestVal: pts.length > 0 ? Number(pts[pts.length - 1]) : NaN
    readonly property real minVal: {
        if (!isNaN(fixedMin))
            return fixedMin;
        if (pts.length === 0)
            return 0;
        let m = Number(pts[0]);
        for (let i = 1; i < pts.length; i++)
            m = Math.min(m, Number(pts[i]));
        return Math.floor(Math.max(0, m - 5));
    }
    readonly property real maxVal: {
        if (!isNaN(fixedMax))
            return fixedMax;
        if (pts.length === 0)
            return 100;
        let m = Number(pts[0]);
        for (let i = 1; i < pts.length; i++)
            m = Math.max(m, Number(pts[i]));
        return Math.max(chart.minVal + 10, Math.ceil(m + 5));
    }
    readonly property real dataMin: {
        if (pts.length === 0)
            return NaN;
        let m = Number(pts[0]);
        for (let i = 1; i < pts.length; i++)
            m = Math.min(m, Number(pts[i]));
        return m;
    }
    readonly property real dataMax: {
        if (pts.length === 0)
            return NaN;
        let m = Number(pts[0]);
        for (let i = 1; i < pts.length; i++)
            m = Math.max(m, Number(pts[i]));
        return m;
    }

    onValuesChanged: canvas.requestPaint()
    onLineColorChanged: canvas.requestPaint()
    onWidthChanged: canvas.requestPaint()

    implicitHeight: Theme.dp(174)
    radius: Theme.shapeMd
    color: Theme.surfaceContainer

    Column {
        anchors.fill: parent
        anchors.margins: Theme.dp(14)
        spacing: Theme.dp(8)

        // Header row: title + mode switcher pills + current readout
        Item {
            width: parent.width
            height: Theme.dp(26)

            Row {
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                spacing: Theme.dp(8)

                LText {
                    anchors.verticalCenter: parent.verticalCenter
                    role: "titleSmall"
                    weight: 620
                    text: chart.title
                }

                // Optional compact 2-mode pill switcher
                Rectangle {
                    visible: chart.modeA !== "" && chart.modeB !== ""
                    anchors.verticalCenter: parent.verticalCenter
                    height: Theme.dp(22)
                    width: modeRow.implicitWidth + Theme.dp(6)
                    radius: Theme.pill(height)
                    color: Theme.surfaceHighest

                    Row {
                        id: modeRow

                        anchors.centerIn: parent
                        spacing: Theme.dp(2)

                        Repeater {
                            model: [chart.modeA, chart.modeB]

                            Rectangle {
                                required property var modelData
                                required property int index

                                height: Theme.dp(18)
                                width: mLbl.implicitWidth + Theme.dp(10)
                                radius: Theme.pill(height)
                                color: chart.activeMode === index ? Theme.primary : "transparent"

                                LText {
                                    id: mLbl

                                    anchors.centerIn: parent
                                    role: "labelSmall"
                                    weight: 600
                                    color: chart.activeMode === index ? Theme.fgPrimary : Theme.subtext
                                    text: modelData
                                }

                                MouseArea {
                                    anchors.fill: parent
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: chart.modePicked(index)
                                }
                            }
                        }
                    }
                }
            }

            LText {
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                role: "titleMedium"
                weight: 700
                tabular: true
                color: chart.lineColor
                text: isNaN(chart.latestVal) ? "—" : (chart.latestVal.toFixed(1) + chart.unit)
            }
        }

        // Smooth Canvas sparkline
        Canvas {
            id: canvas

            width: parent.width
            height: Theme.dp(92)
            antialiasing: true
            renderStrategy: Canvas.Cooperative

            onPaint: {
                const ctx = getContext("2d");
                ctx.clearRect(0, 0, width, height);

                const padTop = 8;
                const padBot = 6;
                const padX = 4;
                const w = Math.max(1, width - padX * 2);
                const h = Math.max(1, height - padTop - padBot);

                // Subtle horizontal guide lines
                ctx.save();
                ctx.strokeStyle = Qt.rgba(Theme.subtext.r, Theme.subtext.g, Theme.subtext.b, 0.14);
                ctx.lineWidth = 1;
                for (let g = 0; g <= 2; g++) {
                    const gy = Math.round(padTop + (h * g) / 2) + 0.5;
                    ctx.beginPath();
                    ctx.moveTo(padX, gy);
                    ctx.lineTo(padX + w, gy);
                    ctx.stroke();
                }
                ctx.restore();

                const data = chart.pts;
                if (!data || data.length === 0)
                    return;

                const lo = chart.minVal;
                const hi = Math.max(lo + 1, chart.maxVal);
                const n = data.length;
                const maxSlots = 30;
                const stepX = w / Math.max(1, maxSlots - 1);
                const startSlot = maxSlots - n;

                const coords = [];
                for (let i = 0; i < n; i++) {
                    const v = Math.max(lo, Math.min(hi, Number(data[i])));
                    const x = padX + (startSlot + i) * stepX;
                    const y = padTop + h * (1.0 - (v - lo) / (hi - lo));
                    coords.push({ x: x, y: y });
                }

                // Single-point fallback
                if (coords.length === 1) {
                    ctx.fillStyle = chart.lineColor;
                    ctx.beginPath();
                    ctx.arc(coords[0].x, coords[0].y, 3.5, 0, Math.PI * 2);
                    ctx.fill();
                    return;
                }

                // Build smooth path via midpoint quadratic curves
                ctx.save();
                ctx.beginPath();
                ctx.moveTo(coords[0].x, coords[0].y);
                for (let i = 1; i < coords.length - 1; i++) {
                    const mx = (coords[i].x + coords[i + 1].x) / 2;
                    const my = (coords[i].y + coords[i + 1].y) / 2;
                    ctx.quadraticCurveTo(coords[i].x, coords[i].y, mx, my);
                }
                const last = coords[coords.length - 1];
                ctx.lineTo(last.x, last.y);

                // Stroke curve
                ctx.strokeStyle = chart.lineColor;
                ctx.lineWidth = 2.4;
                ctx.lineCap = "round";
                ctx.lineJoin = "round";
                ctx.stroke();

                // Translucent vertical gradient fill under curve
                ctx.lineTo(last.x, padTop + h);
                ctx.lineTo(coords[0].x, padTop + h);
                ctx.closePath();
                const grad = ctx.createLinearGradient(0, padTop, 0, padTop + h);
                grad.addColorStop(0.0, Qt.rgba(chart.lineColor.r, chart.lineColor.g, chart.lineColor.b, 0.28));
                grad.addColorStop(1.0, Qt.rgba(chart.lineColor.r, chart.lineColor.g, chart.lineColor.b, 0.0));
                ctx.fillStyle = grad;
                ctx.fill();

                // Glowing live endpoint dot
                ctx.fillStyle = Qt.rgba(chart.lineColor.r, chart.lineColor.g, chart.lineColor.b, 0.28);
                ctx.beginPath();
                ctx.arc(last.x, last.y, 6, 0, Math.PI * 2);
                ctx.fill();

                ctx.fillStyle = chart.lineColor;
                ctx.beginPath();
                ctx.arc(last.x, last.y, 3.2, 0, Math.PI * 2);
                ctx.fill();
                ctx.restore();
            }
        }

        // Footer min / max / window span
        Item {
            width: parent.width
            height: Theme.dp(16)

            LText {
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                role: "labelSmall"
                tabular: true
                color: Theme.subtext
                text: !isNaN(chart.dataMin)
                      ? ("Min " + chart.dataMin.toFixed(1) + chart.unit + "  •  Max " + chart.dataMax.toFixed(1) + chart.unit)
                      : "Mengumpulkan sampel..."
            }

            LText {
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                role: "labelSmall"
                tabular: true
                color: Theme.subtext
                text: (chart.pts.length * 2) + " dtk / 60 dtk"
            }
        }
    }
}
