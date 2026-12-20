// Calendar popup under the clock (click the clock, or
// `qs -c main ipc call calendar toggle`). Today is highlighted,
// weekends dimmed; arrows / scroll / Left-Right change month, Home jumps
// back to today, Esc or a click outside closes.
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland

Scope {
    id: root
    property date today: new Date()
    property int year: today.getFullYear()
    property int month: today.getMonth() // 0-11

    IpcHandler {
        target: "calendar"
        function toggle(): void {
            Ui.calendarOpen = !Ui.calendarOpen;
        }
    }

    function shift(delta) {
        const d = new Date(root.year, root.month + delta, 1);
        root.year = d.getFullYear();
        root.month = d.getMonth();
    }
    function reset() {
        root.today = new Date();
        root.year = root.today.getFullYear();
        root.month = root.today.getMonth();
    }

    // 6 weeks x 7 days, Monday first.
    readonly property var cells: {
        const first = new Date(root.year, root.month, 1);
        const offset = (first.getDay() + 6) % 7;
        const out = [];
        for (let i = 0; i < 42; i++) {
            const d = new Date(root.year, root.month, 1 - offset + i);
            out.push({
                day: d.getDate(),
                inMonth: d.getMonth() === root.month,
                weekend: d.getDay() === 0 || d.getDay() === 6,
                isToday: d.toDateString() === root.today.toDateString()
            });
        }
        return out;
    }

    PanelWindow {
        id: win
        property real amount: Ui.calendarOpen ? 1 : 0
        Behavior on amount {
            NumberAnimation {
                duration: 170
                easing.type: Easing.OutCubic
            }
        }
        visible: Ui.calendarOpen || amount > 0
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
        WlrLayershell.namespace: "calendar"
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.OnDemand

        onVisibleChanged: if (visible) {
            root.reset();
            box.forceActiveFocus();
        }

        MouseArea {
            anchors.fill: parent
            onClicked: Ui.calendarOpen = false
        }

        Rectangle {
            id: box
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.top: parent.top
            anchors.topMargin: 8
            width: 300
            height: col.implicitHeight + 28
            radius: 6
            color: Theme.base00
            border.width: 2
            border.color: Theme.base0D
            opacity: win.amount
            transform: Translate {
                y: (1 - win.amount) * -12
            }
            focus: true
            Keys.onEscapePressed: Ui.calendarOpen = false
            Keys.onLeftPressed: root.shift(-1)
            Keys.onRightPressed: root.shift(1)
            Keys.onPressed: event => {
                if (event.key === Qt.Key_Home)
                    root.reset();
            }

            MouseArea {
                anchors.fill: parent
                onWheel: wheel => root.shift(wheel.angleDelta.y > 0 ? -1 : 1)
            }

            Column {
                id: col
                anchors {
                    left: parent.left
                    right: parent.right
                    top: parent.top
                    margins: 14
                }
                spacing: 10

                // Header: ‹  December 2026  ›
                Item {
                    width: parent.width
                    height: 24
                    Text {
                        anchors.left: parent.left
                        anchors.verticalCenter: parent.verticalCenter
                        text: "\u{f0141}"
                        color: prevArea.containsMouse ? Theme.base0D : Theme.base04
                        font.family: Theme.font
                        font.pixelSize: 16
                        MouseArea {
                            id: prevArea
                            anchors.fill: parent
                            anchors.margins: -6
                            hoverEnabled: true
                            onClicked: root.shift(-1)
                        }
                    }
                    Text {
                        anchors.centerIn: parent
                        text: Qt.formatDate(new Date(root.year, root.month, 1), "MMMM yyyy")
                        color: Theme.base05
                        font.family: Theme.font
                        font.pixelSize: 14
                        font.bold: true
                    }
                    Text {
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        text: "\u{f0142}"
                        color: nextArea.containsMouse ? Theme.base0D : Theme.base04
                        font.family: Theme.font
                        font.pixelSize: 16
                        MouseArea {
                            id: nextArea
                            anchors.fill: parent
                            anchors.margins: -6
                            hoverEnabled: true
                            onClicked: root.shift(1)
                        }
                    }
                }

                Grid {
                    columns: 7
                    spacing: 2

                    Repeater {
                        model: ["Mo", "Tu", "We", "Th", "Fr", "Sa", "Su"]
                        Text {
                            required property string modelData
                            required property int index
                            width: 36
                            height: 22
                            horizontalAlignment: Text.AlignHCenter
                            text: modelData
                            color: index >= 5 ? Theme.base0E : Theme.base04
                            font.family: Theme.font
                            font.pixelSize: 11
                            font.bold: true
                        }
                    }

                    Repeater {
                        model: root.cells
                        Rectangle {
                            required property var modelData
                            width: 36
                            height: 30
                            radius: 4
                            color: modelData.isToday ? Theme.base0D : "transparent"
                            Text {
                                anchors.centerIn: parent
                                text: modelData.day
                                color: modelData.isToday ? Theme.base00 : !modelData.inMonth ? Theme.base03 : modelData.weekend ? Theme.base0E : Theme.base05
                                font.family: Theme.font
                                font.pixelSize: 13
                                font.bold: modelData.isToday
                            }
                        }
                    }
                }
            }
        }
    }
}
