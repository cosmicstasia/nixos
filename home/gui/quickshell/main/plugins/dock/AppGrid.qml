// Full-screen app grid overlay for the dock plugin: search, keyboard
// navigation, running/pinned badges, right-click pin/unpin with feedback,
// and Enter to launch or focus a running app through the shared dock service.
import QtQuick
import Quickshell
import Quickshell.Wayland
import "../.."

PanelWindow {
    id: root

    property var dockService: null
    property string filterText: ""
    property int selectedIndex: 0
    property var allApps: []
    property string statusMessage: ""
    property real appear: 0

    readonly property int baseCellWidth: 124
    readonly property int cellHeight: 128
    readonly property real cardWidth: Math.min(900, Math.max(360, root.width - 96))
    readonly property real cardHeight: Math.min(680, Math.max(360, root.height - 96))
    readonly property int columns: Math.max(1, Math.floor((root.cardWidth - 40) / root.baseCellWidth))
    readonly property var apps: {
        const q = root.filterText.trim().toLowerCase();
        if (q.length === 0)
            return root.allApps;
        return root.allApps.filter(function(entry) {
            if (!entry)
                return false;
            const text = [entry.name, entry.genericName, entry.comment,
                entry.keywords, entry.execString, entry.id]
                .filter(Boolean).join(" ").toLowerCase();
            return text.indexOf(q) !== -1;
        });
    }

    visible: root.dockService !== null && root.dockService.gridOpen
    color: "transparent"
    screen: root.dockService ? root.dockService.targetScreen : null
    anchors {
        top: true
        bottom: true
        left: true
        right: true
    }
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: "dotfiles-dock-apps"
    WlrLayershell.keyboardFocus: root.visible ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

    function tint(color, alpha) {
        return Qt.rgba(color.r, color.g, color.b, alpha);
    }

    function rebuild() {
        const list = [];
        const values = DesktopEntries.applications ? DesktopEntries.applications.values : [];
        for (let i = 0; i < values.length; i++) {
            const entry = values[i];
            if (entry && !entry.noDisplay && entry.name)
                list.push(entry);
        }
        list.sort(function(a, b) {
            return String(a.name).localeCompare(String(b.name));
        });
        root.allApps = list;
        const maxIndex = Math.max(0, root.apps.length - 1);
        root.selectedIndex = Math.max(0, Math.min(root.selectedIndex, maxIndex));
        if (grid)
            grid.currentIndex = root.selectedIndex;
    }

    function selectIndex(index) {
        const count = root.apps.length;
        if (count === 0) {
            root.selectedIndex = 0;
            return;
        }
        root.selectedIndex = Math.max(0, Math.min(count - 1, index));
        if (grid) {
            grid.currentIndex = root.selectedIndex;
            grid.positionViewAtIndex(root.selectedIndex, GridView.Contain);
        }
    }

    function moveSelection(dx, dy) {
        const count = root.apps.length;
        if (count === 0)
            return;
        const cols = Math.max(1, root.columns);
        let row = Math.floor(root.selectedIndex / cols);
        let col = root.selectedIndex % cols;
        if (dx !== 0) {
            col += dx;
            if (col < 0) {
                col = cols - 1;
                row -= 1;
            } else if (col >= cols) {
                col = 0;
                row += 1;
            }
        }
        if (dy !== 0)
            row += dy;
        if (row < 0) {
            root.selectIndex(0);
            return;
        }
        const maxRow = Math.floor((count - 1) / cols);
        if (row > maxRow) {
            root.selectIndex(count - 1);
            return;
        }
        root.selectIndex(row * cols + col);
    }

    function launchIndex(index) {
        const entry = root.apps[index];
        if (!entry || !root.dockService)
            return;
        if (root.dockService.isRunning(entry.id)) {
            const item = root.dockService.itemForId(entry.id);
            if (item) {
                root.dockService.activateItem(item);
                root.dockService.closeApps();
                return;
            }
        }
        root.dockService.launchEntry(entry);
        root.dockService.closeApps();
    }

    function showStatus(message) {
        root.statusMessage = String(message || "");
        statusTimer.restart();
    }

    onVisibleChanged: {
        if (visible) {
            root.appear = 1;
            root.filterText = "";
            root.selectedIndex = 0;
            root.statusMessage = "";
            if (searchInput) {
                searchInput.text = "";
                Qt.callLater(function() {
                    if (searchInput)
                        searchInput.forceActiveFocus();
                });
            }
            root.rebuild();
            if (grid)
                grid.positionViewAtBeginning();
        } else {
            root.appear = 0;
        }
    }

    Component.onCompleted: root.rebuild()

    Behavior on appear {
        NumberAnimation {
            duration: 150
            easing.type: Easing.OutCubic
        }
    }

    Timer {
        id: statusTimer
        interval: 1800
        repeat: false
        onTriggered: root.statusMessage = ""
    }

    Connections {
        target: root.dockService
        function onGridOpenChanged() {
            if (root.dockService && root.dockService.gridOpen)
                root.rebuild();
        }
    }

    Rectangle {
        id: scrim
        anchors.fill: parent
        color: root.tint(Theme.base00, 0.62)
        opacity: root.appear

        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.LeftButton | Qt.RightButton
            onClicked: if (root.dockService) root.dockService.closeApps()
        }
    }

    Rectangle {
        id: gridCard
        anchors.centerIn: parent
        width: root.cardWidth
        height: root.cardHeight
        radius: 16
        color: Theme.base00
        border.width: 1
        border.color: root.tint(Theme.base0D, 0.45)
        opacity: root.appear
        scale: 0.97 + 0.03 * root.appear

        Behavior on scale {
            NumberAnimation {
                duration: 150
                easing.type: Easing.OutCubic
            }
        }

        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.LeftButton | Qt.RightButton
            onClicked: {}
        }

        Column {
            id: contentColumn
            anchors.fill: parent
            anchors.margins: 20
            spacing: 12

            Item {
                id: headerRow
                width: parent.width
                height: 24

                Row {
                    anchors.left: parent.left
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 8

                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: "\u{f01d}"
                        color: Theme.base0D
                        font.family: Theme.font
                        font.pixelSize: 15
                    }
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: "Applications"
                        color: Theme.base05
                        font.family: Theme.font
                        font.pixelSize: 15
                        font.bold: true
                    }
                }

                Text {
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    text: root.apps.length + (root.apps.length === 1 ? " app" : " apps")
                    color: Theme.base03
                    font.family: Theme.font
                    font.pixelSize: 11
                }
            }

            Rectangle {
                id: searchBox
                width: parent.width
                height: 42
                radius: 10
                color: Theme.base01
                border.width: 1
                border.color: searchInput.activeFocus
                    ? root.tint(Theme.base0D, 0.7)
                    : root.tint(Theme.base05, 0.1)

                Text {
                    id: searchGlyph
                    anchors.left: parent.left
                    anchors.leftMargin: 14
                    anchors.verticalCenter: parent.verticalCenter
                    text: "\u{f002}"
                    color: searchInput.activeFocus ? Theme.base0D : Theme.base03
                    font.family: Theme.font
                    font.pixelSize: 13
                }

                TextInput {
                    id: searchInput
                    anchors.left: searchGlyph.right
                    anchors.leftMargin: 10
                    anchors.right: clearButton.left
                    anchors.rightMargin: 8
                    anchors.verticalCenter: parent.verticalCenter
                    height: parent.height
                    verticalAlignment: TextInput.AlignVCenter
                    color: Theme.base05
                    selectionColor: root.tint(Theme.base0D, 0.35)
                    selectedTextColor: Theme.base05
                    font.family: Theme.font
                    font.pixelSize: 13
                    clip: true

                    onTextChanged: {
                        if (root.filterText !== text)
                            root.filterText = text;
                        root.selectedIndex = 0;
                        if (grid) {
                            grid.currentIndex = 0;
                            grid.positionViewAtBeginning();
                        }
                    }

                    Keys.onPressed: function(event) {
                        const key = event.key;
                        if (key === Qt.Key_Escape) {
                            if (root.filterText.length > 0) {
                                root.filterText = "";
                                text = "";
                            } else if (root.dockService) {
                                root.dockService.closeApps();
                            }
                            event.accepted = true;
                        } else if (key === Qt.Key_Return || key === Qt.Key_Enter) {
                            root.launchIndex(root.selectedIndex);
                            event.accepted = true;
                        } else if (key === Qt.Key_Right) {
                            root.moveSelection(1, 0);
                            event.accepted = true;
                        } else if (key === Qt.Key_Left) {
                            root.moveSelection(-1, 0);
                            event.accepted = true;
                        } else if (key === Qt.Key_Down) {
                            root.moveSelection(0, 1);
                            event.accepted = true;
                        } else if (key === Qt.Key_Up) {
                            root.moveSelection(0, -1);
                            event.accepted = true;
                        } else if (key === Qt.Key_Home) {
                            root.selectIndex(0);
                            event.accepted = true;
                        } else if (key === Qt.Key_End) {
                            root.selectIndex(root.apps.length - 1);
                            event.accepted = true;
                        } else if (key === Qt.Key_PageDown) {
                            root.selectIndex(root.selectedIndex + root.columns * 4);
                            event.accepted = true;
                        } else if (key === Qt.Key_PageUp) {
                            root.selectIndex(root.selectedIndex - root.columns * 4);
                            event.accepted = true;
                        }
                    }
                }

                Text {
                    anchors.left: searchInput.left
                    anchors.verticalCenter: parent.verticalCenter
                    visible: searchInput.text.length === 0
                    text: "Search apps…"
                    color: Theme.base03
                    font.family: Theme.font
                    font.pixelSize: 12
                }

                Rectangle {
                    id: clearButton
                    visible: searchInput.text.length > 0
                    anchors.right: parent.right
                    anchors.rightMargin: 10
                    anchors.verticalCenter: parent.verticalCenter
                    width: 22
                    height: 22
                    radius: 11
                    color: clearArea.containsMouse ? root.tint(Theme.base05, 0.12) : "transparent"

                    Text {
                        anchors.centerIn: parent
                        text: "\u{f00d}"
                        color: Theme.base04
                        font.family: Theme.font
                        font.pixelSize: 11
                    }

                    MouseArea {
                        id: clearArea
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            searchInput.text = "";
                            root.filterText = "";
                            searchInput.forceActiveFocus();
                        }
                    }
                }
            }

            Item {
                id: gridWrap
                width: parent.width
                height: Math.max(100, contentColumn.height - headerRow.height - searchBox.height
                    - footerRow.height - contentColumn.spacing * 3)

                GridView {
                    id: grid
                    anchors.fill: parent
                    clip: true
                    model: root.apps
                    cellWidth: Math.max(100, Math.floor(width / root.columns))
                    cellHeight: root.cellHeight
                    boundsBehavior: Flickable.StopAtBounds
                    currentIndex: root.selectedIndex

                    onCurrentIndexChanged: {
                        if (currentIndex !== root.selectedIndex)
                            root.selectedIndex = currentIndex;
                    }

                    delegate: Item {
                        id: cell

                        required property var modelData
                        required property int index
                        readonly property var entry: modelData
                        readonly property bool selected: index === root.selectedIndex
                        readonly property bool hovered: cellArea.containsMouse
                        readonly property bool pinned: !!(root.dockService && cell.entry
                            && root.dockService.isPinned(cell.entry.id))
                        readonly property bool running: !!(root.dockService && cell.entry
                            && root.dockService.isRunning(cell.entry.id))

                        width: grid.cellWidth
                        height: grid.cellHeight

                        Rectangle {
                            anchors.fill: parent
                            anchors.margins: 6
                            radius: 14
                            color: cell.selected ? root.tint(Theme.base0D, 0.16)
                                : cell.hovered ? root.tint(Theme.base05, 0.06) : "transparent"
                            border.width: cell.selected ? 1 : 0
                            border.color: root.tint(Theme.base0D, 0.5)

                            Behavior on color {
                                ColorAnimation { duration: 110 }
                            }
                        }

                        Item {
                            id: iconHolder
                            anchors.horizontalCenter: parent.horizontalCenter
                            anchors.top: parent.top
                            anchors.topMargin: 16
                            width: 58
                            height: 58
                            scale: cell.selected ? 1.06 : cell.hovered ? 1.03 : 1.0

                            Behavior on scale {
                                NumberAnimation {
                                    duration: 130
                                    easing.type: Easing.OutCubic
                                }
                            }

                            Image {
                                id: appIcon
                                anchors.fill: parent
                                sourceSize.width: 128
                                sourceSize.height: 128
                                fillMode: Image.PreserveAspectFit
                                smooth: true
                                mipmap: true
                                source: cell.entry && cell.entry.icon
                                    ? Quickshell.iconPath(cell.entry.icon, true) : ""
                                visible: status === Image.Ready
                            }

                            Text {
                                visible: appIcon.status !== Image.Ready
                                anchors.centerIn: parent
                                text: "\u{f108}"
                                color: Theme.base04
                                font.family: Theme.font
                                font.pixelSize: 30
                            }
                        }

                        Rectangle {
                            visible: cell.pinned
                            anchors.top: parent.top
                            anchors.right: parent.right
                            anchors.topMargin: 12
                            anchors.rightMargin: 12
                            width: 18
                            height: 18
                            radius: 9
                            color: root.tint(Theme.base0A, 0.16)

                            Text {
                                anchors.centerIn: parent
                                text: "★"
                                color: Theme.base0A
                                font.family: Theme.font
                                font.pixelSize: 10
                            }
                        }

                        Rectangle {
                            visible: cell.running
                            anchors.top: parent.top
                            anchors.left: parent.left
                            anchors.topMargin: 14
                            anchors.leftMargin: 14
                            width: 6
                            height: 6
                            radius: 3
                            color: Theme.base0C
                        }

                        Text {
                            anchors.top: iconHolder.bottom
                            anchors.topMargin: 6
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.leftMargin: 8
                            anchors.rightMargin: 8
                            horizontalAlignment: Text.AlignHCenter
                            text: cell.entry ? String(cell.entry.name || "") : ""
                            color: cell.selected || cell.hovered ? Theme.base05 : Theme.base04
                            font.family: Theme.font
                            font.pixelSize: 11
                            wrapMode: Text.Wrap
                            maximumLineCount: 2
                            elide: Text.ElideRight
                            lineHeight: 1.05
                        }

                        MouseArea {
                            id: cellArea
                            anchors.fill: parent
                            hoverEnabled: true
                            acceptedButtons: Qt.LeftButton | Qt.RightButton
                            cursorShape: Qt.PointingHandCursor

                            onEntered: {
                                root.selectedIndex = cell.index;
                                grid.currentIndex = cell.index;
                            }
                            onPositionChanged: {
                                if (root.selectedIndex !== cell.index) {
                                    root.selectedIndex = cell.index;
                                    grid.currentIndex = cell.index;
                                }
                            }
                            onClicked: function(mouse) {
                                root.selectedIndex = cell.index;
                                grid.currentIndex = cell.index;
                                if (!cell.entry || !root.dockService)
                                    return;
                                if (mouse.button === Qt.RightButton) {
                                    const result = root.dockService.togglePin(cell.entry.id);
                                    root.showStatus((result === "pinned" ? "Pinned " : "Unpinned ")
                                        + String(cell.entry.name || ""));
                                } else {
                                    root.launchIndex(cell.index);
                                }
                            }
                        }
                    }
                }

                Column {
                    anchors.centerIn: parent
                    visible: root.apps.length === 0
                    spacing: 8

                    Text {
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: "\u{f002}"
                        color: Theme.base03
                        font.family: Theme.font
                        font.pixelSize: 28
                    }
                    Text {
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: root.filterText.length > 0
                            ? "No apps match “" + root.filterText + "”"
                            : "No applications found"
                        color: Theme.base04
                        font.family: Theme.font
                        font.pixelSize: 13
                    }
                    Text {
                        anchors.horizontalCenter: parent.horizontalCenter
                        visible: root.filterText.length > 0
                        text: "Press Esc to clear the search"
                        color: Theme.base03
                        font.family: Theme.font
                        font.pixelSize: 10
                    }
                }
            }

            Item {
                id: footerRow
                width: parent.width
                height: 18

                Text {
                    anchors.left: parent.left
                    anchors.right: statusText.left
                    anchors.rightMargin: 12
                    anchors.verticalCenter: parent.verticalCenter
                    text: "Type to filter · arrows move · Enter opens · Right-click pins · Esc closes"
                    color: Theme.base03
                    font.family: Theme.font
                    font.pixelSize: 10
                    elide: Text.ElideRight
                }
                Text {
                    id: statusText
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    text: root.statusMessage
                    color: Theme.base0D
                    font.family: Theme.font
                    font.pixelSize: 10
                }
            }
        }
    }
}
