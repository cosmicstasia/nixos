// Quickshell lock screen (config "lock"), launched by `lock-screen` on
// SUPER+Escape, idle timeout and suspend. Uses ext-session-lock; only the
// PAM contexts in LockContext can unlock it.
import Quickshell
import Quickshell.Io
import Quickshell.Wayland

ShellRoot {
    id: root

    // Runtime handshake with `lock-screen`: the helper waits for .ready before
    // sleeping, and writes .resume on wake so auth/clock state is refreshed.
    readonly property string runtimeDir: Quickshell.env("XDG_RUNTIME_DIR") || "/tmp"
    readonly property string readyPath: runtimeDir + "/quickshell-lock.ready"
    readonly property string resumePath: runtimeDir + "/quickshell-lock.resume"

    LockContext {
        id: lockContext

        onUnlockingChanged: {
            if (lockContext.unlocking)
                Quickshell.execDetached(["rm", "-f", root.readyPath]);
        }

        onUnlocked: {
            // Release the compositor lock so the live desktop shows through,
            // then fade the layer-shell copy of the lock screen away over it.
            Quickshell.execDetached(["rm", "-f", root.readyPath]);
            lock.locked = false;
            lockContext.startFade();
        }

        onFadeFinished: {
            Quickshell.execDetached(["rm", "-f", root.readyPath]);
            Qt.quit();
        }
    }

    FileView {
        id: resumeFile
        path: root.resumePath
        watchChanges: true
        printErrors: false
        onFileChanged: {
            reload();
            lockContext.resetForResume();
        }
    }

    WlSessionLock {
        id: lock
        locked: true

        // Set by the compositor once every output is covered by the lock.
        onSecureChanged: {
            if (secure)
                Quickshell.execDetached(["touch", root.readyPath]);
        }

        WlSessionLockSurface {
            // Match the lock backdrop so there is no white frame while the
            // first surface paints after wake.
            color: Theme.base00

            LockSurface {
                anchors.fill: parent
                context: lockContext
            }
        }
    }

    // Identical lock screen under the compositor lock, already mapped while
    // `unlocking` is true. When the session lock is released it sits on top
    // of the desktop at full opacity and fades to transparent.
    Variants {
        model: Quickshell.screens

        PanelWindow {
            id: fadeWin
            required property var modelData
            screen: modelData
            visible: lockContext.unlocking
            color: "transparent"
            anchors {
                top: true
                bottom: true
                left: true
                right: true
            }
            exclusionMode: ExclusionMode.Ignore
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.namespace: "lock-fade"
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

            LockSurface {
                anchors.fill: parent
                context: lockContext
                enabled: false
                animateIntro: false
                live: false
                opacity: lockContext.fadeOpacity
            }
        }
    }
}
