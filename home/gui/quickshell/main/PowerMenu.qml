// Power menu (SUPER+Shift+Escape or the bar's power button):
// Lock, Suspend, Log out, Reboot, Shut down. Arrow keys or the underlined
// letter to pick, Enter to confirm, Esc to close.
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland

Scope {
    id: root
    property bool open: false
    property int current: 0

    readonly property var actions: [
        { key: "l", label: "Lock", icon: "\u{f033e}", cmd: ["lock-screen"] },
        { key: "s", label: "Suspend", icon: "\u{f04b2}", cmd: ["systemctl", "suspend"] },
        { key: "o", label: "Log out", icon: "\u{f0343}", cmd: ["sh", "-c", "sleep 1.2; exec hyprctl dispatch 'hl.dsp.exit()'"] },
        { key: "r", label: "Reboot", icon: "\u{f0709}", cmd: ["systemctl", "reboot"] },
        { key: "p", label: "Shut down", icon: "\u{f0425}", cmd: ["systemctl", "poweroff"] }
    ]

    function run(i) {
        // The window still gets keys while it fades out.
        if (!root.open)
            return;
        root.open = false;
        Quickshell.execDetached(root.actions[i].cmd);
    }

    IpcHandler {
        target: "power"
        function toggle(): void {
            root.current = 0;
            Ui.resetPointer();
            root.open = !root.open;
            if (root.open)
                Ui.closePopups("power");
        }
    }

    PanelWindow {
        id: win
        property real amount: root.open ? 1 : 0
        Behavior on amount {
            NumberAnimation {
                duration: 170
                easing.type: Easing.OutCubic
            }
        }
        visible: root.open || amount > 0
        color: Qt.rgba(0, 0, 0, 0.5 * amount)
        anchors {
            top: true
            bottom: true
            left: true
            right: true
        }
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.namespace: "power"
        WlrLayershell.keyboardFocus: root.open ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

        onVisibleChanged: if (visible)
            buttons.forceActiveFocus()

        MouseArea {
            anchors.fill: parent
            onClicked: root.open = false
        }

        Row {
            id: buttons
            opacity: win.amount
            scale: 0.96 + 0.04 * win.amount
            anchors.centerIn: parent
            spacing: 16
            focus: true

            Keys.onEscapePressed: root.open = false
            Keys.onLeftPressed: root.current = (root.current + root.actions.length - 1) % root.actions.length
            Keys.onRightPressed: root.current = (root.current + 1) % root.actions.length
            Keys.onReturnPressed: root.run(root.current)
            Keys.onEnterPressed: root.run(root.current)
            Keys.onPressed: event => {
                const i = root.actions.findIndex(a => a.key === event.text);
                if (i >= 0) {
                    root.run(i);
                    event.accepted = true;
                }
            }

            Repeater {
                model: root.actions

                Rectangle {
                    required property var modelData
                    required property int index
                    readonly property bool selected: index === root.current
                    width: 128
                    height: 128
                    radius: 6
                    color: selected ? Theme.base01 : Theme.base00
                    border.width: 2
                    border.color: selected ? (index >= 3 ? Theme.base08 : Theme.base0D) : Theme.base02

                    Column {
                        anchors.centerIn: parent
                        spacing: 10
                        Text {
                            textFormat: Text.PlainText
                            anchors.horizontalCenter: parent.horizontalCenter
                            text: modelData.icon
                            font.family: Theme.font
                            font.pixelSize: 40
                            color: selected ? (index >= 3 ? Theme.base08 : Theme.base0D) : Theme.base05
                        }
                        Text {
                            anchors.horizontalCenter: parent.horizontalCenter
                            // underline the shortcut letter
                            textFormat: Text.StyledText
                            text: {
                                const l = modelData.label, k = modelData.key;
                                const i = l.toLowerCase().indexOf(k);
                                return i < 0 ? l : l.slice(0, i) + "<u>" + l[i] + "</u>" + l.slice(i + 1);
                            }
                            font.family: Theme.font
                            font.pixelSize: 13
                            color: Theme.base05
                        }
                    }

                    MouseArea {
                        anchors.fill: parent
                        hoverEnabled: true
                        onPositionChanged: mouse => {
                            if (Ui.pointerMoved(this, mouse))
                                root.current = index;
                        }
                        onClicked: root.run(index)
                    }
                }
            }
        }
    }
}
