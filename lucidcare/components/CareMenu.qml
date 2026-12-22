import QtQuick
import qs
import qs.lucidui

Item {
    id: menu
    property var options: []
    property int currentIndex: 0
    property real menuX: 0
    property real menuY: 0
    property bool opened: false
    signal picked(string key)
    visible: opened
    z: 400
    anchors.fill: parent
    focus: opened

    function showAt(anchor, choices) {
        options = choices;
        currentIndex = Math.max(0, choices.findIndex(it => it.selected));
        const p = anchor.mapToItem(menu, 0, anchor.height);
        menuX = Math.max(Theme.dp(8), Math.min(menu.width - Theme.dp(210), p.x + anchor.width - Theme.dp(202)));
        menuY = Math.max(Theme.dp(8), Math.min(menu.height - choices.length * Theme.dp(38) - Theme.dp(16), p.y));
        opened = true;
        forceActiveFocus();
    }
    function choose() {
        if (options[currentIndex]) picked(options[currentIndex].key);
        opened = false;
    }
    Keys.onEscapePressed: opened = false
    Keys.onUpPressed: currentIndex = (currentIndex + options.length - 1) % Math.max(1, options.length)
    Keys.onDownPressed: currentIndex = (currentIndex + 1) % Math.max(1, options.length)
    Keys.onReturnPressed: choose()
    Keys.onEnterPressed: choose()
    Keys.onSpacePressed: choose()

    MouseArea { anchors.fill: parent; onClicked: menu.opened = false }
    Rectangle {
        x: menu.menuX
        y: menu.menuY
        width: Theme.dp(202)
        height: choices.implicitHeight + Theme.dp(8)
        radius: Theme.shapeMd
        color: Theme.surfaceHigh
        border.width: 1
        border.color: Theme.outline
        Column {
            id: choices
            anchors.fill: parent
            anchors.margins: Theme.dp(4)
            Repeater {
                model: menu.options
                Rectangle {
                    required property var modelData
                    required property int index
                    width: choices.width
                    height: Theme.dp(38)
                    radius: Theme.shapeSm
                    color: index === menu.currentIndex ? Theme.secondaryContainer : "transparent"
                    LText {
                        anchors.left: parent.left
                        anchors.leftMargin: Theme.dp(12)
                        anchors.verticalCenter: parent.verticalCenter
                        role: "bodyMedium"
                        text: modelData.label
                        color: modelData.danger ? Theme.error : Theme.text
                    }
                    Icon {
                        anchors.right: parent.right
                        anchors.rightMargin: Theme.dp(10)
                        anchors.verticalCenter: parent.verticalCenter
                        visible: !!modelData.selected
                        name: "check"
                        size: Theme.dp(17)
                        color: Theme.primary
                    }
                    MouseArea {
                        anchors.fill: parent
                        hoverEnabled: true
                        onEntered: menu.currentIndex = index
                        onClicked: { menu.currentIndex = index; menu.choose(); }
                    }
                }
            }
        }
    }
}
