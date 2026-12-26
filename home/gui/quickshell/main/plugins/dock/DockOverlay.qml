import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland

// Full-screen overlay surface for the dock's app grid.
PanelWindow {
    id: window

    property bool shown: false

    // Fixed when it opens, so it does not follow the pointer to another screen.
    property string homeScreen: ""
    onShownChanged: if (shown)
        window.homeScreen = Hyprland.focusedMonitor ? Hyprland.focusedMonitor.name : ""

    readonly property var targetScreen: {
        const name = window.homeScreen;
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
    WlrLayershell.namespace: "dotfiles-dock-apps"
    WlrLayershell.keyboardFocus: shown ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
}
