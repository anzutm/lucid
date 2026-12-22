import QtQuick
import Quickshell
import Quickshell.Wayland
import qs
import qs.lucidlumen
import qs.lucidui
import "pages"

// Main LucidCare window matching Lucid's Material 3 Expressive glass shell design.
FloatingWindow {
    id: win

    component PageSlide: NumberAnimation {
        duration: Theme.durMedium
        easing.type: Easing.Bezier
        easing.bezierCurve: Theme.easeEmphasizedDecel
    }

    required property var app
    property string startPage: "overview"
    property string page: validPage(win.startPage)

    readonly property var pageOrder: ["overview", "btrfs", "system", "cleaner", "apps"]
    readonly property int pageIndex: Math.max(0, pageOrder.indexOf(win.page))
    readonly property Item host: root

    property int fromIndex: -1
    property int _shownIndex: -1

    function validPage(key) {
        return pageOrder.indexOf(key) >= 0 ? key : "overview";
    }

    function slotX(i) {
        return i === win.pageIndex ? 0 : (i < win.pageIndex ? -pane.width : pane.width);
    }

    function go(key) {
        const next = validPage(key);
        if (win.page !== next)
            win.page = next;
    }

    function present(key) {
        if (key && pageOrder.indexOf(key) >= 0)
            win.go(key);

        const list = ToplevelManager.toplevels.values;
        for (let i = 0; i < list.length; i++) {
            if (list[i].appId === "lucid.care") {
                list[i].activate();
                break;
            }
        }
    }

    function toast(message) {
        snack.show(message, "", null);
    }

    onPageIndexChanged: {
        win.fromIndex = win._shownIndex;
        win._shownIndex = win.pageIndex;
    }
    Component.onCompleted: win._shownIndex = win.pageIndex

    title: "LucidCare"
    visible: true
    // Stay 1 step below full alpha so Hyprland blurs the translucent window surface.
    color: Theme.alpha(Theme.bg, Math.min(Theme.bg.a, 254 / 255))
    implicitWidth: Theme.dp(1060)
    implicitHeight: Theme.dp(720)
    minimumSize.width: Theme.dp(720)
    minimumSize.height: Theme.dp(500)
    onClosed: win.app.closeWindow()

    Item {
        id: root

        anchors.fill: parent
        focus: true
        Keys.onPressed: (e) => {
            const ctrl = (e.modifiers & Qt.ControlModifier) !== 0;
            if (ctrl && (e.key === Qt.Key_W || e.key === Qt.Key_Q)) {
                win.app.closeWindow();
                e.accepted = true;
            } else if (ctrl && e.key === Qt.Key_1) {
                win.go("overview");
                e.accepted = true;
            } else if (ctrl && e.key === Qt.Key_2) {
                win.go("btrfs");
                e.accepted = true;
            } else if (ctrl && e.key === Qt.Key_3) {
                win.go("system");
                e.accepted = true;
            } else if (ctrl && e.key === Qt.Key_4) {
                win.go("cleaner");
                e.accepted = true;
            } else if (ctrl && e.key === Qt.Key_5) {
                win.go("apps");
                e.accepted = true;
            } else if (ctrl && e.key === Qt.Key_Tab) {
                const dir = (e.modifiers & Qt.ShiftModifier) !== 0 ? -1 : 1;
                const nextIdx = (win.pageIndex + dir + win.pageOrder.length) % win.pageOrder.length;
                win.go(win.pageOrder[nextIdx]);
                e.accepted = true;
            } else if ((ctrl && e.key === Qt.Key_R) || e.key === Qt.Key_F5) {
                win.app.refreshRequested(win.page);
                if (win.page !== "apps") win.toast("Menyegarkan tab " + win.page + "...");
                e.accepted = true;
            }
        }

        // ---- Header
        Item {
            id: head

            anchors.top: parent.top
            anchors.left: parent.left
            anchors.right: parent.right
            height: Theme.dp(76)

            // Left: App emblem & title
            Row {
                id: brand

                anchors.left: parent.left
                anchors.leftMargin: Theme.dp(20)
                anchors.verticalCenter: parent.verticalCenter
                spacing: Theme.dp(12)

                Rectangle {
                    anchors.verticalCenter: parent.verticalCenter
                    width: Theme.dp(38)
                    height: Theme.dp(38)
                    radius: Theme.rad(12)
                    color: Theme.primaryContainer

                    Icon {
                        anchors.centerIn: parent
                        name: "monitor_heart"
                        size: Theme.dp(22)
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
                        text: "LucidCare"
                    }

                    LText {
                        role: "labelSmall"
                        color: Theme.subtext
                        text: win.app.hostName
                              ? (win.app.hostName + " • " + win.app.kernelVersion)
                              : "CachyOS Maintenance"
                    }
                }
            }

            // Center navigation
            Tabs {
                id: navTabs

                anchors.centerIn: parent
                width: Math.min(Theme.dp(590), Math.max(Theme.dp(340), head.width - brand.width - actions.width - Theme.dp(44)))
                inline: true
                options: [
                    { key: "overview", label: "Ringkasan", icon: "monitor_heart" },
                    { key: "btrfs", label: "Btrfs", icon: "hard_drive" },
                    { key: "system", label: "Sistem", icon: "shield" },
                    { key: "cleaner", label: "Pembersih", icon: "delete_sweep" },
                    { key: "apps", label: "Apps", icon: "apps" }
                ]
                current: win.page
                onPicked: (key) => win.go(key)
            }

            // Right: daemon status + refresh
            Row {
                id: actions

                anchors.right: parent.right
                anchors.rightMargin: Theme.dp(20)
                anchors.verticalCenter: parent.verticalCenter
                spacing: Theme.dp(8)

                Chip {
                    anchors.verticalCenter: parent.verticalCenter
                    kind: "assist"
                    selected: win.app.ready
                    icon: win.app.ready ? "check_circle" : "sync"
                    text: win.app.ready ? "Daemon aktif" : "Menghubungkan"
                    onClicked: {
                        win.app.call("ping", {}, (res) => {
                            if (res && res.ok)
                                win.toast("cared.py merespons (PID " + win.app.daemonPid + ")");
                            else
                                win.toast("Daemon belum siap");
                        });
                    }
                }

                IconButton {
                    anchors.verticalCenter: parent.verticalCenter
                    variant: "tonal"
                    size: "s"
                    icon: "refresh"
                    tooltip: "Segarkan (F5)"
                    onClicked: {
                        win.app.refreshRequested(win.page);
                        if (win.page !== "apps") win.toast("Menyegarkan " + win.page + "...");
                    }
                }
            }
        }

        // ---- Sunken page container
        Rectangle {
            id: pane

            anchors.top: head.bottom
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            anchors.leftMargin: Theme.dp(12)
            anchors.rightMargin: Theme.dp(12)
            anchors.bottomMargin: Theme.dp(12)
            color: Theme.withBlur(Theme.bgSunken)
            radius: Theme.shapeXl
            clip: true

            OverviewPage {
                x: win.slotX(0)
                visible: win.pageIndex === 0 || win.fromIndex === 0
                width: pane.width
                height: pane.height
                app: win.app
                win: win
                shown: win.page === "overview"

                Behavior on x { PageSlide {} }
            }

            BtrfsPage {
                x: win.slotX(1)
                visible: win.pageIndex === 1 || win.fromIndex === 1
                width: pane.width
                height: pane.height
                app: win.app
                win: win
                shown: win.page === "btrfs"

                Behavior on x { PageSlide {} }
            }

            SystemPage {
                x: win.slotX(2)
                visible: win.pageIndex === 2 || win.fromIndex === 2
                width: pane.width
                height: pane.height
                app: win.app
                win: win
                shown: win.page === "system"

                Behavior on x { PageSlide {} }
            }

            CleanerPage {
                x: win.slotX(3)
                visible: win.pageIndex === 3 || win.fromIndex === 3
                width: pane.width
                height: pane.height
                app: win.app
                win: win
                shown: win.page === "cleaner"

                Behavior on x { PageSlide {} }
            }

            AppsPage {
                x: win.slotX(4)
                visible: win.pageIndex === 4 || win.fromIndex === 4
                width: pane.width
                height: pane.height
                app: win.app
                win: win
                shown: win.page === "apps"

                Behavior on x { PageSlide {} }
            }
        }

        Snackbar {
            id: snack

            z: 350
        }
    }
}
