import QtQuick
import Quickshell
import qs
import qs.lucidui

// Minimalist Dynamic Island-inspired Drop stage inside Lucid's clock popup.
// Zero harsh borders, soft tonal layering, tactile breathing rings, and 1-tap actions.
Item {
    id: page

    property var host: null
    property string selectedId: ""
    property string statusMsg: ""
    property bool statusError: false
    property bool sentPulse: false
    readonly property bool dragging: pageDropArea.containsDrag || stageDropArea.containsDrag

    readonly property var reachable: KdeConnect.reachable || []
    readonly property var offline: KdeConnect.offline || []
    readonly property var paired: KdeConnect.paired || []
    readonly property var activeJob: KdeConnect.activeJob

    function fmtBytes(b) {
        if (!b || b <= 0)
            return "0 B";
        const gib = b / (1024 * 1024 * 1024);
        if (gib >= 1.0)
            return gib.toFixed(2) + " GiB";
        const mib = b / (1024 * 1024);
        if (mib >= 1.0)
            return mib.toFixed(1) + " MiB";
        const kib = b / 1024;
        if (kib >= 1.0)
            return kib.toFixed(0) + " KiB";
        return b + " B";
    }

    function fmtSpeed(bps) {
        if (!bps || bps <= 0)
            return "";
        const mb = bps / (1024 * 1024);
        if (mb >= 1.0)
            return mb.toFixed(1) + " MB/s";
        return Math.round(bps / 1024) + " KB/s";
    }

    readonly property var dev: {
        if (page.selectedId) {
            const found = KdeConnect.device(page.selectedId);
            if (found)
                return found;
        }
        if (page.reachable.length > 0)
            return page.reachable[0];
        if (page.offline.length > 0)
            return page.offline[0];
        return null;
    }

    readonly property bool online: !!(page.dev && page.dev.paired && page.dev.reachable)
    readonly property bool canShare: page.online && KdeConnect.pluginOn(page.dev, "kdeconnect_share")
    readonly property bool canBrowse: page.online && KdeConnect.pluginOn(page.dev, "kdeconnect_sftp")
    readonly property bool canRing: page.online && KdeConnect.pluginOn(page.dev, "kdeconnect_findmyphone")
    readonly property bool canClipboard: page.online && KdeConnect.pluginOn(page.dev, "kdeconnect_clipboard")
    readonly property string devGlyph: page.dev && page.dev.type === "tablet" ? "tablet_android" : "smartphone"
    readonly property int batCharge: (page.dev && page.dev.battery && page.dev.battery.charge !== undefined)
                                     ? page.dev.battery.charge
                                     : -1
    readonly property bool batCharging: !!(page.dev && page.dev.battery && page.dev.battery.charging)
    readonly property string destPath: KdeConnect.prettyPath(KdeConnect.deviceDest(page.dev))

    function nextDevice() {
        if (page.paired.length <= 1 || !page.dev)
            return;
        const at = page.paired.findIndex((d) => {
            return d.id === page.dev.id;
        });
        page.selectedId = page.paired[(at + 1) % page.paired.length].id;
    }

    function openPhoneSettings(anchor) {
        Prefs.settingsRequested(anchor ? ("kdeconnect#" + anchor) : "kdeconnect");
        if (page.host)
            page.host.expanded = false;
    }

    function flash(msg, isErr) {
        page.statusMsg = msg;
        page.statusError = !!isErr;
        page.sentPulse = !isErr;
        flashTimer.restart();
    }

    function sendTextInput() {
        const txt = quickInput.text.trim();
        if (!txt)
            return;
        if (!page.online) {
            page.flash(I18n.tr("No device connected"), true);
            return;
        }
        if (!page.canShare) {
            page.flash(I18n.tr("File sharing is turned off for this device"), true);
            return;
        }
        if (/^https?:\/\/\S+$/i.test(txt)) {
            KdeConnect.shareUrl(page.dev.id, txt);
            page.flash(I18n.tr("Link sent"), false);
        } else {
            KdeConnect.shareText(page.dev.id, txt);
            page.flash(I18n.tr("Text sent"), false);
        }
        quickInput.text = "";
    }

    function handleDrop(drop) {
        if (!page.online) {
            page.flash(I18n.tr("No device connected"), true);
            return false;
        }
        if (!page.canShare) {
            page.flash(I18n.tr("File sharing is turned off for this device"), true);
            return false;
        }
        if (drop.hasUrls && drop.urls.length > 0) {
            const uris = [];
            for (let i = 0; i < drop.urls.length; i++)
                uris.push(String(drop.urls[i]));
            KdeConnect.shareFiles(page.dev.id, uris);
            page.flash(uris.length === 1 ? I18n.tr("Sent 1 file") : I18n.tr("Sent %1 files", uris.length), false);
            return true;
        }
        if (drop.hasText && drop.text.trim().length > 0) {
            const txt = drop.text.trim();
            if (/^https?:\/\/\S+$/i.test(txt)) {
                KdeConnect.shareUrl(page.dev.id, txt);
                page.flash(I18n.tr("Link sent"), false);
            } else {
                KdeConnect.shareText(page.dev.id, txt);
                page.flash(I18n.tr("Text sent"), false);
            }
            return true;
        }
        return false;
    }

    implicitHeight: Theme.dp(404)

    Timer {
        id: flashTimer

        interval: 2800
        onTriggered: {
            page.statusMsg = "";
            page.statusError = false;
            page.sentPulse = false;
        }
    }

    Connections {
        target: KdeConnect

        function onLastSentAtChanged() {
            if (KdeConnect.lastSent > 0 && page.dev) {
                page.flash(
                    KdeConnect.lastSent === 1
                        ? I18n.tr("Sent 1 file to %1", page.dev.name)
                        : I18n.tr("Sent %1 files to %2", KdeConnect.lastSent, page.dev.name),
                    false
                );
            }
        }

        function onLastErrorChanged() {
            if (KdeConnect.lastError)
                page.flash(KdeConnect.lastError, true);
        }

        function onJobFinished(fileName, errorCode, errorMessage) {
            if (errorCode === 0)
                page.flash(fileName ? I18n.tr("Done · %1", fileName) : I18n.tr("Transfer complete"), false);
            else if (errorMessage)
                page.flash(errorMessage, true);
            else
                page.flash(I18n.tr("Transfer cancelled"), true);
        }
    }

    // Full-tab fallback DropArea so releasing anywhere sends cleanly
    DropArea {
        id: pageDropArea

        anchors.fill: parent
        z: 1
        onEntered: (drag) => {
            drag.accepted = drag.hasUrls || drag.hasText;
        }
        onDropped: (drop) => {
            if (page.handleDrop(drop))
                drop.acceptProposedAction();
        }
    }

    // ---- 1. Top Minimalist Device Bar (height: 54dp)
    Rectangle {
        id: topBar

        anchors.top: parent.top
        anchors.left: parent.left
        anchors.right: parent.right
        height: Theme.dp(54)
        radius: Theme.pill(height)
        color: Theme.withBlur(Theme.surfaceLow)

        // Left: Status dot + Device Name + Battery Pill
        Row {
            anchors.left: parent.left
            anchors.leftMargin: Theme.dp(16)
            anchors.right: topActions.left
            anchors.rightMargin: Theme.dp(10)
            anchors.verticalCenter: parent.verticalCenter
            spacing: Theme.dp(10)

            Rectangle {
                id: devBadge

                anchors.verticalCenter: parent.verticalCenter
                width: Theme.dp(32)
                height: Theme.dp(32)
                radius: width / 2
                color: page.online ? Theme.primaryContainer : Theme.surfaceHigh

                Icon {
                    anchors.centerIn: parent
                    name: page.devGlyph
                    size: Theme.dp(18)
                    fill: page.online ? 1 : 0
                    color: page.online ? Theme.fgPrimaryContainer : Theme.subtext
                }

                // Tiny live status dot on corner of phone badge
                Rectangle {
                    anchors.right: parent.right
                    anchors.bottom: parent.bottom
                    width: Theme.dp(9)
                    height: Theme.dp(9)
                    radius: width / 2
                    color: page.online ? Theme.success : Theme.subtext
                    border.width: 2
                    border.color: Theme.surfaceLow
                }
            }

            Column {
                anchors.verticalCenter: parent.verticalCenter
                width: parent.width - devBadge.width - parent.spacing
                spacing: Theme.dp(1)

                Row {
                    width: parent.width
                    spacing: Theme.dp(8)

                    LText {
                        anchors.verticalCenter: parent.verticalCenter
                        width: Math.min(implicitWidth, parent.width - (batPill.visible ? batPill.width + parent.spacing : 0))
                        elide: Text.ElideRight
                        role: "titleSmall"
                        weight: 640
                        text: page.dev ? page.dev.name : I18n.tr("KDE Connect")
                    }

                    Rectangle {
                        id: batPill

                        visible: page.online && page.batCharge >= 0
                        anchors.verticalCenter: parent.verticalCenter
                        height: Theme.dp(20)
                        width: batRow.implicitWidth + Theme.dp(12)
                        radius: Theme.pill(height)
                        color: Theme.surfaceHigh

                        Row {
                            id: batRow

                            anchors.centerIn: parent
                            spacing: Theme.dp(2)

                            LText {
                                anchors.verticalCenter: parent.verticalCenter
                                role: "labelSmall"
                                tabular: true
                                color: page.batCharging ? Theme.success : Theme.subtext
                                text: page.batCharge + "%"
                            }

                            Icon {
                                visible: page.batCharging
                                anchors.verticalCenter: parent.verticalCenter
                                name: "bolt"
                                size: Theme.dp(12)
                                fill: 1
                                color: Theme.success
                            }
                        }
                    }
                }

                LText {
                    width: parent.width
                    elide: Text.ElideRight
                    role: "labelSmall"
                    color: Theme.subtext
                    text: {
                        if (page.online)
                            return (page.dev.links && page.dev.links.length > 0)
                                   ? I18n.tr("Connected over %1", page.dev.links.join(", "))
                                   : I18n.tr("Connected");
                        if (page.dev)
                            return I18n.tr("Offline — open KDE Connect on your device");
                        return I18n.tr("No devices paired");
                    }
                }
            }
        }

        // Right: Compact circular quick actions
        Row {
            id: topActions

            anchors.right: parent.right
            anchors.rightMargin: Theme.dp(10)
            anchors.verticalCenter: parent.verticalCenter
            spacing: Theme.dp(4)

            IconButton {
                visible: page.paired.length > 1
                anchors.verticalCenter: parent.verticalCenter
                variant: "standard"
                size: "s"
                icon: "swap_horiz"
                tooltip: I18n.tr("Switch device")
                onClicked: page.nextDevice()
            }

            IconButton {
                anchors.verticalCenter: parent.verticalCenter
                variant: "tonal"
                size: "s"
                icon: "folder_open"
                disabled: !page.canBrowse
                tooltip: I18n.tr("Browse its files")
                onClicked: {
                    if (page.canBrowse) {
                        KdeConnect.browse(page.dev.id);
                        page.flash(I18n.tr("Opening its files"), false);
                    }
                }
            }

            IconButton {
                anchors.verticalCenter: parent.verticalCenter
                variant: "standard"
                size: "s"
                icon: "phonelink_ring"
                disabled: !page.canRing
                tooltip: I18n.tr("Ring it")
                onClicked: {
                    if (page.canRing) {
                        KdeConnect.ring(page.dev.id);
                        page.flash(I18n.tr("Ringing %1", page.dev.name), false);
                    }
                }
            }

            IconButton {
                anchors.verticalCenter: parent.verticalCenter
                variant: "standard"
                size: "s"
                icon: "refresh"
                tooltip: I18n.tr("Look again")
                onClicked: {
                    KdeConnect.rescan();
                    page.flash(I18n.tr("Scanning network…"), false);
                }
            }

            IconButton {
                anchors.verticalCenter: parent.verticalCenter
                variant: "standard"
                size: "s"
                icon: "settings"
                tooltip: I18n.tr("Phone settings")
                onClicked: page.openPhoneSettings("")
            }
        }
    }

    // ---- 2. Centerpiece: Breathing Dynamic Island Drop Stage (height: 274dp)
    Rectangle {
        id: dropStage

        anchors.top: topBar.bottom
        anchors.topMargin: Theme.dp(12)
        anchors.left: parent.left
        anchors.right: parent.right
        height: Theme.dp(274)
        radius: Theme.shapeXl
        color: {
            if (!page.canShare)
                return Theme.withBlur(Theme.surfaceLow);
            if (page.dragging)
                return Theme.withBlur(Theme.primary);
            return Theme.withBlur(Theme.primaryContainer);
        }
        clip: true

        Behavior on color {
            ColorAnimation { duration: Theme.durMedium }
        }

        // Soft ambient breathing outer scallop
        MaterialShape {
            id: outerAura

            anchors.horizontalCenter: parent.horizontalCenter
            anchors.verticalCenter: parent.verticalCenter
            anchors.verticalCenterOffset: -Theme.dp(34)
            width: Theme.dp(208)
            height: Theme.dp(208)
            shape: "cookie12"
            color: {
                if (!page.canShare)
                    return Theme.alpha(Theme.text, 0.04);
                if (page.dragging)
                    return Theme.alpha(Theme.fgPrimary, 0.14);
                return Theme.alpha(Theme.fgPrimaryContainer, 0.08);
            }
            scale: page.dragging ? 1.16 : (stageHover.hovered ? 1.05 : 1.0)

            Behavior on scale {
                NumberAnimation {
                    duration: Theme.durMedium
                    easing.type: Easing.Bezier
                    easing.bezierCurve: Theme.easeEmphasizedDecel
                }
            }

            RotationAnimation on rotation {
                running: page.visible && page.canShare
                from: 0
                to: 360
                duration: page.dragging ? 8000 : 42000
                loops: Animation.Infinite
            }
        }

        // Inner counter-rotating soft burst
        MaterialShape {
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.verticalCenter: parent.verticalCenter
            anchors.verticalCenterOffset: -Theme.dp(34)
            width: Theme.dp(128)
            height: Theme.dp(128)
            shape: "softBurst"
            color: {
                if (!page.canShare)
                    return Theme.alpha(Theme.text, 0.05);
                if (page.dragging)
                    return Theme.alpha(Theme.fgPrimary, 0.22);
                return Theme.alpha(Theme.fgPrimaryContainer, 0.12);
            }
            scale: page.dragging ? 1.12 : (page.sentPulse ? 1.08 : 1.0)

            Behavior on scale {
                NumberAnimation {
                    duration: Theme.durFastSpatial
                    easing.type: Easing.Bezier
                    easing.bezierCurve: Theme.curveFastSpatial
                }
            }

            RotationAnimation on rotation {
                running: page.visible && page.canShare
                from: 360
                to: 0
                duration: page.dragging ? 6000 : 28000
                loops: Animation.Infinite
            }
        }

        // Hover & click anywhere on the stage to pick files (or open Phone settings when unpaired)
        HoverHandler {
            id: stageHover
        }

        MouseArea {
            anchors.fill: parent
            enabled: page.canShare || !page.dev
            cursorShape: (page.canShare || !page.dev) ? Qt.PointingHandCursor : Qt.ArrowCursor
            onClicked: {
                if (page.canShare)
                    KdeConnect.pickFiles(page.dev.id, I18n.tr("Send to %1", page.dev.name));
                else if (!page.dev)
                    page.openPhoneSettings("");
            }
        }

        DropArea {
            id: stageDropArea

            anchors.fill: parent
            onEntered: (drag) => {
                drag.accepted = drag.hasUrls || drag.hasText;
            }
            onDropped: (drop) => {
                if (page.handleDrop(drop))
                    drop.acceptProposedAction();
            }
        }

        // Center emblem & minimal typography (idle / drag mode)
        Column {
            visible: page.activeJob === null
            anchors.centerIn: parent
            anchors.verticalCenterOffset: -Theme.dp(10)
            width: parent.width - Theme.dp(48)
            spacing: Theme.dp(10)

            Item {
                id: emblemBox

                anchors.horizontalCenter: parent.horizontalCenter
                width: Theme.dp(64)
                height: Theme.dp(64)

                Icon {
                    anchors.centerIn: parent
                    name: {
                        if (page.statusError && page.statusMsg !== "")
                            return "error";
                        if (page.sentPulse)
                            return "check_circle";
                        if (page.dragging)
                            return "download";
                        return "upload_file";
                    }
                    size: Theme.dp(34)
                    fill: 1
                    color: {
                        if (page.statusError && page.statusMsg !== "")
                            return Theme.error;
                        if (!page.canShare)
                            return Theme.subtext;
                        if (page.dragging)
                            return Theme.fgPrimary;
                        return Theme.fgPrimaryContainer;
                    }
                    scale: page.dragging ? 1.15 : 1.0

                    Behavior on scale {
                        NumberAnimation {
                            duration: Theme.durFastSpatial
                            easing.type: Easing.Bezier
                            easing.bezierCurve: Theme.curveFastSpatial
                        }
                    }
                }
            }

            LText {
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                elide: Text.ElideMiddle
                role: "titleLarge"
                weight: 660
                color: {
                    if (page.statusError && page.statusMsg !== "")
                        return Theme.error;
                    if (!page.canShare)
                        return Theme.text;
                    if (page.dragging)
                        return Theme.fgPrimary;
                    return Theme.fgPrimaryContainer;
                }
                text: {
                    if (page.statusMsg !== "")
                        return page.statusMsg;
                    if (!page.dev)
                        return I18n.tr("No devices paired");
                    if (!page.online)
                        return I18n.tr("Waiting for device");
                    if (!page.canShare)
                        return I18n.tr("Sharing is turned off");
                    if (page.dragging)
                        return I18n.tr("Release to send");
                    return I18n.tr("Drop to %1", page.dev.name);
                }
            }

            LText {
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                elide: Text.ElideRight
                role: "bodySmall"
                color: {
                    if (!page.canShare)
                        return Theme.subtext;
                    if (page.dragging)
                        return Theme.alpha(Theme.fgPrimary, 0.85);
                    return Theme.alpha(Theme.fgPrimaryContainer, 0.72);
                }
                text: {
                    if (!page.dev)
                        return I18n.tr("Click anywhere to open Phone settings and pair a device");
                    if (!page.online)
                        return I18n.tr("Make sure both devices are on the same network");
                    if (!page.canShare)
                        return I18n.tr("This device has file sharing turned off.");
                    if (page.dragging)
                        return I18n.tr("Sends straight over your local network");
                    return I18n.tr("Drag files here or click anywhere to browse");
                }
            }
        }

        // Live Transfer Progress View (replaces KDE's QtWidgets KWidgetJobTracker popup)
        Column {
            visible: page.activeJob !== null
            anchors.centerIn: parent
            anchors.verticalCenterOffset: -Theme.dp(6)
            width: Math.min(parent.width - Theme.dp(72), Theme.dp(460))
            spacing: Theme.dp(12)

            Row {
                anchors.horizontalCenter: parent.horizontalCenter
                spacing: Theme.dp(10)

                LText {
                    anchors.verticalCenter: parent.verticalCenter
                    role: "displaySmall"
                    weight: 700
                    tabular: true
                    color: Theme.fgPrimaryContainer
                    text: (page.activeJob ? (page.activeJob.percent || 0) : 0) + "%"
                }
            }

            LText {
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                role: "titleSmall"
                weight: 620
                elide: Text.ElideMiddle
                color: Theme.fgPrimaryContainer
                text: page.activeJob ? (page.activeJob.fileName || I18n.tr("Preparing transfer…")) : ""
            }

            LinearProgress {
                width: parent.width
                height: Theme.dp(10)
                thickness: Theme.dp(6)
                wavy: true
                animated: true
                value: page.activeJob ? Math.max(0, Math.min(1, (page.activeJob.percent || 0) / 100.0)) : 0
                color: Theme.primary
                trackColor: Theme.alpha(Theme.fgPrimaryContainer, 0.2)
            }

            LText {
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                role: "bodySmall"
                tabular: true
                color: Theme.alpha(Theme.fgPrimaryContainer, 0.78)
                text: {
                    if (!page.activeJob)
                        return "";
                    const parts = [];
                    if (page.activeJob.totalBytes > 0)
                        parts.push(page.fmtBytes(page.activeJob.processedBytes) + " / " + page.fmtBytes(page.activeJob.totalBytes));
                    const spd = page.fmtSpeed(page.activeJob.speed);
                    if (spd)
                        parts.push(spd);
                    return parts.join("  ·  ") || I18n.tr("Transferring over local network…");
                }
            }

            Button {
                visible: !!(page.activeJob && page.activeJob.canCancel)
                anchors.horizontalCenter: parent.horizontalCenter
                variant: "tonal"
                size: "xs"
                icon: "close"
                text: I18n.tr("Cancel")
                onClicked: {
                    if (page.activeJob)
                        KdeConnect.cancelJob(page.activeJob.path);
                }
            }
        }

        // Subtle floating destination pill + shortcut to Phone settings at bottom-center of stage
        Row {
            visible: page.destPath !== ""
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.bottom: parent.bottom
            anchors.bottomMargin: Theme.dp(14)
            spacing: Theme.dp(6)

            Rectangle {
                height: Theme.dp(28)
                width: destRow.implicitWidth + Theme.dp(20)
                radius: Theme.pill(height)
                color: page.dragging
                       ? Theme.alpha(Theme.fgPrimary, 0.16)
                       : (page.canShare ? Theme.alpha(Theme.fgPrimaryContainer, 0.12) : Theme.surfaceHigh)

                Row {
                    id: destRow

                    anchors.centerIn: parent
                    spacing: Theme.dp(6)

                    Icon {
                        anchors.verticalCenter: parent.verticalCenter
                        name: "download"
                        size: Theme.dp(14)
                        color: page.dragging
                               ? Theme.fgPrimary
                               : (page.canShare ? Theme.fgPrimaryContainer : Theme.subtext)
                    }

                    LText {
                        anchors.verticalCenter: parent.verticalCenter
                        width: Math.min(implicitWidth, dropStage.width - Theme.dp(116))
                        elide: Text.ElideMiddle
                        role: "labelSmall"
                        weight: 560
                        color: page.dragging
                               ? Theme.fgPrimary
                               : (page.canShare ? Theme.fgPrimaryContainer : Theme.subtext)
                        text: I18n.tr("Saves to %1", page.destPath)
                    }
                }

                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        KdeConnect.openDest(page.dev ? page.dev.id : "");
                        if (page.host)
                            page.host.expanded = false;
                    }
                }
            }

            Rectangle {
                width: Theme.dp(28)
                height: Theme.dp(28)
                radius: width / 2
                color: page.dragging
                       ? Theme.alpha(Theme.fgPrimary, 0.16)
                       : (page.canShare ? Theme.alpha(Theme.fgPrimaryContainer, 0.12) : Theme.surfaceHigh)

                Icon {
                    anchors.centerIn: parent
                    name: "edit"
                    size: Theme.dp(14)
                    color: page.dragging
                           ? Theme.fgPrimary
                           : (page.canShare ? Theme.fgPrimaryContainer : Theme.subtext)
                }

                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: page.openPhoneSettings(I18n.tr("Where files arrive"))
                }
            }
        }
    }

    // ---- 3. Bottom Floating Pill Bar: Quick Text/Link + Clipboard (height: 52dp)
    Rectangle {
        id: quickBar

        anchors.top: dropStage.bottom
        anchors.topMargin: Theme.dp(12)
        anchors.left: parent.left
        anchors.right: parent.right
        height: Theme.dp(52)
        radius: Theme.pill(height)
        color: Theme.withBlur(Theme.surfaceLow)

        Icon {
            id: leadIcon

            anchors.left: parent.left
            anchors.leftMargin: Theme.dp(18)
            anchors.verticalCenter: parent.verticalCenter
            name: "link"
            size: Theme.dp(18)
            color: quickInput.activeFocus ? Theme.primary : Theme.subtext
        }

        TextInput {
            id: quickInput

            anchors.left: leadIcon.right
            anchors.leftMargin: Theme.dp(10)
            anchors.right: rightPills.left
            anchors.rightMargin: Theme.dp(10)
            anchors.verticalCenter: parent.verticalCenter
            enabled: page.canShare
            color: Theme.text
            selectionColor: Theme.primaryContainer
            selectedTextColor: Theme.fgPrimaryContainer
            font.family: Theme.fontFamily
            font.pixelSize: Theme.typeSize("bodyMedium")
            clip: true
            onAccepted: page.sendTextInput()

            LText {
                anchors.fill: parent
                verticalAlignment: Text.AlignVCenter
                elide: Text.ElideRight
                visible: quickInput.text.length === 0
                role: "bodyMedium"
                color: Theme.subtext
                text: page.canShare
                      ? I18n.tr("Send text or a link…")
                      : (page.online ? I18n.tr("File sharing is turned off…") : I18n.tr("Connect a device to send…"))
            }
        }

        Row {
            id: rightPills

            anchors.right: parent.right
            anchors.rightMargin: Theme.dp(8)
            anchors.verticalCenter: parent.verticalCenter
            spacing: Theme.dp(6)

            // Quick Clipboard pill when input is empty
            Button {
                visible: quickInput.text.trim().length === 0
                anchors.verticalCenter: parent.verticalCenter
                variant: "tonal"
                size: "s"
                icon: "content_paste"
                text: I18n.tr("Clipboard")
                disabled: !page.canClipboard
                onClicked: {
                    if (page.canClipboard) {
                        KdeConnect.sendClipboard(page.dev.id);
                        page.flash(I18n.tr("Clipboard sent"), false);
                    }
                }
            }

            // Circular filled Send button pops in when text is typed
            IconButton {
                visible: quickInput.text.trim().length > 0
                anchors.verticalCenter: parent.verticalCenter
                variant: "filled"
                size: "s"
                icon: "send"
                disabled: !page.canShare
                tooltip: I18n.tr("Send")
                onClicked: page.sendTextInput()
            }
        }
    }
}
