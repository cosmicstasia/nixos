// Active-only status indicator strip. Inactive indicators are revealed on
// hover and clicking any of them performs its natural action. The recording
// indicator folds in the old pulsing REC chip and adds a glow driven by the
// live PipeWire microphone peak while wf-recorder is running.
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.Pipewire
import Quickshell.Wayland
import "../../Ui"
import "../.."

BarWidget {
    id: root

    property bool dndOn: NotifState.dnd
    property bool nightLightOn: false
    property string nightLightMode: ""
    property bool nightToggling: false
    property bool overlayHovered: false
    property string overlayHoveredId: ""
    property bool keepAwake: Ui.caffeine
    property int reminderCount: 0
    property string reminderTooltip: ""
    property bool recording: false
    property bool remoteActive: false
    property string remotePeers: ""
    property real micLevel: 0
    property bool hoverHeld: false
    readonly property int hoveredIndex: {
        if (!root.hovered || root.pointerX < 0 || root.orderedIds.length === 0)
            return -1;
        const idx = Math.floor(root.pointerX / root.slotSize);
        return idx >= 0 && idx < root.orderedIds.length ? idx : -1;
    }

    readonly property var allIds: ["dnd", "nightlight", "awake", "reminders", "recording", "remote"]
    readonly property bool reveal: root.hovered || root.hoverHeld || root.overlayHovered
    readonly property var activeMap: ({
        dnd: root.dndOn,
        nightlight: root.nightLightOn,
        awake: root.keepAwake,
        reminders: root.reminderCount > 0,
        recording: root.recording,
        remote: root.remoteActive
    })
    readonly property var activeIds: {
        const out = [];
        for (let i = 0; i < root.allIds.length; i++) {
            const id = root.allIds[i];
            if (root.activeMap[id] === true)
                out.push(id);
        }
        return out;
    }
    readonly property var orderedIds: root.activeIds
    readonly property int slotSize: 22
    readonly property string hoveredId: {
        if (root.hoveredIndex < 0 || root.hoveredIndex >= root.orderedIds.length)
            return "";
        return String(root.orderedIds[root.hoveredIndex]);
    }
    readonly property string activeTooltipId: root.overlayHoveredId !== ""
        ? root.overlayHoveredId : root.hoveredId
    readonly property string tooltipText: root.tooltipFor(root.activeTooltipId)

    readonly property var micSource: Pipewire.defaultAudioSource
    readonly property bool listening: root.recording && root.micSource !== null && root.micSource !== undefined

    implicitWidth: root.orderedIds.length > 0 ? root.orderedIds.length * root.slotSize : 12
    implicitHeight: 22

    function isActive(id) {
        switch (id) {
        case "dnd": return root.dndOn;
        case "nightlight": return root.nightLightOn;
        case "awake": return root.keepAwake;
        case "reminders": return root.reminderCount > 0;
        case "recording": return root.recording;
        case "remote": return root.remoteActive;
        }
        return false;
    }

    function glyphFor(id) {
        switch (id) {
        case "dnd": return "\u{f009b}";
        case "nightlight": return "\u{f0594}";
        case "awake": return "\u{f0176}";
        case "reminders": return "\u{f0f3}";
        case "recording": return "\u{f044a}";
        case "remote": return "\u{f08b}";
        }
        return "";
    }

    function colorFor(id) {
        switch (id) {
        case "dnd": return Theme.base0E;
        case "nightlight": return Theme.base09;
        case "awake": return Theme.base0D;
        case "reminders": return Theme.base0A;
        case "recording": return Theme.base08;
        case "remote": return Theme.base08;
        }
        return Theme.base05;
    }

    function tooltipFor(id) {
        switch (id) {
        case "dnd":
            return root.dndOn ? "Do not disturb · click to allow notifications" : "Do not disturb · click to enable";
        case "nightlight":
            if (root.nightLightOn) {
                return root.nightLightMode === "manual"
                    ? "Night light on (manual) · click to turn off"
                    : "Night light on · click to turn off";
            }
            return root.nightLightMode === "auto-waiting"
                ? "Night light off · auto at sunset · click to warm now"
                : "Night light off · click to turn on";
        case "awake":
            return root.keepAwake ? "Keep awake on · click to allow idle" : "Keep awake off · click to inhibit idle";
        case "reminders":
            if (root.reminderCount > 0)
                return root.reminderTooltip.length > 0 ? root.reminderTooltip : "Pending reminders · click to show";
            return "Reminders · click to set";
        case "recording":
            if (root.recording)
                return "Recording · mic " + Math.round(root.micLevel * 100) + "% · click to stop";
            return "Screen recording · click to start";
        case "remote":
            return root.remoteActive
                ? "Remote session" + (root.remotePeers.length > 0 ? " from " + root.remotePeers : "") + " · click for details"
                : "No remote session";
        }
        return "";
    }

    function followPeak(peak) {
        if (!root.listening) {
            root.micLevel = 0;
            return;
        }
        const value = Number(peak || 0);
        const level = value > 0
            ? Math.max(0, Math.min(1, (60 * Math.log(value) / Math.LN10 + 45) / 30))
            : 0;
        root.micLevel = level > root.micLevel ? level : root.micLevel + (level - root.micLevel) * 0.15;
    }

    function run(cmd) {
        Quickshell.execDetached(cmd);
    }

    function refreshReminders() {
        if (!reminderProc.running)
            reminderProc.running = true;
    }

    function refreshRecording() {
        if (!recCheck.running)
            recCheck.running = true;
    }

    function refreshNightLight() {
        if (root.nightToggling || nightCheck.running)
            return;
        nightCheck.running = true;
    }

    function applyNightLight(raw, code) {
        if (code !== 0) {
            root.nightLightOn = false;
            root.nightLightMode = "";
            return;
        }
        try {
            const data = JSON.parse(String(raw || "{}"));
            root.nightLightOn = data.on === true;
            root.nightLightMode = String(data.mode || "");
        } catch (e) {
            root.nightLightOn = false;
            root.nightLightMode = "";
        }
    }

    function toggleNightLight() {
        if (nightToggleProc.running)
            return;
        root.nightToggling = true;
        root.nightLightOn = !root.nightLightOn;
        nightToggleProc.running = false;
        nightToggleProc.command = ["night-light", "toggle"];
        nightToggleProc.running = true;
    }

    function nightLightSummary() {
        return JSON.stringify({
            on: root.nightLightOn,
            mode: root.nightLightMode,
            toggling: root.nightToggling
        });
    }

    function refreshRemote() {
        if (!remoteProc.running)
            remoteProc.running = true;
    }

    function showReminders() {
        if (!reminderShowProc.running)
            reminderShowProc.running = true;
    }

    function clearReminders() {
        if (!reminderClearProc.running)
            reminderClearProc.running = true;
    }

    function openRemindersPanel() {
        if (root.pluginHost && typeof root.pluginHost.togglePlugin === "function")
            root.pluginHost.togglePlugin("reminders", "");
        else
            root.run(["qs", "-c", "main", "ipc", "call", "plugins", "toggle", "reminders"]);
    }

    function performAction(id, mouse) {
        switch (id) {
        case "dnd":
            NotifState.dnd = !NotifState.dnd;
            break;
        case "nightlight":
            root.toggleNightLight();
            break;
        case "awake":
            Ui.caffeine = !Ui.caffeine;
            break;
        case "reminders":
            if (mouse && mouse.button === Qt.RightButton && root.reminderCount > 0) {
                root.clearReminders();
            } else if (root.reminderCount > 0) {
                root.showReminders();
            } else {
                root.openRemindersPanel();
            }
            break;
        case "recording":
            // `screenrec` sends SIGINT to wf-recorder when one is running and
            // starts a region recording otherwise, preserving the old REC
            // chip's stop-recording click.
            root.run(["screenrec"]);
            recKick.restart();
            break;
        case "remote":
            if (root.remoteActive) {
                const body = root.remotePeers.length > 0
                    ? "Remote session from " + root.remotePeers
                    : "An SSH or Tailscale SSH session is active";
                root.run(["notify-send", "-a", "Remote session", "Remote session", body]);
            }
            break;
        }
    }

    onHoveredChanged: {
        if (root.hovered) {
            hoverHide.stop();
            root.hoverHeld = true;
        } else if (!root.overlayHovered) {
            hoverHide.restart();
        }
    }

    onListeningChanged: if (!root.listening)
        root.micLevel = 0;

    Component.onCompleted: {
        root.refreshReminders();
        root.refreshRecording();
        root.refreshNightLight();
        root.refreshRemote();
    }

    Timer {
        id: hoverHide
        interval: 220
        repeat: false
        onTriggered: if (!root.hovered && !root.overlayHovered)
            root.hoverHeld = false
    }

    Timer {
        id: statePoll
        interval: 2000
        running: true
        repeat: true
        onTriggered: {
            root.refreshNightLight();
            root.refreshRecording();
        }
    }

    Timer {
        id: reminderPoll
        interval: 3000
        running: true
        repeat: true
        onTriggered: root.refreshReminders()
    }

    Timer {
        id: remotePoll
        interval: 4500
        running: true
        repeat: true
        onTriggered: root.refreshRemote()
    }

    Timer {
        id: recKick
        interval: 450
        repeat: false
        onTriggered: root.refreshRecording()
    }

    Timer {
        id: reminderKick
        interval: 180
        repeat: false
        onTriggered: root.refreshReminders()
    }

    Process {
        id: reminderProc
        command: ["reminder", "list", "--json"]
        stdout: StdioCollector {
            waitForEnd: true
            onStreamFinished: {
                let data = null;
                try { data = JSON.parse(String(text || "")); } catch (e) { data = null; }
                if (!data || typeof data !== "object") {
                    root.reminderCount = 0;
                    root.reminderTooltip = "";
                    return;
                }
                root.reminderCount = Number(data.count || 0);
                root.reminderTooltip = String(data.tooltip || "");
            }
        }
        onExited: function(exitCode) {
            if (exitCode !== 0) {
                root.reminderCount = 0;
                root.reminderTooltip = "";
            }
        }
    }

    Process {
        id: reminderShowProc
        command: ["reminder", "show"]
        onExited: reminderKick.restart()
    }

    Process {
        id: reminderClearProc
        command: ["reminder", "clear"]
        onExited: reminderKick.restart()
    }

    Process {
        id: recCheck
        command: ["pgrep", "-x", "wf-recorder"]
        onExited: function(code) {
            root.recording = code === 0;
        }
    }

    Process {
        id: nightCheck
        command: ["night-light", "status", "--json"]
        stdout: StdioCollector {
            id: nightOut
            waitForEnd: true
        }
        onExited: function(code) {
            root.applyNightLight(String(nightOut.text || ""), code);
        }
    }

    Process {
        id: nightToggleProc
        stdout: StdioCollector {
            id: nightToggleOut
            waitForEnd: true
        }
        onExited: function(code) {
            root.nightToggling = false;
            root.applyNightLight(String(nightToggleOut.text || ""), code);
            if (code !== 0)
                root.refreshNightLight();
        }
    }

    Process {
        id: remoteProc
        command: ["remote-session-status"]
        stdout: StdioCollector {
            waitForEnd: true
            onStreamFinished: {
                const lines = String(text || "").split("\n")
                    .map(line => line.trim())
                    .filter(line => line.length > 0);
                root.remotePeers = lines.join(", ");
                root.remoteActive = lines.length > 0;
            }
        }
        onExited: function(code) {
            if (code !== 0) {
                root.remoteActive = false;
                root.remotePeers = "";
            }
        }
    }

    PwObjectTracker {
        objects: root.listening ? [root.micSource] : []
    }

    PwNodePeakMonitor {
        node: root.listening ? root.micSource : null
        enabled: root.listening
        onPeakChanged: root.followPeak(peak)
    }

    Row {
        id: strip
        anchors.left: parent.left
        anchors.verticalCenter: parent.verticalCenter
        spacing: 0

        Repeater {
            model: root.orderedIds

            Item {
                id: slot
                required property string modelData
                required property int index
                readonly property bool active: root.isActive(modelData)
                width: root.slotSize
                height: 22

                // Microphone-driven glow behind the recording glyph.
                Rectangle {
                    visible: slot.modelData === "recording" && root.recording && root.micLevel > 0.02
                    readonly property real size: 12 + 10 * root.micLevel
                    width: size
                    height: size
                    radius: size / 2
                    anchors.centerIn: parent
                    color: Theme.base08
                    opacity: 0.22 + 0.55 * root.micLevel
                }

                Text {
                    id: glyph
                    anchors.centerIn: parent
                    text: root.glyphFor(slot.modelData)
                    color: root.colorFor(slot.modelData)
                    opacity: slot.active ? 1 : 0.45
                    font.family: Theme.font
                    font.pixelSize: 14
                }

                // While recording without a strong signal, keep a gentle pulse
                // so the red icon still reads as live.
                SequentialAnimation on opacity {
                    running: slot.modelData === "recording" && root.recording
                    loops: Animation.Infinite
                    alwaysRunToEnd: false
                    NumberAnimation { to: 0.72; duration: 650 }
                    NumberAnimation { to: 1.0; duration: 650 }
                    onRunningChanged: if (!running)
                        slot.opacity = 1
                }

                Text {
                    visible: slot.modelData === "reminders" && root.reminderCount > 1
                    anchors.right: parent.right
                    anchors.rightMargin: 1
                    anchors.bottom: parent.bottom
                    anchors.bottomMargin: 0
                    text: root.reminderCount
                    color: Theme.base05
                    font.family: Theme.font
                    font.pixelSize: 8
                    font.bold: true
                }
            }
        }
    }

    onClicked: function(mouse) {
        if (mouse.x < 0 || root.orderedIds.length === 0)
            return;
        const idx = Math.floor(mouse.x / root.slotSize);
        if (idx < 0 || idx >= root.orderedIds.length)
            return;
        root.performAction(String(root.orderedIds[idx]), mouse);
    }

    // Hovering the active strip reveals all toggles in a small overlay under
    // the bar. Keeping the revealed icons out of the bar layout prevents the
    // strip from changing width and shifting icons out from under the pointer.
    PanelWindow {
        id: togglePanel
        visible: root.reveal
        screen: root.bar ? root.bar.screen : null
        color: "transparent"
        anchors {
            top: true
            left: true
        }
        readonly property real anchorX: {
            if (!root.bar) return root.width / 2;
            var p = root.mapToItem(null, root.width / 2, 0);
            return p.x;
        }
        readonly property real screenWidth: root.bar && root.bar.screen
            ? root.bar.screen.width : 1920
        margins {
            top: 38
            left: Math.max(8, Math.min(
                togglePanel.screenWidth - toggleCard.implicitWidth - 8,
                togglePanel.anchorX - toggleCard.implicitWidth / 2))
        }
        implicitWidth: toggleCard.implicitWidth
        implicitHeight: toggleCard.implicitHeight
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.namespace: "indicator-toggles"
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

        Rectangle {
            id: toggleCard
            color: Theme.base00
            radius: 10
            border.width: 1
            border.color: root.tint(Theme.base0D, 0.4)
            implicitWidth: 320
            implicitHeight: toggleColumn.implicitHeight + 16

            MouseArea {
                anchors.fill: parent
                hoverEnabled: true
                acceptedButtons: Qt.NoButton
                onEntered: {
                    root.overlayHovered = true;
                    hoverHide.stop();
                }
                onExited: {
                    root.overlayHovered = false;
                    root.overlayHoveredId = "";
                    hoverHide.restart();
                }
            }

            Column {
                id: toggleColumn
                anchors.centerIn: parent
                spacing: 6

                Row {
                    id: toggleRow
                    anchors.horizontalCenter: parent.horizontalCenter
                    spacing: 2

                    Repeater {
                        model: root.allIds

                        Item {
                            id: overlaySlot
                            required property string modelData
                            readonly property bool active: root.isActive(modelData)
                            readonly property bool hot: root.overlayHoveredId === modelData
                            width: root.slotSize
                            height: 28

                            Rectangle {
                                anchors.fill: parent
                                radius: 5
                                color: overlaySlot.hot ? Theme.base01 : "transparent"
                            }

                            Text {
                                anchors.centerIn: parent
                                text: root.glyphFor(overlaySlot.modelData)
                                color: root.colorFor(overlaySlot.modelData)
                                opacity: overlaySlot.active ? 1 : 0.55
                                font.family: Theme.font
                                font.pixelSize: 14
                            }

                            MouseArea {
                                anchors.fill: parent
                                hoverEnabled: true
                                acceptedButtons: Qt.LeftButton | Qt.RightButton
                                onEntered: {
                                    root.overlayHovered = true;
                                    root.overlayHoveredId = overlaySlot.modelData;
                                    hoverHide.stop();
                                }
                                onExited: {
                                    if (root.overlayHoveredId === overlaySlot.modelData)
                                        root.overlayHoveredId = "";
                                }
                                onClicked: function(mouse) {
                                    root.performAction(overlaySlot.modelData, mouse);
                                }
                            }
                        }
                    }
                }

                Text {
                    id: tooltipLabel
                    width: toggleCard.width - 20
                    horizontalAlignment: Text.AlignHCenter
                    visible: text.length > 0
                    text: root.tooltipText
                    textFormat: Text.PlainText
                    wrapMode: Text.WordWrap
                    color: Theme.base05
                    font.family: Theme.font
                    font.pixelSize: 11
                }
            }
        }
    }
}
