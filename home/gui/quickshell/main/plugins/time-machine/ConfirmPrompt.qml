// Inline confirmation strip used before stopping a backup or restoring files.
// Escape cancels, Enter confirms; buttons mirror both actions.
import QtQuick
import "../.."

Item {
    id: root

    property bool opened: false
    property string message: ""
    property string confirmText: "Restore"
    property string cancelText: "Cancel"
    property bool destructive: false
    signal confirmed()
    signal canceled()

    readonly property bool active: opened

    visible: opened
    implicitHeight: opened ? content.implicitHeight + 20 : 0
    height: implicitHeight
    width: parent ? parent.width : 0
    focus: true

    function takeFocus() {
        if (root.opened) root.forceActiveFocus();
    }

    onOpenedChanged: {
        if (root.opened) Qt.callLater(root.takeFocus);
    }

    Keys.onPressed: function(event) {
        if (!root.opened) return;
        if (event.key === Qt.Key_Escape) {
            root.canceled();
            event.accepted = true;
        } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
            root.confirmed();
            event.accepted = true;
        }
    }

    Rectangle {
        anchors.fill: parent
        radius: 8
        color: Theme.base01
        border.width: 1
        border.color: root.destructive ? Theme.base08 : Theme.base0D

        Column {
            id: content
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: 10
            spacing: 10

            Text {
                width: parent.width
                text: root.message
                textFormat: Text.PlainText
                wrapMode: Text.WordWrap
                color: Theme.base05
                font.family: Theme.font
                font.pixelSize: 11
            }

            Row {
                spacing: 8

                Rectangle {
                    height: 28
                    radius: 5
                    implicitWidth: cancelLabel.implicitWidth + 20
                    color: cancelArea.containsMouse ? Theme.base02 : Theme.base00
                    border.width: 1
                    border.color: Theme.base02

                    Text {
                        textFormat: Text.PlainText
                        id: cancelLabel
                        anchors.centerIn: parent
                        text: root.cancelText
                        color: Theme.base05
                        font.family: Theme.font
                        font.pixelSize: 11
                    }
                    MouseArea {
                        id: cancelArea
                        anchors.fill: parent
                        hoverEnabled: true
                        onClicked: root.canceled()
                    }
                }

                Rectangle {
                    height: 28
                    radius: 5
                    implicitWidth: confirmLabel.implicitWidth + 20
                    color: confirmArea.containsMouse
                        ? (root.destructive ? Theme.base08 : Theme.base0D)
                        : (root.destructive ? Theme.base0F : Theme.base0D)

                    Text {
                        textFormat: Text.PlainText
                        id: confirmLabel
                        anchors.centerIn: parent
                        text: root.confirmText
                        color: Theme.base00
                        font.family: Theme.font
                        font.pixelSize: 11
                        font.bold: true
                    }
                    MouseArea {
                        id: confirmArea
                        anchors.fill: parent
                        hoverEnabled: true
                        onClicked: root.confirmed()
                    }
                }
            }
        }
    }
}
