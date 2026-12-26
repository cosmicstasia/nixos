// Shared themed card surface for plugin panels and overlays. Matches the
// desktop's glass-and-accent styling: soft dark surface, thin accent border,
// compact header bar and base05 text.
import QtQuick
import ".."

Rectangle {
    id: root

    property string title: ""
    property int padding: 18
    default property alias content: contentColumn.data

    color: Theme.base00
    radius: 14
    border.width: 1
    border.color: Qt.rgba(Theme.base0D.r, Theme.base0D.g, Theme.base0D.b, 0.38)
    readonly property int headerHeight: titleText.visible
        ? titleText.implicitHeight + 12 : 0
    implicitWidth: contentColumn.implicitWidth + padding * 2
    implicitHeight: root.headerHeight + contentColumn.implicitHeight + padding * 2

    // Consume pointer presses on the card itself so clicking blank card space
    // does not fall through to a full-screen dismissal layer behind it.
    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.AllButtons
        hoverEnabled: true
    }

    Rectangle {
        id: titleAccent
        visible: root.title.length > 0
        anchors.top: parent.top
        anchors.left: parent.left
        anchors.topMargin: root.padding + 1
        anchors.leftMargin: root.padding
        width: 3
        height: 15
        radius: 1.5
        color: Theme.base0D
    }

    Text {
        textFormat: Text.PlainText
        id: titleText
        visible: root.title.length > 0
        anchors.top: parent.top
        anchors.left: titleAccent.visible ? titleAccent.right : parent.left
        anchors.right: parent.right
        anchors.topMargin: root.padding
        anchors.leftMargin: titleAccent.visible ? 9 : root.padding
        anchors.rightMargin: root.padding
        text: root.title
        color: Theme.base05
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
        anchors.topMargin: titleText.visible ? 12 : root.padding
        anchors.leftMargin: root.padding
        anchors.rightMargin: root.padding
        anchors.bottomMargin: root.padding
        spacing: 12
    }
}
