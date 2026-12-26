// Time Machine bar widget: one icon, the same quiet signal as the macOS menu
// bar item. Accent and a slow pulse while a backup runs, red with an
// exclamation badge after a failed run; otherwise it stays out of the way.
// Hover shows when the last backup happened; left click opens the panel and
// right click refreshes now.
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import "../../Ui"
import "../.."
import "Model.js" as Model

BarWidget {
    id: root

    property var status: ({
        ok: false, configured: false, units_installed: false,
        invalid: false, error: "", destinations: []
    })
    property bool loaded: false
    property int clockTick: 0

    readonly property bool configured: root.status.configured === true
    readonly property var destination: Model.firstDestination(root.status)
    readonly property bool running: root.destination ? root.destination.running : false
    readonly property bool failed: root.destination
        ? Model.destinationFailed(root.destination) : false
    readonly property string tooltipText: {
        root.clockTick;
        return Model.tooltip(root.status);
    }
    readonly property color barIconColor: {
        if (root.running) return Theme.base0D;
        if (root.failed) return Theme.base08;
        if (!root.configured) return Qt.rgba(Theme.base05.r, Theme.base05.g, Theme.base05.b, 0.85);
        return Theme.base05;
    }

    visible: root.configured
    implicitWidth: root.configured ? 28 : 0
    implicitHeight: 22

    function refresh() {
        if (statusProc.running) return;
        statusProc.running = false;
        statusProc.command = ["restic-time-machine", "status", "--json"];
        statusProc.running = true;
    }

    Component.onCompleted: root.refresh()

    onRunningChanged: if (!root.running) iconText.opacity = 1.0

    Timer {
        id: pollTimer
        interval: root.running ? 3000 : 60000
        running: true
        repeat: true
        triggeredOnStart: true
        onTriggered: root.refresh()
    }

    Timer {
        interval: 60000
        running: true
        repeat: true
        onTriggered: root.clockTick++
    }

    Process {
        id: statusProc
        stdout: StdioCollector {
            id: statusOut
            waitForEnd: true
        }
        onExited: function(code) {
            root.loaded = true;
            if (code === 0)
                root.status = Model.parseStatus(String(statusOut.text || ""));
        }
    }

    Rectangle {
        anchors.fill: parent
        radius: 6
        color: root.hovered || root.panelOpen ? Theme.base01 : "transparent"

        Behavior on color {
            ColorAnimation { duration: 120 }
        }

        Item {
            anchors.fill: parent

            Text {
                id: iconText
                anchors.centerIn: parent
                text: "\uf1da"
                textFormat: Text.PlainText
                font.family: Theme.font
                font.pixelSize: 14
                renderType: Text.NativeRendering
                color: root.barIconColor

                SequentialAnimation on opacity {
                    running: root.running
                    loops: Animation.Infinite
                    alwaysRunToEnd: true
                    NumberAnimation {
                        from: 1.0; to: 0.45; duration: 900
                        easing.type: Easing.InOutQuad
                    }
                    NumberAnimation {
                        from: 0.45; to: 1.0; duration: 900
                        easing.type: Easing.InOutQuad
                    }
                }
            }

            Rectangle {
                visible: root.failed
                width: 9
                height: 9
                radius: width / 2
                color: Theme.base08
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.horizontalCenterOffset: 6
                anchors.verticalCenter: parent.verticalCenter
                anchors.verticalCenterOffset: -6

                Text {
                    anchors.centerIn: parent
                    text: "!"
                    textFormat: Text.PlainText
                    color: Theme.base00
                    font.family: Theme.font
                    font.pixelSize: 8
                    font.bold: true
                    renderType: Text.NativeRendering
                }
            }
        }
    }

    PanelWindow {
        id: tooltip
        visible: root.hovered && root.configured && root.tooltipText.length > 0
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
                tooltip.screenWidth - tooltipCard.implicitWidth - 8,
                tooltip.anchorX - tooltipCard.implicitWidth / 2))
        }
        implicitWidth: tooltipCard.implicitWidth
        implicitHeight: tooltipCard.implicitHeight
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.namespace: "time-machine-tooltip"
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

        Rectangle {
            id: tooltipCard
            color: Theme.base00
            radius: 8
            border.width: 1
            border.color: root.running ? Theme.base0D
                : (root.failed ? Theme.base08 : Qt.rgba(Theme.base0D.r, Theme.base0D.g, Theme.base0D.b, 0.38))
            implicitWidth: tooltipLabel.implicitWidth + 22
            implicitHeight: tooltipLabel.implicitHeight + 16

            Text {
                id: tooltipLabel
                anchors.centerIn: parent
                text: root.tooltipText
                textFormat: Text.PlainText
                color: root.failed ? Theme.base08 : Theme.base05
                font.family: Theme.font
                font.pixelSize: 11
            }
        }
    }

    onClicked: function(mouse) {
        if (mouse.button === Qt.RightButton) root.refresh();
        else root.openPanel();
    }
}
