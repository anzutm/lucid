import QtQuick
import QtQuick.Controls as Controls
import qs
import qs.lucidui
import "../components"
import "../components/CleanerFormat.js" as Format

// Tab 4: Storage Analyzer (/home top dirs) & Safe Cleaner with preview and confirmation.
Item {
    id: page

    required property var app
    required property var win
    property bool shown: false

    property bool _loadedOnce: false
    property var selectedIds: []

    readonly property var cln: page.app.cleaner
    readonly property var disk: cln ? cln.disk : null
    readonly property var items: (cln && cln.items) ? cln.items : []
    readonly property var topDirs: (cln && cln.topHomeDirs) ? cln.topHomeDirs : []

    readonly property var selectedItems: items.filter(it => selectedIds.includes(it.id) && Format.actionable(it))
    readonly property var safeItems: items.filter(it => !needsReview(it))
    readonly property var reviewItems: items.filter(it => needsReview(it))
    property var pendingItems: []
    property var cleanupResult: null

    function needsReview(item) {
        return item.risk === "review" || item.id === "config_backups" || item.id === "trash";
    }

    function summary(selection) {
        const measured = selection.reduce((sum, item) => sum + (item.reclaimableBytes || 0), 0);
        const unknown = selection.some(item => typeof item.reclaimableBytes !== "number");
        if (!unknown)
            return Format.size(measured);
        return measured ? Format.size(measured) + " + belum terukur" : "ukuran tidak tersedia";
    }

    function cleanLabel(selection) {
        return "Bersihkan " + selection.length + " item (" + summary(selection) + ")";
    }

    function toggleId(id) {
        const item = items.find(it => it.id === id);
        if (app.cleanerBusy || !item || !Format.actionable(item))
            return;
        selectedIds = selectedIds.includes(id) ? selectedIds.filter(key => key !== id) : selectedIds.concat(id);
    }

    function selectSafe() {
        selectedIds = safeItems.filter(it => Format.actionable(it) && it.reclaimableBytes > 0).map(it => it.id);
        if (!selectedIds.length)
            win.toast("Tidak ada item aman dengan perkiraan ruang yang bisa dibebaskan");
    }

    function requestClean() {
        if (!selectedItems.length || app.cleanerBusy)
            return;
        pendingItems = selectedItems.slice();
        confirmCleanDlg.open();
    }

    function executeClean() {
        if (!pendingItems.length || app.cleanerBusy)
            return;
        const confirmed = pendingItems.slice();
        const backups = confirmed.find(it => it.id === "config_backups");
        const args = { ids: confirmed.map(it => it.id) };
        if (backups)
            args.expectedBackups = backups.details;
        app.cleanerBusy = true;
        cleanupResult = null;
        app.call("clean_items", args, res => {
            app.cleanerBusy = false;
            const outcomes = (res && res.results) || [];
            cleanupResult = {
                freedBytes: res?.freedBytes,
                measurementPartial: !!res?.measurementPartial,
                results: confirmed.map(it => {
                    const outcome = outcomes.find(entry => entry.id === it.id);
                    return {
                        title: it.title,
                        ok: !!outcome?.ok,
                        detail: outcome ? outcome.detail : res?.detail || "Hasil tidak tersedia"
                    };
                })
            };
            selectedIds = selectedIds.filter(id => !args.ids.includes(id));
            win.toast(res?.ok ? "Pembersihan selesai" : "Ada kategori yang gagal dibersihkan");
        });
    }

    onShownChanged: {
        if (page.shown && !page._loadedOnce) {
            page._loadedOnce = true;
            page.app.refreshCleaner();
        }
    }

    Component.onCompleted: {
        if (page.shown && !page._loadedOnce) {
            page._loadedOnce = true;
            page.app.refreshCleaner();
        }
    }

    Flickable {
        id: scroll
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

            // ---- 1. Summary & Action Banner
            Rectangle {
                width: parent.width
                height: sumCol.implicitHeight + Theme.dp(32)
                radius: Theme.shapeLg
                color: Theme.surfaceLow
                border.width: 1
                border.color: Theme.outline

                Column {
                    id: sumCol

                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.margins: Theme.dp(16)
                    spacing: Theme.dp(12)

                    LText {
                        width: parent.width
                        wrapMode: Text.WordWrap
                        role: "titleMedium"
                        text: cln ? "Potensi hemat: " + (cln.reclaimablePartial && !cln.totalReclaimableBytes ? "tidak tersedia" :
                                    Format.size(cln.totalReclaimableBytes) + (cln.reclaimablePartial ? " terhitung" : "")) : "Memindai penyimpanan…"
                    }
                    Flow {
                        width: parent.width
                        spacing: Theme.dp(8)
                        Button {
                            variant: "tonal"
                            size: "s"
                            icon: "select_all"
                            text: "Pilih Aman"
                            disabled: page.app.cleanerBusy || !page.items.length
                            activeFocusOnTab: !disabled
                            onClicked: page.selectSafe()
                            Keys.onReturnPressed: clicked()
                            Keys.onSpacePressed: clicked()
                        }
                        Button {
                            variant: "filled"
                            size: "s"
                            danger: true
                            icon: "delete_sweep"
                            text: page.selectedItems.length ? page.cleanLabel(page.selectedItems) : "Bersihkan terpilih"
                            disabled: page.app.cleanerBusy || !page.selectedItems.length
                            activeFocusOnTab: !disabled
                            onClicked: page.requestClean()
                            Keys.onReturnPressed: clicked()
                            Keys.onSpacePressed: clicked()
                        }
                    }
                    LText {
                        role: "bodyMedium"
                        text: "Pemakaian partisi /"
                    }
                    LText {
                        width: parent.width
                        wrapMode: Text.WordWrap
                        role: "bodySmall"
                        color: Theme.subtext
                        text: disk ? Format.size(disk.usedBytes) + " dari " + Format.size(disk.totalBytes) +
                                     " · " + disk.usedPct.toFixed(0) + "% · Tersisa " + Format.size(disk.freeBytes)
                                   : "Kapasitas tidak tersedia"
                    }

                    LinearProgress {
                        visible: !!disk
                        width: parent.width
                        height: Theme.dp(8)
                        thickness: Theme.dp(6)
                        value: disk ? (disk.usedPct / 100.0) : 0
                        color: (disk && disk.usedPct >= 85) ? Theme.warning : Theme.primary
                        trackColor: Theme.surfaceHighest
                    }
                }
            }

            Rectangle {
                visible: !!page.cleanupResult || page.app.cleanerBusy
                width: parent.width
                height: resultCol.implicitHeight + Theme.dp(32)
                radius: Theme.shapeLg
                color: Theme.surfaceLow
                border.color: Theme.outline
                Column {
                    id: resultCol
                    x: Theme.dp(16)
                    y: Theme.dp(16)
                    width: parent.width - Theme.dp(32)
                    spacing: Theme.dp(6)
                    LText {
                        role: "titleMedium"
                        text: page.app.cleanerBusy ? "Pembersihan berlangsung…" : "Hasil pembersihan"
                    }
                    LText {
                        visible: !!page.cleanupResult
                        width: parent.width
                        wrapMode: Text.WordWrap
                        role: "bodyMedium"
                        text: "Ruang dibebaskan (perubahan ruang kosong): " + Format.size(page.cleanupResult?.freedBytes) +
                              (page.cleanupResult?.measurementPartial ? " · Pengukuran sebagian" : "")
                    }
                    Repeater {
                        model: page.cleanupResult?.results || []
                        delegate: LText {
                            required property var modelData
                            width: resultCol.width
                            wrapMode: Text.Wrap
                            textFormat: Text.PlainText
                            role: "bodySmall"
                            color: modelData.ok ? Theme.success : Theme.error
                            text: modelData.title + " · " + (modelData.ok ? "Berhasil" : "Gagal") +
                                  (modelData.detail ? "\n" + modelData.detail : "")
                        }
                    }
                }
            }

            Repeater {
                model: [{ title: "Pembersihan aman", items: page.safeItems },
                        { title: "Perlu diperiksa", items: page.reviewItems }]
                delegate: Rectangle {
                    required property var modelData
                    visible: modelData.items.length > 0
                    width: mainCol.width
                    height: catCol.implicitHeight + Theme.dp(36)
                    radius: Theme.shapeLg
                    color: Theme.surfaceLow
                    border.color: Theme.outline
                    Column {
                        id: catCol
                        x: Theme.dp(18)
                        y: Theme.dp(18)
                        width: parent.width - Theme.dp(36)
                        spacing: Theme.dp(10)
                        LText { role: "titleMedium"; text: parent.parent.modelData.title }
                        Repeater {
                            model: catCol.parent.modelData.items
                            CleanupItemRow {
                                required property var modelData
                                width: catCol.width
                                item: modelData
                                checked: page.selectedIds.includes(modelData.id)
                                busy: page.app.cleanerBusy
                                onToggled: id => page.toggleId(id)
                            }
                        }
                    }
                }
            }

            // ---- 3. Top Home Folders Storage Analyzer
            Rectangle {
                width: parent.width
                height: dirCol.implicitHeight + Theme.dp(36)
                radius: Theme.shapeLg
                color: Theme.surfaceLow
                border.width: 1
                border.color: Theme.outline

                Column {
                    id: dirCol

                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.margins: Theme.dp(18)
                    spacing: Theme.dp(10)

                    Row {
                        spacing: Theme.dp(10)

                        Rectangle {
                            width: Theme.dp(30)
                            height: Theme.dp(30)
                            radius: Theme.rad(10)
                            color: Theme.secondaryContainer

                            Icon {
                                anchors.centerIn: parent
                                name: "folder_open"
                                size: Theme.dp(17)
                                fill: 1
                                color: Theme.fgSecondaryContainer
                            }
                        }

                        Column {
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: Theme.dp(1)

                            LText {
                                role: "titleMedium"
                                weight: 620
                                text: "Folder terbesar di folder pribadi"
                            }

                            LText {
                                role: "labelSmall"
                                color: Theme.subtext
                                text: "Persentase dibanding total ukuran semua subfolder langsung yang terbaca, termasuk folder tersembunyi."
                            }
                        }
                    }

                    Repeater {
                        model: page.topDirs

                        Rectangle {
                            required property var modelData

                            width: dirCol.width
                            height: Theme.dp(46)
                            radius: Theme.shapeSm
                            color: Theme.surfaceContainer

                            Row {
                                id: dirLeft

                                anchors.left: parent.left
                                anchors.leftMargin: Theme.dp(12)
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: Theme.dp(8)
                                width: Theme.dp(150)

                                Icon {
                                    anchors.verticalCenter: parent.verticalCenter
                                    name: "folder"
                                    size: Theme.dp(17)
                                    color: Theme.primary
                                }

                                LText {
                                    anchors.verticalCenter: parent.verticalCenter
                                    role: "bodyMedium"
                                    weight: 600
                                    elide: Text.ElideRight
                                    width: Theme.dp(118)
                                    text: modelData.name
                                }
                            }

                            LinearProgress {
                                anchors.left: dirLeft.right
                                anchors.leftMargin: Theme.dp(10)
                                anchors.right: dirRight.left
                                anchors.rightMargin: Theme.dp(12)
                                anchors.verticalCenter: parent.verticalCenter
                                height: Theme.dp(6)
                                thickness: Theme.dp(5)
                                value: Math.max(0, Math.min(1.0, modelData.pct / 100.0))
                                color: Theme.primary
                                trackColor: Theme.surfaceHighest
                            }

                            Row {
                                id: dirRight

                                anchors.right: parent.right
                                anchors.rightMargin: Theme.dp(8)
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: Theme.dp(8)

                                LText {
                                    anchors.verticalCenter: parent.verticalCenter
                                    role: "labelMedium"
                                    weight: 620
                                    tabular: true
                                    width: Theme.dp(78)
                                    horizontalAlignment: Text.AlignRight
                                    text: Format.size(modelData.bytes)
                                }

                                LText {
                                    anchors.verticalCenter: parent.verticalCenter
                                    role: "labelSmall"
                                    tabular: true
                                    color: Theme.subtext
                                    width: Theme.dp(40)
                                    horizontalAlignment: Text.AlignRight
                                    text: modelData.pct.toFixed(1) + "%"
                                }

                                IconButton {
                                    anchors.verticalCenter: parent.verticalCenter
                                    variant: "standard"
                                    size: "xs"
                                    icon: "open_in_new"
                                    tooltip: "Buka " + modelData.path
                                    activeFocusOnTab: true
                                    Keys.onReturnPressed: clicked()
                                    Keys.onSpacePressed: clicked()
                                    onClicked: page.app.call("open_path", { path: modelData.path }, (res) => {
                                        if (!res || !res.ok)
                                            page.win.toast("Gagal membuka folder");
                                    })
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    Controls.Dialog {
        id: confirmCleanDlg
        anchors.centerIn: parent
        modal: true
        focus: true
        width: Math.min(page.width - Theme.dp(40), Theme.dp(575))
        padding: Theme.dp(16)
        closePolicy: Controls.Popup.CloseOnEscape
        onOpened: cancelButton.forceActiveFocus()
        onClosed: page.pendingItems = []
        background: Rectangle {
            color: Theme.surfaceHigh
            radius: Theme.shapeLg
            border.color: Theme.error
        }
        header: LText {
            padding: Theme.dp(16)
            role: "titleMedium"
            text: "Konfirmasi pembersihan"
        }
        contentItem: Controls.ScrollView {
            implicitHeight: Math.min(confirmation.implicitHeight, Math.max(Theme.dp(90), page.height - Theme.dp(175)))
            contentWidth: availableWidth
            Controls.TextArea {
                id: confirmation
                readOnly: true
                selectByMouse: true
                wrapMode: TextEdit.Wrap
                textFormat: TextEdit.PlainText
                color: Theme.text
                background: null
                text: page.pendingItems.map(it => "• " + it.title + " — " + Format.size(it.reclaimableBytes) +
                    (it.id === "config_backups" ? "\n" + (it.details || []).join("\n") : "")).join("\n\n") +
                    "\n\nTarget yang dibersihkan akan dihapus permanen." +
                    (page.pendingItems.some(it => it.id === "trash") ? "\nIsi Tempat Sampah tidak bisa dipulihkan dari sana setelah dikosongkan." : "")
            }
        }
        footer: Item {
            implicitHeight: Theme.dp(56)
            Row {
                anchors.right: parent.right
                anchors.rightMargin: Theme.dp(16)
                anchors.verticalCenter: parent.verticalCenter
                spacing: Theme.dp(8)
                Button {
                    id: cancelButton
                    text: "Batal"
                    variant: "outlined"
                    activeFocusOnTab: true
                    onClicked: confirmCleanDlg.close()
                    Keys.onReturnPressed: clicked()
                    Keys.onSpacePressed: clicked()
                }
                Button {
                    text: page.cleanLabel(page.pendingItems)
                    danger: true
                    activeFocusOnTab: true
                    onClicked: {
                        page.executeClean();
                        confirmCleanDlg.close();
                    }
                    Keys.onReturnPressed: clicked()
                    Keys.onSpacePressed: clicked()
                }
            }
        }
    }
}
