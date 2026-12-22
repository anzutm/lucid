import QtQuick
import Quickshell
import Quickshell.Io
import qs

// Process & IPC coordinator for LucidCare.
// Owns the cared.py JSON-lines helper, live telemetry/health state, IPC, and idle exit.
Scope {
    id: app

    property bool ready: false
    property bool windowOpen: false
    property string startPage: Quickshell.env("CARE_PAGE") || "overview"
    property string hostName: ""
    property string kernelVersion: ""
    property string daemonVersion: ""
    property int daemonPid: 0
    property string lastError: ""

    // Stage 2-5 reactive state populated by cared.py push events
    property var telemetry: null
    property var health: null
    property var btrfs: null
    property var system: null
    property var cleaner: null
    property var apps: null
    property bool btrfsBusy: false
    property bool systemBusy: false
    property bool cleanerBusy: false
    property bool checkingUpdates: false
    property string btrfsConfig: "root"
    property bool telemetryLoaded: telemetry !== null
    property bool healthLoaded: health !== null

    property int _nextId: 1
    property var _pending: ({})
    property var _queue: []

    readonly property var careApp: app
    readonly property var window: loader.item

    signal eventReceived(var msg)
    signal refreshRequested(string page)

    function call(op, args, cb) {
        const req = Object.assign({}, args || {});
        req.op = op;
        req.id = app._nextId++;
        if (cb)
            app._pending[req.id] = cb;

        const line = JSON.stringify(req) + "\n";
        if (daemon.running && app.ready)
            daemon.write(line);
        else
            app._queue.push(line);
    }

    function receive(line) {
        let m;
        try {
            m = JSON.parse(line);
        } catch (e) {
            return;
        }

        if (m.ev === "ready") {
            app.ready = true;
            app.lastError = "";
            app.hostName = m.host || "";
            app.kernelVersion = m.kernel || "";
            app.daemonVersion = m.version || "";
            app.daemonPid = m.pid || 0;

            const q = app._queue;
            app._queue = [];
            for (const l of q)
                daemon.write(l);

            app.call("set_active", { active: app.windowOpen });
            return;
        }

        if (m.ev === "telemetry") {
            app.telemetry = m;
            return;
        }

        if (m.ev === "health") {
            app.health = m;
            return;
        }

        if (m.ev === "btrfs") {
            app.btrfs = m;
            if (m.config)
                app.btrfsConfig = m.config;
            return;
        }

        if (m.ev === "system") {
            app.system = m;
            if (m.updates)
                app.checkingUpdates = !!m.updates.checking;
            return;
        }

        if (m.ev === "cleaner") {
            app.cleaner = m;
            return;
        }

        if (m.ev === "apps") {
            app.apps = m;
            return;
        }

        if (m.ev) {
            app.eventReceived(m);
            return;
        }

        if (m.id !== undefined) {
            const cb = app._pending[m.id];
            delete app._pending[m.id];
            if (cb)
                cb(m);
            else if (m.ok === false)
                console.warn("lucidcare: " + (m.error || "request failed"));
        }
    }

    function open(page) {
        idle.stop();
        const target = (page && page.length > 0) ? page : "overview";
        if (!app.windowOpen) {
            app.startPage = target;
            app.windowOpen = true;
            if (app.ready)
                app.call("set_active", { active: true });
        } else if (loader.item) {
            loader.item.present(page || "");
        }
    }

    function closeWindow() {
        app.windowOpen = false;
        if (app.ready)
            app.call("set_active", { active: false });
        idle.restart();
    }

    function refreshBtrfs(cfg) {
        app.call("btrfs_overview", { config: cfg || app.btrfsConfig || "root" });
    }

    function refreshSystem() {
        app.call("system_overview");
    }

    function refreshCleaner() {
        app.call("cleaner_overview");
    }

    onRefreshRequested: (page) => {
        if (page === "overview")
            app.call("refresh_overview");
        else if (page === "btrfs")
            app.refreshBtrfs();
        else if (page === "system")
            app.refreshSystem();
        else if (page === "cleaner")
            app.refreshCleaner();
        // AppsPage routes refresh to its current Terpasang/Riwayat/Startup view.
    }

    Component.onCompleted: {
        app.open(app.startPage);
    }

    Process {
        id: daemon

        command: ["python3", Qt.resolvedUrl("cared.py").toString().replace("file://", "")]
        running: true
        stdinEnabled: true
        onExited: (code) => {
            app.ready = false;
            app.lastError = "cared.py exited (" + code + ")";
            console.warn("lucidcare: cared.py stopped (" + code + "), restarting");
            restartTimer.start();
        }

        stdout: SplitParser {
            onRead: (data) => app.receive(data)
        }

        stderr: SplitParser {
            onRead: (data) => console.warn("cared: " + data)
        }
    }

    Timer {
        id: restartTimer

        interval: 1000
        onTriggered: daemon.running = true
    }

    Timer {
        id: idle

        interval: Quickshell.env("CARE_EXIT_ON_CLOSE") === "1" ? 0 : 300000
        onTriggered: {
            if (!app.windowOpen)
                Qt.quit();
        }
    }

    Loader {
        id: loader

        active: app.windowOpen

        sourceComponent: CareWindow {
            app: careApp
            startPage: careApp.startPage
        }
    }

    IpcHandler {
        target: "care"

        function open(page: string): void {
            app.open(page);
        }

        function count(): int {
            return app.windowOpen ? 1 : 0;
        }

        function close(): void {
            app.closeWindow();
        }
    }
}
