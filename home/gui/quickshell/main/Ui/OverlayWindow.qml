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
    property alias cardContent: card.content
    default property alias content: card.content
    signal dismissed()

    visible: root.shown
    color: root.shown ? Qt.rgba(Theme.base00.r, Theme.base00.g, Theme.base00.b, 0.55) : "transparent"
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
        if (visible)
            card.forceActiveFocus();
    }

    MouseArea {
        anchors.fill: parent
        onClicked: root.dismissed()
    }

    PopupCard {
        id: card
        anchors.centerIn: parent
        width: Math.min(root.cardWidth, Math.max(120, root.width - 40))
        height: Math.min(implicitHeight, Math.max(120, root.height - 40))
        title: root.title
        focus: true

        Keys.onEscapePressed: event => {
            root.dismissed();
            event.accepted = true;
        }
    }
}
