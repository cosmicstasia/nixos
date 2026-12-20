// Keybind cheat sheet (SUPER+/): grouped key bindings laid out in columns.
// Esc or a click closes it.
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland

Scope {
    id: root
    property bool open: false

    // keybinds.txt -> [{ title, rows: [{ key, action }] }]
    readonly property var sections: {
        const out = [];
        for (const line of (binds.loaded ? binds.text() : "").split("\n")) {
            if (line.trim() === "")
                continue;
            if (!line.startsWith(" ")) {
                out.push({ title: line, rows: [] });
            } else if (out.length > 0) {
                const parts = line.trim().split(/\s{2,}/);
                out[out.length - 1].rows.push({ key: parts[0], action: parts.slice(1).join(" ") });
            }
        }
        return out;
    }

    IpcHandler {
        target: "cheatsheet"
        function toggle(): void {
            root.open = !root.open;
        }
    }

    FileView {
        id: binds
        path: Qt.resolvedUrl("keybinds.txt")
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
        color: Qt.rgba(0, 0, 0, 0.45 * amount)
        anchors {
            top: true
            bottom: true
            left: true
            right: true
        }
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.namespace: "cheatsheet"
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive

        onVisibleChanged: if (visible)
            sheet.forceActiveFocus()

        MouseArea {
            anchors.fill: parent
            onClicked: root.open = false
        }

        Rectangle {
            id: sheet
            opacity: win.amount
            scale: 0.96 + 0.04 * win.amount
            anchors.fill: parent
            anchors.margins: 40
            radius: 6
            color: Theme.base00
            border.width: 2
            border.color: Theme.base0D
            focus: true
            Keys.onEscapePressed: root.open = false

            Text {
                id: heading
                anchors {
                    top: parent.top
                    left: parent.left
                    margins: 20
                }
                color: Theme.base0D
                font.family: Theme.font
                font.pixelSize: 16
                font.bold: true
                text: "Keybinds"
            }

            Text {
                anchors {
                    top: parent.top
                    right: parent.right
                    margins: 20
                }
                color: Theme.base03
                font.family: Theme.font
                font.pixelSize: 12
                text: "Esc to close"
            }

            // Columns fill top to bottom, then wrap to the right.
            Flow {
                anchors {
                    top: heading.bottom
                    left: parent.left
                    right: parent.right
                    bottom: parent.bottom
                    margins: 20
                }
                flow: Flow.TopToBottom
                spacing: 18

                Repeater {
                    model: root.sections

                    Column {
                        required property var modelData
                        width: 380
                        spacing: 3

                        Text {
                            color: Theme.base0D
                            font.family: Theme.font
                            font.pixelSize: 13
                            font.bold: true
                            text: modelData.title
                        }

                        Repeater {
                            model: modelData.rows

                            Row {
                                required property var modelData
                                spacing: 10

                                Text {
                                    width: 170
                                    elide: Text.ElideRight
                                    color: Theme.base0E
                                    font.family: Theme.font
                                    font.pixelSize: 12
                                    text: modelData.key
                                }
                                Text {
                                    width: 200
                                    elide: Text.ElideRight
                                    color: Theme.base05
                                    font.family: Theme.font
                                    font.pixelSize: 12
                                    text: modelData.action
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
