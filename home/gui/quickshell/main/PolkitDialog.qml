// Polkit agent: graphical authentication prompt for admin actions (`sudo` /
// `run0`, GUI apps, mounting, 1Password...). Shows a pulsing fingerprint
// scanner while PAM waits on fprintd and transitions smoothly to a password
// pill if password fallback is requested.
import QtQuick
import Quickshell
import Quickshell.Services.Polkit
import Quickshell.Wayland

Scope {
    id: root

    PolkitAgent {
        id: agent
    }

    property bool showPassword: false
    readonly property bool needPassword: agent.flow !== null && agent.flow.isResponseRequired
    // The flow keeps its "failed" flag and PAM's last words for good, so track
    // what the last attempt came to here.
    property string lastError: ""
    // Between sending a password and hearing back.
    property bool checking: false
    readonly property bool passwordMode: root.needPassword || root.checking
    readonly property bool isError: root.lastError.length > 0
        || (agent.flow !== null && agent.flow.supplementaryIsError && !root.checking)
    readonly property string promptMessage: {
        if (!agent.flow)
            return "";
        const msg = String(agent.flow.message || "").trim();
        if (/transient unit 'run-p\d+/i.test(msg))
            return "Administrator privileges are required to run this command.";
        return msg;
    }
    readonly property string statusMessage: {
        if (!agent.flow)
            return "";
        if (root.checking)
            return "Checking…";
        if (root.lastError.length > 0)
            return root.lastError;
        const m = String(agent.flow.supplementaryMessage || "").trim();
        if (m.length > 0)
            return m;
        return root.needPassword ? "" : "Touch the fingerprint sensor";
    }

    function tint(color, alpha) {
        return Qt.rgba(color.r, color.g, color.b, alpha);
    }

    function contrastFg(color) {
        const lum = 0.2126 * color.r + 0.7152 * color.g + 0.0722 * color.b;
        return lum > 0.58 ? "#11111b" : "#ffffff";
    }

    function submit() {
        if (!agent.flow || !root.needPassword)
            return;
        root.lastError = "";
        root.checking = true;
        agent.flow.submit(password.text);
        password.text = "";
    }

    function cancel() {
        if (agent.flow)
            agent.flow.cancelAuthenticationRequest();
    }

    Connections {
        target: agent

        function onAuthenticationRequestStarted() {
            root.showPassword = false;
            root.lastError = "";
            root.checking = false;
            password.text = "";
            if (!root.needPassword)
                card.forceActiveFocus();
        }
    }

    Connections {
        target: agent.flow

        function onAuthenticationFailed() {
            root.lastError = root.checking ? "Incorrect password. Try again."
                : "Fingerprint not recognized. Try again.";
            root.checking = false;
            password.text = "";
            root.showPassword = false;
            shakeAnim.restart();
            if (root.needPassword)
                password.forceActiveFocus();
        }

        function onSupplementaryIsErrorChanged() {
            if (agent.flow && agent.flow.supplementaryIsError)
                shakeAnim.restart();
        }

        function onIsResponseRequiredChanged() {
            if (agent.flow && agent.flow.isResponseRequired) {
                root.checking = false;
                password.text = "";
                root.showPassword = false;
                password.forceActiveFocus();
            }
        }
    }

    PanelWindow {
        id: win
        property real amount: agent.isActive ? 1 : 0
        Behavior on amount {
            NumberAnimation {
                duration: 180
                easing.type: Easing.OutCubic
            }
        }
        visible: agent.isActive || amount > 0
        color: Qt.rgba(0, 0, 0, 0.52 * amount)
        anchors {
            top: true
            bottom: true
            left: true
            right: true
        }
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.namespace: "polkit"
        WlrLayershell.keyboardFocus: agent.isActive ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

        onVisibleChanged: if (visible) {
            root.showPassword = false;
            password.text = "";
            if (root.needPassword)
                password.forceActiveFocus();
            else
                card.forceActiveFocus();
        }

        MouseArea {
            anchors.fill: parent
            onClicked: root.cancel()
        }

        Rectangle {
            id: card
            width: Math.min(430, win.width - 48)
            height: content.implicitHeight + 48
            anchors.centerIn: parent
            opacity: win.amount
            scale: 0.95 + 0.05 * win.amount
            radius: 22
            color: root.tint(Theme.base00, 0.92)
            border.width: 1
            border.color: root.isError ? root.tint(Theme.base08, 0.72) : root.tint(Theme.base0D, 0.48)
            Behavior on border.color { ColorAnimation { duration: 180 } }
            focus: true
            Keys.onEscapePressed: root.cancel()
            transform: Translate { id: cardShift; x: 0 }

            SequentialAnimation {
                id: shakeAnim
                NumberAnimation { target: cardShift; property: "x"; from: 0; to: -8; duration: 50 }
                NumberAnimation { target: cardShift; property: "x"; from: -8; to: 8; duration: 70 }
                NumberAnimation { target: cardShift; property: "x"; from: 8; to: -6; duration: 70 }
                NumberAnimation { target: cardShift; property: "x"; from: -6; to: 4; duration: 65 }
                NumberAnimation { target: cardShift; property: "x"; from: 4; to: 0; duration: 55 }
            }

            // Swallow clicks inside the card so the backdrop MouseArea doesn't cancel.
            MouseArea {
                anchors.fill: parent
            }

            // Subtle top glass highlight.
            Rectangle {
                anchors.top: parent.top
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.topMargin: 1
                anchors.leftMargin: 36
                anchors.rightMargin: 36
                height: 1
                color: root.tint(Theme.base05, 0.18)
            }

            Column {
                id: content
                anchors {
                    left: parent.left
                    right: parent.right
                    top: parent.top
                    margins: 24
                }
                spacing: 14

                Text {
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    color: Theme.base05
                    font.family: Theme.font
                    font.pixelSize: 16
                    font.bold: true
                    text: "Authentication required"
                }

                Text {
                    textFormat: Text.PlainText
                    visible: root.promptMessage.length > 0
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.Wrap
                    color: Theme.base04
                    font.family: Theme.font
                    font.pixelSize: 12
                    text: root.promptMessage
                }

                // ---- Fingerprint mode (PAM waiting on fprintd) -----------
                Item {
                    visible: !root.passwordMode
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: 112
                    height: 112

                    Repeater {
                        model: 2

                        Rectangle {
                            id: pulseRing
                            required property int index
                            anchors.centerIn: parent
                            width: 78
                            height: 78
                            radius: 39
                            color: "transparent"
                            border.width: 2
                            border.color: root.isError ? Theme.base08 : Theme.base0D
                            scale: 0.78
                            opacity: 0

                            SequentialAnimation {
                                running: win.visible && !root.passwordMode
                                loops: Animation.Infinite
                                PauseAnimation { duration: pulseRing.index * 800 }
                                ParallelAnimation {
                                    NumberAnimation {
                                        target: pulseRing
                                        property: "scale"
                                        from: 0.78
                                        to: 1.48
                                        duration: 1600
                                        easing.type: Easing.OutCubic
                                    }
                                    NumberAnimation {
                                        target: pulseRing
                                        property: "opacity"
                                        from: 0.5
                                        to: 0
                                        duration: 1600
                                        easing.type: Easing.OutCubic
                                    }
                                }
                            }
                        }
                    }

                    Rectangle {
                        anchors.centerIn: parent
                        width: 78
                        height: 78
                        radius: 39
                        color: root.tint(root.isError ? Theme.base08 : Theme.base0D, 0.16)
                        border.width: 2
                        border.color: root.tint(root.isError ? Theme.base08 : Theme.base0D, 0.82)
                        Behavior on color { ColorAnimation { duration: 200 } }
                        Behavior on border.color { ColorAnimation { duration: 200 } }

                        Text {
                            anchors.centerIn: parent
                            text: "\u{f0237}"
                            color: root.isError ? Theme.base08 : Theme.base0D
                            font.family: Theme.font
                            font.pixelSize: 34
                            Behavior on color { ColorAnimation { duration: 200 } }

                            SequentialAnimation on scale {
                                running: win.visible && !root.passwordMode
                                loops: Animation.Infinite
                                NumberAnimation { from: 1.0; to: 1.07; duration: 1000; easing.type: Easing.InOutSine }
                                NumberAnimation { from: 1.07; to: 1.0; duration: 1000; easing.type: Easing.InOutSine }
                            }
                        }
                    }
                }

                // ---- Password fallback mode ------------------------------
                Rectangle {
                    visible: root.passwordMode
                    width: parent.width
                    height: 46
                    radius: 23
                    color: root.tint(Theme.base01, 0.85)
                    border.width: password.activeFocus ? 2 : 1
                    border.color: root.isError ? Theme.base08
                        : password.activeFocus ? Theme.base0D : root.tint(Theme.base05, 0.22)
                    Behavior on border.color { ColorAnimation { duration: 160 } }

                    TextInput {
                        id: password
                        anchors.left: parent.left
                        anchors.right: pwControls.left
                        anchors.top: parent.top
                        anchors.bottom: parent.bottom
                        anchors.leftMargin: 18
                        anchors.rightMargin: 8
                        verticalAlignment: TextInput.AlignVCenter
                        echoMode: (agent.flow && agent.flow.responseVisible) || root.showPassword
                            ? TextInput.Normal : TextInput.Password
                        passwordCharacter: "•"
                        color: Theme.base05
                        selectionColor: root.tint(Theme.base0D, 0.35)
                        selectedTextColor: Theme.base05
                        font.family: Theme.font
                        font.pixelSize: 14
                        readOnly: root.checking
                        onAccepted: root.submit()
                        Keys.onEscapePressed: root.cancel()
                    }

                    Text {
                        textFormat: Text.PlainText
                        visible: password.text.length === 0
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.left: parent.left
                        anchors.leftMargin: 18
                        text: {
                            const p = agent.flow ? String(agent.flow.inputPrompt || "").trim().replace(/:+\s*$/, "") : "";
                            return p.length > 0 ? p : "Password";
                        }
                        color: Theme.base04
                        font.family: Theme.font
                        font.pixelSize: 13
                    }

                    Row {
                        id: pwControls
                        anchors.right: parent.right
                        anchors.rightMargin: 6
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 4

                        Rectangle {
                            visible: !(agent.flow && agent.flow.responseVisible) && password.text.length > 0
                            width: 30
                            height: 30
                            radius: 15
                            color: eyeArea.containsMouse ? root.tint(Theme.base05, 0.10) : "transparent"

                            Text {
                                textFormat: Text.PlainText
                                anchors.centerIn: parent
                                text: root.showPassword ? "\u{f0209}" : "\u{f0208}"
                                color: Theme.base04
                                font.family: Theme.font
                                font.pixelSize: 14
                            }
                            MouseArea {
                                id: eyeArea
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    root.showPassword = !root.showPassword;
                                    password.forceActiveFocus();
                                }
                            }
                        }

                        Rectangle {
                            id: submitBtn
                            readonly property bool ready: password.text.length > 0
                            width: 34
                            height: 34
                            radius: 17
                            color: ready
                                ? (submitArea.containsMouse ? Qt.lighter(Theme.base0D, 1.08) : Theme.base0D)
                                : root.tint(Theme.base02, 0.70)
                            Behavior on color { ColorAnimation { duration: 150 } }

                            Text {
                                anchors.centerIn: parent
                                text: "\u{f0054}"
                                color: submitBtn.ready ? root.contrastFg(Theme.base0D) : Theme.base04
                                font.family: Theme.font
                                font.pixelSize: 15
                                font.bold: true
                            }
                            MouseArea {
                                id: submitArea
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.submit()
                            }
                        }
                    }
                }

                // Live status / error line.
                Text {
                    textFormat: Text.PlainText
                    visible: root.statusMessage.length > 0
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.Wrap
                    color: root.isError ? Theme.base08 : Theme.base05
                    font.family: Theme.font
                    font.pixelSize: 12
                    text: root.statusMessage
                }

                // Cancel pill.
                Rectangle {
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: 112
                    height: 32
                    radius: 16
                    color: cancelArea.containsMouse ? Theme.base02 : root.tint(Theme.base01, 0.80)
                    border.width: 1
                    border.color: root.tint(Theme.base05, 0.14)
                    Behavior on color { ColorAnimation { duration: 140 } }

                    Text {
                        anchors.centerIn: parent
                        text: "Cancel"
                        color: cancelArea.containsMouse ? Theme.base05 : Theme.base04
                        font.family: Theme.font
                        font.pixelSize: 12
                    }
                    MouseArea {
                        id: cancelArea
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.cancel()
                    }
                }
            }
        }
    }
}
