import QtQuick
import QtQuick.Controls as Controls
import qs
import qs.lucidui
import "BtrfsSnapshots.js" as Snapshots

Rectangle {
    id: row
    required property var members
    property bool busy: false
    property bool expanded: false
    property var unlocked: ({})
    readonly property bool paired: members.length === 2
    readonly property var first: members[0]
    readonly property var latest: members[members.length - 1]
    readonly property string numbers: members.map(s => "#" + s.number).join(" / ")
    readonly property bool locked: members.some(s => s.important && !unlocked[s.number])

    signal menuRequested(Item anchor, var members)
    signal deleteRequested(var members)

    implicitHeight: content.implicitHeight + Theme.dp(20)
    radius: Theme.shapeMd
    color: Theme.surfaceContainer

    Column {
        id: content
        width: parent.width - Theme.dp(24)
        x: Theme.dp(12)
        y: Theme.dp(10)
        spacing: Theme.dp(8)

        Item {
            width: parent.width
            height: Math.max(summary.implicitHeight, actions.implicitHeight)

            Column {
                id: summary
                anchors.left: parent.left
                anchors.right: actions.left
                anchors.rightMargin: Theme.dp(10)
                spacing: Theme.dp(3)
                LText {
                    width: parent.width
                    elide: Text.ElideRight
                    role: "bodyMedium"
                    weight: 620
                    text: Snapshots.title(row.first.description)
                }
                LText {
                    width: parent.width
                    elide: Text.ElideRight
                    role: "bodySmall"
                    color: Theme.subtext
                    text: row.numbers + " · " + Snapshots.relativeDate(row.latest.date, new Date()) +
                          (row.members.some(s => s.important) ? (row.locked ? " · Penting · Terkunci" : " · Penting · Kunci terbuka") : "")
                    HoverHandler { id: dateHover }
                    Controls.ToolTip.visible: dateHover.hovered
                    Controls.ToolTip.text: row.members.map(s => "#" + s.number + " · " + (s.date || "Tanggal tidak tersedia")).join("\n")
                }
            }

            Row {
                id: actions
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                spacing: Theme.dp(4)
                IconButton {
                    icon: row.expanded ? "expand_less" : "expand_more"
                    size: "s"
                    tooltip: row.expanded ? "Lipat rincian" : "Buka rincian"
                    activeFocusOnTab: true
                    onClicked: row.expanded = !row.expanded
                    Keys.onReturnPressed: clicked()
                    Keys.onSpacePressed: clicked()
                }
                IconButton {
                    id: more
                    icon: "more_vert"
                    size: "s"
                    tooltip: "Opsi snapshot " + row.numbers
                    activeFocusOnTab: true
                    onClicked: row.menuRequested(more, row.members)
                    Keys.onReturnPressed: clicked()
                    Keys.onSpacePressed: clicked()
                }
            }
        }

        Column {
            visible: row.expanded
            width: parent.width
            spacing: Theme.dp(8)
            Repeater {
                model: row.expanded ? row.members : []
                delegate: Column {
                    required property var modelData
                    readonly property bool protectedSnap: modelData.active || modelData.default
                    width: parent.width
                    spacing: Theme.dp(4)
                    Divider { width: parent.width }
                    LText {
                        width: parent.width
                        role: "labelLarge"
                        text: "#" + modelData.number +
                              (modelData.type === "pre" ? " · Sebelum" : modelData.type === "post" ? " · Sesudah" : "") +
                              (modelData.important ? " · Penting" : "") +
                              (parent.protectedSnap ? " · Aktif atau bawaan" : "")
                    }
                    LText {
                        width: parent.width
                        role: "bodySmall"
                        color: Theme.subtext
                        text: Snapshots.relativeDate(modelData.date, new Date())
                        HoverHandler { id: fullDateHover }
                        Controls.ToolTip.visible: fullDateHover.hovered
                        Controls.ToolTip.text: modelData.date || "Tanggal tidak tersedia"
                    }
                    Controls.TextArea {
                        width: parent.width
                        readOnly: true
                        selectByMouse: true
                        padding: 0
                        wrapMode: TextEdit.Wrap
                        textFormat: TextEdit.PlainText
                        text: modelData.description || "(tanpa deskripsi)"
                        color: Theme.text
                        font: detailFont.font
                        background: null
                    }
                    LText { id: detailFont; role: "bodyMedium"; visible: false }
                    Button {
                        text: "Hapus #" + modelData.number
                        icon: "delete"
                        size: "xs"
                        variant: "outlined"
                        danger: true
                        disabled: row.busy || parent.protectedSnap || (modelData.important && !row.unlocked[modelData.number])
                        activeFocusOnTab: !disabled
                        onClicked: row.deleteRequested([modelData])
                        Keys.onReturnPressed: clicked()
                        Keys.onSpacePressed: clicked()
                    }
                }
            }
        }
    }
}
