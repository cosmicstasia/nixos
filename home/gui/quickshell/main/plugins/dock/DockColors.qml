pragma Singleton
import QtQuick
import "../.."

// Dock-local palette roles mapped onto the active desktop theme.
QtObject {
    id: root

    function alpha(color, opacity) {
        return Qt.rgba(color.r, color.g, color.b, opacity);
    }

    readonly property color background: Theme.base00
    readonly property color foreground: Theme.base05
    readonly property color accent: Theme.base0D
    readonly property color urgent: Theme.base08
    readonly property color warning: Theme.base0A
    readonly property color muted: Theme.base04

    readonly property QtObject bar: QtObject {
        readonly property color background: Theme.base00
        readonly property color text: Theme.base05
        readonly property color active: Theme.base0D
    }

    readonly property QtObject popups: QtObject {
        readonly property color background: Theme.base00
        readonly property color text: Theme.base05
        readonly property color border: root.alpha(Theme.base0D, 0.38)
    }

    readonly property QtObject menu: QtObject {
        readonly property color background: Theme.base00
        readonly property color text: Theme.base05
        readonly property color border: root.alpha(Theme.base05, 0.18)
        readonly property color scrim: root.alpha(Theme.base00, 0.62)
        readonly property color selectedBackground: root.alpha(Theme.base05, 0.08)
        readonly property color selectedText: Theme.base0D
    }
}
