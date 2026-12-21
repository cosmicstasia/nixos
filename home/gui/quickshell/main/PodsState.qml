// Shared AirPods state for the bar widget and its popup panel.
// Superwhisper Pods (podsd) writes the status JSON; controls use `pods set`.
pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: root

    property bool daemonReachable: false
    property bool connected: false
    property string deviceName: ""
    property string modelName: ""
    property int modelInt: 0
    property bool isProSeries: false
    property bool isHeadset: false
    property bool supportsNoiseOff: true
    property bool supportsNoiseControl: true
    property bool supportsAdaptive: false
    property bool supportsConversationalAwareness: false
    property bool supportsOneBudANC: false
    property int noiseMode: -1
    property int adaptiveNoiseLevel: 0
    property bool oneBudANC: false
    property bool conversationalAwareness: false
    property int earDetectionBehavior: 0
    property string mic: ""
    property string micDictation: ""
    property int lidState: 2
    property var leftPod: ({ level: -1, charging: false, inEar: false })
    property var rightPod: ({ level: -1, charging: false, inEar: false })
    property var caseBattery: ({ level: -1, charging: false })
    property var headsetBattery: ({ level: -1, charging: false })
    property bool schemaUnsupported: false
    property string lastError: ""
    property string actionStatus: ""

    readonly property string stateHome: Quickshell.env("XDG_STATE_HOME")
        || (Quickshell.env("HOME") + "/.local/state")
    readonly property string stateDirectory: stateHome + "/pods"
    readonly property string statePath: stateDirectory + "/status.json"
    readonly property bool hasAirPods: daemonReachable && connected
    readonly property bool hasBattery: daemonReachable && (isHeadset
        ? headsetBattery.level !== -1
        : (leftPod.level !== -1 || rightPod.level !== -1 || caseBattery.level !== -1))
    // The bar shows the mark only while AirPods are connected or reporting battery nearby.
    readonly property bool available: hasAirPods || hasBattery

    readonly property string variant: isHeadset ? "max" : isProSeries ? "pro" : "buds"
    readonly property string displayName: modelName || deviceName || "AirPods"
    readonly property string micCue: !hasAirPods ? ""
        : micDictation === "streaming" ? "Dictating"
        : mic === "recording" ? "Microphone in use"
        : ""

    readonly property var modes: {
        if (!supportsNoiseControl)
            return [];
        const out = [];
        if (supportsNoiseOff)
            out.push(0);
        out.push(2);
        if (supportsAdaptive)
            out.push(3);
        out.push(1);
        return out;
    }

    readonly property string noiseModeName: noiseMode === 0 ? "Off"
        : noiseMode === 1 ? "Noise Cancellation"
        : noiseMode === 2 ? "Transparency"
        : noiseMode === 3 ? "Adaptive"
        : "Unknown"

    readonly property int lowestLevel: {
        const pods = isHeadset ? [headsetBattery] : [leftPod, rightPod];
        const levels = pods.filter(p => p.level !== -1).map(p => p.level);
        return levels.length > 0 ? Math.min.apply(null, levels) : -1;
    }

    readonly property bool lowBattery: {
        const pods = isHeadset ? [headsetBattery] : [leftPod, rightPod];
        return daemonReachable && pods.some(p => p.level !== -1 && p.level <= 20 && !p.charging);
    }

    readonly property string lidLabel: lidState === 0 ? "Lid open"
        : lidState === 1 ? "Lid closed"
        : ""

    readonly property var earChoices: isHeadset ? [
        { label: "Pause when removed", sets: 0, covers: [0, 1] },
        { label: "Never pause", sets: 2, covers: [2] }
    ] : [
        { label: "Pause when one is out", sets: 0, covers: [0] },
        { label: "Pause when both are out", sets: 1, covers: [1] },
        { label: "Never pause", sets: 2, covers: [2] }
    ]

    property var _holds: null
    property var _queued: []
    property string _runningField: ""
    property bool _rereadState: false

    function defaultPod() {
        return { level: -1, charging: false, inEar: false };
    }

    function podFrom(raw) {
        const pod = defaultPod();
        if (!raw || typeof raw !== "object" || raw.available !== true)
            return pod;
        const level = parseInt(raw.level, 10);
        pod.level = isFinite(level) ? Math.max(-1, Math.min(100, level)) : -1;
        pod.charging = raw.charging === true;
        pod.inEar = raw.in_ear === true;
        return pod;
    }

    function intOr(value, fallback) {
        const n = parseInt(value, 10);
        return isFinite(n) ? n : fallback;
    }

    function boolOr(value, fallback) {
        return value === undefined ? fallback : value === true;
    }

    function refresh() {
        if (stateReader.running) {
            _rereadState = true;
            return;
        }
        stateReader.running = true;
    }

    function stateGone() {
        daemonReachable = false;
        connected = false;
        deviceName = "";
        modelName = "";
        modelInt = 0;
        isProSeries = false;
        isHeadset = false;
        mic = "";
        micDictation = "";
        schemaUnsupported = false;
        lastError = "";
        _holds = null;
        settleTimer.stop();
    }

    function applyLine(raw) {
        let parsed;
        try {
            parsed = JSON.parse(String(raw || "").trim());
        } catch (e) {
            daemonReachable = true;
            connected = false;
            schemaUnsupported = false;
            lastError = "Could not read the Pods status file";
            return;
        }
        if (!parsed || typeof parsed !== "object" || parsed.schema_version === undefined) {
            daemonReachable = true;
            connected = false;
            schemaUnsupported = false;
            lastError = "The Pods status file carried no schema_version";
            return;
        }

        const schema = intOr(parsed.schema_version, 0);
        if (schema > 1) {
            daemonReachable = true;
            connected = false;
            schemaUnsupported = true;
            lastError = "Pods speaks status schema " + schema + "; this widget reads 1";
            return;
        }

        daemonReachable = true;
        schemaUnsupported = false;
        lastError = "";
        connected = parsed.connected === true;
        deviceName = String(parsed.device_name || "");
        modelName = String(parsed.model_name || "");
        modelInt = intOr(parsed.model_int, 0);
        isProSeries = parsed.is_pro_series === true;
        isHeadset = parsed.is_headset === true;
        supportsNoiseOff = parsed.supports_noise_off !== false;
        supportsNoiseControl = boolOr(parsed.supports_noise_control, true);
        supportsAdaptive = boolOr(parsed.supports_adaptive, isProSeries);
        supportsConversationalAwareness = boolOr(parsed.supports_conversational_awareness, isProSeries);
        supportsOneBudANC = boolOr(parsed.supports_one_bud_anc, isProSeries);
        mic = typeof parsed.mic === "string" ? parsed.mic : "";
        micDictation = typeof parsed.mic_dictation === "string" ? parsed.mic_dictation : "";
        lidState = intOr(parsed.lid_state, 2);
        leftPod = podFrom(parsed.left);
        rightPod = podFrom(parsed.right);
        const caseRaw = podFrom(parsed["case"]);
        caseBattery = { level: caseRaw.level, charging: caseRaw.charging };
        const headsetRaw = podFrom(parsed.headset);
        headsetBattery = { level: headsetRaw.level, charging: headsetRaw.charging };

        const settled = settleHolds({
            noiseMode: intOr(parsed.noise_mode, -1),
            adaptiveNoiseLevel: intOr(parsed.adaptive_noise_level, 0),
            oneBudANC: parsed.one_bud_anc_mode === true,
            conversationalAwareness: parsed.conversational_awareness === true,
            earDetectionBehavior: intOr(parsed.ear_detection_behavior, 0)
        });
        noiseMode = settled.noiseMode;
        adaptiveNoiseLevel = settled.adaptiveNoiseLevel;
        oneBudANC = settled.oneBudANC;
        conversationalAwareness = settled.conversationalAwareness;
        earDetectionBehavior = settled.earDetectionBehavior;
    }

    function settleHolds(status) {
        if (!_holds)
            return status;
        const shown = {};
        for (const key in status)
            shown[key] = status[key];
        let left = null;
        for (const field in _holds) {
            if (Object.prototype.hasOwnProperty.call(status, field) && status[field] === _holds[field])
                continue;
            shown[field] = _holds[field];
            if (!left)
                left = {};
            left[field] = _holds[field];
        }
        _holds = left;
        if (!left)
            settleTimer.stop();
        return shown;
    }

    function holdChange(field, value) {
        const next = {};
        if (_holds) {
            for (const key in _holds)
                next[key] = _holds[key];
        }
        next[field] = value;
        _holds = next;
        root[field] = value;
        settleTimer.restart();
    }

    function releaseHold(field) {
        if (!_holds || _queued.some(item => item.field === field))
            return;
        const next = {};
        let any = false;
        for (const key in _holds) {
            if (key === field)
                continue;
            next[key] = _holds[key];
            any = true;
        }
        _holds = any ? next : null;
        if (!any)
            settleTimer.stop();
    }

    function send(field, value, key, val) {
        if (!hasAirPods)
            return;
        const entry = { field: field, value: value, command: ["pods", "set", key, val] };
        if (commandProcess.running) {
            holdChange(field, value);
            _queued = _queued.filter(item => item.field !== field).concat([entry]);
            return;
        }
        runEntry(entry);
    }

    function runEntry(entry) {
        _holds = _holds || {};
        holdChange(entry.field, entry.value);
        _runningField = entry.field;
        commandProcess.command = entry.command;
        commandProcess.running = true;
    }

    function setNoiseMode(mode) {
        if (root.modes.indexOf(mode) < 0)
            return;
        const values = ["off", "anc", "transparency", "adaptive"];
        if (mode < 0 || mode >= values.length)
            return;
        send("noiseMode", mode, "noise", values[mode]);
    }

    function cycleNoiseMode() {
        if (!hasAirPods || root.modes.length === 0)
            return;
        const at = root.modes.indexOf(noiseMode);
        setNoiseMode(at < 0 ? root.modes[0] : root.modes[(at + 1) % root.modes.length]);
    }

    function setAdaptiveNoiseLevel(level) {
        const clamped = Math.max(0, Math.min(100, Math.round(level)));
        send("adaptiveNoiseLevel", clamped, "adaptive_level", String(clamped));
    }

    function setConversationalAwareness(enabled) {
        send("conversationalAwareness", enabled, "conversational_awareness", enabled ? "true" : "false");
    }

    function setOneBudANC(enabled) {
        send("oneBudANC", enabled, "one_bud_anc", enabled ? "true" : "false");
    }

    function setEarDetectionBehavior(behavior) {
        const values = ["one", "both", "off"];
        if (behavior < 0 || behavior >= values.length)
            return;
        send("earDetectionBehavior", behavior, "ear_detection", values[behavior]);
    }

    function cycleEarDetection() {
        if (!hasAirPods)
            return;
        const choices = root.earChoices;
        let at = -1;
        for (let i = 0; i < choices.length; i++) {
            if (choices[i].covers.indexOf(earDetectionBehavior) >= 0) {
                at = i;
                break;
            }
        }
        const next = choices[(at + 1) % choices.length];
        setEarDetectionBehavior(next.sets);
    }

    function errorText(raw, code) {
        const lines = String(raw || "").trim().split(/\r?\n/).filter(line => line.trim().length > 0);
        if (lines.length > 0)
            return lines[0].replace(/^Error:\s*/i, "").slice(0, 160);
        return code === 127 ? "pods command not found" : "Could not update AirPods";
    }

    function rearmStateWatch() {
        stateWatch.watchChanges = false;
        stateWatch.watchChanges = true;
        refresh();
    }

    Timer {
        id: settleTimer
        interval: 4000
        repeat: false
        onTriggered: {
            root._holds = null;
            root.refresh();
        }
    }

    Timer {
        id: actionStatusTimer
        interval: 2600
        repeat: false
        onTriggered: root.actionStatus = ""
    }

    FileView {
        id: stateWatch
        path: root.statePath
        watchChanges: true
        preload: false
        printErrors: false
        onFileChanged: root.refresh()
    }

    FileView {
        id: stateDirectoryWatch
        path: root.stateDirectory
        watchChanges: !root.daemonReachable
        preload: false
        printErrors: false
        onFileChanged: root.rearmStateWatch()
    }

    FileView {
        id: stateHomeWatch
        path: root.stateHome
        watchChanges: !root.daemonReachable
        preload: false
        printErrors: false
        onFileChanged: {
            stateDirectoryWatch.watchChanges = false;
            stateDirectoryWatch.watchChanges = Qt.binding(() => !root.daemonReachable);
            root.rearmStateWatch();
        }
    }

    Process {
        id: stateReader
        running: false
        command: ["head", "-c", "65536", "--", root.statePath]
        stdout: StdioCollector {
            id: stateOut
            waitForEnd: true
        }
        onExited: code => {
            if (code !== 0)
                root.stateGone();
            else
                root.applyLine(stateOut.text);
            if (root._rereadState) {
                root._rereadState = false;
                root.refresh();
            }
        }
    }

    Process {
        id: commandProcess
        running: false
        command: []
        stderr: StdioCollector {
            id: commandErr
            waitForEnd: true
        }
        onExited: code => {
            if (code !== 0) {
                root.releaseHold(root._runningField);
                root.refresh();
                root.actionStatus = "";
                root.actionStatus = root.errorText(commandErr.text, code);
                actionStatusTimer.restart();
            }
            if (root._queued.length > 0) {
                const next = root._queued[0];
                root._queued = root._queued.slice(1);
                root.runEntry(next);
            }
        }
    }

    Component.onCompleted: refresh()
}
