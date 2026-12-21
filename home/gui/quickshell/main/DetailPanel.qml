// Shared popup container for the individual bar menus (Wi-Fi, Bluetooth,
// battery, audio, Tailscale). Opened via Ui.detail from the bar; click
// outside or Esc closes it.
import QtQuick
import Quickshell
import Quickshell.Wayland

PanelWindow {
    id: root

    property string detailName: ""
    property int panelWidth: 360
    // Optional panel-specific keyboard shortcut handler; return true when handled.
    property var keyHandler: null
    // Left-aligned panels hang under the NixOS logo; the rest under their bar item.
    property bool alignLeft: false
    readonly property bool opened: Ui.detail === detailName
    default property alias content: column.data

    visible: opened
    color: "transparent"
    anchors {
        top: true
        bottom: true
        left: true
        right: true
    }
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: "detail-" + detailName
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.OnDemand

    onVisibleChanged: if (visible)
        card.forceActiveFocus()

    MouseArea {
        anchors.fill: parent
        onClicked: Ui.detail = ""
    }

    Rectangle {
        id: card
        anchors.top: parent.top
        anchors.topMargin: 42
        x: root.alignLeft ? 10 : root.width - width - 10
        width: Math.min(panelWidth, root.width - 20)
        height: column.implicitHeight + 32
        radius: 8
        color: Theme.base00
        border.width: 2
        border.color: Theme.base0D
        focus: true
        Keys.onPressed: event => {
            if (root.keyHandler && root.keyHandler(event)) {
                event.accepted = true;
                return;
            }
            if (event.key === Qt.Key_Escape) {
                Ui.detail = "";
                event.accepted = true;
            }
        }

        MouseArea {
            anchors.fill: parent
        }

        Column {
            id: column
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: 16
            spacing: 10
        }
    }
}
