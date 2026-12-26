// Display icon for the bar. Click opens the display settings panel.
import QtQuick
import "../../Ui"
import "../.."

BarWidget {
    id: root

    implicitWidth: 28
    implicitHeight: 22

    Rectangle {
        anchors.fill: parent
        radius: 6
        color: root.hovered || root.panelOpen ? Theme.base01 : "transparent"

        Behavior on color {
            ColorAnimation { duration: 120 }
        }

        Text {
            anchors.centerIn: parent
            text: "\uf108"
            textFormat: Text.PlainText
            color: Theme.base05
            font.family: Theme.font
            font.pixelSize: 13
            renderType: Text.NativeRendering
        }
    }

    onClicked: root.openPanel()
}
