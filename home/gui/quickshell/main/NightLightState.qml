// Night light state shared by the indicator strip and Quick Settings, so one
// slow poll serves both and a toggle in either shows in the other at once.
pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: root

    property bool on: false
    property string mode: "" // "auto" | "auto-waiting" | "manual" | "off"
    readonly property bool toggling: toggleProc.running

    function apply(raw, code) {
        let data = {};
        if (code === 0) {
            try { data = JSON.parse(String(raw || "{}")); } catch (e) { data = {}; }
        }
        root.on = data.on === true;
        root.mode = String(data.mode || "");
    }

    function refresh() {
        if (!toggleProc.running && !statusProc.running)
            statusProc.running = true;
    }

    function toggle() {
        if (toggleProc.running)
            return;
        // A status read already under way would report the old state.
        statusProc.running = false;
        root.on = !root.on;
        toggleProc.running = true;
    }

    Timer {
        interval: 30000
        running: true
        repeat: true
        triggeredOnStart: true
        onTriggered: root.refresh()
    }

    Process {
        id: statusProc
        command: ["night-light", "status", "--json"]
        stdout: StdioCollector { id: statusOut; waitForEnd: true }
        onExited: code => {
            if (!toggleProc.running)
                root.apply(statusOut.text, code);
        }
    }

    Process {
        id: toggleProc
        command: ["night-light", "toggle"]
        stdout: StdioCollector { id: toggleOut; waitForEnd: true }
        onExited: code => root.apply(toggleOut.text, code)
    }
}
