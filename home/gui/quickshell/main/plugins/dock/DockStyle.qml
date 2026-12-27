pragma Singleton
import QtQuick
import "../.."

// Dock-local style tokens derived from the active desktop theme.
QtObject {
    id: root

    readonly property real fontScale: 1.0
    readonly property int cornerRadius: 10
    // The shelf, menus and previews, as round as the bar's popups.
    readonly property int surfaceRadius: 14
    readonly property int gapsOut: 10
    readonly property int normalBorderWidth: 1
    readonly property bool reduceMotion: false
    readonly property real touchpadScrollFactor: 3.0
    readonly property real spacingScale: 1.0

    readonly property QtObject font: QtObject {
        readonly property string family: Theme.font
        readonly property string menuFamily: Theme.font
        readonly property int body: 12
        readonly property int caption: 10
        readonly property int heading: 14
        readonly property int title: 16
    }

    readonly property QtObject spacing: QtObject {
        readonly property int xxs: 2
        readonly property int xs: 4
        readonly property int sm: 6
        readonly property int md: 10
        readonly property int lg: 14
        readonly property int xl: 18
        readonly property int panelPadding: 18
        readonly property int controlPaddingX: 10
        readonly property int controlPaddingY: 6
        readonly property int popupRowHeight: 32
    }

    readonly property var easeOut: [0.16, 1.0, 0.3, 1.0]

    function space(px) {
        var n = Number(px);
        if (!isFinite(n) || n <= 0)
            return 0;
        return Math.round(n);
    }

    function duration(ms) {
        return root.reduceMotion ? 0 : (Number(ms) || 0);
    }

    function alpha(color, opacity) {
        var a = Math.max(0, Math.min(1, Number(opacity)));
        if (!color)
            return Qt.rgba(0, 0, 0, a);
        if (typeof color === "string")
            color = Qt.color(color);
        return Qt.rgba(color.r, color.g, color.b, a);
    }

    readonly property color normalFill: alpha(Theme.base05, 0.04)
    readonly property color hoverFill: alpha(Theme.base05, 0.08)
    readonly property color selectedFill: alpha(Theme.base05, 0.14)

    // Shared search-field editing keys for the app grid filter.
    function readingKey(event) {
        return event ? event.key : 0;
    }

    function editsFilter(event, text) {
        if (!text)
            return false;
        if (event.modifiers & (Qt.AltModifier | Qt.MetaModifier))
            return false;
        if (event.key === Qt.Key_U)
            return event.modifiers === Qt.ControlModifier;
        return event.key === Qt.Key_Backspace;
    }

    function editedFilter(event, text) {
        if (event.key === Qt.Key_U)
            return "";
        if (event.modifiers & Qt.ControlModifier)
            return text.replace(/\s+$/, "").replace(/\S+$/, "");
        return text.slice(0, -1);
    }
}
