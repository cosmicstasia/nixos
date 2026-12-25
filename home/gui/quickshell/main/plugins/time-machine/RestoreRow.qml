// One entry in the snapshot browser: a folder to descend into, a file to
// select, or the ".." row that walks back up. Every Text is pinned to
// PlainText because these strings are file names from a backup.
import QtQuick
import "../.."
import "Model.js" as Model

Item {
    id: root

    property string entryName: ""
    property string entryType: "file"
    property var entrySize: null
    property bool selected: false
    property bool hasCursor: false
    signal activated()

    readonly property bool isDirectory: entryType === "dir"
    readonly property bool isUp: entryType === "up"

    implicitHeight: 26
    height: implicitHeight

    Rectangle {
        anchors.fill: parent
        radius: 5
        color: root.selected
            ? Qt.rgba(Theme.base0D.r, Theme.base0D.g, Theme.base0D.b, 0.16)
            : ((mouse.containsMouse || root.hasCursor)
                ? Qt.rgba(Theme.base05.r, Theme.base05.g, Theme.base05.b, 0.09)
                : "transparent")
    }

    Row {
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.leftMargin: 6
        anchors.rightMargin: 6
        anchors.verticalCenter: parent.verticalCenter
        spacing: 8

        Text {
            anchors.verticalCenter: parent.verticalCenter
            width: 14
            text: root.isUp ? "\uf148"
                : (root.isDirectory ? "\uf07b" : "\uf15b")
            textFormat: Text.PlainText
            color: root.isDirectory || root.isUp ? Theme.base05 : Theme.base04
            font.family: Theme.font
            font.pixelSize: 11
            renderType: Text.NativeRendering
        }

        Text {
            anchors.verticalCenter: parent.verticalCenter
            width: parent.width - 14 - meta.implicitWidth - 24
            text: root.entryName + (root.isDirectory ? "/" : "")
            textFormat: Text.PlainText
            elide: Text.ElideMiddle
            color: root.selected ? Theme.base0D : Theme.base05
            font.family: Theme.font
            font.pixelSize: 11
        }

        Text {
            id: meta
            anchors.verticalCenter: parent.verticalCenter
            text: root.isUp || root.isDirectory || root.entrySize === null
                ? "" : Model.humanBytes(root.entrySize)
            textFormat: Text.PlainText
            color: Theme.base04
            font.family: Theme.font
            font.pixelSize: 10
        }
    }

    MouseArea {
        id: mouse
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: root.activated()
    }
}
