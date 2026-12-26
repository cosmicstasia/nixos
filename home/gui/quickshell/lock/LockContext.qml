// Shared lock-screen state: fingerprint (fprintd via PAM) runs continuously in
// the background while password auth starts on demand. Either method unlocks.
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.Pam

Scope {
    id: root

    signal unlocked()
    signal fadeFinished()

    // "ready" | "failed" | "success" | "unavailable"
    property string fpStatus: "ready"
    // Why the sensor is off, while fpStatus is "unavailable".
    property string fpReason: ""
    // The last failure was a finger that did not match, not a sensor problem.
    property bool fpMismatch: false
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
    property bool capsLock: false
    // Animations run for a few seconds after something happens and then rest:
    // redrawing them all the time keeps the CPU and GPU busy while locked.
    property bool lively: true
    // Fade-out opacity of the layer-shell copy that bridges into the desktop.
    property real fadeOpacity: 1
    // Disabled by the visual test harness.
    property bool autoFingerprint: true

    function stir() {
        root.lively = true;
        restTimer.restart();
    }

    function refreshCapsLock() {
        capsDelay.restart();
    }

    onPasswordChanged: {
        root.stir();
        // Do not leave a typed password waiting for someone to press Enter.
        if (root.password.length > 0)
            forgetTimer.restart();
        else
            forgetTimer.stop();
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
        fpRetryLater.stop();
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
        root.stir();
        root.refreshCapsLock();
        fpRestart.stop();
        fpRetryLater.stop();
        resumeResetTimer.stop();
        fingerprintPam.abort();
        passwordPam.abort();
        root.password = "";
        root.passwordBusy = false;
        root.passwordError = "";
        root.fpStatus = "ready";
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
            root.fpMismatch = false;
            if (!fingerprintPam.start())
                root.fingerprintOff();
        }
    }

    function fingerprintOff() {
        root.fpAvailable = false;
        root.fpStatus = "unavailable";
        if (root.fpMismatch) {
            root.fpReason = "Fingerprint off after 4 tries — use your password";
        } else {
            // A busy or missing sensor may come back.
            root.fpReason = "Fingerprint reader unavailable — use your password";
            fpRetryLater.restart();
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
            fpRestart.restart();
            return;
        }
        root.fpFailures += 1;
        if (root.fpFailures >= 4) {
            root.fingerprintOff();
            return;
        }
        // Sensor errors are retried quietly; only a wrong finger is shown.
        if (root.fpMismatch) {
            root.fpStatus = "failed";
            root.stir();
        }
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
            root.startFingerprint();
        }
    }

    Timer {
        id: fpRetryLater
        interval: 60000
        onTriggered: {
            root.fpFailures = 0;
            root.fpAvailable = true;
            root.fpStatus = "ready";
            root.startFingerprint();
        }
    }

    Timer {
        id: restTimer
        interval: 8000
        running: true
        onTriggered: root.lively = false
    }

    Timer {
        id: forgetTimer
        interval: 30000
        onTriggered: {
            if (!root.passwordBusy && !root.unlocking)
                root.clearPassword();
        }
    }

    // Read the state just after the key event has been applied to it.
    Timer {
        id: capsDelay
        interval: 60
        onTriggered: capsProc.running = true
    }

    Process {
        id: capsProc
        command: ["hyprctl", "-j", "devices"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    root.capsLock = JSON.parse(text).keyboards.some(k => k.capsLock === true);
                } catch (e) {
                    root.capsLock = false;
                }
            }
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
            else if (/failed to match/i.test(msg))
                root.fpMismatch = true;
        }

        onCompleted: result => {
            if (root.unlocking || root.resetting)
                return;
            if (result === PamResult.Success) {
                root.fpStatus = "success";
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

    Component.onCompleted: {
        root.startFingerprint();
        root.refreshCapsLock();
    }
}
