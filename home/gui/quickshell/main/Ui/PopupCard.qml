// Shared themed card surface for plugin panels and overlays. Matches the
// existing DetailPanel/Calendar popup styling: Theme.base00 fill, accent
// border and base05 text.
import QtQuick
import ".."

Rectangle {
    id: root

    property string title: ""
    property int padding: 16
    default property alias content: contentColumn.data

    color: Theme.base00
    radius: 8
    border.width: 2
    border.color: Theme.base0D
    implicitWidth: contentColumn.implicitWidth + padding * 2
    implicitHeight: contentColumn.implicitHeight + padding * 2

    Text {
        id: titleText
        visible: root.title.length > 0
        anchors.top: parent.top
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.topMargin: root.padding
        anchors.leftMargin: root.padding
        anchors.rightMargin: root.padding
        text: root.title
        color: Theme.base0D
        font.family: Theme.font
        font.pixelSize: 15
        font.bold: true
        elide: Text.ElideRight
    }

    Column {
        id: contentColumn
        anchors.top: titleText.visible ? titleText.bottom : parent.top
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.topMargin: titleText.visible ? 10 : root.padding
        anchors.leftMargin: root.padding
        anchors.rightMargin: root.padding
        anchors.bottomMargin: root.padding
        spacing: 10
    }
}
