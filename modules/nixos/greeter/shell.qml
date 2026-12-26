// Minimal, theme-aware Quickshell greetd login screen (runs under cage).
// Matches the desktop lock screen's visual language: active wallpaper under a
// translucent theme wash, large light clock, glassy card, immediate password
// entry, and clean Reboot / Power Off pills.
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.Greetd

ShellRoot {
    id: root

    // ---- theme palette (synced by theme.py to /var/lib/greetd-theme/) ----
    property var palette: ({
        base00: "#1a1b26",
        base01: "#32344a",
        base02: "#444b6a",
        base03: "#444b6a",
        base04: "#787c99",
        base05: "#a9b1d6",
        base06: "#acb0d0",
        base07: "#acb0d0",
        base08: "#f7768e",
        base09: "#e0af68",
        base0A: "#e0af68",
        base0B: "#9ece6a",
        base0C: "#449dab",
        base0D: "#7aa2f7",
        base0E: "#ad8ee6",
        base0F: "#ff7a93"
    })
    readonly property color base00: palette.base00 || "#1a1b26"
    readonly property color base01: palette.base01 || "#32344a"
    readonly property color base02: palette.base02 || "#444b6a"
    readonly property color base03: palette.base03 || "#444b6a"
    readonly property color base04: palette.base04 || "#787c99"
    readonly property color base05: palette.base05 || "#a9b1d6"
    readonly property color base08: palette.base08 || "#f7768e"
    readonly property color base0B: palette.base0B || "#9ece6a"
    readonly property color base0D: palette.base0D || "#7aa2f7"
    readonly property color base0E: palette.base0E || "#ad8ee6"
    readonly property string fontFamily: "JetBrainsMono Nerd Font"

    readonly property string themeDir: Quickshell.env("GREETER_THEME_DIR") || "/var/lib/greetd-theme"
    readonly property string configPath: Quickshell.env("GREETER_CONFIG") || "/etc/greetd/greeter.json"

    property string defaultUser: "anastasia"
    property string defaultDisplayName: "Anastasia"
    property string sessionName: "Hyprland"
    property var sessionCommand: ["start-hyprland"]
    property var sessionEnv: ["XDG_SESSION_TYPE=wayland", "XDG_CURRENT_DESKTOP=Hyprland"]

    property string wallpaper: ""
    property string username: defaultUser
    property bool editingUser: false
    property bool showPassword: false
    property bool echoResponse: false
    property string promptText: "Password"
    property string errorText: ""
    property string statusText: ""
    property bool busy: false
    property bool awaitingResponse: false
    property bool hasPendingResponse: false
    property string pendingResponse: ""
    property real intro: 0

    function tint(color, alpha) {
        return Qt.rgba(color.r, color.g, color.b, alpha);
    }

    function contrastFg(color) {
        const lum = 0.2126 * color.r + 0.7152 * color.g + 0.0722 * color.b;
        return lum > 0.58 ? "#11111b" : "#ffffff";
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

    function displayLabel() {
        const u = username.trim();
        if (u === defaultUser && defaultDisplayName.length > 0)
            return defaultDisplayName;
        if (u.length === 0)
            return "there";
        return u.charAt(0).toUpperCase() + u.slice(1);
    }

    function cleanPrompt(msg) {
        const s = String(msg || "").trim().replace(/:+\s*$/, "");
        return s.length > 0 ? s : "Password";
    }

    function submit() {
        if (busy)
            return;
        const user = username.trim();
        if (user.length === 0) {
            errorText = "Enter a username";
            editingUser = true;
            userInput.forceActiveFocus();
            return;
        }
        errorText = "";
        statusText = "";

        if (!Greetd.available) {
            errorText = "Preview mode — greetd socket unavailable";
            passwordInput.text = "";
            shakeAnim.restart();
            return;
        }

        busy = true;
        if (awaitingResponse) {
            awaitingResponse = false;
            const resp = passwordInput.text;
            passwordInput.text = "";
            Greetd.respond(resp);
            return;
        }

        if (Greetd.state !== GreetdState.Inactive)
            Greetd.cancelSession();
        pendingResponse = passwordInput.text;
        hasPendingResponse = true;
        passwordInput.text = "";
        Greetd.createSession(user);
    }

    function resetAuthState() {
        if (Greetd.available && Greetd.state !== GreetdState.Inactive)
            Greetd.cancelSession();
        busy = false;
        awaitingResponse = false;
        hasPendingResponse = false;
        pendingResponse = "";
        echoResponse = false;
        promptText = "Password";
        errorText = "";
        statusText = "";
    }

    Connections {
        target: Greetd

        function onAuthMessage(message, error, responseRequired, echoResponse) {
            if (responseRequired) {
                if (root.hasPendingResponse) {
                    const resp = root.pendingResponse;
                    root.pendingResponse = "";
                    root.hasPendingResponse = false;
                    Greetd.respond(resp);
                    return;
                }
                root.busy = false;
                root.awaitingResponse = true;
                root.echoResponse = echoResponse;
                root.promptText = root.cleanPrompt(message);
                passwordInput.text = "";
                passwordInput.forceActiveFocus();
                return;
            }
            if (error)
                root.errorText = String(message || "").trim();
            else if (message)
                root.statusText = String(message).trim();
        }

        function onReadyToLaunch() {
            root.busy = true;
            root.awaitingResponse = false;
            root.hasPendingResponse = false;
            root.pendingResponse = "";
            root.errorText = "";
            root.statusText = "Starting " + root.sessionName + "…";
            Greetd.launch(root.sessionCommand, root.sessionEnv, true);
        }

        function onAuthFailure(message) {
            root.busy = false;
            root.awaitingResponse = false;
            root.hasPendingResponse = false;
            root.pendingResponse = "";
            root.echoResponse = false;
            root.promptText = "Password";
            root.statusText = "";
            const m = String(message || "").trim();
            // greetd passes on PAM's constant, not a sentence.
            root.errorText = m === "" || /AUTH_ERR|USER_UNKNOWN|authentication failure/i.test(m)
                ? "Incorrect password" : m;
            passwordInput.text = "";
            shakeAnim.restart();
            passwordInput.forceActiveFocus();
        }

        function onError(error) {
            // Cancelling the failed session reports an error of its own; keep
            // the message that explains what went wrong.
            if (root.errorText.length > 0 && !root.busy)
                return;
            root.busy = false;
            root.awaitingResponse = false;
            root.hasPendingResponse = false;
            root.pendingResponse = "";
            root.statusText = "";
            root.errorText = String(error || "Authentication failed").trim();
            passwordInput.text = "";
            shakeAnim.restart();
            passwordInput.forceActiveFocus();
        }
    }

    FileView {
        id: configFile
        path: root.configPath
        printErrors: false
        onLoaded: {
            try {
                const cfg = JSON.parse(text());
                if (cfg.user) {
                    root.defaultUser = String(cfg.user);
                    root.username = root.defaultUser;
                }
                if (cfg.displayName)
                    root.defaultDisplayName = String(cfg.displayName);
                if (cfg.sessionName)
                    root.sessionName = String(cfg.sessionName);
                if (Array.isArray(cfg.sessionCommand) && cfg.sessionCommand.length > 0)
                    root.sessionCommand = cfg.sessionCommand;
                if (Array.isArray(cfg.sessionEnv))
                    root.sessionEnv = cfg.sessionEnv;
            } catch (e) {}
        }
    }

    FileView {
        id: themeFile
        path: root.themeDir + "/theme.json"
        printErrors: false
        onLoaded: {
            try {
                const p = JSON.parse(text());
                if (p && p.base00)
                    root.palette = p;
            } catch (e) {}
        }
    }

    FileView {
        id: wallpaperFile
        path: root.themeDir + "/wallpaper"
        printErrors: false
        onLoaded: {
            const p = text().trim();
            if (p.length > 0)
                root.wallpaper = p;
        }
    }

    SystemClock {
        id: clock
        precision: SystemClock.Minutes
    }

    NumberAnimation {
        id: introAnim
        target: root
        property: "intro"
        from: 0
        to: 1
        duration: 550
        easing.type: Easing.OutCubic
    }

    Component.onCompleted: introAnim.start()

    FloatingWindow {
        id: win
        title: "Login"
        color: root.base00
        visible: true
        implicitWidth: 1920
        implicitHeight: 1200

        onVisibleChanged: if (visible)
            passwordInput.forceActiveFocus()

        // ---- backdrop ----------------------------------------------------
        Rectangle {
            anchors.fill: parent
            gradient: Gradient {
                GradientStop { position: 0; color: Qt.lighter(root.base00, 1.18) }
                GradientStop { position: 0.55; color: root.base00 }
                GradientStop { position: 1; color: Qt.darker(root.base00, 1.35) }
            }
        }

        Image {
            id: wallpaperImage
            anchors.fill: parent
            fillMode: Image.PreserveAspectCrop
            source: root.wallpaper.length > 0 ? "file://" + root.wallpaper : ""
            asynchronous: true
            cache: false
            transformOrigin: Item.Center
            scale: 1.03 + 0.03 * (1 - root.intro)
            opacity: wallpaperImage.status === Image.Ready ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: 300 } }
        }

        // Translucent theme wash + bottom darkening for legibility on bright wallpapers.
        Rectangle {
            anchors.fill: parent
            color: root.tint(root.base00, 0.34)
        }
        Rectangle {
            anchors.fill: parent
            gradient: Gradient {
                GradientStop { position: 0.0; color: Qt.rgba(0, 0, 0, 0.06) }
                GradientStop { position: 0.55; color: Qt.rgba(0, 0, 0, 0.10) }
                GradientStop { position: 1.0; color: Qt.rgba(0, 0, 0, 0.46) }
            }
        }

        // ---- clock -------------------------------------------------------
        Column {
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.top: parent.top
            anchors.topMargin: Math.max(56, win.height * 0.12)
            spacing: 6
            opacity: root.intro

            Text {
                textFormat: Text.PlainText
                anchors.horizontalCenter: parent.horizontalCenter
                text: Qt.formatDateTime(clock.date, "h:mm AP")
                color: root.base05
                font.family: root.fontFamily
                font.pixelSize: Math.min(112, Math.max(72, win.height * 0.105))
                font.weight: Font.Light
            }
            Text {
                textFormat: Text.PlainText
                anchors.horizontalCenter: parent.horizontalCenter
                text: Qt.formatDateTime(clock.date, "dddd, MMMM d").toUpperCase()
                color: root.tint(root.base05, 0.74)
                font.family: root.fontFamily
                font.pixelSize: 15
                font.letterSpacing: 3
            }
        }

        // ---- login card --------------------------------------------------
        Rectangle {
            id: card
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.verticalCenter: parent.verticalCenter
            anchors.verticalCenterOffset: Math.max(44, win.height * 0.05)
            width: Math.min(410, win.width - 48)
            height: cardColumn.implicitHeight + 56
            radius: 26
            color: root.tint(root.base00, 0.68)
            border.width: 1
            border.color: root.tint(root.base0D, 0.42)
            opacity: root.intro
            scale: 0.96 + 0.04 * root.intro

            // Subtle glass top specular line.
            Rectangle {
                anchors.top: parent.top
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.topMargin: 1
                anchors.leftMargin: 44
                anchors.rightMargin: 44
                height: 1
                color: root.tint(root.base05, 0.20)
            }

            Column {
                id: cardColumn
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.top: parent.top
                anchors.topMargin: 28
                width: parent.width - 56
                spacing: 14

                // NixOS emblem.
                Rectangle {
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: 60
                    height: 60
                    radius: 30
                    color: root.tint(root.base0D, 0.14)
                    border.width: 1.5
                    border.color: root.tint(root.base0D, 0.55)

                    Text {
                        anchors.centerIn: parent
                        text: "\u{f313}"
                        color: root.base0D
                        font.family: root.fontFamily
                        font.pixelSize: 28
                    }
                }

                // Greeting.
                Text {
                    textFormat: Text.PlainText
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    text: root.greetingFor(clock.date.getHours()) + ", " + root.displayLabel()
                    color: root.base05
                    font.family: root.fontFamily
                    font.pixelSize: 16
                    font.bold: true
                }

                // Optional inline username input (hidden unless switching user).
                Rectangle {
                    visible: root.editingUser
                    width: parent.width
                    height: 44
                    radius: 22
                    color: root.tint(root.base01, 0.78)
                    border.width: userInput.activeFocus ? 2 : 1
                    border.color: userInput.activeFocus ? root.base0D : root.tint(root.base05, 0.22)

                    TextInput {
                        id: userInput
                        anchors.fill: parent
                        anchors.leftMargin: 18
                        anchors.rightMargin: 18
                        verticalAlignment: TextInput.AlignVCenter
                        color: root.base05
                        selectionColor: root.tint(root.base0D, 0.35)
                        selectedTextColor: root.base05
                        font.family: root.fontFamily
                        font.pixelSize: 14
                        text: root.username
                        onTextChanged: root.username = text
                        Keys.onReturnPressed: {
                            root.editingUser = false;
                            passwordInput.forceActiveFocus();
                        }
                        Keys.onEnterPressed: {
                            root.editingUser = false;
                            passwordInput.forceActiveFocus();
                        }
                        Keys.onEscapePressed: {
                            root.username = root.defaultUser;
                            userInput.text = root.defaultUser;
                            root.editingUser = false;
                            passwordInput.forceActiveFocus();
                        }
                    }

                    Text {
                        visible: userInput.text.length === 0
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.left: parent.left
                        anchors.leftMargin: 18
                        text: "Username"
                        color: root.base04
                        font.family: root.fontFamily
                        font.pixelSize: 13
                    }
                }

                // Password pill (focused immediately on boot).
                Rectangle {
                    id: passwordPill
                    width: parent.width
                    height: 48
                    radius: 24
                    color: root.tint(root.base01, 0.80)
                    border.width: passwordInput.activeFocus ? 2 : 1
                    border.color: root.errorText.length > 0 ? root.base08
                        : passwordInput.activeFocus ? root.base0D : root.tint(root.base05, 0.24)
                    Behavior on border.color { ColorAnimation { duration: 160 } }
                    transform: Translate { id: pillShift; x: 0 }

                    SequentialAnimation {
                        id: shakeAnim
                        NumberAnimation { target: pillShift; property: "x"; from: 0; to: -8; duration: 50 }
                        NumberAnimation { target: pillShift; property: "x"; from: -8; to: 8; duration: 70 }
                        NumberAnimation { target: pillShift; property: "x"; from: 8; to: -6; duration: 70 }
                        NumberAnimation { target: pillShift; property: "x"; from: -6; to: 4; duration: 65 }
                        NumberAnimation { target: pillShift; property: "x"; from: 4; to: 0; duration: 55 }
                    }

                    TextInput {
                        id: passwordInput
                        anchors.left: parent.left
                        anchors.right: pillControls.left
                        anchors.top: parent.top
                        anchors.bottom: parent.bottom
                        anchors.leftMargin: 20
                        anchors.rightMargin: 8
                        verticalAlignment: TextInput.AlignVCenter
                        color: root.base05
                        selectionColor: root.tint(root.base0D, 0.35)
                        selectedTextColor: root.base05
                        font.family: root.fontFamily
                        font.pixelSize: 14
                        echoMode: (root.echoResponse || root.showPassword) ? TextInput.Normal : TextInput.Password
                        passwordCharacter: "•"
                        enabled: !root.busy
                        focus: true
                        onTextChanged: if (root.errorText.length > 0 && text.length > 0)
                            root.errorText = ""
                        Keys.onReturnPressed: root.submit()
                        Keys.onEnterPressed: root.submit()
                        Keys.onEscapePressed: {
                            text = "";
                            root.resetAuthState();
                        }
                    }

                    Text {
                        textFormat: Text.PlainText
                        visible: passwordInput.text.length === 0
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.left: parent.left
                        anchors.leftMargin: 20
                        text: root.busy ? "Signing in…" : root.promptText
                        color: root.base04
                        font.family: root.fontFamily
                        font.pixelSize: 13
                    }

                    Row {
                        id: pillControls
                        anchors.right: parent.right
                        anchors.rightMargin: 7
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 4

                        Rectangle {
                            visible: !root.echoResponse && passwordInput.text.length > 0
                            width: 32
                            height: 32
                            radius: 16
                            color: eyeArea.containsMouse ? root.tint(root.base05, 0.10) : "transparent"

                            Text {
                                textFormat: Text.PlainText
                                anchors.centerIn: parent
                                text: root.showPassword ? "\u{f0209}" : "\u{f0208}"
                                color: root.base04
                                font.family: root.fontFamily
                                font.pixelSize: 15
                            }
                            MouseArea {
                                id: eyeArea
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    root.showPassword = !root.showPassword;
                                    passwordInput.forceActiveFocus();
                                }
                            }
                        }

                        Rectangle {
                            id: submitBtn
                            readonly property bool ready: !root.busy && passwordInput.text.length > 0
                            width: 34
                            height: 34
                            radius: 17
                            color: ready
                                ? (submitArea.containsMouse ? Qt.lighter(root.base0D, 1.08) : root.base0D)
                                : root.tint(root.base02, 0.70)
                            Behavior on color { ColorAnimation { duration: 150 } }

                            Text {
                                textFormat: Text.PlainText
                                anchors.centerIn: parent
                                text: root.busy ? "\u{f0450}" : "\u{f0054}"
                                color: submitBtn.ready ? root.contrastFg(root.base0D) : root.base04
                                font.family: root.fontFamily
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

                // Feedback line (error or status).
                Text {
                    textFormat: Text.PlainText
                    visible: root.errorText.length > 0 || root.statusText.length > 0
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.WordWrap
                    text: root.errorText.length > 0 ? root.errorText : root.statusText
                    color: root.errorText.length > 0 ? root.base08 : root.base0B
                    font.family: root.fontFamily
                    font.pixelSize: 12
                }

                // Quiet user / session footer (click username to switch user).
                Row {
                    anchors.horizontalCenter: parent.horizontalCenter
                    spacing: 8

                    Text {
                        textFormat: Text.PlainText
                        text: root.username
                        color: userToggle.containsMouse ? root.base0D : root.base04
                        font.family: root.fontFamily
                        font.pixelSize: 11
                        Behavior on color { ColorAnimation { duration: 140 } }

                        MouseArea {
                            id: userToggle
                            anchors.fill: parent
                            anchors.margins: -4
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                root.resetAuthState();
                                root.editingUser = !root.editingUser;
                                if (root.editingUser) {
                                    userInput.text = root.username;
                                    userInput.forceActiveFocus();
                                    userInput.selectAll();
                                } else {
                                    passwordInput.forceActiveFocus();
                                }
                            }
                        }
                    }

                    Text {
                        text: "·"
                        color: root.base03
                        font.family: root.fontFamily
                        font.pixelSize: 11
                    }

                    Text {
                        textFormat: Text.PlainText
                        text: root.sessionName
                        color: root.base04
                        font.family: root.fontFamily
                        font.pixelSize: 11
                    }
                }
            }
        }

        // ---- bottom power pills ------------------------------------------
        Row {
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.bottom: parent.bottom
            anchors.bottomMargin: 32
            spacing: 12
            opacity: root.intro

            component PowerPill: Rectangle {
                id: pill
                property string glyph: ""
                property string label: ""
                property color accentColor: root.base05
                signal triggered()

                implicitWidth: pillRow.implicitWidth + 32
                height: 36
                radius: 18
                color: pillArea.containsMouse ? root.tint(root.base01, 0.85) : root.tint(root.base00, 0.62)
                border.width: 1
                border.color: pillArea.containsMouse ? root.tint(accentColor, 0.65) : root.tint(root.base05, 0.16)
                Behavior on color { ColorAnimation { duration: 150 } }
                Behavior on border.color { ColorAnimation { duration: 150 } }

                Row {
                    id: pillRow
                    anchors.centerIn: parent
                    spacing: 8

                    Text {
                        textFormat: Text.PlainText
                        anchors.verticalCenter: parent.verticalCenter
                        text: pill.glyph
                        color: pillArea.containsMouse ? pill.accentColor : root.base04
                        font.family: root.fontFamily
                        font.pixelSize: 14
                        Behavior on color { ColorAnimation { duration: 150 } }
                    }
                    Text {
                        textFormat: Text.PlainText
                        anchors.verticalCenter: parent.verticalCenter
                        text: pill.label
                        color: pillArea.containsMouse ? root.base05 : root.base04
                        font.family: root.fontFamily
                        font.pixelSize: 12
                        Behavior on color { ColorAnimation { duration: 150 } }
                    }
                }

                MouseArea {
                    id: pillArea
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: pill.triggered()
                }
            }

            PowerPill {
                glyph: "\u{f0709}"
                label: "Reboot"
                accentColor: root.base0D
                onTriggered: Quickshell.execDetached(["/run/current-system/sw/bin/systemctl", "reboot"])
            }

            PowerPill {
                glyph: "\u{f0425}"
                label: "Power Off"
                accentColor: root.base08
                onTriggered: Quickshell.execDetached(["/run/current-system/sw/bin/systemctl", "poweroff"])
            }
        }
    }
}
