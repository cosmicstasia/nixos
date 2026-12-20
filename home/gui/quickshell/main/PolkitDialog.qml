// Polkit agent: the password prompt GUI apps get when they need admin rights
// (virt-manager, mounting, 1Password's system prompts...).
import QtQuick
import Quickshell
import Quickshell.Services.Polkit
import Quickshell.Wayland

Scope {
    PolkitAgent {
        id: agent
    }

    Connections {
        target: agent.flow
        function onAuthenticationFailed() {
            password.text = "";
        }
    }

    PanelWindow {
        id: win
        property real amount: agent.isActive ? 1 : 0
        Behavior on amount {
            NumberAnimation {
                duration: 170
                easing.type: Easing.OutCubic
            }
        }
        visible: agent.isActive || amount > 0
        color: Qt.rgba(0, 0, 0, 0.45 * amount)
        anchors {
            top: true
            bottom: true
            left: true
            right: true
        }
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.namespace: "polkit"
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive

        onVisibleChanged: if (visible) {
            password.text = "";
            password.forceActiveFocus();
        }

        Rectangle {
            width: 460
            opacity: win.amount
            scale: 0.96 + 0.04 * win.amount
            height: content.implicitHeight + 32
            anchors.centerIn: parent
            radius: 6
            color: Theme.base00
            border.width: 2
            border.color: Theme.base0E

            Column {
                id: content
                anchors {
                    left: parent.left
                    right: parent.right
                    top: parent.top
                    margins: 16
                }
                spacing: 10

                Text {
                    color: Theme.base0E
                    font.family: Theme.font
                    font.pixelSize: 16
                    font.bold: true
                    text: "Authentication required"
                }
                Text {
                    width: parent.width
                    wrapMode: Text.Wrap
                    color: Theme.base05
                    font.family: Theme.font
                    font.pixelSize: 13
                    text: agent.flow ? agent.flow.message : ""
                }
                Rectangle {
                    width: parent.width
                    height: 34
                    radius: 4
                    color: Theme.base01

                    TextInput {
                        id: password
                        anchors.fill: parent
                        anchors.leftMargin: 10
                        anchors.rightMargin: 10
                        verticalAlignment: TextInput.AlignVCenter
                        echoMode: agent.flow && agent.flow.responseVisible ? TextInput.Normal : TextInput.Password
                        color: Theme.base05
                        font.family: Theme.font
                        font.pixelSize: 14
                        onAccepted: if (agent.flow)
                            agent.flow.submit(text)
                        Keys.onEscapePressed: if (agent.flow)
                            agent.flow.cancelAuthenticationRequest()
                    }
                }
                Text {
                    width: parent.width
                    wrapMode: Text.Wrap
                    visible: text.length > 0
                    color: agent.flow && agent.flow.supplementaryIsError ? Theme.base08 : Theme.base04
                    font.family: Theme.font
                    font.pixelSize: 12
                    text: agent.flow ? agent.flow.supplementaryMessage : ""
                }
                Text {
                    color: Theme.base03
                    font.family: Theme.font
                    font.pixelSize: 11
                    text: "Enter to confirm · Esc to cancel"
                }
            }
        }
    }
}
