// A themed bar-anchored popover: opens directly beneath the bar widget in
// `anchorItem`, clamped to the screen edges, with no full-screen scrim. Click
// outside or press Escape to dismiss. Falls back to the right bar side when
// opened by IPC without a visible bar widget.
import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import ".."

PanelWindow {
    id: root

    property bool shown: false
    property string title: ""
    property int cardWidth: 520
    property Item anchorItem: null
    property string popoverName: "bar-popover"
    property int barOffset: 40
    property int margin: 10
    property real appear: 0
    // Follows the widget, so a bar that shifts while open keeps them lined up.
    readonly property real anchorCenterX: root.anchorItem && root.anchorItem.visible
        && root.anchorItem.width > 0 ? root.anchorItem.centerX : -1
    default property alias content: card.content
    signal dismissed()

    readonly property var targetScreen: {
        if (root.anchorItem && root.anchorItem.bar && root.anchorItem.bar.screen)
            return root.anchorItem.bar.screen;
        const name = Hyprland.focusedMonitor ? Hyprland.focusedMonitor.name : "";
        for (let i = 0; i < Quickshell.screens.length; i++) {
            if (String(Quickshell.screens[i].name) === name)
                return Quickshell.screens[i];
        }
        return Quickshell.screens.length > 0 ? Quickshell.screens[0] : null;
    }

    visible: shown
    screen: targetScreen
    color: "transparent"
    anchors {
        top: true
        bottom: true
        left: true
        right: true
    }
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: root.popoverName
    WlrLayershell.keyboardFocus: root.shown ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None

    onShownChanged: {
        if (shown) {
            root.appear = 1;
            card.forceActiveFocus();
        } else {
            root.appear = 0;
        }
    }

    // For panels whose focused field goes away while they stay open.
    function refocus() {
        card.forceActiveFocus();
    }

    Behavior on appear {
        NumberAnimation { duration: 130; easing.type: Easing.OutCubic }
    }

    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.AllButtons
        onClicked: root.dismissed()
    }

    // Small caret pointing back up at the bar widget the popover came from.
    Rectangle {
        visible: root.anchorCenterX >= 0
        width: 12
        height: 12
        rotation: 45
        color: Theme.base00
        border.width: 1
        border.color: Qt.rgba(Theme.base0D.r, Theme.base0D.g, Theme.base0D.b, 0.38)
        opacity: root.appear
        x: Math.max(card.x + 18, Math.min(card.x + card.width - 30, Math.round(root.anchorCenterX - width / 2)))
        y: card.y - height / 2 + 1
    }

    PopupCard {
        id: card
        width: Math.min(root.cardWidth, Math.max(240, root.width - root.margin * 2))
        height: Math.min(implicitHeight, Math.max(120, root.height - y - root.margin))
        x: root.anchorCenterX >= 0
            ? Math.max(root.margin, Math.min(root.width - width - root.margin, Math.round(root.anchorCenterX - width / 2)))
            : Math.max(root.margin, root.width - width - root.margin)
        y: root.barOffset + Math.round((1 - root.appear) * -8)
        title: root.title
        opacity: root.appear
        scale: 0.985 + 0.015 * root.appear
        transformOrigin: Item.Top
        focus: true

        Behavior on scale {
            NumberAnimation { duration: 130; easing.type: Easing.OutCubic }
        }

        Keys.onEscapePressed: event => {
            root.dismissed();
            event.accepted = true;
        }
    }
}
