// Pending reminders, shared by the indicator strip and the reminders widget.
pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: root

    property int count: 0
    property var reminders: []
    property string tooltip: ""
    property bool _again: false

    function refresh() {
        if (listProc.running)
            root._again = true;
        else
            listProc.running = true;
    }

    function run(args) {
        if (actionProc.running)
            return;
        actionProc.command = ["reminder"].concat(args);
        actionProc.running = true;
    }

    function show() { root.run(["show"]); }
    function clear() { root.run(["clear"]); }
    function set(minutes, message) {
        root.run(message ? ["set", minutes, message] : ["set", minutes]);
    }

    Timer {
        interval: 15000
        running: true
        repeat: true
        triggeredOnStart: true
        onTriggered: root.refresh()
    }

    Process {
        id: listProc
        command: ["reminder", "list", "--json"]
        stdout: StdioCollector { id: listOut; waitForEnd: true }
        onExited: code => {
            let data = null;
            if (code === 0) {
                try { data = JSON.parse(String(listOut.text || "")); } catch (e) { data = null; }
            }
            root.count = data ? Number(data.count || 0) : 0;
            root.reminders = data && Array.isArray(data.reminders) ? data.reminders : [];
            root.tooltip = data ? String(data.tooltip || "") : "";
            if (root._again) {
                root._again = false;
                listProc.running = true;
            }
        }
    }

    Process {
        id: actionProc
        onExited: root.refresh()
    }
}
