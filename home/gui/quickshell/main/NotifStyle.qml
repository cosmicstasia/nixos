// Shared metrics/fonts for the notification deck and its cards.
pragma Singleton
import Quickshell
import QtQuick

Singleton {
    id: root

    readonly property var font: ({
        family: "JetBrainsMono Nerd Font",
        body: 13,
        bodySmall: 11,
        title: 14,
        caption: 11,
        icon: 18,
        displayLarge: 22
    })
    readonly property var spacing: ({
        xs: 2,
        sm: 4,
        md: 8,
        lg: 12,
        controlHeight: 30
    })
    readonly property var bar: ({
        sizeHorizontal: 38,
        sizeVertical: 38
    })
    readonly property int cornerRadius: 8
    readonly property int gapsOut: 10
    readonly property var easeOut: [0.16, 1, 0.3, 1, 1, 1]

    function space(px) {
        return px;
    }

    function duration(ms) {
        return ms;
    }

    function hoverFillFor(text, accent) {
        return Qt.rgba(accent.r, accent.g, accent.b, 0.18);
    }

    function normalFillFor(text, accent, urgent) {
        return Qt.rgba(accent.r, accent.g, accent.b, 0.24);
    }
}
