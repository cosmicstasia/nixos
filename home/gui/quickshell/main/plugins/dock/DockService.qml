// Dock and app grid service. Persists enabled state and pinned apps in
// ~/.local/state/dotfiles/dock.json; discovers apps through Quickshell's
// DesktopEntries and running windows through Hyprland toplevels.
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
        const key = root.normalizeId(id);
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
        return DesktopEntries.heuristicLookup(id) || null;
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
                        const id = root.normalizeId(data.pinned[i]);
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

    // Move a pinned app to a final index in the pinned list (drag reorder).
    function reorderPin(id, targetIndex) {
        const key = root.normalizeId(id);
        const from = root.pinned.indexOf(key);
        if (from === -1)
            return "not pinned";
        const next = root.pinned.slice();
        next.splice(from, 1);
        const target = Math.max(0, Math.min(next.length, Number(targetIndex) || 0));
        next.splice(target, 0, key);
        if (next.join("\u0000") === root.pinned.join("\u0000"))
            return "unchanged";
        root.pinned = next;
        root.saveState();
        return "moved";
    }

    function entryId(entry) {
        return entry ? root.normalizeId(entry.id) : "";
    }

    function iconFor(item) {
        const entry = item && item.entry ? item.entry : null;
        if (entry && entry.icon) {
            const icon = Quickshell.iconPath(entry.icon, true);
            if (icon.length > 0)
                return icon;
        }
        const key = item && item.key ? String(item.key) : "";
        const themed = key ? Quickshell.iconPath(key, true) : "";
        if (themed.length > 0)
            return themed;
        const name = item && item.name ? String(item.name).toLowerCase() : "";
        const byName = name ? Quickshell.iconPath(name, true) : "";
        if (byName.length > 0)
            return byName;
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
        try {
            const workspaceId = Hyprland.focusedWorkspace ? Hyprland.focusedWorkspace.id : -1;
            if (win.minimized && workspaceId >= 1) {
                Hyprland.dispatch('hl.dsp.window.move({ workspace = "' + workspaceId
                    + '", window = "address:' + address + '" })');
            }
            if (Hyprland.usingLua)
                Hyprland.dispatch('hl.dsp.focus({ window = hl.get_window("address:' + address + '") })');
            else
                Hyprland.dispatch("focuswindow address:" + address);
        } catch (e) {
            console.warn("DockService: focusWindow failed: " + e);
        }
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
        let activeIndex = -1;
        for (let i = 0; i < ranked.length; i++) {
            if (ranked[i].activated) {
                activeIndex = i;
                break;
            }
        }
        const pick = activeIndex >= 0
            ? ranked[(activeIndex + 1) % ranked.length]
            : ranked[0];
        root.focusWindow(pick);
    }

    function cycleItem(item, delta) {
        if (!item)
            return;
        const windows = item.windows || [];
        if (windows.length === 0) {
            if (item.entry)
                root.launchEntry(item.entry);
            return;
        }
        if (windows.length === 1) {
            root.focusWindow(windows[0]);
            return;
        }
        let activeIndex = -1;
        for (let i = 0; i < windows.length; i++) {
            if (windows[i].activated) {
                activeIndex = i;
                break;
            }
        }
        let next;
        if (activeIndex < 0)
            next = delta >= 0 ? 0 : windows.length - 1;
        else
            next = (activeIndex + delta + windows.length) % windows.length;
        root.focusWindow(windows[next]);
    }

    // Pinned apps first in pin order, then running apps in first-seen order.
    readonly property var items: {
        const inputPinned = root.pinned;
        const out = [];
        const byKey = {};
        for (let i = 0; i < inputPinned.length; i++) {
            const key = inputPinned[i];
            const entry = root.entryForId(key);
            if (!entry)
                continue;
            const item = {
                key: key,
                pinned: true,
                entry: entry,
                windows: []
            };
            byKey[key] = item;
            out.push(item);
        }
        const toplevels = Hyprland.toplevels ? Hyprland.toplevels.values : [];
        for (let t = 0; t < toplevels.length; t++) {
            const toplevel = toplevels[t];
            const wayland = toplevel.wayland;
            if (!wayland || !wayland.appId)
                continue;
            const ipc = toplevel.lastIpcObject || {};
            if (ipc.parent && !(toplevel.workspace && toplevel.workspace.name === "special:minimized"))
                continue;
            const entry = root.entryForAppId(wayland.appId);
            if (entry && entry.noDisplay)
                continue;
            const key = entry ? root.entryId(entry) : root.normalizeId(wayland.appId);
            if (!key)
                continue;
            let item = byKey[key];
            if (!item) {
                item = {
                    key: key,
                    pinned: root.isPinned(key),
                    entry: entry,
                    windows: []
                };
                byKey[key] = item;
                out.push(item);
            }
            const workspace = toplevel.workspace || null;
            item.windows.push({
                address: String((ipc && ipc.address) || toplevel.address || ""),
                title: String((ipc && ipc.title) || ""),
                workspaceId: workspace ? workspace.id : -1,
                workspaceName: workspace ? String(workspace.name || "") : "",
                minimized: !!workspace && workspace.name === "special:minimized",
                activated: toplevel.activated === true || (ipc && ipc.activated === true)
            });
        }
        for (let i = 0; i < out.length; i++) {
            const item = out[i];
            let active = false;
            for (let w = 0; w < item.windows.length; w++) {
                if (item.windows[w].activated) {
                    active = true;
                    break;
                }
            }
            const entry = item.entry;
            item.running = item.windows.length > 0;
            item.active = active;
            item.windowCount = item.windows.length;
            item.firstUnpinned = i > 0 && out[i - 1].pinned && !item.pinned;
            item.name = entry && entry.name ? String(entry.name)
                : (item.windows.length > 0 && item.windows[0].title
                    ? String(item.windows[0].title)
                    : item.key);
            item.comment = entry && entry.comment ? String(entry.comment) : "";
        }
        return out;
    }

    function itemForId(id) {
        const key = root.normalizeId(id);
        const list = root.items;
        for (let i = 0; i < list.length; i++) {
            if (list[i].key === key)
                return list[i];
        }
        return null;
    }

    function isRunning(id) {
        const item = root.itemForId(id);
        return item ? item.running === true : false;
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
