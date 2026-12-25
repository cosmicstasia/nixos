// Optional dock and app grid service. Persists enabled state and pinned apps
// in ~/.local/state/dotfiles/dock.json; discovers apps through Quickshell's
// DesktopEntries and running windows through Hyprland toplevels. The dock sits
// at the bottom with its own exclusive zone, clear of the top bar.
import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io

Item {
    id: root

    readonly property string statePath: (Quickshell.env("XDG_STATE_HOME")
        || Quickshell.env("HOME") + "/.local/state") + "/dotfiles/dock.json"

    property bool dockEnabled: true
    property var pinned: []
    property bool gridOpen: false

    readonly property bool opened: gridOpen
    signal closed()

    readonly property var targetScreen: {
        const name = Hyprland.focusedMonitor ? Hyprland.focusedMonitor.name : "";
        for (let i = 0; i < Quickshell.screens.length; i++) {
            if (String(Quickshell.screens[i].name) === name)
                return Quickshell.screens[i];
        }
        return Quickshell.screens.length > 0 ? Quickshell.screens[0] : null;
    }

    function normalizeId(value) {
        let id = String(value === undefined || value === null ? "" : value).trim();
        if (id.slice(-8) === ".desktop")
            id = id.slice(0, -8);
        return id;
    }

    function entryForId(id) {
        const key = normalizeId(id);
        if (!key) return null;
        return DesktopEntries.byId(key)
            || DesktopEntries.byId(key + ".desktop")
            || null;
    }

    function entryForAppId(appId) {
        const id = String(appId || "").trim();
        if (!id) return null;
        const direct = entryForId(id);
        if (direct) return direct;
        const heuristic = DesktopEntries.heuristicLookup(id);
        return heuristic || null;
    }

    function loadState(raw) {
        let enabled = true;
        let pinned = [];
        try {
            const data = JSON.parse(String(raw || ""));
            if (data && typeof data === "object") {
                enabled = data.enabled !== false;
                if (Array.isArray(data.pinned)) {
                    const seen = {};
                    for (let i = 0; i < data.pinned.length; i++) {
                        const id = normalizeId(data.pinned[i]);
                        if (id && !seen[id]) {
                            seen[id] = true;
                            pinned.push(id);
                        }
                    }
                }
            }
        } catch (e) {
            enabled = true;
            pinned = [];
        }
        root.dockEnabled = enabled;
        root.pinned = pinned;
    }

    function saveState() {
        Quickshell.execDetached(["mkdir", "-p", root.statePath.replace(/\/[^/]*$/, "")]);
        dockFile.setText(JSON.stringify({
            version: 1,
            enabled: root.dockEnabled,
            pinned: root.pinned
        }, null, 2));
    }

    function setEnabled(value) {
        root.dockEnabled = value === true;
        root.saveState();
        return root.dockEnabled ? "enabled" : "disabled";
    }

    function toggleEnabled() {
        return root.setEnabled(!root.dockEnabled);
    }

    function openApps() {
        root.gridOpen = true;
        return "ok";
    }

    function closeApps() {
        if (!root.gridOpen)
            return "ok";
        root.gridOpen = false;
        root.closed();
        return "ok";
    }

    function toggleApps() {
        return root.gridOpen ? root.closeApps() : root.openApps();
    }

    // PluginHost open/close contract: `plugins toggle dock` toggles the app
    // grid; payload "dock" toggles the dock itself.
    function open(payload) {
        if (String(payload || "") === "dock")
            return root.toggleEnabled();
        return root.openApps();
    }

    function close() {
        return root.closeApps();
    }

    function toggle() {
        return root.toggleApps();
    }

    function isPinned(id) {
        return root.pinned.indexOf(root.normalizeId(id)) !== -1;
    }

    function setPinned(id, value) {
        const key = root.normalizeId(id);
        if (!key)
            return value ? "pinned" : "unpinned";
        const next = root.pinned.filter(other => other !== key);
        if (value)
            next.push(key);
        root.pinned = next;
        root.saveState();
        return value ? "pinned" : "unpinned";
    }

    function togglePin(id) {
        return root.setPinned(id, !root.isPinned(id));
    }

    function pinApp(id) {
        return root.setPinned(id, true);
    }

    function unpinApp(id) {
        return root.setPinned(id, false);
    }

    function entryId(entry) {
        return entry ? root.normalizeId(entry.id) : "";
    }

    function iconFor(item) {
        const entry = item && item.entry ? item.entry : null;
        if (entry && entry.icon) {
            const icon = Quickshell.iconPath(entry.icon, true);
            if (icon.length > 0) return icon;
        }
        const key = item && item.key ? String(item.key) : "";
        const themed = key ? Quickshell.iconPath(key, true) : "";
        if (themed.length > 0) return themed;
        return Quickshell.iconPath("application-x-executable", true);
    }

    function launchEntry(entry) {
        if (!entry)
            return;
        if (typeof entry.execute === "function") {
            entry.execute();
            return;
        }
        if (typeof entry.command === "function")
            Quickshell.execDetached(entry.command);
    }

    function focusWindow(win) {
        if (!win)
            return;
        let address = String(win.address || "").trim();
        if (address && address.indexOf("0x") !== 0)
            address = "0x" + address;
        if (!/^0x[0-9a-f]+$/i.test(address))
            return;
        const workspaceId = Hyprland.focusedWorkspace ? Hyprland.focusedWorkspace.id : -1;
        if (win.minimized && workspaceId >= 1) {
            Hyprland.dispatch('hl.dsp.window.move({ workspace = "' + workspaceId
                + '", window = "address:' + address + '" })');
        }
        if (Hyprland.usingLua)
            Hyprland.dispatch('hl.dsp.focus({ window = hl.get_window("address:' + address + '") })');
        else
            Hyprland.dispatch("focuswindow address:" + address);
    }

    function activateItem(item) {
        if (!item)
            return;
        const windows = item.windows || [];
        if (windows.length === 0) {
            if (item.entry)
                root.launchEntry(item.entry);
            return;
        }
        const focusedWorkspace = Hyprland.focusedWorkspace ? Hyprland.focusedWorkspace.id : -1;
        const ranked = windows.slice().sort(function(a, b) {
            function rank(w) {
                if (w.minimized) return 1;
                return w.workspaceId === focusedWorkspace ? 0 : 2;
            }
            return rank(a) - rank(b);
        });
        let pick = ranked[0];
        for (let i = 0; i < ranked.length; i++) {
            if (ranked[i].activated) {
                pick = ranked[(i + 1) % ranked.length];
                break;
            }
        }
        root.focusWindow(pick);
    }

    // Pinned apps first in pin order, then running apps in first-seen order.
    readonly property var items: {
        const rev = root.pinned.length;
        const out = [];
        const byKey = {};
        for (let i = 0; i < root.pinned.length; i++) {
            const key = root.pinned[i];
            const entry = root.entryForId(key);
            if (!entry) continue;
            const item = { key: key, pinned: true, entry: entry, windows: [] };
            byKey[key] = item;
            out.push(item);
        }
        const toplevels = Hyprland.toplevels ? Hyprland.toplevels.values : [];
        for (let t = 0; t < toplevels.length; t++) {
            const toplevel = toplevels[t];
            const wayland = toplevel.wayland;
            if (!wayland || !wayland.appId) continue;
            const ipc = toplevel.lastIpcObject || {};
            if (ipc.parent && !(toplevel.workspace && toplevel.workspace.name === "special:minimized"))
                continue;
            const entry = root.entryForAppId(wayland.appId);
            if (entry && entry.noDisplay) continue;
            const key = entry ? root.entryId(entry) : root.normalizeId(wayland.appId);
            if (!key) continue;
            let item = byKey[key];
            if (!item) {
                item = { key: key, pinned: root.pinned.indexOf(key) !== -1, entry: entry, windows: [] };
                byKey[key] = item;
                out.push(item);
            }
            const workspace = toplevel.workspace || null;
            item.windows.push({
                address: String((ipc && ipc.address) || toplevel.address || ""),
                title: String((ipc && ipc.title) || ""),
                workspaceId: workspace ? workspace.id : -1,
                minimized: !!workspace && workspace.name === "special:minimized",
                activated: toplevel.activated === true || (ipc && ipc.activated === true)
            });
        }
        return out;
    }

    Component.onCompleted: {
        Quickshell.execDetached(["mkdir", "-p", root.statePath.replace(/\/[^/]*$/, "")]);
        dockFile.reload();
    }

    FileView {
        id: dockFile
        path: root.statePath
        watchChanges: true
        printErrors: false
        onLoaded: root.loadState(text())
        onLoadFailed: root.loadState("")
        onFileChanged: reload()
    }

    Variants {
        model: Quickshell.screens

        delegate: Component {
            DockWindow {
                required property var modelData
                screen: modelData
                dockService: root
            }
        }
    }

    AppGrid {
        dockService: root
    }
}
