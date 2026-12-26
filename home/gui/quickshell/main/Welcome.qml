// First-login welcome: the handful of keys worth knowing, shown once.
// Dismissing it writes ~/.local/state/dotfiles/welcome-seen.
// Show it again: qs -c main ipc call welcome open
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland

Scope {
    id: root
    property bool open: false
    readonly property string marker: (Quickshell.env("XDG_STATE_HOME") || Quickshell.env("HOME") + "/.local/state") + "/dotfiles/welcome-seen"

    readonly property var keys: [
        ["SUPER + Space", "Launch apps"],
        ["SUPER + Return", "Terminal"],
        ["SUPER + 1…9", "Switch workspace"],
        ["SUPER + H J K L", "Move focus"],
        ["SUPER + W", "Close window"],
        ["SUPER + Ctrl + T", "Pick a theme"],
        ["SUPER + N", "Notifications"],
        ["Print", "Screenshot overlay"],
        ["SUPER + Escape", "Lock"],
        ["SUPER + /", "All keybinds"]
    ]

    function dismiss() {
        root.open = false;
        Quickshell.execDetached(["sh", "-c", "mkdir -p \"$(dirname \"$1\")\" && touch \"$1\"", "sh", root.marker]);
    }

    // Shown only if the marker doesn't exist yet.
    FileView {
        path: root.marker
        printErrors: false // missing until first use
        onLoadFailed: root.open = true
    }

    IpcHandler {
        target: "welcome"
        // Not "show": `ipc call welcome show` lists the functions instead.
        function open(): void {
            root.open = true;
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
        WlrLayershell.namespace: "welcome"
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive

        onVisibleChanged: if (visible)
            card.forceActiveFocus()

        Rectangle {
            id: card
            opacity: win.amount
            scale: 0.96 + 0.04 * win.amount
            anchors.centerIn: parent
            width: 520
            height: content.implicitHeight + 56
            radius: 8
            color: Theme.base00
            border.width: 2
            border.color: Theme.base0D
            focus: true
            Keys.onReturnPressed: root.dismiss()
            Keys.onEnterPressed: root.dismiss()
            Keys.onEscapePressed: root.dismiss()

            Column {
                id: content
                anchors {
                    left: parent.left
                    right: parent.right
                    top: parent.top
                    margins: 28
                }
                spacing: 14

                Text {
                    textFormat: Text.PlainText
                    text: "Welcome, " + (Quickshell.env("USER") || "friend")
                    color: Theme.base0D
                    font.family: Theme.font
                    font.pixelSize: 22
                    font.bold: true
                }
                Text {
                    width: parent.width
                    wrapMode: Text.Wrap
                    text: "Your desktop is set up. The keys you'll want first:"
                    color: Theme.base04
                    font.family: Theme.font
                    font.pixelSize: 13
                }

                Grid {
                    columns: 2
                    columnSpacing: 22
                    rowSpacing: 7
                    Repeater {
                        model: root.keys.length * 2
                        Text {
                            textFormat: Text.PlainText
                            required property int index
                            readonly property var pair: root.keys[Math.floor(index / 2)]
                            text: pair[index % 2]
                            color: index % 2 === 0 ? Theme.base0E : Theme.base05
                            font.family: Theme.font
                            font.pixelSize: 13
                            font.bold: index % 2 === 0
                        }
                    }
                }

                Text {
                    width: parent.width
                    wrapMode: Text.Wrap
                    text: "Switch themes any time with SUPER+Ctrl+T (or `theme <name>` in a terminal)."
                    color: Theme.base04
                    font.family: Theme.font
                    font.pixelSize: 12
                }

                Rectangle {
                    anchors.right: parent.right
                    width: 130
                    height: 34
                    radius: 6
                    color: goArea.containsMouse ? Theme.base0E : Theme.base0D
                    Text {
                        anchors.centerIn: parent
                        text: "Let's go  \u{f0054}"
                        color: Theme.base00
                        font.family: Theme.font
                        font.pixelSize: 13
                        font.bold: true
                    }
                    MouseArea {
                        id: goArea
                        anchors.fill: parent
                        hoverEnabled: true
                        onClicked: root.dismiss()
                    }
                }
            }
        }
    }
}
