// Quickshell lock screen (config "lock"), launched by `lock-screen` on
// SUPER+Escape, idle timeout and suspend. Uses ext-session-lock; only the
// PAM contexts in LockContext can unlock it.
import Quickshell
import Quickshell.Wayland

ShellRoot {
    LockContext {
        id: lockContext

        onUnlocked: {
            // Release the compositor lock before quitting; otherwise the
            // compositor keeps showing an unusable fallback lock surface.
            lock.locked = false;
            Qt.quit();
        }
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
}
