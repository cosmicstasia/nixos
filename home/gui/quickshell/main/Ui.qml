// Shared UI state between the bar and its popups.
pragma Singleton
import Quickshell
import QtQuick

Singleton {
    property bool calendarOpen: false
    property bool quickOpen: false
    // "nixos" | "network" | "bluetooth" | "pods" | "battery" | "screentime" | "audio" | "tailscale" | "media" | "tray-manage" | ""
    property string detail: ""
    // Themed system-tray context menu, anchored under its bar icon.
    property bool trayMenuOpen: false
    property var trayItem: null
    property var trayScreen: null
    property real trayAnchorX: 0
    property real trayAnchorY: 0
    // Keep awake: the bar holds an idle inhibitor while this is on.
    property bool caffeine: false
    // Bar widget that most recently opened a popover-style plugin panel.
    property var popoverAnchor: null
    property string popoverOwner: ""

    function setPopoverAnchor(owner, item) {
        popoverOwner = String(owner || "");
        popoverAnchor = item || null;
    }

    function closeTrayMenu() {
        trayMenuOpen = false;
        trayItem = null;
    }

    function openTrayMenu(item, screen, anchorX, anchorY) {
        detail = "";
        calendarOpen = false;
        quickOpen = false;
        trayItem = item;
        trayScreen = screen;
        trayAnchorX = anchorX;
        trayAnchorY = anchorY;
        trayMenuOpen = true;
    }

    function toggleDetail(name) {
        closeTrayMenu();
        const open = detail !== name;
        detail = open ? name : "";
        if (open) {
            calendarOpen = false;
            quickOpen = false;
        }
    }
}
