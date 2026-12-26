// Active screen time tracker: records unlocked, awake focus time and per-app
// usage locally in ~/.local/state/dotfiles/screentime.json.
pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io

Singleton {
    id: root

    readonly property string statePath: (Quickshell.env("XDG_STATE_HOME")
        || Quickshell.env("HOME") + "/.local/state") + "/dotfiles/screentime.json"

    property bool loaded: false
    property bool paused: false
    property bool locked: false
    property int goalMinutes: 360 // 6h default; 0 = off
    property var days: ({})       // "YYYY-MM-DD": { total, apps: { id: secs }, hourly: [24] }

    // Bumped whenever data updates so bindings in Bar / ScreenTimeMenu refresh.
    property int revision: 0

    // Internal tracking state
    property string _currentApp: ""
    property double _lastMs: 0
    property int _unsavedTicks: 0
    property string _todayKey: ""

    readonly property int todaySeconds: {
        const _ = revision;
        const d = days[todayKey()];
        return d ? (Number(d.total) || 0) : 0;
    }

    readonly property int weekAvgSeconds: {
        const _ = revision;
        let sum = 0;
        let count = 0;
        const now = new Date();
        for (let i = 0; i < 7; i++) {
            const dt = new Date(now.getFullYear(), now.getMonth(), now.getDate() - i);
            const k = dateKey(dt);
            const d = days[k];
            if (d && Number(d.total) > 0) {
                sum += Number(d.total);
                count++;
            }
        }
        return count > 0 ? Math.round(sum / count) : 0;
    }

    readonly property var todayHourly: {
        const _ = revision;
        const d = days[todayKey()];
        if (d && Array.isArray(d.hourly) && d.hourly.length === 24)
            return d.hourly;
        return new Array(24).fill(0);
    }

    readonly property var weekSeries: {
        const _ = revision;
        const out = [];
        const now = new Date();
        for (let i = 6; i >= 0; i--) {
            const dt = new Date(now.getFullYear(), now.getMonth(), now.getDate() - i);
            const k = dateKey(dt);
            const d = days[k];
            out.push({
                key: k,
                label: i === 0 ? "Today" : Qt.formatDateTime(dt, "ddd"),
                fullDate: Qt.formatDateTime(dt, "ddd MMM d"),
                seconds: d ? (Number(d.total) || 0) : 0,
                isToday: i === 0
            });
        }
        return out;
    }

    readonly property var topApps: {
        const _ = revision;
        const d = days[todayKey()];
        if (!d || !d.apps)
            return [];
        const entries = [];
        const total = Math.max(1, Number(d.total) || 0);
        const keys = Object.keys(d.apps);
        for (let i = 0; i < keys.length; i++) {
            const id = keys[i];
            const sec = Number(d.apps[id]) || 0;
            if (sec <= 0)
                continue;
            const info = resolveApp(id);
            entries.push({
                id: id,
                name: info.name,
                icon: info.icon,
                seconds: sec,
                pct: Math.round((sec / total) * 100)
            });
        }
        entries.sort((a, b) => b.seconds - a.seconds);
        if (entries.length <= 6)
            return entries;
        const top = entries.slice(0, 6);
        let restSec = 0;
        for (let i = 6; i < entries.length; i++)
            restSec += entries[i].seconds;
        top.push({
            id: "__other__",
            name: "Other (" + (entries.length - 6) + ")",
            icon: "",
            seconds: restSec,
            pct: Math.round((restSec / total) * 100)
        });
        return top;
    }

    function dateKey(dt) {
        const y = dt.getFullYear();
        const m = String(dt.getMonth() + 1).padStart(2, "0");
        const day = String(dt.getDate()).padStart(2, "0");
        return y + "-" + m + "-" + day;
    }

    function todayKey() {
        return dateKey(new Date());
    }

    function activeAppId() {
        const top = Hyprland.activeToplevel;
        if (!top)
            return "";
        const ipc = top.lastIpcObject;
        if (ipc && ipc.class && String(ipc.class).trim().length > 0)
            return String(ipc.class).trim();
        if (top.wayland && top.wayland.appId && String(top.wayland.appId).trim().length > 0)
            return String(top.wayland.appId).trim();
        return "";
    }

    function prettyAppName(id) {
        if (!id)
            return "Desktop";
        const known = {
            "zen-beta": "Zen Browser",
            "zen": "Zen Browser",
            "com.mitchellh.ghostty": "Ghostty",
            "ghostty": "Ghostty",
            "firefox": "Firefox",
            "org.gnome.nautilus": "Files",
            "io.github.lgse.strata": "Strata",
            "org.gnome.evince": "Document Viewer",
            "org.gnome.loupe": "Image Viewer",
            "1password": "1Password",
            "code": "VS Code",
            "emacs": "Emacs",
            "mpv": "mpv"
        };
        const lower = id.toLowerCase();
        if (known[lower])
            return known[lower];
        const parts = id.split(".");
        const raw = parts[parts.length - 1] || id;
        return raw.replace(/[-_]+/g, " ").replace(/\b\w/g, c => c.toUpperCase());
    }

    // Looked up for every app each time the numbers move.
    property var _apps: ({})
    Connections {
        target: DesktopEntries.applications
        function onValuesChanged() {
            root._apps = {};
        }
    }

    function resolveApp(id) {
        if (!root._apps[id])
            root._apps[id] = root.findApp(id);
        return root._apps[id];
    }

    function findApp(id) {
        if (!id)
            return { name: "Desktop", icon: "" };
        const lower = id.toLowerCase();
        try {
            const apps = DesktopEntries.applications.values || [];
            for (let i = 0; i < apps.length; i++) {
                const a = apps[i];
                const eid = String(a.id || "").toLowerCase();
                const wm = String(a.startupClass || "").toLowerCase();
                if (eid === lower || eid === lower + ".desktop" || wm === lower) {
                    return {
                        name: a.name || prettyAppName(id),
                        icon: a.icon ? Quickshell.iconPath(a.icon, true) : ""
                    };
                }
            }
        } catch (e) {
            // Fall through to pretty name.
        }
        return { name: prettyAppName(id), icon: "" };
    }

    function formatShort(seconds) {
        const s = Math.max(0, Math.round(Number(seconds) || 0));
        if (s < 60)
            return "<1m";
        const mins = Math.floor(s / 60);
        const h = Math.floor(mins / 60);
        const m = mins % 60;
        if (h > 0)
            return m > 0 ? (h + "h " + m + "m") : (h + "h");
        return m + "m";
    }

    function formatFull(seconds) {
        const s = Math.max(0, Math.round(Number(seconds) || 0));
        if (s < 60)
            return s + "s";
        const mins = Math.floor(s / 60);
        const h = Math.floor(mins / 60);
        const m = mins % 60;
        if (h > 0)
            return h + "h " + m + "m";
        return m + "m";
    }

    function ensureDay(key) {
        if (!root.days[key]) {
            root.days[key] = {
                total: 0,
                apps: {},
                hourly: new Array(24).fill(0)
            };
        } else {
            if (!root.days[key].apps || typeof root.days[key].apps !== "object")
                root.days[key].apps = {};
            if (!Array.isArray(root.days[key].hourly) || root.days[key].hourly.length !== 24)
                root.days[key].hourly = new Array(24).fill(0);
        }
        return root.days[key];
    }

    function pruneOldDays() {
        const cutoff = new Date();
        cutoff.setDate(cutoff.getDate() - 35);
        const cutoffKey = dateKey(cutoff);
        const keys = Object.keys(root.days);
        for (let i = 0; i < keys.length; i++) {
            if (keys[i] < cutoffKey)
                delete root.days[keys[i]];
        }
    }

    function load() {
        try {
            const raw = JSON.parse(storage.text());
            if (raw && typeof raw === "object") {
                if (raw.days && typeof raw.days === "object")
                    root.days = raw.days;
                if (typeof raw.goalMinutes === "number" && isFinite(raw.goalMinutes))
                    root.goalMinutes = Math.max(0, Math.round(raw.goalMinutes));
                if (typeof raw.paused === "boolean")
                    root.paused = raw.paused;
            }
        } catch (e) {
            // Fresh state file or malformed JSON; keep defaults.
        }
        root.loaded = true;
        root._todayKey = todayKey();
        root._lastMs = Date.now();
        root._currentApp = activeAppId();
        root.revision++;
    }

    function save() {
        if (!root.loaded)
            return;
        root.pruneOldDays();
        storage.setText(JSON.stringify({
            version: 1,
            goalMinutes: root.goalMinutes,
            paused: root.paused,
            days: root.days
        }, null, 2));
        root._unsavedTicks = 0;
    }

    function flush(nextApp) {
        if (!root.loaded)
            return;
        const nowMs = Date.now();
        const prevMs = root._lastMs;
        root._lastMs = nowMs;

        const nowDt = new Date(nowMs);
        const key = dateKey(nowDt);
        const dayChanged = root._todayKey !== "" && root._todayKey !== key;
        root._todayKey = key;

        const appToCredit = root._currentApp;
        if (nextApp !== undefined)
            root._currentApp = nextApp;

        if (prevMs <= 0 || root.paused || root.locked)
            return;

        const deltaSec = (nowMs - prevMs) / 1000;
        // Ignore suspend/sleep jumps and sub-second noise.
        if (deltaSec <= 0.2 || deltaSec > 15)
            return;

        const d = root.ensureDay(key);
        const rounded = deltaSec;
        d.total = (Number(d.total) || 0) + rounded;
        const hr = nowDt.getHours();
        d.hourly[hr] = (Number(d.hourly[hr]) || 0) + rounded;
        if (appToCredit) {
            d.apps[appToCredit] = (Number(d.apps[appToCredit]) || 0) + rounded;
        }
        root.revision++;
        root._unsavedTicks++;

        if (dayChanged || root._unsavedTicks >= 12)
            root.save();
    }

    function togglePaused() {
        root.flush(activeAppId());
        root.paused = !root.paused;
        root.save();
        root.revision++;
    }

    function setGoalMinutes(mins) {
        root.goalMinutes = Math.max(0, Math.round(mins));
        root.save();
        root.revision++;
    }

    function resetToday() {
        const key = todayKey();
        root.days[key] = {
            total: 0,
            apps: {},
            hourly: new Array(24).fill(0)
        };
        root._lastMs = Date.now();
        root.save();
        root.revision++;
    }

    FileView {
        id: storage
        path: root.statePath
        printErrors: false
        onLoaded: root.load()
        onLoadFailed: {
            root.loaded = true;
            root._todayKey = root.todayKey();
            root._lastMs = Date.now();
            root._currentApp = root.activeAppId();
        }
    }

    Process {
        id: lockCheck
        // Exists exactly while the session is locked (lock-screen.service).
        command: ["test", "-e",
            (Quickshell.env("XDG_RUNTIME_DIR") || "/tmp") + "/quickshell-lock.ready"]
        onExited: code => root.locked = (code === 0)
    }

    Connections {
        target: Hyprland
        function onActiveToplevelChanged() {
            root.flush(root.activeAppId());
        }
    }

    Timer {
        interval: 5000
        running: true
        repeat: true
        onTriggered: {
            lockCheck.running = false;
            lockCheck.running = true;
            root.flush(root.activeAppId());
        }
    }

    Component.onCompleted: {
        Quickshell.execDetached(["mkdir", "-p", root.statePath.replace(/\/[^/]*$/, "")]);
        lockCheck.running = true;
    }

    Component.onDestruction: {
        root.flush(root.activeAppId());
        root.save();
    }
}
