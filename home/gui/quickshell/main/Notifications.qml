// Notification daemon: popups in the top-right corner. Click one to dismiss
// it; they expire on their own (5 s unless the app asks otherwise), except
// critical ones, which stay until clicked. Every notification also goes to
// the history (NotifState / NotificationCenter); with do-not-disturb on,
// only critical ones pop up.
//   qs -c main ipc call notifications center   (SUPER+N)
//   qs -c main ipc call notifications dnd      (SUPER+Shift+N)
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.Notifications
import Quickshell.Wayland

Scope {
    NotificationServer {
        id: server
        bodySupported: true
        actionsSupported: false
        imageSupported: true
        onNotification: n => {
            NotifState.add(n);
            // Untracked notifications are dropped (still in the history).
            n.tracked = !NotifState.dnd || n.urgency === NotificationUrgency.Critical;
        }
    }

    IpcHandler {
        target: "notifications"
        function center(): void {
            NotifState.centerOpen = !NotifState.centerOpen;
        }
        function dnd(): void {
            NotifState.dnd = !NotifState.dnd;
        }
        function clear(): void {
            NotifState.clear();
        }
    }

    PanelWindow {
        visible: server.trackedNotifications.values.length > 0 && !NotifState.centerOpen
        color: "transparent"
        anchors {
            top: true
            right: true
        }
        margins {
            top: 38
            right: 10
        }
        implicitWidth: 380
        implicitHeight: stack.implicitHeight
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.namespace: "notifications"

        Column {
            id: stack
            width: parent.width
            spacing: 8

            add: Transition {
                ParallelAnimation {
                    NumberAnimation {
                        property: "x"
                        from: 80
                        to: 0
                        duration: 220
                        easing.type: Easing.OutCubic
                    }
                    NumberAnimation {
                        property: "opacity"
                        from: 0
                        to: 1
                        duration: 220
                    }
                }
            }
            move: Transition {
                NumberAnimation {
                    property: "y"
                    duration: 180
                    easing.type: Easing.OutCubic
                }
            }

            Repeater {
                model: server.trackedNotifications

                delegate: Rectangle {
                    id: card
                    required property var modelData
                    readonly property bool critical: modelData.urgency === NotificationUrgency.Critical

                    width: stack.width
                    height: Math.max(body.implicitHeight, thumb.visible ? thumb.height : 0) + 20
                    radius: 6
                    color: Theme.base00
                    border.width: 2
                    border.color: critical ? Theme.base08 : Theme.base0D

                    Timer {
                        running: !card.critical
                        interval: card.modelData.expireTimeout > 0 ? card.modelData.expireTimeout * 1000 : 5000
                        onTriggered: card.modelData.expire()
                    }

                    // Image sent with the notification (e.g. a screenshot thumbnail).
                    Image {
                        id: thumb
                        visible: status === Image.Ready
                        anchors {
                            right: parent.right
                            top: parent.top
                            margins: 10
                        }
                        width: 96
                        height: 64
                        fillMode: Image.PreserveAspectCrop
                        sourceSize.width: 192
                        source: card.modelData.image || ""
                    }

                    Column {
                        id: body
                        anchors {
                            left: parent.left
                            right: thumb.visible ? thumb.left : parent.right
                            top: parent.top
                            margins: 10
                        }
                        spacing: 4

                        Text {
                            width: parent.width
                            elide: Text.ElideRight
                            color: Theme.base04
                            font.family: Theme.font
                            font.pixelSize: 11
                            text: card.modelData.appName
                            visible: text.length > 0
                        }
                        Text {
                            width: parent.width
                            wrapMode: Text.Wrap
                            color: Theme.base05
                            font.family: Theme.font
                            font.pixelSize: 14
                            font.bold: true
                            text: card.modelData.summary
                        }
                        Text {
                            width: parent.width
                            wrapMode: Text.Wrap
                            maximumLineCount: 6
                            elide: Text.ElideRight
                            textFormat: Text.PlainText
                            color: Theme.base05
                            font.family: Theme.font
                            font.pixelSize: 13
                            text: card.modelData.body
                            visible: text.length > 0
                        }
                    }

                    MouseArea {
                        anchors.fill: parent
                        onClicked: card.modelData.dismiss()
                    }
                }
            }
        }
    }
}
