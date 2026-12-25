pragma Singleton
// User shell configuration (~/.config/quickshell/shell.json), watched live.
//
// This file only supplies optional overrides and per-widget settings. Every
// discovered plugin and its default bar widget (manifest barWidget.defaultSection,
// unless barWidget.defaultVisible is false) is on out of the box. The persistent
// drag-and-drop layout in ~/.local/state/dotfiles/bar.json (BarState.qml) always
// keeps priority: shell.json can add a plugin widget, disable a plugin or move a
// default, but it never reorders widgets the owner has arranged.
//
// Supported shape:
//   {
//     "version": 1,
//     "bar": {
//       "layout": {
//         "left":   [ "reminders", { "id": "weather", "units": "C" } ],
//         "center": [],
//         "right":  [ "agents" ]
//       }
//     },
//     "plugins": [ "weather" ],
//     "disabledPlugins": [ "speedtest" ]
//   }
//
// Entries in bar.layout may be bare id strings or objects with an `id` plus
// per-widget settings. All discovered plugins are enabled by default;
// disabledPlugins[] turns one off, and plugins[] explicitly force-enables a
// plugin (overriding disabledPlugins[] if both list it).
import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: root

    readonly property string configPath: (Quickshell.env("XDG_CONFIG_HOME")
        || (Quickshell.env("HOME") + "/.config")) + "/quickshell/shell.json"
    readonly property var emptyConfig: ({
        version: 1,
        bar: { layout: { left: [], center: [], right: [] } },
        plugins: [],
        disabledPlugins: []
    })

    property var config: root.emptyConfig
    property int revision: 0

    function isPlainObject(value) {
        return value !== null && typeof value === "object" && !Array.isArray(value);
    }

    function normalizeEntry(entry) {
        if (typeof entry === "string") {
            var id = entry.trim();
            return id.length > 0 ? { id: id } : null;
        }
        if (!isPlainObject(entry) || entry.id === undefined || entry.id === null)
            return null;
        var id = String(entry.id).trim();
        if (id.length === 0)
            return null;
        var copy = {};
        for (var key in entry)
            copy[key] = entry[key];
        copy.id = id;
        return copy;
    }

    function normalizeSection(list) {
        var out = [];
        if (!Array.isArray(list))
            return out;
        var seen = {};
        for (var i = 0; i < list.length; i++) {
            var entry = normalizeEntry(list[i]);
            if (!entry || seen[entry.id])
                continue;
            seen[entry.id] = true;
            out.push(entry);
        }
        return out;
    }

    function normalizeIdList(list) {
        var out = [];
        if (!Array.isArray(list))
            return out;
        for (var i = 0; i < list.length; i++) {
            var value = list[i];
            if (isPlainObject(value))
                value = value.id;
            if (value === undefined || value === null)
                continue;
            var id = String(value).trim();
            if (id.length > 0 && out.indexOf(id) === -1)
                out.push(id);
        }
        return out;
    }

    function normalizeConfig(raw) {
        var out = {
            version: 1,
            bar: { layout: { left: [], center: [], right: [] } },
            plugins: [],
            disabledPlugins: []
        };
        if (!isPlainObject(raw))
            return out;
        out.plugins = normalizeIdList(raw.plugins);
        out.disabledPlugins = normalizeIdList(raw.disabledPlugins);
        if (isPlainObject(raw.bar) && isPlainObject(raw.bar.layout)) {
            out.bar.layout.left = normalizeSection(raw.bar.layout.left);
            out.bar.layout.center = normalizeSection(raw.bar.layout.center);
            out.bar.layout.right = normalizeSection(raw.bar.layout.right);
        }
        return out;
    }

    function load() {
        var text = "";
        try {
            text = String(configFile.text() || "");
        } catch (e) {
            text = "";
        }
        if (text.trim().length === 0) {
            root.config = root.emptyConfig;
            root.revision++;
            return;
        }
        try {
            root.config = root.normalizeConfig(JSON.parse(text));
            root.revision++;
        } catch (e) {
            console.warn("shell.json parse failed, keeping existing defaults:", e);
        }
    }

    FileView {
        id: configFile
        path: root.configPath
        watchChanges: true
        printErrors: false
        onLoaded: root.load()
        onLoadFailed: root.load()
        onFileChanged: reload()
    }

    function layoutSection(section) {
        var layout = root.config && root.config.bar && root.config.bar.layout;
        return layout && Array.isArray(layout[section]) ? layout[section] : [];
    }

    function layoutEntries() {
        var out = [];
        var sections = ["left", "center", "right"];
        for (var s = 0; s < sections.length; s++) {
            var entries = layoutSection(sections[s]);
            for (var i = 0; i < entries.length; i++)
                out.push({ section: sections[s], entry: entries[i] });
        }
        return out;
    }

    function layoutIds() {
        var out = [];
        var entries = layoutEntries();
        for (var i = 0; i < entries.length; i++)
            out.push(entries[i].entry.id);
        return out;
    }

    function isInBarLayout(id) {
        return layoutIds().indexOf(String(id)) !== -1;
    }

    function sectionFor(id) {
        var key = String(id);
        var sections = ["left", "center", "right"];
        for (var s = 0; s < sections.length; s++) {
            var entries = layoutSection(sections[s]);
            for (var i = 0; i < entries.length; i++) {
                if (entries[i].id === key)
                    return sections[s];
            }
        }
        return "";
    }

    function entryFor(id) {
        var key = String(id);
        var sections = ["left", "center", "right"];
        for (var s = 0; s < sections.length; s++) {
            var entries = layoutSection(sections[s]);
            for (var i = 0; i < entries.length; i++) {
                if (entries[i].id === key)
                    return entries[i];
            }
        }
        return null;
    }

    function settingsFor(id) {
        var entry = entryFor(id);
        if (!entry)
            return ({});
        var out = {};
        for (var key in entry) {
            if (key !== "id")
                out[key] = entry[key];
        }
        return out;
    }

    function isDisabled(id) {
        var key = String(id);
        return (root.config.disabledPlugins || []).indexOf(key) !== -1;
    }

    function isListed(id) {
        var key = String(id);
        return (root.config.plugins || []).indexOf(key) !== -1;
    }

    // plugins[] is an explicit opt-in/override, independent of bar placement.
    function isExplicitlyEnabled(id) {
        return isListed(id);
    }
}
