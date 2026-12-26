// Reminders overlay: two-step flow (minutes, then optional message) backed by
// the `reminder` helper, which schedules a transient systemd user timer that
// sends a desktop notification when it fires.
import QtQuick
import Quickshell
import "../../Ui"
import "../.."

Panel {
    id: root

    property string step: "minutes"
    property string minutesText: ""
    property string messageText: ""
    property string errorText: ""

    function reset() {
        root.step = "minutes";
        root.minutesText = "";
        root.messageText = "";
        root.errorText = "";
        if (minutesInput)
            minutesInput.text = "";
        if (messageInput)
            messageInput.text = "";
    }

    function prepare() {
        reset();
        Qt.callLater(function() { minutesInput.forceActiveFocus(); });
    }

    function focusInput() {
        if (root.step === "minutes")
            minutesInput.forceActiveFocus();
        else
            messageInput.forceActiveFocus();
    }

    function submitMinutes() {
        const value = root.minutesText.trim();
        if (!/^[0-9]+$/.test(value) || Number(value) <= 0) {
            root.errorText = "Enter a positive number of minutes";
            return;
        }
        root.minutesText = String(parseInt(value, 10));
        root.errorText = "";
        root.step = "message";
        Qt.callLater(function() { messageInput.forceActiveFocus(); });
    }

    function backToMinutes() {
        root.errorText = "";
        root.step = "minutes";
        Qt.callLater(function() { minutesInput.forceActiveFocus(); });
    }

    function submitMessage() {
        const minutes = root.minutesText;
        if (minutes.length === 0)
            return;
        const message = root.messageText.trim();
        ReminderState.set(minutes, message);
        root.close();
    }

    OverlayWindow {
        id: overlay
        shown: root.opened
        title: "Reminders"
        cardWidth: 420
        onDismissed: root.close()
        onShownChanged: {
            if (shown)
                root.prepare();
            else
                root.reset();
        }

        Column {
            width: parent.width
            spacing: 12

            Text {
                textFormat: Text.PlainText
                width: parent.width
                wrapMode: Text.WordWrap
                text: root.step === "minutes"
                    ? "How many minutes from now should I remind you?"
                    : "Reminder in " + root.minutesText + " minute" + (root.minutesText === "1" ? "" : "s")
                color: Theme.base05
                font.family: Theme.font
                font.pixelSize: 13
            }

            // ---- step 1: minutes -------------------------------------
            Rectangle {
                visible: root.step === "minutes"
                width: parent.width
                height: 38
                radius: 6
                color: Theme.base01
                border.width: 1
                border.color: minutesInput.activeFocus ? Theme.base0D : Theme.base02

                TextInput {
                    id: minutesInput
                    clip: true
                    anchors.fill: parent
                    anchors.leftMargin: 12
                    anchors.rightMargin: 12
                    verticalAlignment: TextInput.AlignVCenter
                    color: Theme.base05
                    selectionColor: Qt.rgba(Theme.base0D.r, Theme.base0D.g, Theme.base0D.b, 0.35)
                    selectedTextColor: Theme.base05
                    font.family: Theme.font
                    font.pixelSize: 14
                    inputMethodHints: Qt.ImhDigitsOnly
                    maximumLength: 6
                    onTextChanged: {
                        if (root.minutesText !== text)
                            root.minutesText = text;
                    }
                    onAccepted: root.submitMinutes()
                    Keys.onEscapePressed: function(event) {
                        root.close();
                        event.accepted = true;
                    }
                }
                Text {
                    anchors.left: parent.left
                    anchors.leftMargin: 12
                    anchors.verticalCenter: parent.verticalCenter
                    visible: minutesInput.text.length === 0
                    text: "Minutes (e.g. 15)"
                    color: Theme.base03
                    font.family: Theme.font
                    font.pixelSize: 12
                }
            }

            // ---- step 2: optional message ----------------------------
            Rectangle {
                visible: root.step === "message"
                width: parent.width
                height: 38
                radius: 6
                color: Theme.base01
                border.width: 1
                border.color: messageInput.activeFocus ? Theme.base0D : Theme.base02

                TextInput {
                    id: messageInput
                    clip: true
                    anchors.fill: parent
                    anchors.leftMargin: 12
                    anchors.rightMargin: 12
                    verticalAlignment: TextInput.AlignVCenter
                    color: Theme.base05
                    selectionColor: Qt.rgba(Theme.base0D.r, Theme.base0D.g, Theme.base0D.b, 0.35)
                    selectedTextColor: Theme.base05
                    font.family: Theme.font
                    font.pixelSize: 14
                    onTextChanged: {
                        if (root.messageText !== text)
                            root.messageText = text;
                    }
                    onAccepted: root.submitMessage()
                    Keys.onEscapePressed: function(event) {
                        root.close();
                        event.accepted = true;
                    }
                }
                Text {
                    anchors.left: parent.left
                    anchors.leftMargin: 12
                    anchors.verticalCenter: parent.verticalCenter
                    visible: messageInput.text.length === 0
                    text: "Message (optional)"
                    color: Theme.base03
                    font.family: Theme.font
                    font.pixelSize: 12
                }
            }

            Text {
                textFormat: Text.PlainText
                visible: root.errorText.length > 0
                width: parent.width
                wrapMode: Text.WordWrap
                text: root.errorText
                color: Theme.base08
                font.family: Theme.font
                font.pixelSize: 11
            }

            Row {
                spacing: 8

                Rectangle {
                    visible: root.step === "minutes"
                    width: 78
                    height: 28
                    radius: 5
                    color: nextArea.containsMouse ? Theme.base0D : Theme.base02

                    Text {
                        anchors.centerIn: parent
                        text: "Next"
                        color: root.minutesText.trim().length > 0 ? Theme.base00 : Theme.base03
                        font.family: Theme.font
                        font.pixelSize: 11
                        font.bold: true
                    }
                    MouseArea {
                        id: nextArea
                        anchors.fill: parent
                        hoverEnabled: true
                        onClicked: root.submitMinutes()
                    }
                }

                Rectangle {
                    visible: root.step === "message"
                    width: 78
                    height: 28
                    radius: 5
                    color: backArea.containsMouse ? Theme.base02 : Theme.base01
                    border.width: 1
                    border.color: Theme.base02

                    Text {
                        anchors.centerIn: parent
                        text: "Back"
                        color: Theme.base04
                        font.family: Theme.font
                        font.pixelSize: 11
                    }
                    MouseArea {
                        id: backArea
                        anchors.fill: parent
                        hoverEnabled: true
                        onClicked: root.backToMinutes()
                    }
                }

                Rectangle {
                    visible: root.step === "message"
                    width: 108
                    height: 28
                    radius: 5
                    color: setArea.containsMouse ? Theme.base0D : Theme.base02

                    Text {
                        anchors.centerIn: parent
                        text: "Set reminder"
                        color: Theme.base05
                        font.family: Theme.font
                        font.pixelSize: 11
                        font.bold: true
                    }
                    MouseArea {
                        id: setArea
                        anchors.fill: parent
                        hoverEnabled: true
                        onClicked: root.submitMessage()
                    }
                }
            }

            Text {
                textFormat: Text.PlainText
                width: parent.width
                text: root.step === "minutes"
                    ? "Enter to continue · Esc to cancel"
                    : "Enter to set · Back to change minutes · Esc to cancel"
                color: Theme.base03
                font.family: Theme.font
                font.pixelSize: 10
            }
        }
    }
}
