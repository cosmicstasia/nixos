// Full-screen app grid overlay for the dock plugin: search, arrow keys,
// Enter to launch (through the same DesktopEntry.execute path the launcher
// uses) and right-click to pin/unpin an app in the dock.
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

    readonly property int cellWidth: 112
    readonly property int cellHeight: 118
    readonly property int gridCardWidth: Math.min(820, Math.max(320, root.width - 80))
    readonly property int columns: Math.max(1, Math.floor((gridCardWidth - 32) / cellWidth))
    readonly property var apps: {
        const q = root.filterText.trim().toLowerCase();
        if (q.length === 0)
            return root.allApps;
        return root.allApps.filter(function(entry) {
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
        let list = [];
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
        root.selectedIndex = Math.max(0, Math.min(root.selectedIndex, list.length - 1));
        if (grid)
            grid.currentIndex = root.selectedIndex;
    }

    function moveSelection(delta) {
        if (root.apps.length === 0)
            return;
        root.selectedIndex = Math.max(0, Math.min(root.apps.length - 1, root.selectedIndex + delta));
        grid.currentIndex = root.selectedIndex;
        grid.positionViewAtIndex(root.selectedIndex, GridView.Contain);
    }

    function launchIndex(index) {
        const entry = root.apps[index];
        if (!entry)
            return;
        if (root.dockService) {
            root.dockService.launchEntry(entry);
            root.dockService.closeApps();
        }
    }

    onVisibleChanged: {
        if (visible) {
            root.rebuild();
            root.filterText = "";
            root.selectedIndex = 0;
            if (searchInput) {
                searchInput.text = "";
                Qt.callLater(function() { searchInput.forceActiveFocus(); });
            }
            if (grid)
                grid.positionViewAtBeginning();
        }
    }

    Component.onCompleted: root.rebuild()

    Connections {
        target: root.dockService
        function onGridOpenChanged() {
            if (root.dockService && root.dockService.gridOpen)
                root.rebuild();
        }
    }

    Rectangle {
        anchors.fill: parent
        color: root.tint(Theme.base00, 0.62)

        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.LeftButton | Qt.RightButton
            onClicked: if (root.dockService) root.dockService.closeApps()
        }
    }

    Rectangle {
        id: gridCard
        anchors.centerIn: parent
        width: root.gridCardWidth
        height: Math.min(600, Math.max(300, root.height - 80))
        radius: 12
        color: Theme.base00
        border.width: 2
        border.color: Theme.base0D

        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.LeftButton | Qt.RightButton
            onClicked: {}
        }

        Column {
            anchors.fill: parent
            anchors.margins: 16
            spacing: 12

            Rectangle {
                width: parent.width
                height: 38
                radius: 7
                color: Theme.base01
                border.width: 1
                border.color: searchInput.activeFocus ? Theme.base0D : Theme.base02

                TextInput {
                    id: searchInput
                    anchors.fill: parent
                    anchors.leftMargin: 12
                    anchors.rightMargin: 12
                    verticalAlignment: TextInput.AlignVCenter
                    color: Theme.base05
                    selectionColor: root.tint(Theme.base0D, 0.35)
                    selectedTextColor: Theme.base05
                    font.family: Theme.font
                    font.pixelSize: 13
                    onTextChanged: {
                        if (root.filterText !== text)
                            root.filterText = text;
                        root.selectedIndex = 0;
                        grid.currentIndex = 0;
                    }
                    Keys.onPressed: function(event) {
                        if (event.key === Qt.Key_Escape) {
                            if (root.filterText.length > 0) {
                                root.filterText = "";
                                text = "";
                            } else if (root.dockService) {
                                root.dockService.closeApps();
                            }
                            event.accepted = true;
                        } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                            root.launchIndex(root.selectedIndex);
                            event.accepted = true;
                        } else if (event.key === Qt.Key_Right) {
                            root.moveSelection(1);
                            event.accepted = true;
                        } else if (event.key === Qt.Key_Left) {
                            root.moveSelection(-1);
                            event.accepted = true;
                        } else if (event.key === Qt.Key_Down) {
                            root.moveSelection(root.columns);
                            event.accepted = true;
                        } else if (event.key === Qt.Key_Up) {
                            root.moveSelection(-root.columns);
                            event.accepted = true;
                        }
                    }
                }
                Text {
                    anchors.left: parent.left
                    anchors.leftMargin: 12
                    anchors.verticalCenter: parent.verticalCenter
                    visible: searchInput.text.length === 0
                    text: "Search apps…"
                    color: Theme.base03
                    font.family: Theme.font
                    font.pixelSize: 12
                }
            }

            Item {
                width: parent.width
                height: parent.height - 38 - 18 - 12

                GridView {
                    id: grid
                    anchors.fill: parent
                    clip: true
                    model: root.apps
                    cellWidth: root.cellWidth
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
                        readonly property bool pinned: root.dockService
                            && root.dockService.isPinned(entry.id)

                        width: root.cellWidth
                        height: root.cellHeight

                        Rectangle {
                            anchors.fill: parent
                            anchors.margins: 4
                            radius: 8
                            color: cell.selected ? Theme.base02
                                : cellArea.containsMouse ? Theme.base01 : "transparent"

                            Image {
                                id: appIcon
                                anchors.horizontalCenter: parent.horizontalCenter
                                anchors.top: parent.top
                                anchors.topMargin: 12
                                width: 48
                                height: 48
                                sourceSize.width: 96
                                sourceSize.height: 96
                                fillMode: Image.PreserveAspectFit
                                smooth: true
                                source: cell.entry && cell.entry.icon
                                    ? Quickshell.iconPath(cell.entry.icon, true) : ""
                            }
                            Text {
                                visible: appIcon.status !== Image.Ready
                                anchors.centerIn: appIcon
                                text: "\u{f108}"
                                color: Theme.base04
                                font.family: Theme.font
                                font.pixelSize: 28
                            }
                            Text {
                                visible: cell.pinned
                                anchors.top: parent.top
                                anchors.right: parent.right
                                anchors.topMargin: 6
                                anchors.rightMargin: 8
                                text: "★"
                                color: Theme.base0A
                                font.family: Theme.font
                                font.pixelSize: 12
                            }
                            Text {
                                anchors.top: appIcon.bottom
                                anchors.topMargin: 8
                                anchors.left: parent.left
                                anchors.right: parent.right
                                anchors.leftMargin: 6
                                anchors.rightMargin: 6
                                horizontalAlignment: Text.AlignHCenter
                                text: cell.entry ? cell.entry.name : ""
                                color: cell.selected ? Theme.base05 : Theme.base04
                                font.family: Theme.font
                                font.pixelSize: 10
                                wrapMode: Text.Wrap
                                maximumLineCount: 2
                                elide: Text.ElideRight
                            }
                        }

                        MouseArea {
                            id: cellArea
                            anchors.fill: parent
                            hoverEnabled: true
                            acceptedButtons: Qt.LeftButton | Qt.RightButton
                            cursorShape: Qt.PointingHandCursor
                            onPositionChanged: root.selectedIndex = cell.index
                            onClicked: function(mouse) {
                                root.selectedIndex = cell.index;
                                if (mouse.button === Qt.RightButton) {
                                    if (root.dockService)
                                        root.dockService.togglePin(cell.entry.id);
                                } else {
                                    root.launchIndex(cell.index);
                                }
                            }
                        }
                    }
                }

                Text {
                    anchors.centerIn: parent
                    visible: root.apps.length === 0
                    text: root.filterText.length > 0 ? "No matching apps" : "No applications found"
                    color: Theme.base03
                    font.family: Theme.font
                    font.pixelSize: 12
                }
            }

            Text {
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                text: "Type to filter · arrows to move · Enter to launch · Right-click to pin/unpin in dock · Esc to close"
                color: Theme.base03
                font.family: Theme.font
                font.pixelSize: 10
            }
        }
    }
}
