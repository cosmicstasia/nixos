// Bar indicator shown while reminders are pending. Left click lists pending
// reminders in a notification (or opens the overlay when there are none),
// right click clears them, and hover shows a tooltip with every pending timer.
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import "../../Ui"
import "../.."

BarWidget {
    id: root

    readonly property var reminders: ReminderState.reminders
    readonly property int reminderCount: ReminderState.count

    readonly property bool hasReminders: root.reminderCount > 0

    visible: root.hasReminders
    implicitWidth: root.hasReminders ? 26 : 0
    implicitHeight: 22

    onClicked: function(mouse) {
        if (!root.hasReminders) {
            if (mouse.button !== Qt.RightButton)
                root.openPanel();
            return;
        }
        if (mouse.button === Qt.RightButton)
            ReminderState.clear();
        else
            ReminderState.show();
    }

    Rectangle {
        anchors.fill: parent
        radius: 4
        color: root.hovered ? Theme.base01 : "transparent"

        Text {
            anchors.centerIn: parent
            text: "\u{f0f3}"
            color: Theme.base0A
            font.family: Theme.font
            font.pixelSize: 14
        }
        Text {
            anchors.right: parent.right
            anchors.rightMargin: 1
            anchors.bottom: parent.bottom
            anchors.bottomMargin: 1
            visible: root.reminderCount > 1
            text: root.reminderCount
            color: Theme.base05
            font.family: Theme.font
            font.pixelSize: 8
            font.bold: true
        }
    }

    PanelWindow {
        id: tooltip
        visible: root.hovered && root.hasReminders
        screen: root.bar ? root.bar.screen : null
        color: "transparent"
        anchors {
            top: true
            left: true
        }
        // Under the widget, wherever it sits on the bar.
        readonly property real anchorX: {
            root.hovered;
            return root.mapToItem(null, root.width / 2, 0).x;
        }
        margins {
            top: 38
            left: Math.max(8, Math.min(
                (root.bar && root.bar.screen ? root.bar.screen.width : 1920) - tooltipCard.implicitWidth - 8,
                tooltip.anchorX - tooltipCard.implicitWidth / 2))
        }
        implicitWidth: tooltipCard.implicitWidth
        implicitHeight: tooltipCard.implicitHeight
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.namespace: "reminder-tooltip"
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

        Rectangle {
            id: tooltipCard
            color: Theme.base00
            radius: 10
            border.width: 1
            border.color: root.tint(Theme.base0D, 0.4)
            implicitWidth: tooltipColumn.implicitWidth + 24
            implicitHeight: tooltipColumn.implicitHeight + 18

            Column {
                id: tooltipColumn
                anchors.centerIn: parent
                spacing: 4

                Text {
                    text: root.reminderCount === 1 ? "1 pending reminder" : root.reminderCount + " pending reminders"
                    color: Theme.base0D
                    font.family: Theme.font
                    font.pixelSize: 12
                    font.bold: true
                }

                Repeater {
                    model: root.reminders
                    delegate: Text {
                        required property var modelData
                        text: "• " + String(modelData.label || "Reminder")
                            + " — in " + String(modelData.remaining || "")
                            + (modelData.atTime ? " (" + String(modelData.atTime) + ")" : "")
                        color: Theme.base05
                        font.family: Theme.font
                        font.pixelSize: 11
                    }
                }

                Text {
                    text: "Click to show · Right-click to clear"
                    color: Theme.base03
                    font.family: Theme.font
                    font.pixelSize: 10
                }
            }
        }
    }
}
