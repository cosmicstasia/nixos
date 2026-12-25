// One screen's bottom dock: an apps button and pinned/running app icons.
// Anchored to the bottom with its own exclusive zone so it never covers the
// top bar and reserves sensible space while visible.
import QtQuick
import Quickshell
import Quickshell.Wayland
import "../.."

PanelWindow {
    id: root

    property var dockService: null
    readonly property int dockHeight: 62

    visible: root.dockService !== null && root.dockService.dockEnabled
    color: "transparent"
    implicitHeight: root.dockHeight
    anchors {
        bottom: true
        left: true
        right: true
    }
    exclusionMode: ExclusionMode.Normal
    WlrLayershell.namespace: "dotfiles-dock"
    WlrLayershell.layer: WlrLayer.Top
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

    function tint(color, alpha) {
        return Qt.rgba(color.r, color.g, color.b, alpha);
    }

    Rectangle {
        id: shelf
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 6
        height: 50
        width: dockRow.implicitWidth + 16
        radius: 12
        color: root.tint(Theme.base00, 0.88)
        border.width: 1
        border.color: root.tint(Theme.base02, 0.95)

        Row {
            id: dockRow
            anchors.centerIn: parent
            spacing: 3

            // Apps grid button (9 squares, drawn so it stays crisp).
            Rectangle {
                id: appsButton
                width: 42
                height: 42
                radius: 8
                color: appsArea.containsMouse ? Theme.base01 : "transparent"

                Grid {
                    anchors.centerIn: parent
                    columns: 3
                    spacing: 3
                    Repeater {
                        model: 9
                        Rectangle {
                            width: 4
                            height: 4
                            radius: 1
                            color: Theme.base05
                        }
                    }
                }
                MouseArea {
                    id: appsArea
                    anchors.fill: parent
                    hoverEnabled: true
                    acceptedButtons: Qt.LeftButton
                    cursorShape: Qt.PointingHandCursor
                    onClicked: if (root.dockService) root.dockService.openApps()
                }
            }

            Rectangle {
                width: 1
                height: 26
                anchors.verticalCenter: parent.verticalCenter
                color: Theme.base02
                visible: appRepeater.count > 0
            }

            Repeater {
                id: appRepeater
                model: root.dockService ? root.dockService.items : []

                Rectangle {
                    id: slot
                    required property var modelData
                    readonly property bool running: modelData.windows
                        && modelData.windows.length > 0
                    readonly property bool pinned: root.dockService
                        && root.dockService.isPinned(modelData.key)
                    readonly property var entry: modelData.entry
                    readonly property string iconSource: root.dockService
                        ? root.dockService.iconFor(modelData) : ""

                    width: 42
                    height: 42
                    radius: 8
                    color: slotArea.containsMouse ? Theme.base01 : "transparent"

                    Image {
                        id: icon
                        anchors.centerIn: parent
                        width: 28
                        height: 28
                        sourceSize.width: 56
                        sourceSize.height: 56
                        fillMode: Image.PreserveAspectFit
                        smooth: true
                        source: slot.iconSource
                    }
                    Text {
                        visible: icon.status !== Image.Ready
                        anchors.centerIn: parent
                        text: "\u{f108}"
                        color: slot.entry ? Theme.base05 : Theme.base04
                        font.family: Theme.font
                        font.pixelSize: 18
                    }
                    // Running indicator.
                    Rectangle {
                        visible: slot.running
                        anchors.bottom: parent.bottom
                        anchors.horizontalCenter: parent.horizontalCenter
                        anchors.bottomMargin: 1
                        width: 6
                        height: 2
                        radius: 1
                        color: Theme.base0D
                    }

                    MouseArea {
                        id: slotArea
                        anchors.fill: parent
                        hoverEnabled: true
                        acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
                        cursorShape: Qt.PointingHandCursor
                        onClicked: function(mouse) {
                            if (!root.dockService)
                                return;
                            if (mouse.button === Qt.RightButton) {
                                root.dockService.togglePin(slot.modelData.key);
                            } else if (mouse.button === Qt.MiddleButton) {
                                if (slot.entry)
                                    root.dockService.launchEntry(slot.entry);
                            } else {
                                root.dockService.activateItem(slot.modelData);
                            }
                        }
                    }
                }
            }
        }
    }
}
