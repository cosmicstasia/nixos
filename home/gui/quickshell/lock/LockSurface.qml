// Full-screen lock surface (one per monitor). The active wallpaper under a
// translucent theme wash and glassy card, a live clock, a pulsing fingerprint
// scanner and a password fallback. Colours follow the active theme palette.
import QtQuick
import Quickshell
import Quickshell.Io

Item {
    id: root

    required property LockContext context

    readonly property color accent: Theme.base0D
    readonly property color ok: Theme.base0B
    readonly property color bad: Theme.base08
    readonly property bool fpSuccess: context.fpStatus === "success"
    readonly property bool fpFailed: context.fpStatus === "failed"
    // Off for the hidden copy that only takes over for the fade-out.
    property bool live: true
    readonly property bool lively: root.live && context.lively
    readonly property bool fpPulse: root.lively && context.fpStatus === "ready"
    readonly property color fpColor: fpSuccess ? ok : fpFailed ? bad
        : context.fpStatus === "unavailable" ? Theme.base03 : accent

    property string wallpaper: ""
    property real intro: 0
    property bool animateIntro: true

    function tint(color, alpha) {
        return Qt.rgba(color.r, color.g, color.b, alpha);
    }

    function greetingFor(h) {
        if (h < 5)
            return "Good night";
        if (h < 12)
            return "Good morning";
        if (h < 18)
            return "Good afternoon";
        return "Good evening";
    }

    function cap(s) {
        return s && s.length > 0 ? s[0].toUpperCase() + s.slice(1) : "";
    }

    SystemClock {
        id: clock
        // Seconds precision catches the wall clock up within a second after
        // resume, instead of showing a stale minute while the timer re-arms.
        precision: SystemClock.Seconds
    }

    FileView {
        id: wallpaperFile
        path: (Quickshell.env("XDG_STATE_HOME") || Quickshell.env("HOME") + "/.local/state") + "/themes/wallpaper"
        printErrors: false
        onLoaded: {
            const p = text().trim();
            if (p.length > 0)
                root.wallpaper = p;
        }
    }

    Component.onCompleted: {
        if (root.animateIntro)
            introAnim.start();
        else
            root.intro = 1;
    }

    ParallelAnimation {
        id: introAnim
        NumberAnimation {
            target: root
            property: "intro"
            from: 0
            to: 1
            duration: 360
            easing.type: Easing.OutCubic
        }
    }

    // ---- background ------------------------------------------------------
    Rectangle {
        anchors.fill: parent
        gradient: Gradient {
            GradientStop { position: 0; color: Qt.lighter(Theme.base00, 1.18) }
            GradientStop { position: 0.55; color: Theme.base00 }
            GradientStop { position: 1; color: Qt.darker(Theme.base00, 1.35) }
        }
    }

    Image {
        id: wallpaperImage
        anchors.fill: parent
        fillMode: Image.PreserveAspectCrop
        source: root.wallpaper.length > 0 ? "file://" + root.wallpaper : ""
        asynchronous: true
        cache: true
        transformOrigin: Item.Center
        scale: 1.04 + 0.04 * (1 - root.intro)
        opacity: wallpaperImage.status === Image.Ready ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
    }

    // Translucent theme-coloured wash over the wallpaper; a little extra
    // darkening at the bottom keeps the card readable on bright wallpapers.
    Rectangle {
        anchors.fill: parent
        color: root.tint(Theme.base00, 0.34)
    }
    Rectangle {
        anchors.fill: parent
        gradient: Gradient {
            GradientStop { position: 0.0; color: Qt.rgba(0, 0, 0, 0.0) }
            GradientStop { position: 0.55; color: Qt.rgba(0, 0, 0, 0.08) }
            GradientStop { position: 1.0; color: Qt.rgba(0, 0, 0, 0.42) }
        }
    }

    // Soft drifting glows add a little colour and motion to the backdrop.
    Rectangle {
        width: 520
        height: 520
        radius: 260
        x: -180
        y: root.height - 390
        color: Theme.base0D
        opacity: 0.06
        SequentialAnimation on opacity {
            running: root.lively
            loops: Animation.Infinite
            NumberAnimation { to: 0.11; duration: 7000; easing.type: Easing.InOutSine }
            NumberAnimation { to: 0.05; duration: 7000; easing.type: Easing.InOutSine }
        }
    }
    Rectangle {
        width: 440
        height: 440
        radius: 220
        x: root.width - 260
        y: -140
        color: Theme.base0E
        opacity: 0.06
        SequentialAnimation on opacity {
            running: root.lively
            loops: Animation.Infinite
            NumberAnimation { to: 0.11; duration: 8500; easing.type: Easing.InOutSine }
            NumberAnimation { to: 0.05; duration: 8500; easing.type: Easing.InOutSine }
        }
    }

    // ---- clock -----------------------------------------------------------
    Column {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        anchors.topMargin: Math.max(56, root.height * 0.12)
        spacing: 6
        opacity: root.intro

        Text {
            textFormat: Text.PlainText
            anchors.horizontalCenter: parent.horizontalCenter
            text: Qt.formatDateTime(clock.date, "h:mm AP")
            color: Theme.base05
            font.family: Theme.font
            font.pixelSize: Math.min(112, Math.max(76, root.height * 0.11))
            font.weight: Font.Light
        }
        Text {
            textFormat: Text.PlainText
            anchors.horizontalCenter: parent.horizontalCenter
            text: Qt.formatDateTime(clock.date, "dddd, MMMM d").toUpperCase()
            color: root.tint(Theme.base05, 0.72)
            font.family: Theme.font
            font.pixelSize: 16
            font.letterSpacing: 3
        }
    }

    // ---- unlock card -----------------------------------------------------
    Rectangle {
        id: card
        z: 2
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.verticalCenter: parent.verticalCenter
        anchors.verticalCenterOffset: Math.max(76, root.height * 0.10)
        width: Math.min(440, root.width - 48)
        height: cardColumn.implicitHeight + 56
        radius: 28
        color: root.tint(Theme.base00, 0.62)
        border.width: 1
        border.color: root.tint(root.accent, 0.45)
        opacity: root.intro
        scale: 0.96 + 0.04 * root.intro

        Rectangle {
            anchors.top: parent.top
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.topMargin: 1
            anchors.leftMargin: 44
            anchors.rightMargin: 44
            height: 1
            color: root.tint(Theme.base05, 0.22)
        }

        Column {
            id: cardColumn
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.top: parent.top
            anchors.topMargin: 28
            width: parent.width - 56
            spacing: 14

            Text {
                textFormat: Text.PlainText
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                text: root.greetingFor(clock.date.getHours()) + ", " + root.cap(Quickshell.env("USER"))
                color: root.tint(Theme.base05, 0.8)
                font.family: Theme.font
                font.pixelSize: 13
                font.letterSpacing: 0.5
            }

            // Fingerprint scanner: pulsing rings while active, a green burst
            // on success and a red shake on a failed scan.
            Item {
                anchors.horizontalCenter: parent.horizontalCenter
                width: 132
                height: 132

                Repeater {
                    model: 2

                    Rectangle {
                        id: pulseRing
                        required property int index
                        anchors.centerIn: parent
                        width: 92
                        height: 92
                        radius: 46
                        color: "transparent"
                        border.width: 2
                        border.color: root.fpColor
                        scale: 0.74
                        opacity: 0

                        SequentialAnimation {
                            running: root.fpPulse
                            alwaysRunToEnd: true
                            loops: Animation.Infinite
                            PauseAnimation { duration: pulseRing.index * 850 }
                            ParallelAnimation {
                                NumberAnimation {
                                    target: pulseRing
                                    property: "scale"
                                    from: 0.74
                                    to: 1.55
                                    duration: 1700
                                    easing.type: Easing.OutCubic
                                }
                                NumberAnimation {
                                    target: pulseRing
                                    property: "opacity"
                                    from: 0.5
                                    to: 0
                                    duration: 1700
                                    easing.type: Easing.OutCubic
                                }
                            }
                        }
                    }
                }

                Rectangle {
                    id: burstRing
                    anchors.centerIn: parent
                    width: 92
                    height: 92
                    radius: 46
                    color: "transparent"
                    border.width: 3
                    border.color: root.ok
                    opacity: 0
                    scale: 0.9
                }

                SequentialAnimation {
                    id: successBurst
                    ParallelAnimation {
                        NumberAnimation {
                            target: burstRing
                            property: "scale"
                            from: 0.9
                            to: 2.3
                            duration: 550
                            easing.type: Easing.OutCubic
                        }
                        NumberAnimation {
                            target: burstRing
                            property: "opacity"
                            from: 0.85
                            to: 0
                            duration: 550
                            easing.type: Easing.OutCubic
                        }
                    }
                }

                Item {
                    anchors.centerIn: parent
                    width: 92
                    height: 92
                    transform: Translate { id: fpShift; x: 0 }

                    Rectangle {
                        anchors.fill: parent
                        radius: 46
                        color: root.tint(root.fpColor, 0.16)
                        border.width: 2
                        border.color: root.tint(root.fpColor, 0.85)
                        Behavior on color { ColorAnimation { duration: 220 } }
                        Behavior on border.color { ColorAnimation { duration: 220 } }
                    }

                    Text {
                        anchors.centerIn: parent
                        text: "\u{f0237}"
                        color: root.fpColor
                        font.family: Theme.font
                        font.pixelSize: 40
                        transformOrigin: Item.Center
                        Behavior on color { ColorAnimation { duration: 220 } }

                        SequentialAnimation on scale {
                            running: root.fpPulse
                            alwaysRunToEnd: true
                            loops: Animation.Infinite
                            NumberAnimation {
                                from: 1.0
                                to: 1.08
                                duration: 1100
                                easing.type: Easing.InOutSine
                            }
                            NumberAnimation {
                                from: 1.08
                                to: 1.0
                                duration: 1100
                                easing.type: Easing.InOutSine
                            }
                        }
                    }
                }

                SequentialAnimation {
                    id: failShake
                    NumberAnimation { target: fpShift; property: "x"; from: 0; to: -7; duration: 55 }
                    NumberAnimation { target: fpShift; property: "x"; from: -7; to: 7; duration: 80 }
                    NumberAnimation { target: fpShift; property: "x"; from: 7; to: -5; duration: 80 }
                    NumberAnimation { target: fpShift; property: "x"; from: -5; to: 4; duration: 80 }
                    NumberAnimation { target: fpShift; property: "x"; from: 4; to: 0; duration: 60 }
                }
            }

            Text {
                textFormat: Text.PlainText
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                text: {
                    if (root.fpSuccess)
                        return "Unlocked";
                    switch (root.context.fpStatus) {
                    case "unavailable":
                        return root.context.fpReason;
                    case "failed":
                        return "Not recognized — try again";
                    default:
                        return "Touch the fingerprint sensor";
                    }
                }
                color: root.fpSuccess ? root.ok : root.fpFailed ? root.bad : Theme.base05
                font.family: Theme.font
                font.pixelSize: 13
                font.bold: root.fpSuccess
                Behavior on color { ColorAnimation { duration: 200 } }
            }

            Row {
                anchors.horizontalCenter: parent.horizontalCenter
                spacing: 10

                Rectangle {
                    anchors.verticalCenter: parent.verticalCenter
                    width: 54
                    height: 1
                    color: root.tint(Theme.base05, 0.18)
                }
                Text {
                    text: "or type your password"
                    color: Theme.base04
                    font.family: Theme.font
                    font.pixelSize: 11
                    font.letterSpacing: 0.5
                }
                Rectangle {
                    anchors.verticalCenter: parent.verticalCenter
                    width: 54
                    height: 1
                    color: root.tint(Theme.base05, 0.18)
                }
            }

            Rectangle {
                anchors.horizontalCenter: parent.horizontalCenter
                width: parent.width
                height: 48
                radius: 24
                color: root.tint(Theme.base01, 0.78)
                border.width: passwordInput.activeFocus ? 2 : 1
                border.color: root.context.passwordError.length > 0 ? root.bad
                    : passwordInput.activeFocus ? root.accent : root.tint(Theme.base05, 0.25)
                Behavior on border.color { ColorAnimation { duration: 180 } }
                transform: Translate { id: pwShift; x: 0 }

                SequentialAnimation {
                    id: passwordShake
                    NumberAnimation { target: pwShift; property: "x"; from: 0; to: -6; duration: 50 }
                    NumberAnimation { target: pwShift; property: "x"; from: -6; to: 6; duration: 70 }
                    NumberAnimation { target: pwShift; property: "x"; from: 6; to: -4; duration: 70 }
                    NumberAnimation { target: pwShift; property: "x"; from: -4; to: 0; duration: 60 }
                }

                TextInput {
                    id: passwordInput
                    anchors.fill: parent
                    anchors.leftMargin: 20
                    anchors.rightMargin: 20
                    verticalAlignment: TextInput.AlignVCenter
                    color: Theme.base05
                    selectionColor: root.tint(root.accent, 0.35)
                    selectedTextColor: Theme.base05
                    font.family: Theme.font
                    font.pixelSize: 14
                    echoMode: TextInput.Password
                    passwordCharacter: "•"
                    inputMethodHints: Qt.ImhSensitiveData
                    readOnly: root.context.passwordBusy || root.context.unlocking
                    focus: true
                    activeFocusOnPress: true
                    onTextChanged: {
                        if (text !== root.context.password)
                            root.context.password = text;
                    }
                    onAccepted: root.context.submitPassword()
                    Keys.onPressed: event => {
                        root.context.stir();
                        if (event.key === Qt.Key_CapsLock)
                            root.context.refreshCapsLock();
                        else if (event.key === Qt.Key_Escape)
                            root.context.clearPassword();
                        else
                            return;
                        event.accepted = true;
                    }
                    Keys.onReleased: event => {
                        if (event.key === Qt.Key_CapsLock)
                            root.context.refreshCapsLock();
                    }
                    Component.onCompleted: forceActiveFocus()
                }

                Text {
                    anchors.left: parent.left
                    anchors.leftMargin: 20
                    anchors.verticalCenter: parent.verticalCenter
                    visible: passwordInput.text.length === 0
                    text: "Password"
                    color: Theme.base04
                    font.family: Theme.font
                    font.pixelSize: 13
                }

                Text {
                    anchors.right: parent.right
                    anchors.rightMargin: 18
                    anchors.verticalCenter: parent.verticalCenter
                    visible: root.context.passwordBusy
                    text: "Checking…"
                    color: Theme.base04
                    font.family: Theme.font
                    font.pixelSize: 11
                }
            }

            Text {
                textFormat: Text.PlainText
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                text: root.context.passwordBusy ? "Verifying password…"
                    : root.context.passwordError.length > 0
                        ? root.context.passwordError + (root.context.capsLock ? " — Caps Lock is on" : "")
                    : root.context.capsLock ? "Caps Lock is on"
                    : "Press Enter to unlock"
                color: root.context.passwordError.length > 0 ? root.bad
                    : root.context.capsLock ? Theme.base0A : root.tint(Theme.base05, 0.45)
                font.family: Theme.font
                font.pixelSize: 11
                Behavior on color { ColorAnimation { duration: 180 } }
            }
        }
    }

    // Clicking anywhere outside the field brings keyboard focus back to it.
    MouseArea {
        anchors.fill: parent
        z: 1
        hoverEnabled: true
        onPositionChanged: root.context.stir()
        onClicked: passwordInput.forceActiveFocus()
    }

    Connections {
        target: root.context

        function onFpStatusChanged() {
            if (root.context.fpStatus === "success")
                successBurst.restart();
            else if (root.context.fpStatus === "failed")
                failShake.restart();
            else if (root.context.fpStatus === "unavailable")
                passwordInput.forceActiveFocus();
        }

        function onPasswordChanged() {
            if (passwordInput.text !== root.context.password)
                passwordInput.text = root.context.password;
        }

        function onPasswordBusyChanged() {
            if (!root.context.passwordBusy && !root.context.unlocking)
                passwordInput.forceActiveFocus();
        }

        function onPasswordErrorChanged() {
            if (root.context.passwordError.length > 0)
                passwordShake.restart();
        }

        function onResumeCountChanged() {
            if (!root.context.unlocking && !root.context.passwordBusy)
                passwordInput.forceActiveFocus();
        }
    }
}
