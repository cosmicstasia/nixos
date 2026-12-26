// Shared popup container for the individual bar menus (Wi-Fi, Bluetooth,
// battery, audio, Tailscale). Opened via Ui.detail from the bar; click
// outside or Esc closes it.
import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland

PanelWindow {
    id: root

    property string detailName: ""
    property int panelWidth: 360
    // Optional panel-specific keyboard shortcut handler; return true when handled.
    property var keyHandler: null
    // Fixed when it opens, so it does not follow the pointer to another screen.
    property string homeScreen: ""
    onOpenedChanged: if (opened)
        root.homeScreen = Hyprland.focusedMonitor ? Hyprland.focusedMonitor.name : ""
    // The bar icon this panel belongs to.
    readonly property var icon: Ui.detailIcon(root.detailName, root.homeScreen)
    property real appear: root.opened ? 1 : 0
    Behavior on appear {
        NumberAnimation { duration: 130; easing.type: Easing.OutCubic }
    }
    readonly property bool opened: Ui.detail === detailName
    default property alias content: column.data

    visible: opened
    screen: {
        const name = root.icon ? root.icon.screenName : root.homeScreen;
        return Quickshell.screens.find(s => s.name === name) || Quickshell.screens[0] || null;
    }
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

    // Give the card the keyboard back when a text field inside it goes away,
    // so Escape keeps closing the panel.
    function refocus() {
        card.forceActiveFocus();
    }

    MouseArea {
        anchors.fill: parent
        onClicked: Ui.detail = ""
    }

    // Small caret pointing back up at the icon.
    Rectangle {
        visible: root.icon !== null
        width: 12
        height: 12
        rotation: 45
        color: Theme.base00
        border.width: 1
        border.color: card.border.color
        opacity: root.appear
        x: root.icon ? Math.max(card.x + 18, Math.min(card.x + card.width - 30,
            Math.round(root.icon.centerX - width / 2))) : 0
        y: card.y - height / 2 + 1
    }

    Rectangle {
        id: card
        y: 40 + Math.round((1 - root.appear) * -8)
        x: root.icon
            ? Math.max(10, Math.min(root.width - width - 10, Math.round(root.icon.centerX - width / 2)))
            : root.width - width - 10
        width: Math.min(panelWidth, root.width - 20)
        // Taller than the screen: scroll instead of running off the edge.
        height: Math.min(column.implicitHeight + 36, root.height - y - 10)
        radius: 14
        opacity: root.appear
        color: Theme.base00
        border.width: 1
        border.color: Qt.rgba(Theme.base0D.r, Theme.base0D.g, Theme.base0D.b, 0.38)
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

        Flickable {
            anchors.fill: parent
            anchors.margins: 18
            contentWidth: width
            contentHeight: column.implicitHeight
            interactive: contentHeight > height + 1
            boundsBehavior: Flickable.StopAtBounds
            clip: interactive

            Column {
                id: column
                width: parent.width
                spacing: 10
            }
        }
    }
}
