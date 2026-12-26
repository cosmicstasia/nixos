// On-screen display for volume (follows PipeWire's default output by itself)
// and brightness (the brightness keys call `qs -c main ipc call osd brightness`).
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.Pipewire
import Quickshell.Wayland

Scope {
    id: root

    property string kind: "volume"
    property real value: 0
    property bool muted: false
    property bool shown: false
    // Ignore the volume "changes" PipeWire reports while starting up.
    property bool armed: false

    readonly property var sink: Pipewire.defaultAudioSink

    function flash(k) {
        root.kind = k;
        root.shown = true;
        hideTimer.restart();
    }

    PwObjectTracker {
        objects: [root.sink]
    }

    Connections {
        target: root.sink ? root.sink.audio : null
        function onVolumeChanged() {
            root.value = root.sink.audio.volume;
            root.muted = root.sink.audio.muted;
            if (root.armed)
                root.flash("volume");
        }
        function onMutedChanged() {
            root.muted = root.sink.audio.muted;
            root.value = root.sink.audio.volume;
            if (root.armed)
                root.flash("volume");
        }
    }

    Timer {
        interval: 3000
        running: true
        onTriggered: root.armed = true
    }

    Timer {
        id: hideTimer
        interval: 1300
        onTriggered: root.shown = false
    }

    IpcHandler {
        target: "osd"
        function brightness(): void {
            brightnessRead.running = true;
        }
    }

    Process {
        id: brightnessRead
        // e.g. "intel_backlight,backlight,512,50%,1023"
        command: ["brightnessctl", "-m"]
        stdout: StdioCollector {
            onStreamFinished: {
                root.value = parseInt(text.split(",")[3]) / 100;
                root.muted = false;
                root.flash("brightness");
            }
        }
    }

    PanelWindow {
        id: win
        property real amount: root.shown ? 1 : 0
        Behavior on amount {
            NumberAnimation {
                duration: 140
                easing.type: Easing.OutCubic
            }
        }
        visible: root.shown || amount > 0
        color: "transparent"
        anchors.bottom: true
        margins.bottom: 90
        implicitWidth: 320
        implicitHeight: 52
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.namespace: "osd"

        Rectangle {
            anchors.fill: parent
            opacity: win.amount
            radius: 6
            color: Theme.base00
            border.width: 2
            border.color: Theme.base0D

            Row {
                anchors.centerIn: parent
                spacing: 14

                Text {
                    textFormat: Text.PlainText
                    anchors.verticalCenter: parent.verticalCenter
                    color: Theme.base05
                    font.family: Theme.font
                    font.pixelSize: 20
                    // nf-md-volume_high / volume_off / brightness_6
                    text: root.kind === "brightness" ? "\u{f00df}" : (root.muted ? "\u{f075f}" : "\u{f057e}")
                }

                Rectangle {
                    anchors.verticalCenter: parent.verticalCenter
                    width: 200
                    height: 8
                    radius: 4
                    color: Theme.base02

                    Rectangle {
                        width: parent.width * Math.max(0, Math.min(1, root.value))
                        height: parent.height
                        radius: 4
                        color: root.muted ? Theme.base03 : Theme.base0D
                    }
                }

                Text {
                    textFormat: Text.PlainText
                    anchors.verticalCenter: parent.verticalCenter
                    width: 40
                    color: Theme.base05
                    font.family: Theme.font
                    font.pixelSize: 13
                    text: Math.round(root.value * 100) + "%"
                }
            }
        }
    }
}
