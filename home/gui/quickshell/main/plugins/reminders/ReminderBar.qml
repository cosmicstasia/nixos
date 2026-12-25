// Bar indicator shown while reminders are pending. Left click lists pending
// reminders in a notification (or opens the overlay when there are none),
// right click clears them, and hover shows a tooltip with every pending timer.
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import "../../Ui"
import "../.."

BarWidget {
    id: root

    property var reminders: []
    property int reminderCount: 0
    property string tooltipText: ""

    readonly property bool hasReminders: root.reminderCount > 0

    visible: root.hasReminders
    implicitWidth: root.hasReminders ? 26 : 0
    implicitHeight: 22

    function refresh() {
        if (!listProc.running)
            listProc.running = true;
    }

    function update(raw) {
        let data = null;
        try { data = JSON.parse(String(raw || "")); } catch (e) { data = null; }
        if (!data || typeof data !== "object") {
            root.reminderCount = 0;
            root.reminders = [];
            root.tooltipText = "";
            return;
        }
        root.reminderCount = Number(data.count || 0);
        root.reminders = Array.isArray(data.reminders) ? data.reminders : [];
        root.tooltipText = String(data.tooltip || "");
    }

    function showReminders() {
        if (!showProc.running)
            showProc.running = true;
    }

    function clearReminders() {
        if (!clearProc.running)
            clearProc.running = true;
    }

    Component.onCompleted: refresh()

    Timer {
        interval: 3000
        running: true
        repeat: true
        triggeredOnStart: true
        onTriggered: root.refresh()
    }

    Process {
        id: listProc
        command: ["reminder", "list", "--json"]
        stdout: StdioCollector {
            waitForEnd: true
            onStreamFinished: root.update(text)
        }
        onExited: function(exitCode) {
            if (exitCode !== 0) {
                root.reminderCount = 0;
                root.reminders = [];
                root.tooltipText = "";
            }
        }
    }

    Process {
        id: showProc
        command: ["reminder", "show"]
        onExited: refreshTimer.restart()
    }

    Process {
        id: clearProc
        command: ["reminder", "clear"]
        onExited: refreshTimer.restart()
    }

    Timer {
        id: refreshTimer
        interval: 150
        repeat: false
        onTriggered: root.refresh()
    }

    onClicked: function(mouse) {
        if (!root.hasReminders) {
            if (mouse.button !== Qt.RightButton)
                root.openPanel();
            return;
        }
        if (mouse.button === Qt.RightButton)
            root.clearReminders();
        else
            root.showReminders();
    }

    Rectangle {
        anchors.fill: parent
        radius: 4
        color: root.hovered ? Theme.base01 : "transparent"

        Text {
            anchors.centerIn: parent
            text: "\u{f0f3}"
            color: Theme.base0A
            font.family: Theme.font
            font.pixelSize: 14
        }
        Text {
            anchors.right: parent.right
            anchors.rightMargin: 1
            anchors.bottom: parent.bottom
            anchors.bottomMargin: 1
            visible: root.reminderCount > 1
            text: root.reminderCount
            color: Theme.base05
            font.family: Theme.font
            font.pixelSize: 8
            font.bold: true
        }
    }

    PanelWindow {
        id: tooltip
        visible: root.hovered && root.hasReminders
        screen: root.bar ? root.bar.screen : null
        color: "transparent"
        anchors {
            top: true
            right: true
        }
        margins {
            top: 38
            right: 12
        }
        implicitWidth: tooltipCard.implicitWidth
        implicitHeight: tooltipCard.implicitHeight
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.namespace: "reminder-tooltip"
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

        Rectangle {
            id: tooltipCard
            color: Theme.base00
            radius: 10
            border.width: 1
            border.color: root.tint(Theme.base0D, 0.4)
            implicitWidth: tooltipColumn.implicitWidth + 24
            implicitHeight: tooltipColumn.implicitHeight + 18

            Column {
                id: tooltipColumn
                anchors.centerIn: parent
                spacing: 4

                Text {
                    text: root.reminderCount === 1 ? "1 pending reminder" : root.reminderCount + " pending reminders"
                    color: Theme.base0D
                    font.family: Theme.font
                    font.pixelSize: 12
                    font.bold: true
                }

                Repeater {
                    model: root.reminders
                    delegate: Text {
                        required property var modelData
                        text: "• " + String(modelData.label || "Reminder")
                            + " — in " + String(modelData.remaining || "")
                            + (modelData.atTime ? " (" + String(modelData.atTime) + ")" : "")
                        color: Theme.base05
                        font.family: Theme.font
                        font.pixelSize: 11
                    }
                }

                Text {
                    text: "Click to show · Right-click to clear"
                    color: Theme.base03
                    font.family: Theme.font
                    font.pixelSize: 10
                }
            }
        }
    }
}
