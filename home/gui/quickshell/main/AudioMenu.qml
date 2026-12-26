// Audio menu: master output/input volume + mute, device switchers, and
// per-app playback sliders. Opens from the bar's volume item; scrolling
// the bar item still adjusts output volume directly.
import QtQuick
import Quickshell
import Quickshell.Services.Pipewire

DetailPanel {
    id: root

    detailName: "audio"
    panelWidth: 380

    readonly property var sink: Pipewire.defaultAudioSink
    readonly property var source: Pipewire.defaultAudioSource
    readonly property var allNodes: Pipewire.nodes.values || []

    readonly property var sinks: allNodes.filter(n => n && n.isSink && !n.isStream && n.audio !== null)
    readonly property var sources: allNodes.filter(n => n && !n.isSink && !n.isStream && n.audio !== null && !String(n.name || "").endsWith(".monitor"))
    readonly property var streams: allNodes.filter(n => n && n.isStream && n.isSink && n.audio !== null)

    PwObjectTracker {
        objects: root.sinks.concat(root.sources, root.streams)
    }

    function nodeLabel(n, fallback) {
        if (!n)
            return fallback;
        return n.nickname || n.description || (n.properties && (n.properties["application.name"] || n.properties["media.name"])) || n.name || fallback;
    }

    function streamLabel(n) {
        if (!n)
            return "App";
        const p = n.properties || {};
        return p["application.name"] || n.description || p["media.name"] || n.name || "App";
    }

    function sinkIcon(node) {
        if (!node || !node.audio)
            return "\u{f075f}";
        const v = node.audio.volume;
        if (node.audio.muted || v === 0)
            return "\u{f075f}";
        return v < 0.34 ? "\u{f057f}" : v < 0.67 ? "\u{f0580}" : "\u{f057e}";
    }

    component SectionLabel: Text {
        textFormat: Text.PlainText
        color: Theme.base03
        font.family: Theme.font
        font.pixelSize: 10
        font.bold: true
        font.letterSpacing: 1.0
    }

    component VolumeSlider: Row {
        id: slider
        property var node: null
        property string glyph: "\u{f057e}"
        property bool allowMute: true
        readonly property real volume: node && node.audio ? node.audio.volume : 0
        readonly property bool muted: node && node.audio ? node.audio.muted : false

        width: parent.width
        spacing: 10

        Rectangle {
            width: 26
            height: 26
            radius: 5
            color: iconArea.containsMouse && slider.allowMute ? Theme.base01 : "transparent"

            Text {
                textFormat: Text.PlainText
                anchors.centerIn: parent
                text: slider.glyph
                color: slider.muted ? Theme.base03 : Theme.base05
                font.family: Theme.font
                font.pixelSize: 16
            }
            MouseArea {
                id: iconArea
                anchors.fill: parent
                hoverEnabled: true
                enabled: slider.allowMute && slider.node !== null
                onClicked: if (slider.node && slider.node.audio)
                    slider.node.audio.muted = !slider.node.audio.muted
            }
        }

        Rectangle {
            id: track
            anchors.verticalCenter: parent.verticalCenter
            width: parent.width - 78
            height: 6
            radius: 3
            color: Theme.base02

            Rectangle {
                width: parent.width * Math.max(0, Math.min(1, slider.volume))
                height: parent.height
                radius: 3
                color: slider.muted ? Theme.base03 : Theme.base0D
            }

            Rectangle {
                x: parent.width * Math.max(0, Math.min(1, slider.volume)) - width / 2
                anchors.verticalCenter: parent.verticalCenter
                width: 14
                height: 14
                radius: 7
                color: Theme.base05
                border.width: 2
                border.color: slider.muted ? Theme.base03 : Theme.base0D
            }

            MouseArea {
                anchors.fill: parent
                anchors.margins: -8
                function set(mx) {
                    if (!slider.node || !slider.node.audio || track.width <= 0)
                        return;
                    slider.node.audio.muted = false;
                    slider.node.audio.volume = Math.max(0, Math.min(1, (mx - 8) / track.width));
                }
                onPressed: mouse => set(mouse.x)
                onPositionChanged: mouse => {
                    if (pressed)
                        set(mouse.x);
                }
            }
        }

        Text {
            textFormat: Text.PlainText
            anchors.verticalCenter: parent.verticalCenter
            width: 32
            horizontalAlignment: Text.AlignRight
            text: Math.round(slider.volume * 100) + "%"
            color: slider.muted ? Theme.base03 : Theme.base04
            font.family: Theme.font
            font.pixelSize: 11
        }
    }

    component DeviceRow: Rectangle {
        id: row
        property var device: null
        property bool active: false
        property string label: ""
        signal picked()

        width: parent.width
        height: 28
        radius: 5
        color: active ? Theme.base01 : rowArea.containsMouse ? Theme.base01 : "transparent"
        border.width: active ? 1 : 0
        border.color: Theme.base0D

        Row {
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.leftMargin: 8
            anchors.rightMargin: 8
            anchors.verticalCenter: parent.verticalCenter
            spacing: 8

            Rectangle {
                anchors.verticalCenter: parent.verticalCenter
                width: 8
                height: 8
                radius: 4
                color: row.active ? Theme.base0D : "transparent"
                border.width: 1
                border.color: row.active ? Theme.base0D : Theme.base03
            }

            Text {
                textFormat: Text.PlainText
                anchors.verticalCenter: parent.verticalCenter
                width: parent.width - 16
                elide: Text.ElideRight
                text: row.label
                color: row.active ? Theme.base05 : Theme.base04
                font.family: Theme.font
                font.pixelSize: 12
                font.bold: row.active
            }
        }

        MouseArea {
            id: rowArea
            anchors.fill: parent
            hoverEnabled: true
            onClicked: row.picked()
        }
    }

    // ---- header -----------------------------------------------------------
    Text {
        text: "Audio"
        color: Theme.base05
        font.family: Theme.font
        font.pixelSize: 15
        font.bold: true
    }

    Text {
        visible: root.sink === null && root.source === null
        text: "No audio devices"
        color: Theme.base03
        font.family: Theme.font
        font.pixelSize: 12
    }

    // ---- output -----------------------------------------------------------
    Column {
        visible: root.sink !== null
        width: parent.width
        spacing: 8

        SectionLabel { text: "OUTPUT" }

        VolumeSlider {
            node: root.sink
            glyph: root.sinkIcon(root.sink)
        }

        Column {
            visible: root.sinks.length > 1
            width: parent.width
            spacing: 3

            Repeater {
                model: root.sinks

                DeviceRow {
                    required property var modelData
                    device: modelData
                    active: root.sink !== null && modelData.id === root.sink.id
                    label: root.nodeLabel(modelData, "Output")
                    onPicked: Pipewire.preferredDefaultAudioSink = modelData
                }
            }
        }
    }

    // ---- input ------------------------------------------------------------
    Rectangle {
        visible: root.sink !== null && root.source !== null
        width: parent.width
        height: 1
        color: Theme.base02
    }

    Column {
        visible: root.source !== null
        width: parent.width
        spacing: 8

        SectionLabel { text: "INPUT" }

        VolumeSlider {
            node: root.source
            glyph: root.source && root.source.audio && root.source.audio.muted ? "\u{f036d}" : "\u{f036c}"
        }

        Column {
            visible: root.sources.length > 1
            width: parent.width
            spacing: 3

            Repeater {
                model: root.sources

                DeviceRow {
                    required property var modelData
                    device: modelData
                    active: root.source !== null && modelData.id === root.source.id
                    label: root.nodeLabel(modelData, "Microphone")
                    onPicked: Pipewire.preferredDefaultAudioSource = modelData
                }
            }
        }
    }

    // ---- per-app playback streams -----------------------------------------
    Rectangle {
        visible: root.streams.length > 0
        width: parent.width
        height: 1
        color: Theme.base02
    }

    Column {
        visible: root.streams.length > 0
        width: parent.width
        spacing: 8

        SectionLabel { text: "APPS" }

        Repeater {
            model: root.streams

            Column {
                required property var modelData
                width: parent.width
                spacing: 4

                Text {
                    textFormat: Text.PlainText
                    width: parent.width
                    elide: Text.ElideRight
                    text: root.streamLabel(modelData)
                    color: Theme.base04
                    font.family: Theme.font
                    font.pixelSize: 11
                }
                VolumeSlider {
                    node: modelData
                    glyph: root.sinkIcon(modelData)
                }
            }
        }
    }
}
