// Shared Tailscale state, polling and actions for the bar indicator and its
// popup panel.
pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: root

    property bool installed: true
    property bool active: false
    property bool needsLogin: false
    property string backendState: "Starting"
    property string statusText: "Checking…"
    property string authUrl: ""
    property string selfName: ""
    property string selfDnsName: ""
    property string selfIp: ""
    property string tailnetName: ""
    property var peers: []
    property var exitNodes: []
    property bool wantPeers: false

    property bool actionBusy: false
    property string actionStatus: ""
    property string notice: ""
    property string lastError: ""
    // From the last button press. Kept apart from lastError, which every
    // status poll clears.
    property string actionError: ""

    property int _desired: -1 // -1 follow daemon, 0/1 optimistic toggle
    property bool _fullPeers: false
    property bool _statusRunning: false
    property bool _statusAgain: false
    property bool _againFull: false
    property string _statusRaw: ""
    property string _actionText: ""
    property bool _urlOpened: false

    readonly property bool isActive: _desired === -1 ? active : _desired === 1

    function cleanDns(name) {
        const s = String(name || "");
        return s.endsWith(".") ? s.slice(0, -1) : s;
    }

    function shortDns(name) {
        const s = cleanDns(name);
        return s.split(".")[0] || s;
    }

    function firstIp(ips, family) {
        if (!ips || !ips.length)
            return "";
        for (let i = 0; i < ips.length; i++) {
            const ip = String(ips[i] || "");
            if (family === "v6" ? ip.indexOf("fd7a:") === 0 : ip.indexOf("100.") === 0)
                return ip;
        }
        return String(ips[0] || "");
    }

    function osGlyph(os) {
        const value = String(os || "").toLowerCase();
        if (value === "linux")
            return "\u{f17c}";
        if (value === "macos" || value === "ios")
            return "\u{f179}";
        if (value === "windows")
            return "\u{f17a}";
        if (value === "android")
            return "\u{f17b}";
        return "\u{f108}";
    }

    function cleanError(text) {
        const raw = String(text || "").trim();
        if (/access denied/i.test(raw))
            return "Access denied — authorize this user to control Tailscale.";
        const lines = raw.split(/\r?\n/).filter(line => line.trim().length > 0);
        return lines.length > 0 ? lines[0].slice(0, 200) : "Tailscale command failed";
    }

    function parseStatus(raw) {
        let data;
        try {
            data = JSON.parse(raw);
        } catch (e) {
            root.lastError = "Could not parse Tailscale status";
            return;
        }
        root.installed = true;
        root.backendState = data.BackendState || "Unknown";
        root.authUrl = data.AuthURL || "";
        root.active = root.backendState === "Running";
        root.needsLogin = root.backendState === "NeedsLogin";
        if (root._desired !== -1 && root.active === (root._desired === 1))
            root._desired = -1;

        const self = data.Self || {};
        root.selfName = self.HostName || "";
        root.selfDnsName = root.cleanDns(self.DNSName || "");
        root.selfIp = root.firstIp(self.TailscaleIPs || [], "v4");
        root.tailnetName = (data.CurrentTailnet && data.CurrentTailnet.Name) || data.MagicDNSSuffix || "";

        if (root.active)
            root.statusText = "Connected";
        else if (root.needsLogin)
            root.statusText = "Needs login";
        else if (root.backendState === "Stopped")
            root.statusText = "Disconnected";
        else
            root.statusText = root.backendState;

        if (root._fullPeers) {
            const map = data.Peer || {};
            const list = [];
            for (const key in map) {
                const p = map[key] || {};
                const ips = p.TailscaleIPs || [];
                list.push({
                    key: key,
                    // iOS reports every device as "localhost".
                    hostName: p.HostName && p.HostName !== "localhost" ? p.HostName
                        : root.shortDns(p.DNSName) || key,
                    dnsName: root.cleanDns(p.DNSName || ""),
                    ip: root.firstIp(ips, "v4"),
                    ipv6: root.firstIp(ips, "v6"),
                    os: String(p.OS || ""),
                    online: p.Online === true,
                    exitNode: p.ExitNode === true,
                    exitNodeOption: p.ExitNodeOption === true
                });
            }
            list.sort((a, b) => (Number(b.online) - Number(a.online)) || a.hostName.localeCompare(b.hostName));
            root.peers = list;
            root.exitNodes = list.filter(p => p.exitNodeOption);
        } else if (!root.active) {
            root.peers = [];
            root.exitNodes = [];
        }
        root.lastError = "";
    }

    function refresh(full) {
        if (!root.installed)
            return;
        const wantFull = full === true || root.wantPeers;
        if (statusProc.running) {
            root._statusAgain = true;
            root._againFull = wantFull;
            return;
        }
        root._fullPeers = wantFull;
        root._statusRunning = true;
        root._statusRaw = "";
        statusProc.command = wantFull
            ? ["tailscale", "status", "--json"]
            : ["tailscale", "status", "--json", "--peers=false"];
        statusProc.running = true;
        statusWatchdog.restart();
    }

    function maybeOpenUrl(text) {
        if (root._urlOpened)
            return;
        const match = String(text || "").match(/https?:\/\/\S+/);
        if (!match)
            return;
        root._urlOpened = true;
        root.actionStatus = "Finish signing in in your browser…";
        AppLaunch.run(["xdg-open", match[0]]);
    }

    function handleActionOutput(data) {
        root._actionText += String(data || "") + "\n";
        root.maybeOpenUrl(data);
    }

    function runAction(command, label) {
        if (actionProc.running)
            return;
        root._actionText = "";
        root._urlOpened = false;
        root.actionStatus = label || "";
        root.notice = "";
        root.lastError = "";
        root.actionError = "";
        root.actionBusy = true;
        actionProc.command = command;
        actionProc.running = true;
    }

    function down() {
        if (!root.installed || actionProc.running)
            return;
        root._desired = 0;
        root.runAction(["tailscale", "down"], "Disconnecting…");
    }

    function up() {
        if (!root.installed || actionProc.running)
            return;
        if (root.needsLogin && root.authUrl.length > 0) {
            root.notice = "Opening sign-in page…";
            noticeTimer.restart();
            AppLaunch.run(["xdg-open", root.authUrl]);
            return;
        }
        root._desired = 1;
        root.runAction(["tailscale", "up", "--timeout=30s"], "Connecting…");
    }

    function toggle() {
        if (root.isActive)
            root.down();
        else
            root.up();
    }

    function setExitNode(peer) {
        if (!root.isActive || !peer || root.actionBusy)
            return;
        const target = peer.exitNode ? "" : (peer.ip || peer.dnsName);
        if (!peer.exitNode && target === "")
            return;
        root.runAction(
            ["tailscale", "set", "--exit-node=" + target],
            peer.exitNode ? "Clearing exit node…" : "Using " + peer.hostName + " as exit node…"
        );
    }

    function authorizeOperator() {
        const user = Quickshell.env("USER") || Quickshell.env("LOGNAME") || "";
        if (!/^[A-Za-z0-9_][A-Za-z0-9_.-]*$/.test(user))
            return;
        root.runAction(["pkexec", "tailscale", "set", "--operator=" + user], "Authorizing Tailscale control…");
    }

    function copyText(text) {
        const value = String(text || "");
        if (value === "")
            return;
        const escaped = "'" + value.replace(/'/g, "'\\''") + "'";
        Quickshell.execDetached(["sh", "-c", "printf %s " + escaped + " | wl-copy"]);
        root.notice = "Copied " + value;
        noticeTimer.restart();
    }

    Timer {
        interval: root.wantPeers ? 5000 : 15000
        repeat: true
        running: true
        triggeredOnStart: true
        onTriggered: root.refresh(root.wantPeers)
    }

    Timer {
        id: delayedRefresh
        interval: 500
        repeat: false
        onTriggered: root.refresh(root.wantPeers)
    }

    Timer {
        id: noticeTimer
        interval: 1800
        repeat: false
        onTriggered: root.notice = ""
    }

    Timer {
        id: statusWatchdog
        interval: 12000
        repeat: false
        onTriggered: {
            if (statusProc.running) {
                statusProc.running = false;
                root._statusRunning = false;
                root._statusAgain = false;
                root.lastError = "Tailscale status timed out";
            }
        }
    }

    Connections {
        target: Ui

        function onDetailChanged() {
            const open = Ui.detail === "tailscale";
            root.wantPeers = open;
            if (open)
                root.refresh(true);
        }
    }

    Process {
        id: statusProc
        command: []

        stdout: StdioCollector {
            id: statusOut
            waitForEnd: true
            onStreamFinished: root._statusRaw = text
        }
        stderr: StdioCollector {
            id: statusErr
            waitForEnd: true
        }

        onExited: code => {
            statusWatchdog.stop();
            root._statusRunning = false;
            const raw = String(statusOut.text || root._statusRaw || "");
            const err = String(statusErr.text || "");
            if (code === 0 && raw.length > 0) {
                root.parseStatus(raw);
            } else {
                root.installed = code !== 127;
                root.active = false;
                root.needsLogin = false;
                root._desired = -1;
                root.backendState = code === 127 ? "Not installed" : "Stopped";
                root.statusText = code === 127 ? "Not installed" : "Disconnected";
                root.peers = [];
                root.exitNodes = [];
                if (code !== 127)
                    root.lastError = err.trim() || "Tailscale status unavailable";
            }
            if (root._statusAgain) {
                root._statusAgain = false;
                root.refresh(root._againFull === true);
            }
        }
    }

    Process {
        id: actionProc
        command: []

        stdout: SplitParser {
            onRead: data => root.handleActionOutput(data)
        }
        stderr: SplitParser {
            onRead: data => root.handleActionOutput(data)
        }

        onExited: code => {
            root.actionBusy = false;
            root.actionStatus = "";
            if (code !== 0) {
                // Also when sign-in was not finished in time.
                root._desired = -1;
                if (!root._urlOpened)
                    root.actionError = root.cleanError(root._actionText);
            }
            delayedRefresh.restart();
        }
    }
}
