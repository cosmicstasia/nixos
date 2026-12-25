// Full-screen themed scrim + centered PopupCard, for plugin panels and
// overlays. Clicking the scrim or pressing Escape asks the owner to close.
import QtQuick
import Quickshell
import Quickshell.Wayland
import ".."

PanelWindow {
    id: root

    property bool shown: false
    property string title: ""
    property int cardWidth: 520
    property real appear: 0
    property alias cardContent: card.content
    default property alias content: card.content
    signal dismissed()

    function tint(color, alpha) {
        return Qt.rgba(color.r, color.g, color.b, alpha);
    }

    visible: root.shown
    color: "transparent"
    anchors {
        top: true
        bottom: true
        left: true
        right: true
    }
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: "plugin-panel"
    WlrLayershell.keyboardFocus: root.shown ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

    onVisibleChanged: {
        if (visible) {
            root.appear = 1;
            card.forceActiveFocus();
        } else {
            root.appear = 0;
        }
    }

    Behavior on appear {
        NumberAnimation {
            duration: 140
            easing.type: Easing.OutCubic
        }
    }

    Rectangle {
        anchors.fill: parent
        color: root.tint(Theme.base00, 0.62)
        opacity: root.appear

        MouseArea {
            anchors.fill: parent
            onClicked: root.dismissed()
        }
    }

    PopupCard {
        id: card
        anchors.centerIn: parent
        width: Math.min(root.cardWidth, Math.max(120, root.width - 40))
        height: Math.min(implicitHeight, Math.max(120, root.height - 40))
        title: root.title
        focus: true
        opacity: root.appear
        scale: 0.97 + 0.03 * root.appear

        Behavior on scale {
            NumberAnimation {
                duration: 140
                easing.type: Easing.OutCubic
            }
        }

        Keys.onEscapePressed: event => {
            root.dismissed();
            event.accepted = true;
        }
    }
}
