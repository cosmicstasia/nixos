// Persistent bar layout: widget order in the left, centre and right sections,
// tray icon order, pinned/hidden tray items, and whether the tray drawer is
// expanded.
pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import "services"

Singleton {
    id: root

    readonly property var defaultSections: ({
        left: ["nixos", "workspaces", "title"],
        center: ["clock"],
        right: [
            "media", "tray", "volume", "network", "bluetooth",
            "pods", "tailscale", "screentime", "battery", "notifications", "power"
        ]
    })
    readonly property string statePath: (Quickshell.env("XDG_STATE_HOME")
        || Quickshell.env("HOME") + "/.local/state") + "/dotfiles/bar.json"

    property var sections: ({
        left: ["nixos", "workspaces", "title"],
        center: ["clock"],
        right: [
            "media", "tray", "volume", "network", "bluetooth",
            "pods", "tailscale", "screentime", "battery", "notifications", "power"
        ]
    })
    readonly property var leftOrder: sections.left || []
    readonly property var centerOrder: sections.center || []
    readonly property var rightOrder: sections.right || []
    property var trayOrder: []
    property var trayPinned: []
    property var trayHidden: []
    property bool trayExpanded: false

    FileView {
        id: storage
        path: root.statePath
        printErrors: false
        onLoaded: root.load()
    }

    Component.onCompleted: {
        Quickshell.execDetached([
            "mkdir", "-p", root.statePath.replace(/\/[^/]*$/, "")
        ]);
        // Pick up shell.json extras even if its FileView finished before this
        // singleton connected to ShellConfig.revision.
        root.load();
    }

    Connections {
        target: ShellConfig
        function onRevisionChanged() {
            root.load();
        }
    }

    Connections {
        target: PluginRegistry
        function onRevisionChanged() {
            root.load();
        }
    }

    function homeSection(id) {
        const defaults = root.defaultSections;
        const names = ["left", "center", "right"];
        for (let s = 0; s < names.length; s++) {
            if (defaults[names[s]].indexOf(id) !== -1)
                return names[s];
        }
        const configured = ShellConfig.sectionFor(id);
        if (configured !== "")
            return configured;
        return "right";
    }

    function normalizeSections(value) {
        const defaults = root.defaultSections;
        const out = { left: [], center: [], right: [] };
        const used = {};
        const names = ["left", "center", "right"];

        function take(list, section) {
            if (!Array.isArray(list))
                return;
            for (let i = 0; i < list.length; i++) {
                const id = String(list[i] || "");
                // Keep unknown ids saved from an earlier layout: the plugin may
                // not be discovered yet (or temporarily unavailable), and
                // dropping it would lose the owner's drag position when it
                // returns. Hidden slots are harmless until then.
                if (id !== "" && !used[id]) {
                    used[id] = true;
                    out[section].push(id);
                }
            }
        }

        // Saved drag order always wins for widgets already in bar.json.
        if (value && typeof value === "object") {
            for (let s = 0; s < names.length; s++)
                take(value[names[s]], names[s]);
        }

        // shell.json supplies explicit placement/settings for anything the
        // saved layout does not already place, in the section it names.
        const extraEntries = ShellConfig.layoutEntries();
        for (let i = 0; i < extraEntries.length; i++) {
            const entry = extraEntries[i];
            const id = String(entry.entry.id || "");
            if (id === "" || used[id])
                continue;
            used[id] = true;
            const section = names.indexOf(entry.section) !== -1 ? entry.section : homeSection(id);
            out[section].push(id);
        }

        // Add newly introduced built-in defaults to their home sections.
        for (let s = 0; s < names.length; s++) {
            const name = names[s];
            const home = defaults[name];
            for (let i = 0; i < home.length; i++) {
                const id = home[i];
                if (!used[id]) {
                    used[id] = true;
                    out[name].push(id);
                }
            }
        }

        // Shipped plugin bar widgets appear by default in the section named
        // by their manifest unless disabled or defaultVisible: false. They are
        // appended after the built-in defaults, whose order stays unchanged.
        const pluginDefaults = PluginRegistry.defaultBarWidgets();
        for (let i = 0; i < pluginDefaults.length; i++) {
            const entry = pluginDefaults[i];
            const id = String(entry.id || "");
            if (id === "" || used[id])
                continue;
            used[id] = true;
            // Next to the widget it names, wherever that has been moved to.
            const host = entry.after
                ? names.find(name => out[name].indexOf(entry.after) !== -1) : undefined;
            if (host) {
                out[host].splice(out[host].indexOf(entry.after) + 1, 0, id);
                continue;
            }
            const section = names.indexOf(entry.section) !== -1 ? entry.section : "right";
            out[section].push(id);
        }
        return out;
    }

    function normalizeIdList(value) {
        const out = [];
        if (!Array.isArray(value))
            return out;
        for (let i = 0; i < value.length; i++) {
            const id = String(value[i] || "");
            if (id !== "" && out.indexOf(id) === -1)
                out.push(id);
        }
        return out;
    }

    function load() {
        try {
            const raw = JSON.parse(storage.text());
            if (raw.sections && typeof raw.sections === "object") {
                root.sections = root.normalizeSections(raw.sections);
            } else if (Array.isArray(raw.rightOrder)) {
                root.sections = root.normalizeSections({
                    left: root.defaultSections.left,
                    center: root.defaultSections.center,
                    right: raw.rightOrder
                });
            } else {
                root.sections = root.normalizeSections(root.defaultSections);
            }
            root.trayOrder = root.trayKeys(raw.trayOrder);
            root.trayPinned = root.trayKeys(raw.trayPinned);
            root.trayHidden = root.trayKeys(raw.trayHidden);
            root.trayExpanded = raw.trayExpanded === true;
        } catch (e) {
            // Keep the defaults if the state file is missing or malformed.
            root.sections = root.normalizeSections(root.defaultSections);
        }
    }

    function save() {
        storage.setText(JSON.stringify({
            sections: root.sections,
            trayOrder: root.trayOrder,
            trayPinned: root.trayPinned,
            trayHidden: root.trayHidden,
            trayExpanded: root.trayExpanded
        }, null, 2));
    }

    function sectionOf(id) {
        const names = ["left", "center", "right"];
        for (let i = 0; i < names.length; i++) {
            const list = root.sections[names[i]] || [];
            if (list.indexOf(id) !== -1)
                return names[i];
        }
        return "";
    }

    function moveWidget(id, targetSection, index) {
        const next = {
            left: (root.sections.left || []).slice(),
            center: (root.sections.center || []).slice(),
            right: (root.sections.right || []).slice()
        };
        const names = ["left", "center", "right"];
        for (let i = 0; i < names.length; i++) {
            const at = next[names[i]].indexOf(id);
            if (at !== -1)
                next[names[i]].splice(at, 1);
        }
        if (!next[targetSection])
            return;
        const list = next[targetSection];
        const pos = Math.max(0, Math.min(index, list.length));
        list.splice(pos, 0, id);
        root.sections = root.normalizeSections(next);
        root.save();
    }

    function setTrayOrder(order) {
        // Keep the place of apps that are not running right now.
        const next = root.trayKeys(order);
        root.trayOrder = next.concat(root.trayOrder.filter(id => next.indexOf(id) === -1));
        root.save();
    }

    // Electron numbers its tray ids afresh ("Notion_status_icon_16"), so drop
    // the number or a pin is forgotten the next time the icon appears.
    function trayKey(id) {
        return String(id || "").replace(/_status_icon_\d+$/, "_status_icon");
    }

    function trayKeys(list) {
        return root.normalizeIdList(Array.isArray(list) ? list.map(root.trayKey) : list);
    }

    function isTrayPinned(id) {
        return root.trayPinned.indexOf(root.trayKey(id)) !== -1;
    }

    function isTrayHidden(id) {
        return root.trayHidden.indexOf(root.trayKey(id)) !== -1;
    }

    function toggleTrayPinned(id) {
        const key = root.trayKey(id);
        if (!key)
            return;
        const p = root.trayPinned.slice();
        const h = root.trayHidden.slice();
        const pi = p.indexOf(key);
        if (pi !== -1) {
            p.splice(pi, 1);
        } else {
            p.push(key);
            const hi = h.indexOf(key);
            if (hi !== -1)
                h.splice(hi, 1);
        }
        root.trayPinned = p;
        root.trayHidden = h;
        root.save();
    }

    function toggleTrayHidden(id) {
        const key = root.trayKey(id);
        if (!key)
            return;
        const p = root.trayPinned.slice();
        const h = root.trayHidden.slice();
        const hi = h.indexOf(key);
        if (hi !== -1) {
            h.splice(hi, 1);
        } else {
            h.push(key);
            const pi = p.indexOf(key);
            if (pi !== -1)
                p.splice(pi, 1);
        }
        root.trayPinned = p;
        root.trayHidden = h;
        root.save();
    }

    function setTrayExpanded(value) {
        root.trayExpanded = value === true;
        root.save();
    }

    function toggleTrayExpanded() {
        root.setTrayExpanded(!root.trayExpanded);
    }

    // Keep persisted tray order first; newly appeared items go after existing
    // ones in the order the tray service reported them.
    function sortedTrayItems(values) {
        const list = (values || []).slice();
        const order = root.trayOrder || [];
        const rank = {};
        for (let i = 0; i < order.length; i++)
            rank[order[i]] = i;
        const ranked = list.map(function (item, index) {
            return {
                item: item,
                index: index,
                rank: Object.prototype.hasOwnProperty.call(rank, root.trayKey(item.id))
                    ? rank[root.trayKey(item.id)] : order.length + index
            };
        });
        ranked.sort(function (a, b) {
            const diff = a.rank - b.rank;
            return diff !== 0 ? diff : a.index - b.index;
        });
        return ranked.map(function (entry) { return entry.item; });
    }
}
