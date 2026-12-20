// Audio menu: output volume slider and mute. Opens from the bar's volume item;
// scrolling the bar item still changes volume directly.
import QtQuick
import Quickshell
import Quickshell.Services.Pipewire

DetailPanel {
    id: root

    detailName: "audio"

    readonly property var sink: Pipewire.defaultAudioSink
    readonly property real volume: sink && sink.audio ? sink.audio.volume : 0
    readonly property bool muted: sink && sink.audio ? sink.audio.muted : false

    PwObjectTracker {
        objects: [root.sink]
    }

    Text {
        text: "Audio"
        color: Theme.base05
        font.family: Theme.font
        font.pixelSize: 15
        font.bold: true
    }

    Text {
        visible: root.sink === null
        text: "No audio output"
        color: Theme.base03
        font.family: Theme.font
        font.pixelSize: 12
    }

    Column {
        visible: root.sink !== null
        width: parent.width
        spacing: 10

        Text {
            width: parent.width
            elide: Text.ElideRight
            text: root.sink ? (root.sink.description || root.sink.name || "Default output") : ""
            color: Theme.base04
            font.family: Theme.font
            font.pixelSize: 12
        }

        Row {
            width: parent.width
            spacing: 10

            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: root.muted || root.volume === 0 ? "\u{f075f}" : root.volume < 0.5 ? "\u{f057f}" : "\u{f057e}"
                color: root.muted ? Theme.base03 : Theme.base05
                font.family: Theme.font
                font.pixelSize: 18
            }

            Rectangle {
                id: track
                anchors.verticalCenter: parent.verticalCenter
                width: parent.width - 80
                height: 8
                radius: 4
                color: Theme.base02

                Rectangle {
                    width: parent.width * Math.max(0, Math.min(1, root.volume))
                    height: parent.height
                    radius: 4
                    color: root.muted ? Theme.base03 : Theme.base0D
                }

                Rectangle {
                    x: parent.width * Math.max(0, Math.min(1, root.volume)) - width / 2
                    anchors.verticalCenter: parent.verticalCenter
                    width: 16
                    height: 16
                    radius: 8
                    color: Theme.base05
                    border.width: 2
                    border.color: Theme.base0D
                }

                MouseArea {
                    anchors.fill: parent
                    anchors.margins: -8
                    function set(mx) {
                        if (!root.sink || !root.sink.audio)
                            return;
                        root.sink.audio.muted = false;
                        root.sink.audio.volume = Math.max(0, Math.min(1, (mx - 8) / track.width));
                    }
                    onPressed: mouse => set(mouse.x)
                    onPositionChanged: mouse => set(mouse.x)
                }
            }

            Text {
                anchors.verticalCenter: parent.verticalCenter
                width: 36
                horizontalAlignment: Text.AlignRight
                text: Math.round(root.volume * 100) + "%"
                color: Theme.base04
                font.family: Theme.font
                font.pixelSize: 12
            }
        }

        Rectangle {
            width: 110
            height: 28
            radius: 5
            color: muteArea.containsMouse ? Theme.base02 : Theme.base01

            Text {
                anchors.centerIn: parent
                text: root.muted ? "Unmute" : "Mute"
                color: Theme.base05
                font.family: Theme.font
                font.pixelSize: 12
            }
            MouseArea {
                id: muteArea
                anchors.fill: parent
                hoverEnabled: true
                onClicked: if (root.sink && root.sink.audio)
                    root.sink.audio.muted = !root.sink.audio.muted
            }
        }
    }
}
