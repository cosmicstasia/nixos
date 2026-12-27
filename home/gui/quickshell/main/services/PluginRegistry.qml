pragma Singleton
// Discovers and describes every plugin shipped under plugins/<name>/manifest.json.
//
// Discovery is a directory scan through `sh` globbing, so adding a new plugin
// directory needs no list edited in code. The shell's existing pieces are
// registered as built-in manifests too; their entry points point at the
// existing files at the shell root and they are never re-instantiated by the
// plugin host.
//
// Manifests are validated before registration (safe ids and relative entry
// points only). Every discovered plugin is enabled by default; disabledPlugins[]
// turns one off, and plugins[] can still explicitly force-enable a plugin (even
// one also listed in disabledPlugins[]) or document intent in shell.json.
import QtQuick
import Quickshell
import Quickshell.Io
import ".."

Singleton {
    id: root

    readonly property string shellDir: Quickshell.shellDir || ""
    readonly property string pluginsDir: shellDir + "/plugins"

    // { pluginId: manifest } — manifests carry __sourceDir/__isBuiltin.
    property var plugins: ({})
    readonly property var installedPlugins: root.plugins
    property int revision: 0
    property bool scanning: false
    property bool ready: false
    property var host: null

    // Non-visual bar widget instances registered by Bar.qml's plugin slots.
    property var barWidgetInstances: ({})

    property var _readers: []
    property int _scanGeneration: 0

    signal scanFinished()

    function isPlainObject(value) {
        return value !== null && typeof value === "object" && !Array.isArray(value);
    }

    function isSafeEntryPoint(value) {
        if (typeof value !== "string" || value.length === 0)
            return false;
        if (value.charAt(0) === "/" || value.indexOf("\\") !== -1)
            return false;
        if (value.indexOf("..") !== -1)
            return false;
        return !/[\x00-\x1f]/.test(value);
    }

    function validateManifest(raw, relativePath) {
        if (!isPlainObject(raw)) {
            console.warn("PluginRegistry: manifest is not an object at " + relativePath);
            return null;
        }
        if (raw.schemaVersion !== undefined && raw.schemaVersion !== 1) {
            console.warn("PluginRegistry: unsupported schemaVersion at " + relativePath);
            return null;
        }
        var id = String(raw.id === undefined || raw.id === null ? "" : raw.id);
        if (id.length === 0 || id === "." || id === ".." || id === "__proto__"
                || id === "constructor" || id === "prototype"
                || id.indexOf("/") !== -1 || id.indexOf("\\") !== -1
                || /[\x00-\x1f]/.test(id)) {
            console.warn("PluginRegistry: invalid plugin id '" + id + "' at " + relativePath);
            return null;
        }
        if (!Array.isArray(raw.kinds) || raw.kinds.length === 0) {
            console.warn("PluginRegistry: kinds must be a non-empty array at " + relativePath);
            return null;
        }
        for (var k = 0; k < raw.kinds.length; k++) {
            if (typeof raw.kinds[k] !== "string" || raw.kinds[k].length === 0) {
                console.warn("PluginRegistry: invalid kind at " + relativePath);
                return null;
            }
        }
        if (raw.entryPoint !== undefined && raw.entryPoint !== null
                && raw.entryPoint !== "" && !isSafeEntryPoint(raw.entryPoint)) {
            console.warn("PluginRegistry: unsafe entryPoint at " + relativePath);
            return null;
        }
        if (raw.entryPoints !== undefined && raw.entryPoints !== null) {
            if (!isPlainObject(raw.entryPoints)) {
                console.warn("PluginRegistry: entryPoints must be an object at " + relativePath);
                return null;
            }
            for (var key in raw.entryPoints) {
                if (!isSafeEntryPoint(raw.entryPoints[key])) {
                    console.warn("PluginRegistry: unsafe entryPoints." + key + " at " + relativePath);
                    return null;
                }
            }
        }
        var hasEntry = typeof raw.entryPoint === "string" && raw.entryPoint.length > 0;
        if (!hasEntry && isPlainObject(raw.entryPoints)) {
            for (var entryKey in raw.entryPoints) {
                hasEntry = true;
                break;
            }
        }
        if (!hasEntry && raw.builtin !== true) {
            console.warn("PluginRegistry: missing entryPoint at " + relativePath);
            return null;
        }
        if (raw.barWidget !== undefined && raw.barWidget !== null) {
            if (!isPlainObject(raw.barWidget)) {
                console.warn("PluginRegistry: barWidget must be an object at " + relativePath);
                return null;
            }
            var section = raw.barWidget.defaultSection;
            if (section !== undefined && ["left", "center", "right"].indexOf(String(section)) === -1) {
                console.warn("PluginRegistry: invalid barWidget.defaultSection at " + relativePath);
                return null;
            }
            if (raw.barWidget.defaultVisible !== undefined
                    && typeof raw.barWidget.defaultVisible !== "boolean") {
                console.warn("PluginRegistry: invalid barWidget.defaultVisible at " + relativePath);
                return null;
            }
        }

        var manifest = JSON.parse(JSON.stringify(raw));
        manifest.id = id;
        manifest.name = typeof raw.name === "string" && raw.name.length > 0 ? raw.name : id;
        manifest.kinds = raw.kinds.slice();
        manifest.description = typeof raw.description === "string" ? raw.description : "";
        manifest.keepLoaded = raw.keepLoaded === true;
        manifest.builtin = raw.builtin === true;
        manifest.barWidget = isPlainObject(raw.barWidget) ? JSON.parse(JSON.stringify(raw.barWidget)) : null;
        manifest.__sourcePath = relativePath;
        var slash = relativePath.lastIndexOf("/");
        manifest.__sourceDir = root.pluginsDir + "/" + (slash >= 0 ? relativePath.substring(0, slash) : "");
        manifest.__isBuiltin = manifest.builtin;
        return manifest;
    }

    function clearReaders() {
        for (var i = 0; i < root._readers.length; i++) {
            if (root._readers[i])
                root._readers[i].destroy();
        }
        root._readers = [];
    }

    function scan() {
        if (root.scanning || root.pluginsDir.length === 0)
            return;
        root.scanning = true;
        root.ready = false;
        root._scanGeneration++;
        root.clearReaders();
        root.plugins = ({});
        root.revision++;
        scanProcess.running = false;
        scanProcess.command = [
            "sh", "-c",
            "for d in \"$1\"/*/manifest.json; do [ -f \"$d\" ] && printf '%s\\n' \"$d\"; done",
            "sh", root.pluginsDir
        ];
        scanProcess.running = true;
    }

    function loadManifestPaths(text) {
        var generation = root._scanGeneration;
        var lines = String(text || "").split("\n");
        var prefix = root.pluginsDir.replace(/\/+$/, "") + "/";
        var paths = [];
        for (var i = 0; i < lines.length; i++) {
            var line = lines[i].trim();
            if (line.length === 0)
                continue;
            var relative = line.indexOf(prefix) === 0 ? line.substring(prefix.length) : line;
            if (relative.length > 0 && paths.indexOf(relative) === -1)
                paths.push(relative);
        }
        paths.sort();
        if (generation !== root._scanGeneration)
            return;
        if (paths.length === 0) {
            root.scanning = false;
            root.ready = true;
            root.scanFinished();
            return;
        }
        var remaining = paths.length;
        function finishOne() {
            remaining--;
            if (remaining <= 0 && root.scanning) {
                root.scanning = false;
                root.ready = true;
                root.scanFinished();
            }
        }
        for (var p = 0; p < paths.length; p++) {
            var relativePath = paths[p];
            var reader = manifestReader.createObject(root, {
                relativePath: relativePath,
                baseDir: root.pluginsDir
            });
            if (!reader) {
                finishOne();
                continue;
            }
            reader.manifestLoaded.connect(function(path, raw) {
                if (generation === root._scanGeneration)
                    root.registerManifestFile(path, raw);
                finishOne();
            });
            reader.manifestFailed.connect(function(path) {
                console.warn("PluginRegistry: failed to read " + path);
                finishOne();
            });
            root._readers.push(reader);
        }
    }

    function registerManifestFile(relativePath, raw) {
        var manifest = null;
        try {
            manifest = root.validateManifest(JSON.parse(raw), relativePath);
        } catch (e) {
            console.warn("PluginRegistry: bad manifest at " + relativePath + ": " + e);
            return;
        }
        if (!manifest)
            return;
        var existing = root.plugins[manifest.id];
        if (existing && existing.__sourcePath === relativePath)
            return;
        var next = {};
        for (var key in root.plugins)
            next[key] = root.plugins[key];
        next[manifest.id] = manifest;
        root.plugins = next;
        root.revision++;
    }

    Component {
        id: manifestReader
        PluginManifestReader {}
    }

    Process {
        id: scanProcess
        stdout: StdioCollector {
            id: scanStdout
            waitForEnd: true
        }
        onExited: function(exitCode) {
            root.loadManifestPaths(scanStdout.text || "");
        }
    }

    Component.onCompleted: scan()

    // -------------------------------------------------------------- queries

    function manifestFor(id) {
        return root.plugins[String(id)] || null;
    }

    function has(id) {
        return root.manifestFor(id) !== null;
    }

    function hasKind(id, kind) {
        var manifest = root.manifestFor(id);
        return !!manifest && manifest.kinds.indexOf(kind) !== -1;
    }

    function isBuiltin(id) {
        var manifest = root.manifestFor(id);
        return !!manifest && manifest.__isBuiltin === true;
    }

    function isEnabled(id) {
        var key = String(id);
        var manifest = root.manifestFor(key);
        if (!manifest)
            return false;
        // All discovered plugins are on by default. disabledPlugins[] turns
        // one off, while plugins[] is an explicit override that forces it back
        // on (and remains useful for documenting/settings intent).
        if (ShellConfig.isListed(key))
            return true;
        if (ShellConfig.isDisabled(key))
            return false;
        return true;
    }

    function isBarWidget(id) {
        return root.hasKind(id, "bar-widget");
    }

    function keepLoaded(id) {
        var manifest = root.manifestFor(id);
        return !!(manifest && manifest.keepLoaded === true);
    }

    function barWidgetSection(id) {
        var manifest = root.manifestFor(id);
        if (manifest && isPlainObject(manifest.barWidget)
                && typeof manifest.barWidget.defaultSection === "string")
            return manifest.barWidget.defaultSection;
        return "right";
    }

    function barWidgetDefaultVisible(id) {
        var manifest = root.manifestFor(id);
        if (!manifest || !isPlainObject(manifest.barWidget))
            return true;
        return manifest.barWidget.defaultVisible !== false;
    }

    // Bar widgets shipped by non-builtin plugins that should be placed by
    // default (schema defaultVisible is true unless explicitly false).
    function defaultBarWidgets() {
        var registryRevision = root.revision;
        var shellRevision = ShellConfig.revision;
        var out = [];
        for (var id in root.plugins) {
            var manifest = root.plugins[id];
            if (!manifest || manifest.__isBuiltin)
                continue;
            if (!root.isEnabled(id))
                continue;
            if (manifest.kinds.indexOf("bar-widget") === -1)
                continue;
            if (!root.barWidgetDefaultVisible(id))
                continue;
            if (root.entryPointFor(manifest, "bar-widget").length === 0)
                continue;
            out.push({
                id: id,
                section: root.barWidgetSection(id),
                after: root.isPlainObject(manifest.barWidget)
                    ? String(manifest.barWidget.defaultAfter || "") : ""
            });
        }
        out.sort(function(a, b) { return a.id.localeCompare(b.id); });
        return out;
    }

    function entryPointFor(manifest, kind) {
        if (!manifest)
            return "";
        var entries = manifest.entryPoints;
        if (root.isPlainObject(entries)) {
            var keys;
            if (kind === "bar-widget")
                keys = ["barWidget", "bar-widget", "bar"];
            else if (kind === "bar")
                keys = ["bar", "barWidget"];
            else if (kind === "panel")
                keys = ["panel", "overlay", "menu"];
            else if (kind === "overlay")
                keys = ["overlay", "panel"];
            else if (kind === "service")
                keys = ["service"];
            else
                keys = [String(kind || "")];
            for (var i = 0; i < keys.length; i++) {
                if (typeof entries[keys[i]] === "string" && entries[keys[i]].length > 0)
                    return entries[keys[i]];
            }
            if (typeof manifest.entryPoint === "string" && manifest.entryPoint.length > 0
                    && (kind === "panel" || kind === "overlay" || kind === "bar-widget" || kind === "service"))
                return manifest.entryPoint;
        }
        if (typeof manifest.entryPoint === "string" && manifest.entryPoint.length > 0) {
            // A plugin with several kinds and one entryPoint only claims that
            // file for its primary kind unless the caller asks for it.
            if (kind === undefined || kind === null || kind === "" || manifest.kinds.indexOf(kind) !== -1
                    || (kind === "bar-widget" && manifest.kinds.indexOf("bar-widget") !== -1)
                    || (kind === "panel" && (manifest.kinds.indexOf("panel") !== -1 || manifest.kinds.indexOf("overlay") !== -1))
                    || (kind === "overlay" && (manifest.kinds.indexOf("overlay") !== -1 || manifest.kinds.indexOf("panel") !== -1))
                    || (kind === "service" && manifest.kinds.indexOf("service") !== -1))
                return manifest.entryPoint;
        }
        return "";
    }

    function entryPointUrl(manifestOrId, kind) {
        var manifest = typeof manifestOrId === "string" ? root.manifestFor(manifestOrId) : manifestOrId;
        if (!manifest)
            return "";
        var entry = root.entryPointFor(manifest, kind);
        if (!root.isSafeEntryPoint(entry))
            return "";
        var base = manifest.__isBuiltin ? root.shellDir : (manifest.__sourceDir || "");
        if (!base || base.length === 0)
            return "";
        var resolved = base.replace(/\/+$/, "") + "/" + entry;
        if (resolved.indexOf("..") !== -1)
            return "";
        // The shell's own files go by Quickshell's address for them. Under
        // file:// a plugin would get its own copies of Ui, NotifState and the
        // other singletons, and nothing it set there would reach the shell.
        const own = root.shellDir.replace(/\/+$/, "") + "/";
        const inside = resolved.indexOf(own) === 0;
        return (inside ? "qs:@/qs/" : "file:///")
            + resolved.slice(inside ? own.length : 1).split("/").map(encodeURIComponent).join("/");
    }

    function primaryLoaderKind(manifest) {
        if (!manifest)
            return "";
        if (manifest.kinds.indexOf("overlay") !== -1)
            return "overlay";
        if (manifest.kinds.indexOf("panel") !== -1)
            return "panel";
        if (manifest.kinds.indexOf("bar-widget") !== -1)
            return "bar-widget";
        if (manifest.kinds.indexOf("service") !== -1)
            return "service";
        return manifest.kinds[0] || "";
    }

    function panelPlugins() {
        // Reading revision makes QML bindings re-evaluate after a rescan or a
        // shell.json enable/disable edit.
        var registryRevision = root.revision;
        var shellRevision = ShellConfig.revision;
        var out = [];
        for (var id in root.plugins) {
            var manifest = root.plugins[id];
            if (!manifest || manifest.__isBuiltin)
                continue;
            if (!root.isEnabled(id))
                continue;
            if (manifest.kinds.indexOf("panel") !== -1 || manifest.kinds.indexOf("overlay") !== -1)
                out.push(id);
        }
        out.sort();
        return out;
    }

    function servicePlugins() {
        var registryRevision = root.revision;
        var shellRevision = ShellConfig.revision;
        var out = [];
        for (var id in root.plugins) {
            var manifest = root.plugins[id];
            if (!manifest || manifest.__isBuiltin)
                continue;
            if (!root.isEnabled(id))
                continue;
            if (manifest.kinds.indexOf("service") !== -1
                    && root.entryPointFor(manifest, "service").length > 0)
                out.push(id);
        }
        out.sort();
        return out;
    }

    function pluginList() {
        var registryRevision = root.revision;
        var shellRevision = ShellConfig.revision;
        var out = [];
        for (var id in root.plugins) {
            var manifest = root.plugins[id];
            if (!manifest)
                continue;
            out.push({
                id: id,
                name: manifest.name,
                kinds: manifest.kinds,
                builtin: manifest.__isBuiltin === true,
                enabled: root.isEnabled(id),
                keepLoaded: manifest.keepLoaded === true
            });
        }
        out.sort(function(a, b) { return a.id.localeCompare(b.id); });
        return out;
    }

    // ------------------------------------------------------------- lifecycle

    function open(id, payload) {
        return root.host ? root.host.openPlugin(String(id), payload === undefined ? "" : String(payload)) : false;
    }

    function close(id) {
        return root.host ? root.host.closePlugin(String(id)) : false;
    }

    function toggle(id, payload) {
        return root.host ? root.host.togglePlugin(String(id), payload === undefined ? "" : String(payload)) : false;
    }

    function callPlugin(id, action, arg) {
        return root.host ? root.host.callPlugin(String(id), String(action), arg === undefined ? "" : String(arg)) : "unknown";
    }

    function openBarWidget(id) {
        var item = root.barWidgetItem(id);
        if (item && typeof item.open === "function") {
            try {
                item.open();
                return true;
            } catch (e) {
                console.warn("PluginRegistry: open bar widget " + id + " threw: " + e);
            }
        }
        return false;
    }

    function closeBarWidget(id) {
        var item = root.barWidgetItem(id);
        if (item && typeof item.close === "function") {
            try {
                item.close();
                return true;
            } catch (e) {
                console.warn("PluginRegistry: close bar widget " + id + " threw: " + e);
            }
        }
        return false;
    }

    function registerBarWidget(id, item) {
        var key = String(id);
        var current = root.barWidgetInstances[key] || [];
        if (current.indexOf(item) !== -1)
            return;
        var arr = current.slice();
        arr.push(item);
        var next = {};
        for (var existing in root.barWidgetInstances)
            next[existing] = root.barWidgetInstances[existing];
        next[key] = arr;
        root.barWidgetInstances = next;
    }

    function unregisterBarWidget(id, item) {
        var key = String(id);
        var current = root.barWidgetInstances[key] || [];
        var arr = current.filter(function(entry) { return entry !== item; });
        if (arr.length === current.length)
            return;
        var next = {};
        for (var existing in root.barWidgetInstances) {
            if (existing !== key)
                next[existing] = root.barWidgetInstances[existing];
        }
        if (arr.length > 0)
            next[key] = arr;
        root.barWidgetInstances = next;
    }

    function barWidgetItem(id) {
        var arr = root.barWidgetInstances[String(id)] || [];
        return arr.length > 0 ? arr[0] : null;
    }
}
