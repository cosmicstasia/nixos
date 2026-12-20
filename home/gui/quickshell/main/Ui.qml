// Shared UI state between the bar and its popups.
pragma Singleton
import Quickshell
import QtQuick

Singleton {
    property bool calendarOpen: false
    property bool quickOpen: false
    // "network" | "bluetooth" | "battery" | "audio" | "tailscale" | ""
    property string detail: ""
    // Keep awake: the bar holds an idle inhibitor while this is on.
    property bool caffeine: false

    function toggleDetail(name) {
        const open = detail !== name;
        detail = open ? name : "";
        if (open) {
            calendarOpen = false;
            quickOpen = false;
        }
    }
}
