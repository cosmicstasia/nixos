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

    // Whole sections, split into columns of about the same height.
    function columns(count) {
        const size = s => s.rows.length + 2;
        const target = root.sections.reduce((n, s) => n + size(s), 0) / count;
        const out = [[]];
        let filled = 0;
        for (const section of root.sections) {
            if (out.length < count && filled > 0 && filled + size(section) / 2 > target) {
                out.push([]);
                filled = 0;
            }
            out[out.length - 1].push(section);
            filled += size(section);
        }
        return out;
    }

    IpcHandler {
        target: "cheatsheet"
        function toggle(): void {
            root.open = !root.open;
            if (root.open)
                Ui.closePopups("cheatsheet");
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
        WlrLayershell.keyboardFocus: root.open ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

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
            readonly property int columnCount: Math.max(1, Math.min(3, Math.floor((win.width - 120) / 480)))
            anchors.centerIn: parent
            width: Math.min(win.width - 80, columnCount * 500 + (columnCount - 1) * 28 + 40)
            height: Math.min(win.height - 80, body.implicitHeight + 92)
            radius: 14
            color: Theme.base00
            border.width: 1
            border.color: Qt.rgba(Theme.base0D.r, Theme.base0D.g, Theme.base0D.b, 0.38)

            MouseArea {
                anchors.fill: parent
            }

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

            Flickable {
                anchors {
                    top: heading.bottom
                    left: parent.left
                    right: parent.right
                    bottom: parent.bottom
                    margins: 20
                }
                contentHeight: body.implicitHeight
                interactive: contentHeight > height + 1
                boundsBehavior: Flickable.StopAtBounds
                clip: true

                Row {
                    id: body
                    spacing: 28

                    Repeater {
                        model: root.columns(sheet.columnCount)

                        Column {
                            id: sheetColumn
                            required property var modelData
                            width: (sheet.width - 40 - (sheet.columnCount - 1) * body.spacing) / sheet.columnCount
                            spacing: 18

                            Repeater {
                                model: sheetColumn.modelData

                                Column {
                                    id: section
                                    required property var modelData
                                    width: sheetColumn.width
                                    spacing: 3

                                    Text {
                                        textFormat: Text.PlainText
                                        color: Theme.base0D
                                        font.family: Theme.font
                                        font.pixelSize: 13
                                        font.bold: true
                                        text: section.modelData.title
                                    }

                                    Repeater {
                                        model: section.modelData.rows

                                        Row {
                                            id: bind
                                            required property var modelData
                                            spacing: 10

                                            Text {
                                                textFormat: Text.PlainText
                                                width: 186
                                                wrapMode: Text.WordWrap
                                                color: Theme.base0E
                                                font.family: Theme.font
                                                font.pixelSize: 12
                                                text: bind.modelData.key
                                            }
                                            Text {
                                                textFormat: Text.PlainText
                                                width: section.width - 196
                                                wrapMode: Text.WordWrap
                                                color: Theme.base05
                                                font.family: Theme.font
                                                font.pixelSize: 12
                                                text: bind.modelData.action
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
