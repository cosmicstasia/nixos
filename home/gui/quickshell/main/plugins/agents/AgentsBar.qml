// Compact AI agent summary for the bar: the fullest rate-limit window, or
// today's tokens across agents. Hidden entirely when no provider has data.
// Click opens the agents panel; right-click refreshes.
import QtQuick
import Quickshell
import Quickshell.Io
import "../../Ui"
import "../.."
import "Model.js" as Model

BarWidget {
    id: root

    property var report: ({ schemaVersion: 1, generatedAt: "", generatedAtMs: 0, providers: [] })
    property bool loading: false

    readonly property int refreshIntervalSec: Math.max(30,
        Number(root.setting("refreshIntervalSec", 900)) || 900)
    readonly property bool hasData: Model.hasData(root.report)
    readonly property string summary: Model.summary(root.report)

    visible: root.hasData
    implicitWidth: root.hasData ? chip.implicitWidth : 0
    implicitHeight: 22

    function refresh(arg) {
        if (proc.running)
            return "busy";
        root.loading = true;
        proc.command = ["agent-usage"];
        proc.running = true;
        return "ok";
    }

    function applyReport(raw) {
        const parsed = Model.parseReport(raw);
        root.loading = false;
        if (parsed.providers.length > 0)
            root.report = parsed;
    }

    Component.onCompleted: root.refresh()

    Process {
        id: proc
        stdout: StdioCollector {
            id: procOut
            waitForEnd: true
        }
        onExited: function(code) {
            if (code === 0 || String(procOut.text || "").length > 0)
                root.applyReport(String(procOut.text || ""));
            else
                root.loading = false;
        }
    }

    Timer {
        interval: root.refreshIntervalSec * 1000
        running: true
        repeat: true
        onTriggered: root.refresh()
    }

    Rectangle {
        id: chip
        anchors.fill: parent
        radius: 6
        color: root.hovered || root.panelOpen ? Theme.base01 : "transparent"
        implicitWidth: chipRow.implicitWidth + 14
        implicitHeight: 22

        Behavior on color {
            ColorAnimation { duration: 120 }
        }

        Row {
            id: chipRow
            anchors.centerIn: parent
            spacing: 5

            Text {
                text: "\u{f06a9}"
                color: Theme.base0D
                font.family: Theme.font
                font.pixelSize: 13
                verticalAlignment: Text.AlignVCenter
            }
            Text {
                textFormat: Text.PlainText
                text: root.summary
                color: Theme.base05
                font.family: Theme.font
                font.pixelSize: 12
                verticalAlignment: Text.AlignVCenter
            }
        }
    }

    onClicked: function(mouse) {
        if (mouse.button === Qt.RightButton)
            root.refresh();
        else
            root.openPanel();
    }
}
