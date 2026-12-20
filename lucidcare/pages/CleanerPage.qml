import QtQuick
import qs
import qs.lucidui
import "../components"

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

    readonly property real selectedBytes: {
        let sum = 0;
        for (let i = 0; i < page.items.length; i++) {
            const it = page.items[i];
            if (page.selectedIds.indexOf(it.id) >= 0)
                sum += (it.reclaimableBytes > 0 ? it.reclaimableBytes : (it.bytes || 0));
        }
        return sum;
    }

    function fmtSize(b) {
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

    function isSelected(id) {
        return page.selectedIds.indexOf(id) >= 0;
    }

    function toggleId(id) {
        const next = page.selectedIds.slice();
        const idx = next.indexOf(id);
        if (idx >= 0)
            next.splice(idx, 1);
        else
            next.push(id);
        page.selectedIds = next;
    }

    function selectSafe() {
        const next = [];
        for (let i = 0; i < page.items.length; i++) {
            const it = page.items[i];
            if (it.risk === "safe" && (it.reclaimableBytes > 0))
                next.push(it.id);
        }
        page.selectedIds = next;
        if (next.length === 0)
            page.win.toast("Tidak ada kategori aman dengan sisa cache untuk dipilih");
    }

    function requestClean() {
        if (page.selectedIds.length === 0 || page.app.cleanerBusy)
            return;
        const names = [];
        for (let i = 0; i < page.items.length; i++) {
            if (page.selectedIds.indexOf(page.items[i].id) >= 0)
                names.push("• " + page.items[i].title);
        }
        confirmCleanDlg.show({
            title: "Bersihkan " + page.selectedIds.length + " Kategori?",
            message: "Estimasi ruang dibebaskan: " + page.fmtSize(page.selectedBytes) + "\n\nTarget terpilih:\n" + names.join("\n"),
            confirmText: "Bersihkan Sekarang",
            confirmIcon: "delete_sweep",
            danger: true
        });
    }

    function executeClean() {
        if (page.selectedIds.length === 0 || page.app.cleanerBusy)
            return;
        const ids = page.selectedIds.slice();
        page.app.cleanerBusy = true;
        page.app.call("clean_items", { ids: ids }, (res) => {
            page.app.cleanerBusy = false;
            if (res && res.ok) {
                page.selectedIds = [];
                const freed = res.freedBytes ? (" (" + page.fmtSize(res.freedBytes) + " dibebaskan)") : "";
                page.win.toast("Pembersihan selesai" + freed);
            } else {
                page.win.toast((res && (res.detail || res.error)) || "Pembersihan gagal");
            }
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

                    Item {
                        width: parent.width
                        height: Theme.dp(42)

                        Row {
                            anchors.left: parent.left
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: Theme.dp(12)

                            Rectangle {
                                width: Theme.dp(40)
                                height: Theme.dp(40)
                                radius: Theme.rad(12)
                                color: Theme.primaryContainer

                                Icon {
                                    anchors.centerIn: parent
                                    name: "delete_sweep"
                                    size: Theme.dp(22)
                                    fill: 1
                                    color: Theme.fgPrimaryContainer
                                }
                            }

                            Column {
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: Theme.dp(2)

                                LText {
                                    role: "titleMedium"
                                    weight: 630
                                    tabular: true
                                    text: cln
                                          ? ("Potensi Hemat: " + page.fmtSize(cln.totalReclaimableBytes))
                                          : "Memindai cache & penyimpanan..."
                                }

                                LText {
                                    role: "bodySmall"
                                    color: Theme.subtext
                                    tabular: true
                                    text: disk
                                          ? ("Partisi / terpakai " + page.fmtSize(disk.usedBytes) + " dari " + page.fmtSize(disk.totalBytes) + " (" + disk.usedPct.toFixed(0) + "%) • sisa " + page.fmtSize(disk.freeBytes))
                                          : "Membaca kapasitas disk..."
                                }
                            }
                        }

                        Row {
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: Theme.dp(8)

                            LoadingIndicator {
                                visible: page.app.cleanerBusy || !cln
                                anchors.verticalCenter: parent.verticalCenter
                                width: Theme.dp(28)
                                height: Theme.dp(28)
                            }

                            Button {
                                anchors.verticalCenter: parent.verticalCenter
                                variant: "tonal"
                                size: "s"
                                icon: "select_all"
                                text: "Pilih Aman"
                                disabled: page.app.cleanerBusy || page.items.length === 0
                                onClicked: page.selectSafe()
                            }

                            Button {
                                anchors.verticalCenter: parent.verticalCenter
                                variant: "filled"
                                size: "s"
                                danger: true
                                icon: "delete_sweep"
                                text: page.selectedIds.length > 0
                                      ? ("Bersihkan (" + page.fmtSize(page.selectedBytes) + ")")
                                      : "Bersihkan Terpilih"
                                disabled: page.app.cleanerBusy || page.selectedIds.length === 0
                                onClicked: page.requestClean()
                            }
                        }
                    }

                    LinearProgress {
                        width: parent.width
                        height: Theme.dp(8)
                        thickness: Theme.dp(6)
                        value: disk ? (disk.usedPct / 100.0) : 0
                        color: (disk && disk.usedPct >= 85) ? Theme.warning : Theme.primary
                        trackColor: Theme.surfaceHighest
                    }
                }
            }

            // ---- 2. Safe Cleanup Categories
            Rectangle {
                width: parent.width
                height: catCol.implicitHeight + Theme.dp(36)
                radius: Theme.shapeLg
                color: Theme.surfaceLow
                border.width: 1
                border.color: Theme.outline

                Column {
                    id: catCol

                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.margins: Theme.dp(18)
                    spacing: Theme.dp(10)

                    Item {
                        width: parent.width
                        height: Theme.dp(28)

                        LText {
                            anchors.left: parent.left
                            anchors.verticalCenter: parent.verticalCenter
                            role: "titleMedium"
                            weight: 620
                            text: "Kategori Pembersihan Aman"
                        }

                        LText {
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            role: "labelSmall"
                            color: Theme.subtext
                            text: "Centang item lalu klik Bersihkan • Klik \"Lihat rincian\" untuk preview"
                        }
                    }

                    Repeater {
                        model: page.items

                        CleanupItemRow {
                            required property var modelData

                            width: catCol.width
                            item: modelData
                            checked: page.isSelected(modelData.id)
                            busy: page.app.cleanerBusy
                            onToggled: (id) => page.toggleId(id)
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
                                text: "Folder Terbesar di /home"
                            }

                            LText {
                                role: "labelSmall"
                                color: Theme.subtext
                                text: "Klik tombol buka untuk menelusuri langsung di file manager"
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
                                value: Math.max(0.02, Math.min(1.0, (modelData.pct || 0) / 100.0))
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
                                    text: page.fmtSize(modelData.bytes)
                                }

                                LText {
                                    anchors.verticalCenter: parent.verticalCenter
                                    role: "labelSmall"
                                    tabular: true
                                    color: Theme.subtext
                                    width: Theme.dp(40)
                                    horizontalAlignment: Text.AlignRight
                                    text: (modelData.pct || 0).toFixed(0) + "%"
                                }

                                IconButton {
                                    anchors.verticalCenter: parent.verticalCenter
                                    variant: "standard"
                                    size: "xs"
                                    icon: "open_in_new"
                                    tooltip: "Buka " + modelData.path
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

    ConfirmActionDialog {
        id: confirmCleanDlg

        onConfirmed: page.executeClean()
    }
}
