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

    property var thermalLimit: null

    readonly property var pts: Array.isArray(values) ? values : []
    readonly property var samples: pts.filter(v => typeof v === "number" && isFinite(v))
    readonly property var latestVal: pts.length ? pts[pts.length - 1] : null
    readonly property real minVal: isNaN(fixedMin) ? 0 : fixedMin
    readonly property real maxVal: isNaN(fixedMax)
                                         ? Math.max(10, Math.ceil(dataMax / 10) * 10 || 0)
                                         : fixedMax
    readonly property real dataMin: samples.length ? Math.min(...samples) : NaN
    readonly property real dataMax: samples.length ? Math.max(...samples) : NaN

    onValuesChanged: canvas.requestPaint()
    onLineColorChanged: canvas.requestPaint()
    onMinValChanged: canvas.requestPaint()
    onMaxValChanged: canvas.requestPaint()
    onThermalLimitChanged: canvas.requestPaint()
    onWidthChanged: canvas.requestPaint()

    implicitHeight: Theme.dp(214)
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

        }

        LText {
            width: parent.width
            role: "bodyMedium"
            tabular: true
            color: chart.lineColor
            text: typeof chart.latestVal === "number" ? chart.latestVal.toFixed(1) + chart.unit : "Unavailable"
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

                const lo = chart.minVal;
                const hi = Math.max(lo + 1, chart.maxVal);
                const yFor = value => padTop + h * (1 - (Math.max(lo, Math.min(hi, value)) - lo) / (hi - lo));
                if (typeof chart.thermalLimit === "number") {
                    ctx.strokeStyle = Theme.error;
                    ctx.setLineDash([5, 4]);
                    ctx.beginPath();
                    ctx.moveTo(padX, yFor(chart.thermalLimit));
                    ctx.lineTo(padX + w, yFor(chart.thermalLimit));
                    ctx.stroke();
                    ctx.setLineDash([]);
                }

                const grad = ctx.createLinearGradient(0, padTop, 0, padTop + h);
                grad.addColorStop(0, Theme.alpha(chart.lineColor, 0.28));
                grad.addColorStop(1, Theme.alpha(chart.lineColor, 0));
                const data = chart.pts;
                let segment = [];
                function drawSegment() {
                    if (!segment.length)
                        return;
                    const first = segment[0];
                    const last = segment[segment.length - 1];
                    ctx.beginPath();
                    ctx.moveTo(first.x, first.y);
                    for (let i = 1; i < segment.length; i++)
                        ctx.lineTo(segment[i].x, segment[i].y);
                    ctx.strokeStyle = chart.lineColor;
                    ctx.lineWidth = 2;
                    ctx.stroke();
                    ctx.lineTo(last.x, padTop + h);
                    ctx.lineTo(first.x, padTop + h);
                    ctx.closePath();
                    ctx.fillStyle = grad;
                    ctx.fill();
                    ctx.fillStyle = chart.lineColor;
                    ctx.beginPath();
                    ctx.arc(last.x, last.y, 3, 0, Math.PI * 2);
                    ctx.fill();
                    segment = [];
                }
                for (let i = 0; i < data.length; i++) {
                    if (typeof data[i] === "number")
                        segment.push({ x: padX + (30 - data.length + i) * w / 29, y: yFor(data[i]) });
                    else
                        drawSegment();
                }
                drawSegment();
            }
        }

        LText {
            width: parent.width
            role: "bodyMedium"
            color: Theme.text
            elide: Text.ElideRight
            text: "Scale " + chart.minVal + "–" + chart.maxVal + chart.unit +
                  (typeof chart.thermalLimit === "number" ? " · Temperature limit " + chart.thermalLimit + "°C" :
                   chart.unit === "°C" ? " · Temperature limit unavailable" : "")
        }
    }
}
