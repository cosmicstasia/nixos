// The long-lived plugin host. Instantiated once by shell.qml.
//
// - Panels/overlays are lazy: a Loader is only active while a plugin is open
//   (or after its first open when the manifest says keepLoaded: true).
// - Services are mounted while enabled.
// - Exposes the shared `plugins` IPC target:
//     qs -c main ipc call plugins open <id>
//     qs -c main ipc call plugins close <id>
//     qs -c main ipc call plugins toggle <id>
//     qs -c main ipc call plugins call <id> <action>
//     qs -c main ipc call plugins list
//     qs -c main ipc call plugins rescan
import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import ".."

Item {
    id: root
    visible: false
    width: 0
    height: 0

    // pluginId -> true while summoned.
    property var openPanels: ({})
    // pluginId -> true once it has been loaded at least once (keepLoaded keeps
    // the Loader active after close).
    property var loadedOnce: ({})
    // pluginId -> queued payload string for the next open().
    property var pendingPayloads: ({})
    // pluginId -> live panel/overlay item.
    property var panelItems: ({})
    // pluginId -> live service item.
    property var serviceItems: ({})

    // Opened by a shortcut or the launcher rather than its bar icon: hang the
    // panel from the icon on the focused screen all the same.
    function anchorToIcon(id) {
        if (Ui.popoverOwner === id && Ui.popoverAnchor)
            return;
        var icons = PluginRegistry.barWidgetInstances[id] || [];
        var focused = Hyprland.focusedMonitor ? Hyprland.focusedMonitor.name : "";
        var icon = icons.find(item => item && item.bar && item.bar.screen && item.bar.screen.name === focused)
            || icons[0] || null;
        if (icon)
            Ui.setPopoverAnchor(id, icon);
    }

    Component.onCompleted: PluginRegistry.host = root
    Component.onDestruction: {
        if (PluginRegistry.host === root)
            PluginRegistry.host = null
    }

    function setInMap(map, key, value) {
        var next = {};
        for (var existing in map) {
            if (existing !== key)
                next[existing] = map[existing];
        }
        if (value !== undefined && value !== null)
            next[key] = value;
        return next;
    }

    function hasPanelKind(id) {
        return PluginRegistry.hasKind(id, "panel") || PluginRegistry.hasKind(id, "overlay");
    }

    function setPayload(id, payload) {
        root.pendingPayloads = root.setInMap(root.pendingPayloads, id, payload);
    }

    function takePayload(id) {
        var payload = root.pendingPayloads[id];
        root.pendingPayloads = root.setInMap(root.pendingPayloads, id, null);
        return payload === undefined || payload === null ? "" : String(payload);
    }

    function attach(pluginId, item) {
        if (!item)
            return;
        if ("pluginId" in item)
            item.pluginId = pluginId;
        if ("pluginHost" in item)
            item.pluginHost = root;
        if ("manifest" in item)
            item.manifest = PluginRegistry.manifestFor(pluginId);
        if ("payload" in item) {
            var queued = root.pendingPayloads[pluginId];
            item.payload = queued === undefined || queued === null ? "" : String(queued);
        }
        if (item.closed && typeof item.closed.connect === "function") {
            item.closed.connect(function() { root.markClosed(pluginId); });
        }
    }

    function deliverOpen(pluginId, item) {
        if (!item)
            return;
        var payload = root.pendingPayloads[pluginId];
        if (payload === undefined)
            return;
        root.pendingPayloads = root.setInMap(root.pendingPayloads, pluginId, null);
        if (typeof item.open === "function") {
            try {
                item.open(String(payload));
            } catch (e) {
                console.warn("PluginHost: " + pluginId + ".open() threw: " + e);
            }
        } else if ("opened" in item) {
            item.opened = true;
        }
    }

    function openPlugin(pluginId, payload) {
        var id = String(pluginId || "");
        var manifest = PluginRegistry.manifestFor(id);
        if (!manifest || !PluginRegistry.isEnabled(id)) {
            console.warn("PluginHost: unknown or disabled plugin: " + id);
            return false;
        }
        if (manifest.__isBuiltin) {
            console.warn("PluginHost: " + id + " is a built-in handled by the shell");
            return false;
        }
        if (root.hasPanelKind(id)) {
            root.opening = id;
            Ui.closePopups("plugin");
            root.opening = "";
            root.anchorToIcon(id);
            root.setPayload(id, payload === undefined ? "" : String(payload));
            root.loadedOnce = root.setInMap(root.loadedOnce, id, true);
            root.openPanels = root.setInMap(root.openPanels, id, true);
            var item = root.panelItems[id];
            if (item)
                root.deliverOpen(id, item);
            return true;
        }
        if (PluginRegistry.hasKind(id, "bar-widget")) {
            return PluginRegistry.openBarWidget(id);
        }
        // Service plugins can opt into the same open/close contract (the dock
        // service uses it for its app-grid overlay).
        if (PluginRegistry.hasKind(id, "service")) {
            var service = root.serviceItems[id];
            if (service && typeof service.open === "function") {
                root.openPanels = root.setInMap(root.openPanels, id, true);
                try {
                    service.open(payload === undefined ? "" : String(payload));
                    return true;
                } catch (e) {
                    console.warn("PluginHost: " + id + ".open() threw: " + e);
                    root.openPanels = root.setInMap(root.openPanels, id, false);
                }
            }
            return false;
        }
        return false;
    }

    // Any other popup opening replaces an open plugin panel.
    property string opening: ""
    Connections {
        target: Ui
        function onPopupOpened(name) {
            for (var id in root.openPanels) {
                if (root.openPanels[id] === true && id !== root.opening && root.hasPanelKind(id))
                    root.closePlugin(id);
            }
        }
    }

    function closePlugin(pluginId) {
        var id = String(pluginId || "");
        if (PluginRegistry.hasKind(id, "bar-widget") && !root.hasPanelKind(id))
            return PluginRegistry.closeBarWidget(id);
        if (!root.hasPanelKind(id) && PluginRegistry.hasKind(id, "service")) {
            var service = root.serviceItems[id];
            if (service && typeof service.close === "function") {
                try {
                    service.close();
                } catch (e) {
                    console.warn("PluginHost: " + id + ".close() threw: " + e);
                }
            }
            root.openPanels = root.setInMap(root.openPanels, id, false);
            root.pendingPayloads = root.setInMap(root.pendingPayloads, id, null);
            return true;
        }
        var item = root.panelItems[id];
        if (item && typeof item.close === "function") {
            try {
                item.close();
            } catch (e) {
                console.warn("PluginHost: " + id + ".close() threw: " + e);
            }
        } else if (item && "opened" in item) {
            item.opened = false;
        }
        root.openPanels = root.setInMap(root.openPanels, id, false);
        root.pendingPayloads = root.setInMap(root.pendingPayloads, id, null);
        root.forgetIcon(id);
        return true;
    }

    // The next open may come from a shortcut, on another screen.
    function forgetIcon(id) {
        if (Ui.popoverOwner === id)
            Ui.setPopoverAnchor("", null);
    }

    // Called when a panel closes itself (Escape, scrim click, etc.) so the
    // Loader can unload non-keepLoaded content without re-running close().
    function markClosed(pluginId) {
        var id = String(pluginId || "");
        root.openPanels = root.setInMap(root.openPanels, id, false);
        root.pendingPayloads = root.setInMap(root.pendingPayloads, id, null);
        root.forgetIcon(id);
    }

    function isOpen(pluginId) {
        var id = String(pluginId || "");
        var item = root.panelItems[id];
        if (item && item.opened !== undefined)
            return item.opened === true;
        var service = root.serviceItems[id];
        if (service && service.opened !== undefined)
            return service.opened === true;
        return root.openPanels[id] === true;
    }

    function togglePlugin(pluginId, payload) {
        return root.isOpen(pluginId) ? root.closePlugin(pluginId) : root.openPlugin(pluginId, payload);
    }

    function callPlugin(pluginId, action, arg) {
        var id = String(pluginId || "");
        var method = String(action || "");
        if (method.length === 0)
            return "unknown";
        var candidates = [
            root.panelItems[id],
            root.serviceItems[id],
            PluginRegistry.barWidgetItem(id)
        ];
        for (var i = 0; i < candidates.length; i++) {
            var item = candidates[i];
            if (item && typeof item[method] === "function") {
                try {
                    var result = item[method](arg);
                    return result === undefined || result === null ? "ok" : String(result);
                } catch (e) {
                    console.warn("PluginHost: " + id + "." + method + "() threw: " + e);
                    return "error";
                }
            }
        }
        return "unknown";
    }

    // -------------------------------------------------------- panel loaders

    Repeater {
        model: PluginRegistry.panelPlugins()

        Loader {
            id: panelLoader
            required property string modelData
            readonly property string pluginId: modelData
            active: root.openPanels[pluginId] === true
                || (root.loadedOnce[pluginId] === true && PluginRegistry.keepLoaded(pluginId))
            source: PluginRegistry.entryPointUrl(pluginId, PluginRegistry.primaryLoaderKind(PluginRegistry.manifestFor(pluginId)))
            asynchronous: true

            onLoaded: {
                if (!item)
                    return;
                root.attach(pluginId, item);
                root.panelItems = root.setInMap(root.panelItems, pluginId, item);
                root.deliverOpen(pluginId, item);
            }
            onActiveChanged: {
                if (!active)
                    root.panelItems = root.setInMap(root.panelItems, pluginId, null);
            }
            onStatusChanged: {
                if (status === Loader.Error) {
                    console.warn("PluginHost: panel plugin " + pluginId + " failed to load");
                    root.markClosed(pluginId);
                }
            }
            Component.onDestruction: {
                if (item)
                    root.panelItems = root.setInMap(root.panelItems, pluginId, null);
            }
        }
    }

    // ------------------------------------------------------ service loaders

    Repeater {
        model: PluginRegistry.servicePlugins()

        Loader {
            id: serviceLoader
            required property string modelData
            readonly property string pluginId: modelData
            visible: false
            active: true
            source: PluginRegistry.entryPointUrl(pluginId, "service")
            asynchronous: true

            onLoaded: {
                if (!item)
                    return;
                root.attach(pluginId, item);
                root.serviceItems = root.setInMap(root.serviceItems, pluginId, item);
            }
            onStatusChanged: {
                if (status === Loader.Error)
                    console.warn("PluginHost: service plugin " + pluginId + " failed to load");
            }
            Component.onDestruction: {
                if (item)
                    root.serviceItems = root.setInMap(root.serviceItems, pluginId, null);
            }
        }
    }

    // --------------------------------------------------------------- IPC

    IpcHandler {
        target: "plugins"

        function open(id: string): string {
            return root.openPlugin(id, "") ? "ok" : "unknown";
        }

        function openPayload(id: string, payload: string): string {
            return root.openPlugin(id, payload) ? "ok" : "unknown";
        }

        function close(id: string): string {
            return root.closePlugin(id) ? "ok" : "unknown";
        }

        function toggle(id: string): string {
            return root.togglePlugin(id, "") ? "ok" : "unknown";
        }

        function togglePayload(id: string, payload: string): string {
            return root.togglePlugin(id, payload) ? "ok" : "unknown";
        }

        function call(id: string, action: string): string {
            return root.callPlugin(id, action, "");
        }

        function callArg(id: string, action: string, arg: string): string {
            return root.callPlugin(id, action, arg);
        }

        function list(): string {
            return JSON.stringify(PluginRegistry.pluginList());
        }

        function rescan(): string {
            PluginRegistry.scan();
            return "ok";
        }

        function ping(): string {
            return "ok";
        }
    }
}
