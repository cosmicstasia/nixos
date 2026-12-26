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

    // Bar icons by panel name, one per screen, so a panel opens under its own
    // icon however it was opened.
    property var detailIcons: ({})

    function registerDetailIcon(name, item) {
        const next = Object.assign({}, detailIcons);
        next[name] = (next[name] || []).concat([item]);
        detailIcons = next;
    }

    function unregisterDetailIcon(name, item) {
        const next = Object.assign({}, detailIcons);
        next[name] = (next[name] || []).filter(entry => entry !== item);
        detailIcons = next;
    }

    // The visible icon on the given screen, else on any screen.
    function detailIcon(name, screenName) {
        const icons = (detailIcons[name] || []).filter(item => item && item.visible && item.width > 0);
        return icons.find(item => item.screenName === screenName) || icons[0] || null;
    }

    // Popups often open under a pointer that is not being used. Hover should
    // only select something once the pointer has really moved.
    property real _pointerX: -1
    property real _pointerY: -1

    function resetPointer() {
        _pointerX = -1;
        _pointerY = -1;
    }

    function pointerMoved(area, mouse) {
        const p = area.mapToGlobal(mouse.x, mouse.y);
        const known = _pointerX >= 0;
        const moved = known && (Math.abs(p.x - _pointerX) > 3 || Math.abs(p.y - _pointerY) > 3);
        if (!known || moved) {
            _pointerX = p.x;
            _pointerY = p.y;
        }
        return moved;
    }

    function setPopoverAnchor(owner, item) {
        popoverOwner = String(owner || "");
        popoverAnchor = item || null;
    }

    function closeTrayMenu() {
        trayMenuOpen = false;
        trayItem = null;
    }

    function openTrayMenu(item, screen, anchorX, anchorY) {
        closePopups("tray");
        trayItem = item;
        trayScreen = screen;
        trayAnchorX = anchorX;
        trayAnchorY = anchorY;
        trayMenuOpen = true;
    }

    function toggleDetail(name) {
        detail = detail !== name ? name : "";
    }

    // Only one popup at a time. Opening any of them closes the others, however
    // it was opened; PluginHost closes plugin panels on popupOpened.
    signal popupOpened(string name)

    function closePopups(keep) {
        if (keep !== "detail")
            detail = "";
        if (keep !== "calendar")
            calendarOpen = false;
        if (keep !== "quick")
            quickOpen = false;
        if (keep !== "tray")
            closeTrayMenu();
        if (keep !== "center")
            NotifState.centerOpen = false;
        popupOpened(keep);
    }

    onDetailChanged: if (detail !== "")
        closePopups("detail")
    onCalendarOpenChanged: if (calendarOpen)
        closePopups("calendar")
    onQuickOpenChanged: if (quickOpen)
        closePopups("quick")
}
