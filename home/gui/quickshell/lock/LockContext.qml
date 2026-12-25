// Shared lock-screen state: fingerprint (fprintd via PAM) runs continuously in
// the background while password auth starts on demand. Either method unlocks.
import QtQuick
import Quickshell
import Quickshell.Services.Pam

Scope {
    id: root

    signal unlocked()
    signal fadeFinished()

    // "ready" | "scanning" | "failed" | "success" | "unavailable"
    property string fpStatus: "ready"
    property string fpMessage: ""
    property bool fpAvailable: true
    property int fpFailures: 0
    property bool fpTimedOut: false

    property string password: ""
    property bool passwordBusy: false
    property string passwordError: ""
    property bool unlocking: false
    // True briefly while a wake-from-sleep reset aborts/restarts PAM.
    property bool resetting: false
    property int resumeCount: 0
    // Fade-out opacity of the layer-shell copy that bridges into the desktop.
    property real fadeOpacity: 1
    // Disabled by the visual test harness.
    property bool autoFingerprint: true

    onPasswordChanged: {
        if (root.password.length > 0 && root.passwordError.length > 0)
            root.passwordError = "";
    }

    function unlock() {
        if (root.unlocking)
            return;
        root.unlocking = true;
        root.password = "";
        root.passwordError = "";
        root.fpTimedOut = false;
        root.resetting = false;
        resumeResetTimer.stop();
        fpRestart.stop();
        fingerprintPam.abort();
        passwordPam.abort();
        unlockTimer.restart();
    }

    function startFade() {
        root.fadeOpacity = 1;
        fadeAnim.restart();
    }

    // Called after resume: discard PAM conversations that were frozen across
    // suspend and restart fingerprint auth cleanly.
    function resetForResume() {
        if (root.unlocking)
            return;
        root.resetting = true;
        fpRestart.stop();
        resumeResetTimer.stop();
        fingerprintPam.abort();
        passwordPam.abort();
        root.password = "";
        root.passwordBusy = false;
        root.passwordError = "";
        root.fpStatus = "ready";
        root.fpMessage = "";
        root.fpAvailable = true;
        root.fpFailures = 0;
        root.fpTimedOut = false;
        root.resumeCount += 1;
        resumeResetTimer.restart();
    }

    function startFingerprint() {
        if (!root.autoFingerprint || !root.fpAvailable || root.unlocking || root.resetting)
            return;
        if (!fingerprintPam.active) {
            root.fpTimedOut = false;
            if (!fingerprintPam.start()) {
                root.fpAvailable = false;
                root.fpStatus = "unavailable";
                root.fpMessage = "Fingerprint unavailable";
            }
        }
    }

    function fingerprintFailed() {
        if (root.unlocking || root.resetting || !root.autoFingerprint)
            return;
        // An untouched sensor timing out is not a failed scan; retry it
        // indefinitely so long-idle locks still offer fingerprint unlock.
        if (root.fpTimedOut) {
            root.fpTimedOut = false;
            root.fpStatus = "ready";
            root.fpMessage = "";
            fpRestart.restart();
            return;
        }
        root.fpFailures += 1;
        if (root.fpFailures >= 4) {
            root.fpAvailable = false;
            root.fpStatus = "unavailable";
            root.fpMessage = "Fingerprint unavailable";
            return;
        }
        root.fpStatus = "failed";
        if (root.fpMessage.length === 0)
            root.fpMessage = "Fingerprint not recognized";
        fpRestart.restart();
    }

    function submitPassword() {
        if (root.password.length === 0 || root.passwordBusy || root.unlocking || root.resetting)
            return;
        root.passwordBusy = true;
        root.passwordError = "";
        if (!passwordPam.start()) {
            root.passwordBusy = false;
            root.passwordError = "Authentication unavailable";
        }
    }

    function clearPassword() {
        root.password = "";
        root.passwordError = "";
    }

    Timer {
        id: unlockTimer
        interval: 550
        onTriggered: root.unlocked()
    }

    NumberAnimation {
        id: fadeAnim
        target: root
        property: "fadeOpacity"
        from: 1
        to: 0
        duration: 450
        easing.type: Easing.OutCubic
        onFinished: root.fadeFinished()
    }

    Timer {
        id: fpRestart
        interval: 1200
        onTriggered: {
            if (root.unlocking || root.resetting || !root.fpAvailable || !root.autoFingerprint)
                return;
            root.fpStatus = "ready";
            root.fpMessage = "";
            root.startFingerprint();
        }
    }

    Timer {
        id: resumeResetTimer
        interval: 250
        onTriggered: {
            root.resetting = false;
            root.startFingerprint();
        }
    }

    PamContext {
        id: fingerprintPam
        configDirectory: "/etc/quickshell/lock-pam"
        config: "fingerprint.conf"

        onPamMessage: {
            if (root.unlocking || root.resetting)
                return;
            const msg = fingerprintPam.message;
            if (/timed out/i.test(msg))
                root.fpTimedOut = true;
            if (msg.length > 0)
                root.fpMessage = msg;
            if (fingerprintPam.messageIsError) {
                if (root.fpStatus !== "success")
                    root.fpStatus = "failed";
            } else if (msg.length > 0 && root.fpStatus !== "success" && root.fpStatus !== "unavailable") {
                root.fpStatus = "scanning";
            }
        }

        onCompleted: result => {
            if (root.unlocking || root.resetting)
                return;
            if (result === PamResult.Success) {
                root.fpStatus = "success";
                root.fpMessage = "Fingerprint matched";
                root.unlock();
            } else if (result !== PamResult.Error) {
                root.fingerprintFailed();
            }
        }

        onError: error => {
            if (!root.unlocking && !root.resetting)
                root.fingerprintFailed();
        }
    }

    PamContext {
        id: passwordPam
        configDirectory: "/etc/quickshell/lock-pam"
        config: "password.conf"

        onPamMessage: {
            if (root.unlocking || root.resetting)
                return;
            if (passwordPam.responseRequired)
                passwordPam.respond(root.password);
        }

        onCompleted: result => {
            if (root.unlocking || root.resetting || result === PamResult.Error)
                return;
            root.passwordBusy = false;
            if (result === PamResult.Success) {
                root.passwordError = "";
                root.fpStatus = "success";
                root.fpMessage = "Authenticated";
                root.unlock();
            } else {
                root.password = "";
                root.passwordError = result === PamResult.MaxTries ? "Too many attempts" : "Incorrect password";
            }
        }

        onError: error => {
            if (root.unlocking || root.resetting)
                return;
            root.passwordBusy = false;
            root.password = "";
            root.passwordError = "Authentication unavailable";
        }
    }

    Component.onCompleted: root.startFingerprint()
}
