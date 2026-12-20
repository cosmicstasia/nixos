// App launcher, clipboard history and theme picker, opened over IPC:
//   qs -c main ipc call launcher toggle      (SUPER+Space)
//   qs -c main ipc call launcher clipboard   (SUPER+Shift+V)
//   qs -c main ipc call launcher themes      (SUPER+Ctrl+T)
// Type to filter, Up/Down (or Ctrl+N/P) to move, Enter to run, Esc to close.
// Apps you launch most come first (counts in
// ~/.local/state/dotfiles/launcher.json); names starting with what you typed
// beat names merely containing it. Type a sum (e.g. 2*(3+4)) and Enter copies
// the result.
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland

Scope {
    id: root

    property bool open: false
    property string mode: "apps" // "apps" | "clipboard" | "themes"
    property var clipItems: []
    property string query: ""

    // ---- launch counts (frequency ranking) --------------------------------
    readonly property string statsPath: (Quickshell.env("XDG_STATE_HOME") || Quickshell.env("HOME") + "/.local/state") + "/dotfiles/launcher.json"
    property var counts: ({})

    FileView {
        id: stats
        printErrors: false // missing until first use
        path: root.statsPath
        onLoaded: {
            try {
                root.counts = JSON.parse(text());
            } catch (e) {}
        }
    }
    Component.onCompleted: Quickshell.execDetached(["mkdir", "-p", root.statsPath.replace(/\/[^/]*$/, "")])

    function bump(id) {
        const c = Object.assign({}, root.counts);
        c[id] = (c[id] || 0) + 1;
        root.counts = c;
        stats.setText(JSON.stringify(c));
    }

    // ---- calculator -------------------------------------------------------
    // Only digits, operators and brackets are evaluated (^ means power).
    readonly property var calc: {
        const q = root.query.trim();
        if (root.mode !== "apps" || !/^[\d\s.+\-*\/%^()]+$/.test(q) || !/\d/.test(q) || !/[+\-*\/%^]/.test(q))
            return null;
        try {
            const v = Function("return (" + q.replace(/\^/g, "**") + ")")();
            if (typeof v !== "number" || !isFinite(v))
                return null;
            const out = Number.isInteger(v) ? String(v) : String(parseFloat(v.toPrecision(12)));
            return { calc: true, name: "= " + out, value: out, icon: "accessories-calculator" };
        } catch (e) {
            return null;
        }
    }

    readonly property var results: {
        const q = root.query.toLowerCase();
        if (root.mode === "apps") {
            const score = e => (e.name.toLowerCase().startsWith(q) ? 1000000 : 0) + (root.counts[e.id] || 0);
            const apps = DesktopEntries.applications.values
                .filter(e => !e.noDisplay && (e.name.toLowerCase().includes(q)
                    || (e.genericName || "").toLowerCase().includes(q)))
                .sort((a, b) => score(b) - score(a) || a.name.localeCompare(b.name))
                .slice(0, 60);
            return root.calc ? [root.calc].concat(apps) : apps;
        }
        if (root.mode === "themes")
            return root.themes.filter(t => t.name.includes(q));
        return root.clipItems.filter(l => l.toLowerCase().includes(q)).slice(0, 60);
    }

    // ~/.config/themes/themes.json: every theme with its palette; the active
    // one is read from ~/.local/state/themes/current.
    readonly property var themes: {
        try {
            const doc = JSON.parse(themesFile.text());
            const active = currentThemeFile.loaded ? currentThemeFile.text().trim() : "";
            const hex = (c, k) => (c[k] || "#000000").replace("#", "");
            return Object.keys(doc.themes).map(name => {
                const c = doc.themes[name].colors;
                return {
                    name: name,
                    active: name === active,
                    colors: {
                        base00: hex(c, "background"),
                        base01: hex(c, "color0"),
                        base02: hex(c, "color8"),
                        base03: hex(c, "color8"),
                        base04: hex(c, "color7"),
                        base05: hex(c, "foreground"),
                        base06: hex(c, "color15"),
                        base07: hex(c, "color15"),
                        base08: hex(c, "color1"),
                        base09: hex(c, "color3"),
                        base0A: hex(c, "color3"),
                        base0B: hex(c, "color2"),
                        base0C: hex(c, "color6"),
                        base0D: hex(c, "accent"),
                        base0E: hex(c, "color5"),
                        base0F: hex(c, "color9")
                    }
                };
            });
        } catch (e) {
            return [];
        }
    }

    FileView {
        id: themesFile
        path: (Quickshell.env("XDG_CONFIG_HOME") || Quickshell.env("HOME") + "/.config") + "/themes/themes.json"
        watchChanges: true
        onFileChanged: reload()
    }

    FileView {
        id: currentThemeFile
        path: (Quickshell.env("XDG_STATE_HOME") || Quickshell.env("HOME") + "/.local/state") + "/themes/current"
        watchChanges: true
        onFileChanged: reload()
    }

    // "tokyo-night" -> "Tokyo Night"
    function prettyName(n) {
        return n.split("-").map(w => w.charAt(0).toUpperCase() + w.slice(1)).join(" ");
    }

    function show(m) {
        root.mode = m;
        root.query = "";
        if (m === "clipboard")
            clipList.running = true;
        root.open = true;
    }

    function activate(i) {
        const item = root.results[i];
        if (item === undefined)
            return;
        if (root.mode === "apps" && item.calc) {
            Quickshell.execDetached(["wl-copy", item.value]);
        } else if (root.mode === "apps") {
            root.bump(item.id);
            item.execute();
        } else if (root.mode === "themes") {
            // `theme` switches the whole desktop and restarts this shell.
            Quickshell.execDetached(["theme", item.name]);
        } else {
            // cliphist lines are "<id>\t<preview>"; decode by the whole line.
            clipCopy.command = ["sh", "-c", "printf '%s' \"$1\" | cliphist decode | wl-copy", "sh", item];
            clipCopy.running = true;
        }
        root.open = false;
    }

    IpcHandler {
        target: "launcher"
        function toggle(): void {
            root.open ? root.open = false : root.show("apps");
        }
        function clipboard(): void {
            root.open ? root.open = false : root.show("clipboard");
        }
        function themes(): void {
            root.open ? root.open = false : root.show("themes");
        }
    }

    Process {
        id: clipList
        command: ["cliphist", "list"]
        stdout: StdioCollector {
            onStreamFinished: root.clipItems = text.split("\n").filter(l => l.length > 0)
        }
    }

    Process {
        id: clipCopy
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
        color: "transparent"
        anchors {
            top: true
            bottom: true
            left: true
            right: true
        }
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.namespace: "launcher"
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive

        onVisibleChanged: if (visible) {
            input.text = "";
            list.currentIndex = 0;
            input.forceActiveFocus();
        }

        // Click outside the box to close.
        MouseArea {
            anchors.fill: parent
            onClicked: root.open = false
        }

        Rectangle {
            width: 600
            opacity: win.amount
            scale: 0.96 + 0.04 * win.amount
            height: 440
            anchors.centerIn: parent
            radius: 6
            color: Theme.base00
            border.color: Theme.base0D
            border.width: 2

            MouseArea {
                anchors.fill: parent
            }

            Column {
                anchors.fill: parent
                anchors.margins: 14
                spacing: 10

                Rectangle {
                    width: parent.width
                    height: 36
                    radius: 4
                    color: Theme.base01

                    Text {
                        anchors.fill: parent
                        anchors.leftMargin: 10
                        verticalAlignment: Text.AlignVCenter
                        visible: input.text.length === 0
                        color: Theme.base03
                        font.family: Theme.font
                        font.pixelSize: 15
                        text: ({ apps: "Search apps…", clipboard: "Search clipboard…", themes: "Pick a theme…" })[root.mode]
                    }

                    TextInput {
                        id: input
                        anchors.fill: parent
                        anchors.leftMargin: 10
                        anchors.rightMargin: 10
                        verticalAlignment: TextInput.AlignVCenter
                        color: Theme.base05
                        selectionColor: Theme.base02
                        font.family: Theme.font
                        font.pixelSize: 15
                        onTextChanged: {
                            root.query = text;
                            list.currentIndex = 0;
                        }
                        Keys.onEscapePressed: root.open = false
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
                }

                ListView {
                    id: list
                    width: parent.width
                    height: parent.height - 46
                    clip: true
                    model: root.results
                    highlightMoveDuration: 0

                    delegate: Rectangle {
                        id: row
                        required property var modelData
                        required property int index
                        readonly property bool current: ListView.isCurrentItem
                        width: ListView.view.width
                        height: 36
                        radius: 4
                        color: current ? Theme.base02 : "transparent"

                        Row {
                            anchors.fill: parent
                            anchors.leftMargin: 10
                            anchors.rightMargin: 10
                            spacing: 10

                            // App icon (apps mode).
                            Image {
                                visible: root.mode === "apps"
                                anchors.verticalCenter: parent.verticalCenter
                                width: 22
                                height: 22
                                sourceSize.width: 22
                                sourceSize.height: 22
                                source: root.mode === "apps" ? Quickshell.iconPath(row.modelData.icon || "", "application-x-executable") : ""
                            }

                            // Active-theme check mark (themes mode).
                            Text {
                                visible: root.mode === "themes"
                                anchors.verticalCenter: parent.verticalCenter
                                width: 16
                                color: Theme.base0B
                                font.family: Theme.font
                                font.pixelSize: 14
                                text: row.modelData.active ? "\u{f012c}" : ""
                            }

                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                width: parent.width - (root.mode === "themes" ? 216 : root.mode === "apps" ? 32 : 0)
                                elide: Text.ElideRight
                                color: row.current ? Theme.base0D : Theme.base05
                                font.family: Theme.font
                                font.pixelSize: 14
                                text: root.mode === "apps" ? row.modelData.name : root.mode === "themes" ? root.prettyName(row.modelData.name) : row.modelData.replace(/^\d+\t/, "")
                            }

                            // Palette swatches (themes mode).
                            Row {
                                visible: root.mode === "themes"
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: 3
                                Repeater {
                                    model: root.mode === "themes" ? ["base00", "base05", "base08", "base0A", "base0B", "base0D", "base0E"] : []
                                    Rectangle {
                                        required property string modelData
                                        width: 22
                                        height: 16
                                        radius: 3
                                        color: "#" + row.modelData.colors[modelData]
                                        border.width: 1
                                        border.color: Theme.base02
                                    }
                                }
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
            }
        }
    }
}
