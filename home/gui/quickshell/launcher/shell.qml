// Spotlight-style launcher built with Quickshell.
// On GNOME Wayland it runs as a regular FloatingWindow (Mutter has no
// layer-shell); toggle it with the GNOME shortcut (Ctrl+Space) which calls
//   qs -c launcher ipc call launcher toggle
// Type to filter apps (most-used first), Enter to launch, Esc to close.
// Type a calculation (e.g. 2*(3+4)) and Enter copies the result.
import QtQuick
import Quickshell
import Quickshell.Io

ShellRoot {
    id: root

    property bool shown: false
    property string query: ""
    property var counts: ({})

    readonly property string statsPath:
        (Quickshell.env("XDG_STATE_HOME") || Quickshell.env("HOME") + "/.local/state")
        + "/quickshell-launcher/stats.json"

    function show() {
        query = "";
        list.currentIndex = 0;
        shown = true;
        input.forceActiveFocus();
    }

    function hide() {
        shown = false;
    }

    function toggle() {
        if (shown)
            hide();
        else
            show();
    }

    function bump(id) {
        const c = Object.assign({}, counts);
        c[id] = (c[id] || 0) + 1;
        counts = c;
        stats.setText(JSON.stringify(c));
    }

    function activate(i) {
        const item = results[i];
        if (item === undefined)
            return;
        if (item.calc) {
            Quickshell.execDetached(["wl-copy", item.value]);
        } else {
            bump(item.id);
            item.execute();
        }
        hide();
    }

    FileView {
        id: stats
        printErrors: false
        path: root.statsPath
        onLoaded: {
            try {
                root.counts = JSON.parse(text());
            } catch (e) {}
        }
    }

    Component.onCompleted: {
        Quickshell.execDetached(["mkdir", "-p", root.statsPath.replace(/\/[^/]*$/, "")]);
    }

    readonly property var calc: {
        const q = root.query.trim();
        if (!/^[\d\s.+\-*\/%^()]+$/.test(q) || !/\d/.test(q) || !/[+\-*\/%^]/.test(q))
            return null;
        try {
            const v = Function("return (" + q.replace(/\^/g, "**") + ")")();
            if (typeof v !== "number" || !isFinite(v))
                return null;
            const out = Number.isInteger(v) ? String(v) : String(parseFloat(v.toPrecision(12)));
            return { calc: true, name: "= " + out, value: out };
        } catch (e) {
            return null;
        }
    }

    readonly property var results: {
        const q = root.query.trim().toLowerCase();
        const score = e => (e.name.toLowerCase().startsWith(q) ? 1000000 : 0) + (root.counts[e.id] || 0);
        const apps = DesktopEntries.applications.values
            .filter(e => !e.noDisplay && (q.length === 0
                || e.name.toLowerCase().includes(q)
                || (e.genericName || "").toLowerCase().includes(q)))
            .sort((a, b) => score(b) - score(a) || a.name.localeCompare(b.name))
            .slice(0, 50);
        return root.calc ? [root.calc].concat(apps) : apps;
    }

    IpcHandler {
        target: "launcher"
        function toggle(): void { root.toggle(); }
        function show(): void { root.show(); }
        function hide(): void { root.hide(); }
    }

    FloatingWindow {
        id: win
        title: "Launcher"
        visible: root.shown
        color: "#00000000"
        implicitWidth: 640
        implicitHeight: 440

        onVisibleChanged: {
            if (visible) {
                input.text = "";
                list.currentIndex = 0;
                Qt.callLater(() => input.forceActiveFocus());
            }
        }

        // GNOME Adwaita dark colours.
        Rectangle {
            anchors.fill: parent
            radius: 12
            color: "#f71c1c1f"
            border.width: 1
            border.color: "#46464e"

            Column {
                id: layout
                anchors.fill: parent
                anchors.margins: 14
                spacing: 10

                Rectangle {
                    id: searchBox
                    width: parent.width
                    height: 44
                    radius: 10
                    color: "#2a2a2e"
                    border.width: 1
                    border.color: input.activeFocus ? "#3584e4" : "#3d3d44"

                    TextInput {
                        id: input
                        anchors.fill: parent
                        anchors.leftMargin: 14
                        anchors.rightMargin: 14
                        verticalAlignment: TextInput.AlignVCenter
                        color: "#ffffff"
                        selectionColor: "#3584e4"
                        selectedTextColor: "#ffffff"
                        font.family: "Adwaita Sans"
                        font.pixelSize: 16
                        onTextChanged: {
                            root.query = text;
                            list.currentIndex = 0;
                        }
                        Keys.onEscapePressed: root.hide()
                        Keys.onReturnPressed: root.activate(list.currentIndex)
                        Keys.onEnterPressed: root.activate(list.currentIndex)
                        Keys.onUpPressed: list.decrementCurrentIndex()
                        Keys.onDownPressed: list.incrementCurrentIndex()
                        Keys.onPressed: event => {
                            if (event.modifiers & Qt.ControlModifier) {
                                if (event.key === Qt.Key_N) {
                                    list.incrementCurrentIndex();
                                    event.accepted = true;
                                } else if (event.key === Qt.Key_P) {
                                    list.decrementCurrentIndex();
                                    event.accepted = true;
                                }
                            }
                        }
                    }

                    Text {
                        anchors.fill: parent
                        anchors.leftMargin: 14
                        verticalAlignment: Text.AlignVCenter
                        visible: input.text.length === 0
                        color: "#9a9aa4"
                        font.family: "Adwaita Sans"
                        font.pixelSize: 16
                        text: "Search apps, or type a calculation…"
                    }
                }

                ListView {
                    id: list
                    width: parent.width
                    height: parent.height - searchBox.height - footer.height - 2 * layout.spacing
                    clip: true
                    model: root.results
                    highlightMoveDuration: 0
                    boundsBehavior: Flickable.StopAtBounds

                    Text {
                        anchors.centerIn: parent
                        visible: list.count === 0
                        color: "#9a9aa4"
                        font.family: "Adwaita Sans"
                        font.pixelSize: 15
                        text: "No results"
                    }

                    delegate: Rectangle {
                        id: row
                        required property var modelData
                        required property int index
                        readonly property bool current: ListView.isCurrentItem
                        width: ListView.view.width
                        height: 44
                        radius: 8
                        color: current ? "#3584e4" : "transparent"

                        Row {
                            anchors.fill: parent
                            anchors.leftMargin: 10
                            anchors.rightMargin: 10
                            spacing: 12

                            Image {
                                anchors.verticalCenter: parent.verticalCenter
                                width: 24
                                height: 24
                                sourceSize.width: 24
                                sourceSize.height: 24
                                source: row.modelData.calc
                                    ? Quickshell.iconPath("accessories-calculator", "application-x-executable")
                                    : Quickshell.iconPath(row.modelData.icon || "", "application-x-executable")
                            }

                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                width: parent.width - 40
                                elide: Text.ElideRight
                                color: "#ffffff"
                                font.family: "Adwaita Sans"
                                font.pixelSize: 15
                                text: row.modelData.name
                            }
                        }

                        MouseArea {
                            anchors.fill: parent
                            hoverEnabled: true
                            onEntered: list.currentIndex = index
                            onClicked: root.activate(index)
                        }
                    }
                }

                Item {
                    id: footer
                    width: parent.width
                    height: 20

                    Text {
                        anchors.left: parent.left
                        anchors.verticalCenter: parent.verticalCenter
                        color: "#8f8f99"
                        font.family: "Adwaita Sans"
                        font.pixelSize: 12
                        text: "↑↓ navigate · Enter open · Esc close"
                    }

                    Text {
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        color: "#8f8f99"
                        font.family: "Adwaita Sans"
                        font.pixelSize: 12
                        text: root.results.length + " results"
                    }
                }
            }
        }

        Shortcut {
            sequences: ["Escape"]
            onActivated: root.hide()
        }
    }
}
