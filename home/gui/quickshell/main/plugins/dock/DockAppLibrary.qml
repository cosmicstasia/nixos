import QtQuick
import Quickshell
import "AppSearch.js" as AppSearch

// Thin adapter over Quickshell's DesktopEntries for the dock and app grid.
QtObject {
    id: root

    signal appsChanged()

    function sortedEntries(query) {
        const values = DesktopEntries.applications ? DesktopEntries.applications.values : [];
        return AppSearch.sortedEntries(values, query, function(entry) {
            return !entry || entry.noDisplay === true;
        });
    }

    function entryName(entry) {
        return AppSearch.entryName(entry);
    }

    function version(entry) {
        if (!entry)
            return "";
        return String(entry.genericName || "").trim();
    }

    function iconSource(icon) {
        const candidates = Array.isArray(icon) ? icon : [icon];
        for (let i = 0; i < candidates.length; i++) {
            const name = String(candidates[i] || "").trim();
            if (!name)
                continue;
            if (name.indexOf("file://") === 0 || name.indexOf("image://") === 0)
                return name;
            const path = name.charAt(0) === "/" ? name : Quickshell.iconPath(name, true);
            if (path && path.length > 0)
                return path;
        }
        return Quickshell.iconPath("application-x-executable", true);
    }

    function launch(desktopId, name) {
        const key = String(desktopId || "");
        if (!key)
            return;
        const entry = DesktopEntries.byId(key) || DesktopEntries.byId(key + ".desktop");
        if (!entry)
            return;
        if (typeof entry.execute === "function") {
            entry.execute();
            return;
        }
        if (typeof entry.command === "function")
            Quickshell.execDetached(entry.command);
    }

    function entrySubtext(entry) {
        return String((entry && entry.genericName) || "");
    }

    function dockClickMode(key) {
        return "";
    }

    function refreshIcons() {}
    function refreshVersions() {}

    property Connections desktopEntries: Connections {
        target: DesktopEntries.applications
        function onValuesChanged() {
            root.appsChanged();
        }
    }
}
