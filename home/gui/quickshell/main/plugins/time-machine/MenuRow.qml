// One row in the Time Machine panel menu: left-aligned label, subtle hover
// highlight that bleeds slightly past the content edge, optional destructive
// styling.
import QtQuick
import "../.."

Item {
    id: root

    property string label: ""
    property bool destructive: false
    signal clicked()

    implicitHeight: 28
    height: implicitHeight

    Rectangle {
        anchors.fill: parent
        anchors.leftMargin: -6
        anchors.rightMargin: -6
        radius: 6
        color: mouse.containsMouse
            ? Qt.rgba(Theme.base05.r, Theme.base05.g, Theme.base05.b, 0.08)
            : "transparent"
    }

    Text {
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        text: root.label
        textFormat: Text.PlainText
        elide: Text.ElideRight
        color: root.destructive ? Theme.base08 : Theme.base05
        font.family: Theme.font
        font.pixelSize: 12
    }

    MouseArea {
        id: mouse
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: root.clicked()
    }
}
