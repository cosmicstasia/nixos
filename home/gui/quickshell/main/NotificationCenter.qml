// Notification centre (SUPER+N or the bar's bell): a panel on the right with
// the last 50 notifications, a do-not-disturb toggle and "Clear all".
// Esc or clicking outside closes it.
import QtQuick
import Quickshell
import Quickshell.Wayland

Scope {
    PanelWindow {
        id: win
        property real amount: NotifState.centerOpen ? 1 : 0
        Behavior on amount {
            NumberAnimation {
                duration: 220
                easing.type: Easing.OutCubic
            }
        }
        visible: NotifState.centerOpen || amount > 0
        color: "transparent"
        anchors {
            top: true
            bottom: true
            left: true
            right: true
        }
        exclusionMode: ExclusionMode.Normal
        exclusiveZone: 0
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.namespace: "notification-center"
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.OnDemand

        onVisibleChanged: if (visible)
            panel.forceActiveFocus()

        // Click outside the panel to close.
        MouseArea {
            anchors.fill: parent
            onClicked: NotifState.centerOpen = false
        }

        component Pill: Rectangle {
            id: pill
            property string label
            property bool on: false
            signal clicked
            implicitWidth: pillText.implicitWidth + 18
            implicitHeight: 26
            radius: 4
            color: on ? Theme.base0D : pillArea.containsMouse ? Theme.base02 : Theme.base01
            Text {
                textFormat: Text.PlainText
                id: pillText
                anchors.centerIn: parent
                text: pill.label
                color: pill.on ? Theme.base00 : Theme.base05
                font.family: Theme.font
                font.pixelSize: 12
            }
            MouseArea {
                id: pillArea
                anchors.fill: parent
                hoverEnabled: true
                onClicked: pill.clicked()
            }
        }

        Rectangle {
            id: panel
            opacity: win.amount
            transform: Translate {
                x: (1 - win.amount) * 60
            }
            anchors {
                top: parent.top
                right: parent.right
                bottom: parent.bottom
                margins: 10
            }
            width: 400
            radius: 14
            color: Theme.base00
            border.width: 1
            border.color: Qt.rgba(Theme.base0D.r, Theme.base0D.g, Theme.base0D.b, 0.38)
            focus: true
            Keys.onEscapePressed: NotifState.centerOpen = false

            MouseArea {
                anchors.fill: parent
            }

            Row {
                id: header
                anchors {
                    top: parent.top
                    left: parent.left
                    right: parent.right
                    margins: 14
                }
                spacing: 8

                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    width: parent.width - dndPill.width - clearPill.width - 16
                    text: "Notifications"
                    color: Theme.base0D
                    font.family: Theme.font
                    font.pixelSize: 16
                    font.bold: true
                }
                Pill {
                    id: dndPill
                    label: "\u{f009b}  Do not disturb"
                    on: NotifState.dnd
                    onClicked: NotifState.dnd = !NotifState.dnd
                }
                Pill {
                    id: clearPill
                    label: "Clear all"
                    onClicked: NotifState.clear()
                }
            }

            Text {
                anchors.centerIn: parent
                visible: NotifState.history.count === 0
                text: "\u{f009a}\n\nAll caught up"
                horizontalAlignment: Text.AlignHCenter
                color: Theme.base03
                font.family: Theme.font
                font.pixelSize: 15
            }

            ListView {
                anchors {
                    top: header.bottom
                    left: parent.left
                    right: parent.right
                    bottom: parent.bottom
                    margins: 14
                }
                clip: true
                spacing: 8
                model: NotifState.history

                delegate: Rectangle {
                    id: card
                    required property string appName
                    required property string summary
                    required property string body
                    required property bool critical
                    required property string time
                    required property int index
                    width: ListView.view.width
                    height: col.implicitHeight + 18
                    radius: 6
                    color: Theme.base01
                    border.width: critical ? 2 : 0
                    border.color: Theme.base08

                    Column {
                        id: col
                        anchors {
                            left: parent.left
                            right: parent.right
                            top: parent.top
                            margins: 9
                        }
                        spacing: 3
                        Row {
                            width: parent.width
                            Text {
                                textFormat: Text.PlainText
                                width: parent.width - stamp.width
                                elide: Text.ElideRight
                                text: card.appName
                                color: Theme.base04
                                font.family: Theme.font
                                font.pixelSize: 11
                            }
                            Text {
                                textFormat: Text.PlainText
                                id: stamp
                                text: card.time
                                color: Theme.base03
                                font.family: Theme.font
                                font.pixelSize: 11
                            }
                        }
                        Text {
                            textFormat: Text.PlainText
                            width: parent.width
                            wrapMode: Text.Wrap
                            text: card.summary
                            color: Theme.base05
                            font.family: Theme.font
                            font.pixelSize: 13
                            font.bold: true
                        }
                        Text {
                            width: parent.width
                            visible: text.length > 0
                            wrapMode: Text.Wrap
                            maximumLineCount: 4
                            elide: Text.ElideRight
                            textFormat: Text.PlainText
                            text: card.body
                            color: Theme.base05
                            font.family: Theme.font
                            font.pixelSize: 12
                        }
                    }

                    // Click a card to remove it from the history.
                    MouseArea {
                        anchors.fill: parent
                        onClicked: NotifState.removeHistory(card.index)
                    }
                }
            }
        }
    }
}
