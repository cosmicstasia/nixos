// Hide the Quickshell launcher's window from the GNOME dash / Dash to Dock.
// On Wayland a client cannot set skip-taskbar, so the shell filters its app
// out of Shell.AppSystem.get_running(). The window stays focusable and
// alt-tabbable; it just gets no dock icon.
import Shell from 'gi://Shell';

import { Extension } from 'resource:///org/gnome/shell/extensions/extension.js';

export default class QuickshellHideExtension extends Extension {
    enable() {
        this._origGetRunning = Shell.AppSystem.prototype.get_running;
        const self = this;
        Shell.AppSystem.prototype.get_running = function () {
            return self._origGetRunning.call(this).filter(app => !self._isLauncher(app));
        };
    }

    disable() {
        if (this._origGetRunning) {
            Shell.AppSystem.prototype.get_running = this._origGetRunning;
            this._origGetRunning = null;
        }
    }

    _isLauncher(app) {
        const id = (app.get_id() || '').toLowerCase();
        if (id.includes('quickshell'))
            return true;
        const name = (app.get_name() || '').toLowerCase();
        if (name.includes('quickshell'))
            return true;
        return app.get_windows().some(w => {
            const title = w.get_title() || '';
            const wmclass = (typeof w.get_wm_class === 'function' ? w.get_wm_class() : '') || '';
            return title === 'Launcher' || wmclass.toLowerCase().includes('quickshell');
        });
    }
}
