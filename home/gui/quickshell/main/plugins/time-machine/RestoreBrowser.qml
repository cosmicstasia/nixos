// Walking through a backup snapshot one folder at a time. Snapshots are read
// from the read-only restic FUSE mount; restores always land in a fresh
// directory under ~/Restored so nothing in place is overwritten.
import QtQuick
import Quickshell
import Quickshell.Io
import "../.."
import "Model.js" as Model

FocusScope {
    id: root

    signal back()
    signal mountActiveChanged(bool active)

    property bool snapshotsLoaded: false
    property bool snapshotsBusy: false
    property bool snapshotsQueued: false
    property string snapshotsError: ""
    property var snapshots: []

    property bool mountWaiting: false
    property int mountWaitTries: 0

    property string browseId: ""
    property string rootPath: ""
    property var snapshotRoots: []
    property string currentSnapshot: ""
    property string currentPath: ""
    property var entries: []
    property bool listBusy: false
    property string listError: ""
    property bool listTruncated: false
    property var listCache: ({})
    property var pendingList: null
    property var lsRequest: null

    property var selected: null
    property int cursorIndex: 0
    property string filter: ""

    property bool restoreBusy: false
    property string restoreTarget: ""
    property string restoreError: ""
    property string restoreTargetPath: ""
    property string restoreTargetName: ""
    property bool confirmOpen: false

    readonly property string currentFolderName: {
        var path = root.currentPath;
        if (path === "" || path === "/") return "/";
        return path.substring(path.lastIndexOf("/") + 1);
    }
    readonly property bool atRoot: root.currentPath === root.rootPath || root.currentPath === ""

    readonly property var rows: {
        var out = [];
        if (!root.atRoot)
            out.push({ name: "..", type: "up", path: "", size: null, mtime: null });
        var list = root.visibleEntries;
        for (var i = 0; i < list.length; i++) out.push(list[i]);
        return out;
    }

    readonly property var visibleEntries: {
        var all = root.entries || [];
        if (root.filter === "") return all;
        var needle = root.filter.toLowerCase();
        var out = [];
        for (var i = 0; i < all.length; i++) {
            if (String(all[i].name).toLowerCase().indexOf(needle) !== -1)
                out.push(all[i]);
        }
        return out;
    }

    width: parent ? parent.width : 0
    implicitHeight: column.implicitHeight
    height: implicitHeight

    function takeFocus() {
        keySink.forceActiveFocus();
    }

    function findSnapshot(id) {
        for (var i = 0; i < root.snapshots.length; i++) {
            if (String(root.snapshots[i].id) === String(id))
                return root.snapshots[i];
        }
        return null;
    }

    function containsRoot(roots, path) {
        for (var i = 0; i < roots.length; i++) {
            if (String(roots[i]) === path) return true;
        }
        return false;
    }

    function isAtOrBelowRoot(path, base) {
        if (base === "/") return path.indexOf("/") === 0;
        return path === base || path.indexOf(base + "/") === 0;
    }

    function clearFilter() {
        root.filter = "";
        root.cursorIndex = 0;
    }

    function appendFilter(text) {
        if (text === undefined || text === null) return;
        var ch = String(text);
        if (ch.length !== 1 || ch < " ") return;
        root.filter += ch;
        root.cursorIndex = 0;
    }

    function backspaceFilter() {
        if (root.filter.length > 0) {
            root.filter = root.filter.slice(0, -1);
            root.cursorIndex = 0;
        }
    }

    function clearListings() {
        root.listCache = ({});
        root.entries = [];
        root.currentPath = "";
        root.currentSnapshot = "";
        root.listTruncated = false;
        root.listError = "";
        root.selected = null;
        root.pendingList = null;
    }

    function startLoad() {
        root.takeFocus();
        root.snapshotsLoaded = false;
        root.snapshots = [];
        root.browseId = "";
        root.snapshotRoots = [];
        root.rootPath = "";
        root.filter = "";
        root.cursorIndex = 0;
        root.restoreTarget = "";
        root.restoreError = "";
        root.confirmOpen = false;
        root.snapshotsError = "";
        root.clearListings();
        root.mountWaitTries = 0;
        root.mountWaiting = true;

        mountProc.running = false;
        mountProc.command = ["restic-backup-ctl", "mount"];
        mountProc.running = true;

        root.requestSnapshots();
        mountPoll.restart();
    }

    function requestSnapshots() {
        if (root.snapshotsBusy) {
            root.snapshotsQueued = true;
            return;
        }
        root.snapshotsBusy = true;
        root.snapshotsQueued = false;
        snapshotsProc.running = false;
        snapshotsProc.command = ["restic-time-machine", "snapshots", "--json"];
        snapshotsProc.running = true;
    }

    function handleSnapshots(code, raw) {
        root.snapshotsBusy = false;
        if (root.snapshotsQueued) {
            root.snapshotsQueued = false;
            Qt.callLater(root.requestSnapshots);
        }
        var payload = Model.parseSnapshotList(raw);
        if (code === 0 && payload.ok && payload.snapshots.length > 0) {
            root.mountWaiting = false;
            mountPoll.stop();
            root.snapshotsError = "";
            root.snapshots = payload.snapshots;
            root.snapshotsLoaded = true;
            root.mountActiveChanged(true);
            if (root.browseId === "" || root.findSnapshot(root.browseId) === null) {
                root.openSnapshot(payload.snapshots[0].id);
            }
            return;
        }
        if (code === 0 && payload.ok && payload.snapshots.length === 0) {
            root.snapshots = [];
            root.snapshotsLoaded = true;
            if (root.mountWaiting && root.mountWaitTries < 80) {
                root.snapshotsError = "";
                return;
            }
            root.mountWaiting = false;
            mountPoll.stop();
            root.snapshotsError = "No snapshots found in this backup repository";
            return;
        }
        var error = payload.error || "could not read snapshots";
        if (root.mountWaiting) {
            root.snapshotsError = root.mountWaitTries >= 80 ? error : "";
            if (root.mountWaitTries >= 80) {
                root.mountWaiting = false;
                mountPoll.stop();
            }
            return;
        }
        root.snapshotsError = error;
    }

    function openRoot(path) {
        root.rootPath = String(path);
        root.selected = null;
        root.cursorIndex = 0;
        root.clearFilter();
        root.listPath(root.browseId, root.rootPath);
        root.takeFocus();
    }

    function openSnapshot(id) {
        var previous = root.currentPath;
        var previousRoot = root.rootPath;
        root.browseId = String(id);
        root.selected = null;
        root.cursorIndex = 0;
        root.clearFilter();

        var snapshot = root.findSnapshot(root.browseId);
        var roots = snapshot && snapshot.paths ? snapshot.paths : [];
        root.snapshotRoots = roots.slice();
        root.rootPath = roots.length > 0 ? String(roots[0]) : "/";
        if (root.containsRoot(roots, previousRoot)) root.rootPath = previousRoot;

        var target = root.rootPath;
        if (previous !== "" && root.isAtOrBelowRoot(previous, root.rootPath)) target = previous;
        root.listPath(root.browseId, target);
    }

    function listPath(snapshotId, path) {
        var targetPath = String(path);
        root.listError = "";
        root.currentSnapshot = String(snapshotId);
        root.currentPath = targetPath;

        var key = String(snapshotId) + "\n" + targetPath;
        if (root.listCache[key] !== undefined) {
            var record = root.listCache[key];
            root.entries = record.entries;
            root.listTruncated = record.truncated;
            root.listBusy = false;
            return;
        }
        if (lsProc.running) {
            root.pendingList = { snapshot: String(snapshotId), path: targetPath };
            return;
        }
        root.listBusy = true;
        root.entries = [];
        root.listTruncated = false;
        root.lsRequest = { snapshot: String(snapshotId), path: targetPath };
        lsProc.running = false;
        lsProc.command = [
            "restic-time-machine", "ls",
            "--snapshot", String(snapshotId),
            "--path", targetPath,
            "--json"
        ];
        lsProc.running = true;
    }

    function handleListing(code, raw) {
        root.listBusy = false;
        var request = root.lsRequest;
        var payload = Model.parseListing(raw);
        if (code === 0 && payload.ok) {
            var requestedKey = (request ? request.snapshot + "\n" + request.path : "");
            var record = { entries: payload.entries, truncated: payload.truncated };
            if (requestedKey !== "") root.listCache[requestedKey] = record;
            root.listCache[payload.path ? (String(root.currentSnapshot) + "\n" + payload.path) : requestedKey] = record;
            if (requestedKey === String(root.currentSnapshot) + "\n" + root.currentPath) {
                root.entries = payload.entries;
                root.listTruncated = payload.truncated;
                root.listError = "";
            }
        } else if (request && request.snapshot === root.currentSnapshot
                   && request.path === root.currentPath) {
            root.listError = payload.error || "could not read this folder";
            root.entries = [];
        }
        if (root.pendingList !== null) {
            var pending = root.pendingList;
            root.pendingList = null;
            Qt.callLater(function() { root.listPath(pending.snapshot, pending.path); });
        }
    }

    function enterDirectory(path) {
        root.selected = null;
        root.cursorIndex = 0;
        root.clearFilter();
        root.listPath(root.browseId, path);
    }

    function goUp() {
        var path = root.currentPath;
        if (path === root.rootPath || path === "/" || path === "") return;
        var parent = path.substring(0, path.lastIndexOf("/"));
        if (parent === "") parent = "/";
        root.enterDirectory(parent);
    }

    function moveCursor(delta) {
        if (root.rows.length === 0) return;
        var next = root.cursorIndex + delta;
        if (next < 0) next = 0;
        if (next > root.rows.length - 1) next = root.rows.length - 1;
        root.cursorIndex = next;
        listView.positionViewAtIndex(next, ListView.Contain);
    }

    function activateCursor() {
        if (root.cursorIndex < 0 || root.cursorIndex >= root.rows.length) return;
        var row = root.rows[root.cursorIndex];
        if (String(row.type) === "up") root.goUp();
        else if (String(row.type) === "dir") root.enterDirectory(String(row.path));
        else root.selected = row;
    }

    function requestRestore(path, name) {
        if (root.restoreBusy) return;
        root.restoreTargetPath = String(path);
        root.restoreTargetName = String(name);
        root.confirmOpen = true;
    }

    function confirmCancel() {
        root.confirmOpen = false;
        root.takeFocus();
    }

    function confirmAccept() {
        if (root.restoreTargetPath !== "") {
            root.confirmOpen = false;
            root.restore(root.browseId, root.restoreTargetPath);
        }
        root.takeFocus();
    }

    function restore(snapshot, path) {
        if (root.restoreBusy) return;
        root.restoreBusy = true;
        root.restoreError = "";
        root.restoreTarget = "";
        restoreProc.running = false;
        restoreProc.command = [
            "restic-time-machine", "restore",
            "--snapshot", String(snapshot),
            "--path", String(path),
            "--json"
        ];
        restoreProc.running = true;
    }

    function handleRestore(code, raw) {
        root.restoreBusy = false;
        var payload = Model.parseRestore(raw);
        if (code === 0 && payload.ok) {
            root.restoreTarget = payload.target;
            root.restoreError = "";
            Quickshell.execDetached([
                "restic-time-machine", "notify-restore",
                "--target", payload.target,
                "--restored", payload.restored
            ]);
        } else {
            root.restoreError = payload.error || "restore failed";
        }
        root.takeFocus();
    }

    onRowsChanged: {
        if (root.cursorIndex > root.rows.length - 1)
            root.cursorIndex = Math.max(0, root.rows.length - 1);
    }

    onVisibleChanged: {
        if (visible) root.startLoad();
        else {
            mountPoll.stop();
            root.mountWaiting = false;
            root.confirmOpen = false;
        }
    }

    Item {
        id: keySink
        anchors.fill: parent
        focus: true

        Keys.onPressed: function(event) {
            if (root.confirmOpen) return;
            if (event.key === Qt.Key_Escape) {
                if (root.filter !== "") root.clearFilter();
                else root.back();
                event.accepted = true;
            } else if (event.key === Qt.Key_Down) {
                root.moveCursor(1); event.accepted = true;
            } else if (event.key === Qt.Key_Up) {
                root.moveCursor(-1); event.accepted = true;
            } else if (event.key === Qt.Key_PageDown) {
                root.moveCursor(10); event.accepted = true;
            } else if (event.key === Qt.Key_PageUp) {
                root.moveCursor(-10); event.accepted = true;
            } else if (event.key === Qt.Key_Home) {
                root.moveCursor(-root.rows.length); event.accepted = true;
            } else if (event.key === Qt.Key_End) {
                root.moveCursor(root.rows.length); event.accepted = true;
            } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                root.activateCursor(); event.accepted = true;
            } else if (event.key === Qt.Key_Backspace) {
                if (root.filter !== "") root.backspaceFilter();
                else root.goUp();
                event.accepted = true;
            } else if (event.key === Qt.Key_Left) {
                root.goUp(); event.accepted = true;
            } else if (event.text && event.text.length === 1 && event.text >= " ") {
                root.appendFilter(event.text); event.accepted = true;
            }
        }
    }

    Timer {
        id: mountPoll
        interval: 750
        repeat: true
        running: false
        onTriggered: {
            if (!root.mountWaiting || root.snapshotsBusy) return;
            root.mountWaitTries++;
            if (root.mountWaitTries > 80) {
                root.mountWaiting = false;
                root.snapshotsError = "Snapshots did not mount in time";
                mountPoll.stop();
                return;
            }
            root.requestSnapshots();
        }
    }

    Process {
        id: mountProc
        onExited: function(code) {
            if (code !== 0 && root.mountWaiting) {
                root.mountWaiting = false;
                mountPoll.stop();
                root.snapshotsError = "Could not start the snapshot mount";
            }
        }
    }

    Process {
        id: snapshotsProc
        stdout: StdioCollector {
            id: snapshotsOut
            waitForEnd: true
        }
        onExited: function(code) {
            root.handleSnapshots(code, String(snapshotsOut.text || ""));
        }
    }

    Process {
        id: lsProc
        stdout: StdioCollector {
            id: lsOut
            waitForEnd: true
        }
        onExited: function(code) {
            root.handleListing(code, String(lsOut.text || ""));
        }
    }

    Process {
        id: restoreProc
        stdout: StdioCollector {
            id: restoreOut
            waitForEnd: true
        }
        onExited: function(code) {
            root.handleRestore(code, String(restoreOut.text || ""));
        }
    }

    Column {
        id: column
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        spacing: 8

        Row {
            width: parent.width
            spacing: 8

            Rectangle {
                width: 28
                height: 28
                radius: 5
                color: backArea.containsMouse ? Theme.base02 : Theme.base01
                border.width: 1
                border.color: Theme.base02

                Text {
                    anchors.centerIn: parent
                    text: "\uf060"
                    color: Theme.base05
                    font.family: Theme.font
                    font.pixelSize: 11
                }
                MouseArea {
                    id: backArea
                    anchors.fill: parent
                    hoverEnabled: true
                    onClicked: {
                        if (root.confirmOpen) root.confirmCancel();
                        else root.back();
                    }
                }
            }

            Selector {
                id: snapshotSelector
                width: parent.width - 36
                anchors.verticalCenter: parent.verticalCenter
                placeholder: root.mountWaiting ? "Mounting snapshots…" : "No snapshots"
                value: root.browseId
                options: {
                    var list = [];
                    for (var i = 0; i < root.snapshots.length; i++) {
                        var snapshot = root.snapshots[i];
                        list.push({
                            value: String(snapshot.id),
                            label: Model.shortDate(snapshot.time)
                        });
                    }
                    return list;
                }
                onChanged: function(value) {
                    root.openSnapshot(value);
                    root.takeFocus();
                }
            }
        }

        Row {
            width: parent.width
            visible: root.snapshotRoots.length > 1
            spacing: 8

            Text {
                id: sourceLabel
                anchors.verticalCenter: parent.verticalCenter
                text: "Source"
                textFormat: Text.PlainText
                color: Theme.base04
                font.family: Theme.font
                font.pixelSize: 10
            }

            Selector {
                width: parent.width - sourceLabel.implicitWidth - parent.spacing
                anchors.verticalCenter: parent.verticalCenter
                options: {
                    var list = [];
                    for (var i = 0; i < root.snapshotRoots.length; i++) {
                        var path = String(root.snapshotRoots[i]);
                        list.push({ value: path, label: path });
                    }
                    return list;
                }
                value: root.rootPath
                onChanged: function(value) {
                    root.openRoot(value);
                    root.takeFocus();
                }
            }
        }

        Text {
            width: parent.width
            visible: root.mountWaiting || root.snapshotsBusy || root.snapshotsError !== ""
            text: root.mountWaiting
                ? "Mounting snapshots… (read-only)"
                : (root.snapshotsBusy ? "Loading snapshots…" : root.snapshotsError)
            textFormat: Text.PlainText
            wrapMode: Text.WordWrap
            color: root.snapshotsError !== "" && !root.mountWaiting && !root.snapshotsBusy
                ? Theme.base08 : Theme.base04
            font.family: Theme.font
            font.pixelSize: 10
        }

        Text {
            width: parent.width
            visible: root.currentPath !== ""
                && (root.snapshotRoots.length <= 1 || root.currentPath !== root.rootPath)
            text: root.currentPath
            textFormat: Text.PlainText
            elide: Text.ElideLeft
            color: Theme.base04
            font.family: Theme.font
            font.pixelSize: 10
        }

        Text {
            width: parent.width
            visible: text !== ""
            text: {
                var total = root.entries.length;
                if (total === 0) return "";
                if (root.filter !== "") {
                    return "\u201C" + root.filter + "\u201D \u00b7 "
                        + root.visibleEntries.length + " of " + total;
                }
                return total < 12 ? "" : total + " items \u00b7 type to filter";
            }
            textFormat: Text.PlainText
            elide: Text.ElideRight
            color: root.filter !== "" ? Theme.base0D : Theme.base04
            font.family: Theme.font
            font.pixelSize: 10
        }

        Text {
            width: parent.width
            visible: root.listBusy || root.listError !== ""
            text: root.listBusy ? "Reading folder…" : root.listError
            textFormat: Text.PlainText
            wrapMode: Text.WordWrap
            color: root.listError !== "" ? Theme.base08 : Theme.base04
            font.family: Theme.font
            font.pixelSize: 10
        }

        Rectangle {
            width: parent.width
            height: Math.min(300, Math.max(60, listView.contentHeight + 4))
            visible: !root.listBusy && root.listError === ""
            color: "transparent"

            ListView {
                id: listView
                anchors.fill: parent
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                model: root.rows

                delegate: RestoreRow {
                    required property var modelData
                    required property int index
                    width: listView.width
                    entryName: String(modelData.name)
                    entryType: String(modelData.type)
                    entrySize: modelData.size
                    selected: root.selected
                        && String(root.selected.path) === String(modelData.path)
                    hasCursor: index === root.cursorIndex
                    onActivated: {
                        root.cursorIndex = index;
                        root.activateCursor();
                        root.takeFocus();
                    }
                }
            }
        }

        Text {
            width: parent.width
            visible: root.listTruncated
            text: "Showing the first entries only — use the filter, or open a subfolder."
            textFormat: Text.PlainText
            wrapMode: Text.WordWrap
            color: Theme.base04
            font.family: Theme.font
            font.pixelSize: 10
        }

        Text {
            width: parent.width
            visible: text !== ""
            text: {
                if (root.listBusy || root.listError !== "") return "";
                if (root.entries.length === 0)
                    return root.currentPath === "" ? "" : "This folder is empty in this snapshot.";
                if (root.visibleEntries.length === 0) return "Nothing here matches the filter.";
                return "";
            }
            textFormat: Text.PlainText
            wrapMode: Text.WordWrap
            color: Theme.base04
            font.family: Theme.font
            font.pixelSize: 10
        }

        Rectangle {
            width: parent.width
            height: 1
            color: Qt.rgba(Theme.base05.r, Theme.base05.g, Theme.base05.b, 0.12)
        }

        MenuRow {
            width: parent.width
            visible: root.selected !== null && !root.restoreBusy
            label: root.selected
                ? "Restore \u201C" + String(root.selected.name) + "\u201D" : ""
            onClicked: root.requestRestore(
                String(root.selected.path), String(root.selected.name))
        }

        MenuRow {
            width: parent.width
            visible: root.currentPath !== ""
                && root.currentPath !== "/" && !root.restoreBusy
            label: "Restore this folder (" + root.currentFolderName + ")"
            onClicked: root.requestRestore(root.currentPath, root.currentFolderName)
        }

        Text {
            width: parent.width
            visible: root.restoreBusy
            text: "Restoring…"
            textFormat: Text.PlainText
            color: Theme.base04
            font.family: Theme.font
            font.pixelSize: 11
        }

        Text {
            width: parent.width
            visible: root.restoreTarget !== "" || root.restoreError !== ""
            text: root.restoreError !== ""
                ? root.restoreError
                : "Restored into " + root.restoreTarget
            textFormat: Text.PlainText
            wrapMode: Text.WrapAnywhere
            color: root.restoreError !== "" ? Theme.base08 : Theme.base0D
            font.family: Theme.font
            font.pixelSize: 10
        }

        ConfirmPrompt {
            id: restoreConfirm
            width: parent.width
            opened: root.confirmOpen
            message: root.restoreTargetName !== ""
                ? "Restore \u201C" + Model.plain(root.restoreTargetName)
                    + "\u201D into ~/Restored? Nothing outside that folder is touched."
                : ""
            confirmText: "Restore"
            cancelText: "Cancel"
            onConfirmed: root.confirmAccept()
            onCanceled: root.confirmCancel()
        }
    }

    // Compact click-to-open selector that expands inline, so the panel card
    // grows instead of needing a floating popup layer.
    component Selector: Item {
        id: selector

        property var options: []
        property string value: ""
        property string placeholder: ""
        property bool open: false
        signal changed(string value)

        readonly property string currentLabel: {
            for (var i = 0; i < selector.options.length; i++) {
                if (String(selector.options[i].value) === selector.value)
                    return String(selector.options[i].label);
            }
            return selector.placeholder;
        }

        implicitHeight: header.height + (selector.open ? optionColumn.implicitHeight + 4 : 0)
        height: implicitHeight

        Rectangle {
            id: header
            width: parent.width
            height: 28
            radius: 5
            color: Theme.base01
            border.width: 1
            border.color: selector.open ? Theme.base0D : Theme.base02

            Text {
                anchors.left: parent.left
                anchors.leftMargin: 9
                anchors.right: arrow.left
                anchors.rightMargin: 6
                anchors.verticalCenter: parent.verticalCenter
                text: selector.currentLabel
                textFormat: Text.PlainText
                elide: Text.ElideRight
                color: Theme.base05
                font.family: Theme.font
                font.pixelSize: 11
            }
            Text {
                id: arrow
                anchors.right: parent.right
                anchors.rightMargin: 9
                anchors.verticalCenter: parent.verticalCenter
                text: "\uf078"
                rotation: selector.open ? 180 : 0
                color: Theme.base04
                font.family: Theme.font
                font.pixelSize: 9
            }
            MouseArea {
                anchors.fill: parent
                hoverEnabled: true
                onClicked: selector.open = !selector.open
            }
        }

        Column {
            id: optionColumn
            x: 0
            y: header.height + 4
            width: parent.width
            visible: selector.open
            spacing: 2

            Repeater {
                model: selector.options
                delegate: Rectangle {
                    required property var modelData
                    required property int index
                    width: optionColumn.width
                    height: 28
                    radius: 5
                    color: optionArea.containsMouse || String(modelData.value) === selector.value
                        ? Theme.base02 : Theme.base00
                    border.width: 1
                    border.color: Theme.base02
                    Text {
                        anchors.left: parent.left
                        anchors.leftMargin: 8
                        anchors.right: parent.right
                        anchors.rightMargin: 8
                        anchors.verticalCenter: parent.verticalCenter
                        text: String(modelData.label)
                        textFormat: Text.PlainText
                        elide: Text.ElideRight
                        color: String(modelData.value) === selector.value
                            ? Theme.base0D : Theme.base05
                        font.family: Theme.font
                        font.pixelSize: 11
                    }
                    MouseArea {
                        id: optionArea
                        anchors.fill: parent
                        hoverEnabled: true
                        onClicked: {
                            selector.value = String(modelData.value);
                            selector.open = false;
                            selector.changed(String(modelData.value));
                        }
                    }
                }
            }
        }
    }
}
