// Native 3×3 dot Tailscale mark, drawn with Rectangles instead of an SVG so
// it stays crisp at bar sizes. Crossed out when disconnected, with a warning
// badge when the node needs login.
import QtQuick

Item {
    id: root

    property real iconSize: 15
    property color color: Theme.base05
    property color badgeColor: Theme.base08
    property bool crossed: false
    property bool warning: false

    width: iconSize
    height: iconSize
    implicitWidth: iconSize
    implicitHeight: iconSize

    readonly property real dotSize: Math.max(2, iconSize * 0.24)
    readonly property real mid: (iconSize - dotSize) / 2
    readonly property real end: iconSize - dotSize

    component Dot: Rectangle {
        width: root.dotSize
        height: root.dotSize
        radius: width / 2
        color: root.color
    }

    Dot { x: 0; y: 0; opacity: 0.24 }
    Dot { x: root.mid; y: 0; opacity: 0.24 }
    Dot { x: root.end; y: 0; opacity: 0.24 }
    Dot { x: 0; y: root.mid; opacity: 1.0 }
    Dot { x: root.mid; y: root.mid; opacity: 1.0 }
    Dot { x: root.end; y: root.mid; opacity: 1.0 }
    Dot { x: 0; y: root.end; opacity: 0.24 }
    Dot { x: root.mid; y: root.end; opacity: 1.0 }
    Dot { x: root.end; y: root.end; opacity: 0.24 }

    Rectangle {
        visible: root.crossed
        anchors.centerIn: parent
        width: parent.width * 1.22
        height: Math.max(2, parent.height * 0.14)
        radius: height / 2
        color: root.color
        rotation: -45
    }

    Rectangle {
        visible: root.warning
        width: Math.max(7, parent.width * 0.42)
        height: width
        radius: width / 2
        color: root.badgeColor
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        border.width: 1
        border.color: Theme.base00

        Text {
            anchors.centerIn: parent
            text: "!"
            color: Theme.base00
            font.family: Theme.font
            font.pixelSize: Math.max(6, parent.height * 0.72)
            font.bold: true
        }
    }
}
