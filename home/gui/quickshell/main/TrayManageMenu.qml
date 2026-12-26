// Tray manager popup: right-click the tray chevron to pin icons beside the
// chevron or hide them from the bar. State is persisted in BarState.
import QtQuick
import Quickshell
import Quickshell.Services.SystemTray

DetailPanel {
    id: root

    detailName: "tray-manage"
    panelWidth: 320

    readonly property var items: BarState.sortedTrayItems(SystemTray.items.values)

    function itemLabel(item) {
        if (!item)
            return "";
        return item.tooltipTitle || item.title || item.id || "Tray icon";
    }

    Text {
        text: "System tray"
        color: Theme.base05
        font.family: Theme.font
        font.pixelSize: 15
        font.bold: true
    }

    Text {
        width: parent.width
        wrapMode: Text.Wrap
        text: "Pin icons to keep them visible when the drawer is collapsed, or hide them."
        color: Theme.base04
        font.family: Theme.font
        font.pixelSize: 11
    }

    Text {
        visible: root.items.length === 0
        text: "No tray icons active"
        color: Theme.base03
        font.family: Theme.font
        font.pixelSize: 12
    }

    Column {
        visible: root.items.length > 0
        width: parent.width
        spacing: 4

        Repeater {
            model: root.items

            Rectangle {
                id: row
                required property var modelData
                readonly property bool pinned: BarState.isTrayPinned(modelData.id)
                readonly property bool hidden: BarState.isTrayHidden(modelData.id)

                width: parent.width
                height: 36
                radius: 6
                color: Theme.base01

                Row {
                    anchors.left: parent.left
                    anchors.right: controls.left
                    anchors.leftMargin: 10
                    anchors.rightMargin: 8
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 8

                    Image {
                        id: icon
                        width: 16
                        height: 16
                        sourceSize.width: 16
                        sourceSize.height: 16
                        smooth: true
                        opacity: row.hidden ? 0.35 : 1
                        source: row.modelData.icon
                    }
                    Text {
                        textFormat: Text.PlainText
                        anchors.verticalCenter: parent.verticalCenter
                        width: parent.width - 24
                        elide: Text.ElideRight
                        text: root.itemLabel(row.modelData)
                        color: row.hidden ? Theme.base03 : Theme.base05
                        font.family: Theme.font
                        font.pixelSize: 12
                    }
                }

                Row {
                    id: controls
                    anchors.right: parent.right
                    anchors.rightMargin: 6
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 4

                    Rectangle {
                        width: 52
                        height: 24
                        radius: 4
                        color: row.pinned ? Theme.base0D : pinArea.containsMouse ? Theme.base02 : "transparent"
                        border.width: row.pinned ? 0 : 1
                        border.color: Theme.base02

                        Text {
                            textFormat: Text.PlainText
                            anchors.centerIn: parent
                            text: row.pinned ? "Pinned" : "Pin"
                            color: row.pinned ? Theme.base00 : Theme.base04
                            font.family: Theme.font
                            font.pixelSize: 10
                            font.bold: row.pinned
                        }
                        MouseArea {
                            id: pinArea
                            anchors.fill: parent
                            hoverEnabled: true
                            onClicked: BarState.toggleTrayPinned(row.modelData.id)
                        }
                    }

                    Rectangle {
                        width: 48
                        height: 24
                        radius: 4
                        color: row.hidden ? Theme.base08 : hideArea.containsMouse ? Theme.base02 : "transparent"
                        border.width: row.hidden ? 0 : 1
                        border.color: Theme.base02

                        Text {
                            textFormat: Text.PlainText
                            anchors.centerIn: parent
                            text: row.hidden ? "Hidden" : "Hide"
                            color: row.hidden ? Theme.base00 : Theme.base04
                            font.family: Theme.font
                            font.pixelSize: 10
                            font.bold: row.hidden
                        }
                        MouseArea {
                            id: hideArea
                            anchors.fill: parent
                            hoverEnabled: true
                            onClicked: BarState.toggleTrayHidden(row.modelData.id)
                        }
                    }
                }
            }
        }
    }
}
