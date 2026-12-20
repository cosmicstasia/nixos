// Quickshell lock screen (config "lock"), launched by `lock-screen` on
// SUPER+Escape, idle timeout and suspend. Uses ext-session-lock; only the
// PAM contexts in LockContext can unlock it.
import Quickshell
import Quickshell.Wayland

ShellRoot {
    LockContext {
        id: lockContext

        onUnlocked: {
            // Release the compositor lock so the live desktop shows through,
            // then fade the layer-shell copy of the lock screen away over it.
            lock.locked = false;
            lockContext.startFade();
        }

        onFadeFinished: Qt.quit()
    }

    WlSessionLock {
        id: lock
        locked: true

        WlSessionLockSurface {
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
                opacity: lockContext.fadeOpacity
            }
        }
    }
}
