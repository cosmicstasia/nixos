// Persistent bar layout: widget order in the left, centre and right sections,
// tray icon order, pinned/hidden tray items, and whether the tray drawer is
// expanded.
pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: root

    readonly property var defaultSections: ({
        left: ["nixos", "workspaces", "title"],
        center: ["clock"],
        right: [
            "recording", "media", "tray", "volume", "network", "bluetooth",
            "pods", "tailscale", "screentime", "battery", "notifications", "power"
        ]
    })
    readonly property string statePath: (Quickshell.env("XDG_STATE_HOME")
        || Quickshell.env("HOME") + "/.local/state") + "/dotfiles/bar.json"

    property var sections: ({
        left: ["nixos", "workspaces", "title"],
        center: ["clock"],
        right: [
            "recording", "media", "tray", "volume", "network", "bluetooth",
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

    Component.onCompleted: Quickshell.execDetached([
        "mkdir", "-p", root.statePath.replace(/\/[^/]*$/, "")
    ])

    function normalizeSections(value) {
        const defaults = root.defaultSections;
        const known = defaults.left.concat(defaults.center, defaults.right);
        const out = { left: [], center: [], right: [] };
        const used = {};
        const names = ["left", "center", "right"];

        function take(list, section) {
            if (!Array.isArray(list))
                return;
            for (let i = 0; i < list.length; i++) {
                const id = String(list[i] || "");
                if (known.indexOf(id) !== -1 && !used[id]) {
                    used[id] = true;
                    out[section].push(id);
                }
            }
        }

        if (value && typeof value === "object") {
            for (let s = 0; s < names.length; s++)
                take(value[names[s]], names[s]);
        }

        // Add newly introduced defaults to their home sections.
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
            root.trayOrder = root.normalizeIdList(raw.trayOrder);
            root.trayPinned = root.normalizeIdList(raw.trayPinned);
            root.trayHidden = root.normalizeIdList(raw.trayHidden);
            root.trayExpanded = raw.trayExpanded === true;
        } catch (e) {
            // Keep the defaults if the state file is missing or malformed.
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
        root.trayOrder = root.normalizeIdList(order);
        root.save();
    }

    function isTrayPinned(id) {
        return root.trayPinned.indexOf(String(id || "")) !== -1;
    }

    function isTrayHidden(id) {
        return root.trayHidden.indexOf(String(id || "")) !== -1;
    }

    function toggleTrayPinned(id) {
        const key = String(id || "");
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
        const key = String(id || "");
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
                rank: Object.prototype.hasOwnProperty.call(rank, item.id)
                    ? rank[item.id] : order.length + index
            };
        });
        ranked.sort(function (a, b) {
            const diff = a.rank - b.rank;
            return diff !== 0 ? diff : a.index - b.index;
        });
        return ranked.map(function (entry) { return entry.item; });
    }
}
