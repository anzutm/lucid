import QtQuick
import QtQuick.Controls as Controls
import qs
import qs.lucidui
import "SchedulerNames.js" as SchedulerNames

Rectangle {
    id: card
    property var scheduler: null
    property bool busy: false
    property string changeState: ""
    property string changeDetail: ""
    signal switchRequested(string sched, string mode)

    readonly property string state: scheduler ? scheduler.scxState : "unavailable"
    readonly property string activeName: state === "disabled" ? "EEVDF (bawaan)" :
        state === "enabled" && scheduler ? scheduler.scxOps || scheduler.scxName || "" : ""
    readonly property string activeKey: state === "disabled" ? "default" :
        state === "enabled" && scheduler ? scheduler.scxName || SchedulerNames.key(activeName) : ""
    readonly property bool external: state === "enabled" && scheduler && !scheduler.managed
    readonly property var choices: scheduler && Array.isArray(scheduler.choices) ? scheduler.choices : []
    readonly property var tiles: {
        const keys = ["default"].concat(choices);
        if (activeKey && !keys.includes(activeKey))
            keys.push(activeKey);
        return keys;
    }
    readonly property bool canSwitch: !!(scheduler && scheduler.hasScxctl && Array.isArray(scheduler.choices)
                                         && !external && (state === "enabled" || state === "disabled"))
    readonly property var modeLabels: ({auto: "Otomatis", gaming: "Gim", powersave: "Hemat daya",
                                        lowlatency: "Latensi rendah", server: "Server"})

    implicitHeight: col.implicitHeight + Theme.dp(36)
    radius: Theme.shapeLg
    color: Theme.surfaceLow
    border.width: 1
    border.color: Theme.outline

    Column {
        id: col
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.margins: Theme.dp(18)
        spacing: Theme.dp(10)

        LText { role: "titleMedium"; text: "Pemilih scheduler CPU" }
        Chip {
            kind: "assist"
            icon: "tune"
            text: SchedulerNames.label(card.activeName)
            HoverHandler { id: nameHover }
            Controls.ToolTip.visible: nameHover.hovered && card.state === "enabled" && !!card.activeName
            Controls.ToolTip.text: card.activeName
        }
        LText {
            width: parent.width
            wrapMode: Text.WordWrap
            role: "bodyMedium"
            color: Theme.subtext
            text: card.external ? "Scheduler aktif dijalankan di luar scx_loader. Penggantian dari sini tidak tersedia." :
                  card.canSwitch ? "Perlu kata sandi admin" : "Kendali scheduler tidak tersedia."
        }
        LText {
            visible: !Array.isArray(card.scheduler?.choices)
            role: "bodySmall"
            color: Theme.subtext
            text: "Daftar dari scx_loader tidak tersedia"
        }
        Flow {
            width: parent.width
            spacing: Theme.dp(8)
            Repeater {
                model: card.tiles
                Button {
                    required property string modelData
                    readonly property bool selected: modelData === card.activeKey
                    text: modelData === "default" ? "EEVDF (bawaan)" : SchedulerNames.format(selected ? card.activeName : modelData)
                    icon: selected ? "check_circle" : "swap_horiz"
                    variant: selected ? "tonal" : "outlined"
                    disabled: !selected && (!card.canSwitch || card.busy)
                    activeFocusOnTab: !disabled
                    onClicked: if (!selected && !disabled) card.switchRequested(modelData, "auto")
                    Keys.onReturnPressed: clicked()
                    Keys.onSpacePressed: clicked()
                }
            }
        }
        Flow {
            visible: card.canSwitch && card.state === "enabled" && !!card.scheduler?.modes?.length
            width: parent.width
            spacing: Theme.dp(8)
            Repeater {
                model: card.scheduler?.modes || []
                Chip {
                    required property string modelData
                    kind: "filter"
                    text: card.modeLabels[modelData] || modelData
                    selected: card.scheduler.scxMode === modelData
                    disabled: card.busy
                    activeFocusOnTab: !disabled
                    onClicked: if (!selected && !disabled) card.switchRequested(card.activeKey, modelData)
                    Keys.onReturnPressed: clicked()
                    Keys.onSpacePressed: clicked()
                }
            }
        }
        LText {
            visible: card.changeState !== ""
            width: parent.width
            wrapMode: Text.WordWrap
            role: "bodyMedium"
            color: card.changeState === "failed" ? Theme.error :
                   card.changeState === "success" ? Theme.success : Theme.subtext
            text: card.changeDetail
        }
    }
}
