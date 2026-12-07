import QtQuick
import Quickshell.Io
import qs

Item {
    id: page

    property string openId: ""
    property string expanded: ""
    readonly property var current: page.openId !== "" ? KdeConnect.device(page.openId) : null
    readonly property bool detailed: page.current !== null && page.current.reachable && page.current.paired
    readonly property var asking: KdeConnect.devices.filter((d) => {
        return d.pairRequestedByPeer;
    })
    readonly property var nearby: KdeConnect.nearby.filter((d) => {
        return !d.pairRequestedByPeer;
    })

    // a device dropping off the network takes its panel with it. deferred,
    // because `detailed` is derived from `openId` and writing it back inside
    // the handler is a binding loop
    function closeDetail() {
        if (!page.detailed)
            page.openId = "";

    }

    implicitWidth: parent ? parent.width : Theme.dp(700)
    implicitHeight: page.detailed ? detailView.implicitHeight : listView.implicitHeight
    enabled: Prefs.kdeConnectEnabled
    opacity: page.enabled ? 1 : 0.38
    onDetailedChanged: {
        if (!page.detailed)
            Qt.callLater(page.closeDetail);

    }

    Column {
        id: listView

        width: parent.width
        spacing: Theme.dp(26)
        visible: !page.detailed
        opacity: page.detailed ? 0 : 1

        SettingCard {
            title: I18n.tr("THIS MACHINE")

            SettingRow {
                title: I18n.tr("Status")
                description: KdeConnect.installed ? I18n.tr("Links this machine to a phone or tablet on the same network: files both ways, a shared clipboard, its notifications here, and a remote for whatever it is playing. %1.", KdeConnect.summary) : I18n.tr("KDE Connect is not installed. Install the kdeconnect package and this page comes to life.")
                enabled: KdeConnect.installed
                disabledReason: I18n.tr("KDE Connect is not installed. Install the kdeconnect package and this page comes to life.")
                warning: KdeConnect.lastError
            }

            SettingRow {
                title: I18n.tr("Name your phone sees")
                visible: KdeConnect.active
                enabled: KdeConnect.running
                description: KdeConnect.selfId !== "" ? I18n.tr("This machine's KDE Connect ID is %1.", KdeConnect.selfId) : I18n.tr("Waiting for the KDE Connect daemon…")

                M3TextField {
                    width: Theme.dp(260)
                    enabled: KdeConnect.running
                    placeholder: I18n.tr("archlinux")
                    text: KdeConnect.selfName
                    onAccepted: (v) => {
                        if (v.trim() !== "")
                            KdeConnect.setName(v.trim());

                    }
                }

            }

            SettingRow {
                title: I18n.tr("Connect over")
                visible: KdeConnect.active && KdeConnect.backends.length > 0
                enabled: KdeConnect.running
                description: I18n.tr("The network is the fast path. Bluetooth is a fallback for when the two are not on the same Wi-Fi.")
                stacked: true
                showDivider: false

                Flow {
                    width: parent.width
                    spacing: Theme.dp(16)

                    Repeater {
                        model: KdeConnect.backends

                        CheckLine {
                            required property var modelData

                            label: modelData.name === "LAN" ? I18n.tr("This network") : modelData.name
                            checked: modelData.enabled
                            onToggled: KdeConnect.setBackend(modelData.name, !modelData.enabled)
                        }

                    }

                }

            }

        }

        SettingCard {
            title: I18n.tr("FILES")
            visible: KdeConnect.active

            SettingRow {
                title: I18n.tr("Where files arrive")
                enabled: KdeConnect.running
                description: {
                    if (KdeConnect.pairedCount === 0)
                        return I18n.tr("%1 — pair a device to choose a different folder.", KdeConnect.prettyPath(KdeConnect.sharedDest));

                    if (KdeConnect.mixedDest)
                        return I18n.tr("Different folder per device. Change it here for all paired devices, or pick a device below.");

                    return KdeConnect.prettyPath(KdeConnect.sharedDest);
                }

                Row {
                    spacing: Theme.dp(8)

                    M3Button {
                        variant: "text"
                        visible: KdeConnect.hasCustomDest
                        enabled: KdeConnect.running
                        text: I18n.tr("Reset")
                        onClicked: KdeConnect.setDest("", "")
                    }

                    M3Button {
                        variant: "text"
                        visible: !KdeConnect.mixedDest
                        enabled: KdeConnect.running && KdeConnect.sharedDest !== ""
                        text: I18n.tr("Open")
                        onClicked: KdeConnect.openDest(KdeConnect.paired.length > 0 ? KdeConnect.paired[0].id : "")
                    }

                    M3Button {
                        text: folderPicker.running ? I18n.tr("Choosing…") : I18n.tr("Change…")
                        enabled: KdeConnect.running && KdeConnect.pairedCount > 0 && !folderPicker.running
                        onClicked: {
                            folderPicker.command = ["python3", Qt.resolvedUrl("pickfile.py").toString().replace("file://", ""), "--directory", "--title", I18n.tr("Save received files to"), "--file", KdeConnect.sharedDest];
                            folderPicker.running = true;
                        }
                    }

                }

            }

            SettingRow {
                title: I18n.tr("Drop tab in the clock")
                resetKey: "kdeConnectClockDrop"
                description: I18n.tr("Drag files, links or text onto the clock pill to send them to your phone, and watch active transfers in the bar.")
                showDivider: false

                M3Switch {
                    checked: Prefs.kdeConnectClockDrop
                    onToggled: (v) => {
                        Prefs.kdeConnectClockDrop = v;
                    }
                }

            }

        }

        SettingCard {
            title: I18n.tr("DEVICES")
            visible: KdeConnect.active

            SettingRow {
                title: I18n.tr("Your devices")
                enabled: KdeConnect.running
                description: KdeConnect.running ? I18n.tr("Open KDE Connect on the phone and it turns up here. Pick a connected one to open it.") : I18n.tr("The KDE Connect daemon is not answering. It normally starts itself the moment something asks for it.")
                stacked: true
                showDivider: KdeConnect.devices.length > 0

                M3Button {
                    variant: "tonal"
                    enabled: KdeConnect.running
                    text: I18n.tr("Look again")
                    onClicked: KdeConnect.rescan()
                }

            }

            Column {
                width: parent.width
                topPadding: Theme.dp(4)
                bottomPadding: Theme.dp(8)
                spacing: Theme.dp(2)

                GroupLabel {
                    text: I18n.tr("Wants to pair")
                    visible: page.asking.length > 0
                }

                Repeater {
                    model: page.asking

                    KdeDeviceRow {
                        expanded: true
                    }

                }

                GroupLabel {
                    text: I18n.tr("Connected")
                    visible: KdeConnect.reachable.length > 0
                }

                Repeater {
                    model: KdeConnect.reachable

                    KdeDeviceRow {
                        expanded: page.expanded === modelData.id
                        onOpened: page.openId = modelData.id
                        onExpandRequested: page.expanded = expanded ? "" : modelData.id
                    }

                }

                GroupLabel {
                    text: I18n.tr("Paired, offline")
                    visible: KdeConnect.offline.length > 0
                }

                Repeater {
                    model: KdeConnect.offline

                    KdeDeviceRow {
                        expanded: page.expanded === modelData.id
                        onExpandRequested: page.expanded = expanded ? "" : modelData.id
                    }

                }

                GroupLabel {
                    text: I18n.tr("Nearby")
                    visible: page.nearby.length > 0
                }

                Repeater {
                    model: page.nearby

                    KdeDeviceRow {
                        expanded: page.expanded === modelData.id
                        onExpandRequested: page.expanded = expanded ? "" : modelData.id
                    }

                }

                Text {
                    width: parent.width
                    visible: KdeConnect.running && KdeConnect.devices.length === 0
                    horizontalAlignment: Text.AlignHCenter
                    topPadding: Theme.dp(18)
                    bottomPadding: Theme.dp(18)
                    text: I18n.tr("No devices yet. Install KDE Connect on your phone, open it, and it will appear here.")
                    color: Theme.subtext
                    font.family: Theme.fontFamily
                    font.pixelSize: Theme.fontBody
                    font.variableAxes: Theme.axes(Theme.fontBody, 420, 0)
                }

            }

        }

        Behavior on opacity {
            NumberAnimation {
                duration: Theme.durShort
            }

        }

    }

    KdeDetail {
        id: detailView

        width: parent.width
        visible: page.detailed
        opacity: page.detailed ? 1 : 0
        dev: page.current !== null ? page.current : ({
            "id": "",
            "name": "",
            "type": "",
            "links": [],
            "loaded": [],
            "supported": [],
            "key": ""
        })
        onBack: page.openId = ""

        Behavior on opacity {
            NumberAnimation {
                duration: Theme.durShort
            }

        }

    }

    Process {
        id: folderPicker

        stdout: StdioCollector {
            onStreamFinished: {
                const dir = this.text.trim();
                if (dir === "")
                    return ;

                KdeConnect.setDest("", dir === KdeConnect.defaultDest ? "" : dir);
            }
        }

    }

    Behavior on opacity {
        NumberAnimation {
            duration: Theme.durShort
        }

    }

    component GroupLabel: Text {
        color: Theme.subtext
        font.family: Theme.fontFamily
        font.pixelSize: Theme.fontTitleSm
        font.variableAxes: Theme.axes(Theme.fontTitleSm, 600, 0)
        font.weight: Font.DemiBold
        font.letterSpacing: 0.1
        leftPadding: Theme.dp(22)
        topPadding: Theme.dp(14)
        bottomPadding: Theme.dp(6)
    }

}
