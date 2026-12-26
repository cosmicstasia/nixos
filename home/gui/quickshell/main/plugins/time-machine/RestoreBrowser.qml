// Walking through a backup snapshot one folder at a time. Snapshots are read
// from the read-only restic FUSE mount; restores always land in a fresh
// directory under ~/Restored so nothing in place is overwritten.
import QtQuick
import Quickshell
import Quickshell.Io
import "../.."
import "Model.js" as Model

FocusScope {
    id: browserRoot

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
        var path = browserRoot.currentPath;
        if (path === "" || path === "/") return "/";
        return path.substring(path.lastIndexOf("/") + 1);
    }
    readonly property bool atRoot: browserRoot.currentPath === browserRoot.rootPath || browserRoot.currentPath === ""

    readonly property var rows: {
        var out = [];
        if (!browserRoot.atRoot)
            out.push({ name: "..", type: "up", path: "", size: null, mtime: null });
        var list = browserRoot.visibleEntries;
        for (var i = 0; i < list.length; i++) out.push(list[i]);
        return out;
    }

    readonly property var visibleEntries: {
        var all = browserRoot.entries || [];
        if (browserRoot.filter === "") return all;
        var needle = browserRoot.filter.toLowerCase();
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
        for (var i = 0; i < browserRoot.snapshots.length; i++) {
            if (String(browserRoot.snapshots[i].id) === String(id))
                return browserRoot.snapshots[i];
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
        browserRoot.filter = "";
        browserRoot.cursorIndex = 0;
    }

    function appendFilter(text) {
        if (text === undefined || text === null) return;
        var ch = String(text);
        if (ch.length !== 1 || ch < " ") return;
        browserRoot.filter += ch;
        browserRoot.cursorIndex = 0;
    }

    function backspaceFilter() {
        if (browserRoot.filter.length > 0) {
            browserRoot.filter = browserRoot.filter.slice(0, -1);
            browserRoot.cursorIndex = 0;
        }
    }

    function clearListings() {
        browserRoot.listCache = ({});
        browserRoot.entries = [];
        browserRoot.currentPath = "";
        browserRoot.currentSnapshot = "";
        browserRoot.listTruncated = false;
        browserRoot.listError = "";
        browserRoot.selected = null;
        browserRoot.pendingList = null;
    }

    function startLoad() {
        browserRoot.takeFocus();
        browserRoot.snapshotsLoaded = false;
        browserRoot.snapshots = [];
        browserRoot.browseId = "";
        browserRoot.snapshotRoots = [];
        browserRoot.rootPath = "";
        browserRoot.filter = "";
        browserRoot.cursorIndex = 0;
        browserRoot.restoreTarget = "";
        browserRoot.restoreError = "";
        browserRoot.confirmOpen = false;
        browserRoot.snapshotsError = "";
        browserRoot.clearListings();
        browserRoot.mountWaitTries = 0;
        browserRoot.mountWaiting = true;

        mountProc.running = false;
        mountProc.command = ["restic-backup-ctl", "mount"];
        mountProc.running = true;

        browserRoot.requestSnapshots();
        mountPoll.restart();
    }

    function requestSnapshots() {
        if (browserRoot.snapshotsBusy) {
            browserRoot.snapshotsQueued = true;
            return;
        }
        browserRoot.snapshotsBusy = true;
        browserRoot.snapshotsQueued = false;
        snapshotsProc.running = false;
        snapshotsProc.command = ["restic-time-machine", "snapshots", "--json"];
        snapshotsProc.running = true;
    }

    function handleSnapshots(code, raw) {
        browserRoot.snapshotsBusy = false;
        if (browserRoot.snapshotsQueued) {
            browserRoot.snapshotsQueued = false;
            Qt.callLater(browserRoot.requestSnapshots);
        }
        var payload = Model.parseSnapshotList(raw);
        if (code === 0 && payload.ok && payload.snapshots.length > 0) {
            browserRoot.mountWaiting = false;
            mountPoll.stop();
            browserRoot.snapshotsError = "";
            browserRoot.snapshots = payload.snapshots;
            browserRoot.snapshotsLoaded = true;
            browserRoot.mountActiveChanged(true);
            if (browserRoot.browseId === "" || browserRoot.findSnapshot(browserRoot.browseId) === null) {
                browserRoot.openSnapshot(payload.snapshots[0].id);
            }
            return;
        }
        if (code === 0 && payload.ok && payload.snapshots.length === 0) {
            browserRoot.snapshots = [];
            browserRoot.snapshotsLoaded = true;
            if (browserRoot.mountWaiting && browserRoot.mountWaitTries < 80) {
                browserRoot.snapshotsError = "";
                return;
            }
            browserRoot.mountWaiting = false;
            mountPoll.stop();
            browserRoot.snapshotsError = "No snapshots found in this backup repository";
            return;
        }
        var error = payload.error || "could not read snapshots";
        if (browserRoot.mountWaiting) {
            browserRoot.snapshotsError = browserRoot.mountWaitTries >= 80 ? error : "";
            if (browserRoot.mountWaitTries >= 80) {
                browserRoot.mountWaiting = false;
                mountPoll.stop();
            }
            return;
        }
        browserRoot.snapshotsError = error;
    }

    function openRoot(path) {
        browserRoot.rootPath = String(path);
        browserRoot.selected = null;
        browserRoot.cursorIndex = 0;
        browserRoot.clearFilter();
        browserRoot.listPath(browserRoot.browseId, browserRoot.rootPath);
        browserRoot.takeFocus();
    }

    function openSnapshot(id) {
        var previous = browserRoot.currentPath;
        var previousRoot = browserRoot.rootPath;
        browserRoot.browseId = String(id);
        browserRoot.selected = null;
        browserRoot.cursorIndex = 0;
        browserRoot.clearFilter();

        var snapshot = browserRoot.findSnapshot(browserRoot.browseId);
        var roots = snapshot && snapshot.paths ? snapshot.paths : [];
        browserRoot.snapshotRoots = roots.slice();
        browserRoot.rootPath = roots.length > 0 ? String(roots[0]) : "/";
        if (browserRoot.containsRoot(roots, previousRoot)) browserRoot.rootPath = previousRoot;

        var target = browserRoot.rootPath;
        if (previous !== "" && browserRoot.isAtOrBelowRoot(previous, browserRoot.rootPath)) target = previous;
        browserRoot.listPath(browserRoot.browseId, target);
    }

    function listPath(snapshotId, path) {
        var targetPath = String(path);
        browserRoot.listError = "";
        browserRoot.currentSnapshot = String(snapshotId);
        browserRoot.currentPath = targetPath;
        browserRoot.pendingList = null;

        var key = String(snapshotId) + "\n" + targetPath;
        if (browserRoot.listCache[key] !== undefined) {
            var record = browserRoot.listCache[key];
            browserRoot.entries = record.entries;
            browserRoot.listTruncated = record.truncated;
            browserRoot.listBusy = false;
            return;
        }
        if (lsProc.running) {
            browserRoot.pendingList = { snapshot: String(snapshotId), path: targetPath };
            return;
        }
        browserRoot.listBusy = true;
        browserRoot.entries = [];
        browserRoot.listTruncated = false;
        browserRoot.lsRequest = { snapshot: String(snapshotId), path: targetPath };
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
        browserRoot.listBusy = false;
        var request = browserRoot.lsRequest;
        var payload = Model.parseListing(raw);
        if (code === 0 && payload.ok) {
            var requestedKey = (request ? request.snapshot + "\n" + request.path : "");
            var record = { entries: payload.entries, truncated: payload.truncated };
            if (requestedKey !== "") browserRoot.listCache[requestedKey] = record;
            // Under the snapshot that was asked for; the user may have moved on.
            if (request && payload.path)
                browserRoot.listCache[request.snapshot + "\n" + payload.path] = record;
            if (requestedKey === String(browserRoot.currentSnapshot) + "\n" + browserRoot.currentPath) {
                browserRoot.entries = payload.entries;
                browserRoot.listTruncated = payload.truncated;
                browserRoot.listError = "";
            }
        } else if (request && request.snapshot === browserRoot.currentSnapshot
                   && request.path === browserRoot.currentPath) {
            browserRoot.listError = payload.error || "could not read this folder";
            browserRoot.entries = [];
        }
        if (browserRoot.pendingList !== null) {
            var pending = browserRoot.pendingList;
            browserRoot.pendingList = null;
            Qt.callLater(function() { browserRoot.listPath(pending.snapshot, pending.path); });
        }
    }

    function enterDirectory(path) {
        browserRoot.selected = null;
        browserRoot.cursorIndex = 0;
        browserRoot.clearFilter();
        browserRoot.listPath(browserRoot.browseId, path);
    }

    function goUp() {
        var path = browserRoot.currentPath;
        if (path === browserRoot.rootPath || path === "/" || path === "") return;
        var parent = path.substring(0, path.lastIndexOf("/"));
        if (parent === "") parent = "/";
        browserRoot.enterDirectory(parent);
    }

    function moveCursor(delta) {
        if (browserRoot.rows.length === 0) return;
        var next = browserRoot.cursorIndex + delta;
        if (next < 0) next = 0;
        if (next > browserRoot.rows.length - 1) next = browserRoot.rows.length - 1;
        browserRoot.cursorIndex = next;
        listView.positionViewAtIndex(next, ListView.Contain);
    }

    function activateCursor() {
        if (browserRoot.cursorIndex < 0 || browserRoot.cursorIndex >= browserRoot.rows.length) return;
        var row = browserRoot.rows[browserRoot.cursorIndex];
        if (String(row.type) === "up") browserRoot.goUp();
        else if (String(row.type) === "dir") browserRoot.enterDirectory(String(row.path));
        else browserRoot.selected = row;
    }

    function requestRestore(path, name) {
        if (browserRoot.restoreBusy) return;
        browserRoot.restoreTargetPath = String(path);
        browserRoot.restoreTargetName = String(name);
        browserRoot.confirmOpen = true;
    }

    function confirmCancel() {
        browserRoot.confirmOpen = false;
        browserRoot.takeFocus();
    }

    function confirmAccept() {
        if (browserRoot.restoreTargetPath !== "") {
            browserRoot.confirmOpen = false;
            browserRoot.restore(browserRoot.browseId, browserRoot.restoreTargetPath);
        }
        browserRoot.takeFocus();
    }

    function restore(snapshot, path) {
        if (browserRoot.restoreBusy) return;
        browserRoot.restoreBusy = true;
        browserRoot.restoreError = "";
        browserRoot.restoreTarget = "";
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
        browserRoot.restoreBusy = false;
        var payload = Model.parseRestore(raw);
        if (code === 0 && payload.ok) {
            browserRoot.restoreTarget = payload.target;
            browserRoot.restoreError = "";
            Quickshell.execDetached([
                "restic-time-machine", "notify-restore",
                "--target", payload.target,
                "--restored", payload.restored
            ]);
        } else {
            browserRoot.restoreError = payload.error || "restore failed";
            // The panel may be closed by now.
            Quickshell.execDetached(["notify-send", "-a", "Time Machine", "-u", "critical",
                "--", "Restore failed", browserRoot.restoreError]);
        }
        browserRoot.takeFocus();
    }

    onRowsChanged: {
        if (browserRoot.cursorIndex > browserRoot.rows.length - 1)
            browserRoot.cursorIndex = Math.max(0, browserRoot.rows.length - 1);
    }

    onVisibleChanged: {
        if (visible) browserRoot.startLoad();
        else {
            mountPoll.stop();
            browserRoot.mountWaiting = false;
            browserRoot.confirmOpen = false;
        }
    }

    Item {
        id: keySink
        anchors.fill: parent
        focus: true

        Keys.onPressed: function(event) {
            if (browserRoot.confirmOpen) return;
            if (event.key === Qt.Key_Escape) {
                if (browserRoot.filter !== "") browserRoot.clearFilter();
                else browserRoot.back();
                event.accepted = true;
            } else if (event.key === Qt.Key_Down) {
                browserRoot.moveCursor(1); event.accepted = true;
            } else if (event.key === Qt.Key_Up) {
                browserRoot.moveCursor(-1); event.accepted = true;
            } else if (event.key === Qt.Key_PageDown) {
                browserRoot.moveCursor(10); event.accepted = true;
            } else if (event.key === Qt.Key_PageUp) {
                browserRoot.moveCursor(-10); event.accepted = true;
            } else if (event.key === Qt.Key_Home) {
                browserRoot.moveCursor(-browserRoot.rows.length); event.accepted = true;
            } else if (event.key === Qt.Key_End) {
                browserRoot.moveCursor(browserRoot.rows.length); event.accepted = true;
            } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                browserRoot.activateCursor(); event.accepted = true;
            } else if (event.key === Qt.Key_Backspace) {
                if (browserRoot.filter !== "") browserRoot.backspaceFilter();
                else browserRoot.goUp();
                event.accepted = true;
            } else if (event.key === Qt.Key_Left) {
                browserRoot.goUp(); event.accepted = true;
            } else if (event.text && event.text.length === 1 && event.text >= " ") {
                browserRoot.appendFilter(event.text); event.accepted = true;
            }
        }
    }

    Timer {
        id: mountPoll
        interval: 750
        repeat: true
        running: false
        onTriggered: {
            if (!browserRoot.mountWaiting || browserRoot.snapshotsBusy) return;
            browserRoot.mountWaitTries++;
            if (browserRoot.mountWaitTries > 80) {
                browserRoot.mountWaiting = false;
                browserRoot.snapshotsError = "Snapshots did not mount in time";
                mountPoll.stop();
                return;
            }
            browserRoot.requestSnapshots();
        }
    }

    Process {
        id: mountProc
        onExited: function(code) {
            if (code !== 0 && browserRoot.mountWaiting) {
                browserRoot.mountWaiting = false;
                mountPoll.stop();
                browserRoot.snapshotsError = "Could not start the snapshot mount";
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
            browserRoot.handleSnapshots(code, String(snapshotsOut.text || ""));
        }
    }

    Process {
        id: lsProc
        stdout: StdioCollector {
            id: lsOut
            waitForEnd: true
        }
        onExited: function(code) {
            browserRoot.handleListing(code, String(lsOut.text || ""));
        }
    }

    Process {
        id: restoreProc
        stdout: StdioCollector {
            id: restoreOut
            waitForEnd: true
        }
        onExited: function(code) {
            browserRoot.handleRestore(code, String(restoreOut.text || ""));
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
                        if (browserRoot.confirmOpen) browserRoot.confirmCancel();
                        else browserRoot.back();
                    }
                }
            }

            Selector {
                id: snapshotSelector
                width: parent.width - 36
                anchors.verticalCenter: parent.verticalCenter
                placeholder: browserRoot.mountWaiting ? "Mounting snapshots…" : "No snapshots"
                value: browserRoot.browseId
                options: {
                    var list = [];
                    for (var i = 0; i < browserRoot.snapshots.length; i++) {
                        var snapshot = browserRoot.snapshots[i];
                        list.push({
                            value: String(snapshot.id),
                            label: Model.shortDate(snapshot.time)
                        });
                    }
                    return list;
                }
                onChanged: function(value) {
                    browserRoot.openSnapshot(value);
                    browserRoot.takeFocus();
                }
            }
        }

        Row {
            width: parent.width
            visible: browserRoot.snapshotRoots.length > 1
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
                    for (var i = 0; i < browserRoot.snapshotRoots.length; i++) {
                        var path = String(browserRoot.snapshotRoots[i]);
                        list.push({ value: path, label: path });
                    }
                    return list;
                }
                value: browserRoot.rootPath
                onChanged: function(value) {
                    browserRoot.openRoot(value);
                    browserRoot.takeFocus();
                }
            }
        }

        Text {
            width: parent.width
            visible: browserRoot.mountWaiting || browserRoot.snapshotsBusy || browserRoot.snapshotsError !== ""
            text: browserRoot.mountWaiting
                ? "Mounting snapshots… (read-only)"
                : (browserRoot.snapshotsBusy ? "Loading snapshots…" : browserRoot.snapshotsError)
            textFormat: Text.PlainText
            wrapMode: Text.WordWrap
            color: browserRoot.snapshotsError !== "" && !browserRoot.mountWaiting && !browserRoot.snapshotsBusy
                ? Theme.base08 : Theme.base04
            font.family: Theme.font
            font.pixelSize: 10
        }

        Text {
            width: parent.width
            visible: browserRoot.currentPath !== ""
                && (browserRoot.snapshotRoots.length <= 1 || browserRoot.currentPath !== browserRoot.rootPath)
            text: browserRoot.currentPath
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
                var total = browserRoot.entries.length;
                if (total === 0) return "";
                if (browserRoot.filter !== "") {
                    return "\u201C" + browserRoot.filter + "\u201D \u00b7 "
                        + browserRoot.visibleEntries.length + " of " + total;
                }
                return total < 12 ? "" : total + " items \u00b7 type to filter";
            }
            textFormat: Text.PlainText
            elide: Text.ElideRight
            color: browserRoot.filter !== "" ? Theme.base0D : Theme.base04
            font.family: Theme.font
            font.pixelSize: 10
        }

        Text {
            width: parent.width
            visible: browserRoot.listBusy || browserRoot.listError !== ""
            text: browserRoot.listBusy ? "Reading folder…" : browserRoot.listError
            textFormat: Text.PlainText
            wrapMode: Text.WordWrap
            color: browserRoot.listError !== "" ? Theme.base08 : Theme.base04
            font.family: Theme.font
            font.pixelSize: 10
        }

        Rectangle {
            width: parent.width
            height: Math.min(300, Math.max(60, listView.contentHeight + 4))
            visible: !browserRoot.listBusy && browserRoot.listError === ""
            color: "transparent"

            ListView {
                id: listView
                anchors.fill: parent
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                model: browserRoot.rows

                delegate: RestoreRow {
                    required property var modelData
                    required property int index
                    width: listView.width
                    entryName: String(modelData.name)
                    entryType: String(modelData.type)
                    entrySize: modelData.size
                    selected: browserRoot.selected
                        && String(browserRoot.selected.path) === String(modelData.path)
                    hasCursor: index === browserRoot.cursorIndex
                    onActivated: {
                        browserRoot.cursorIndex = index;
                        browserRoot.takeFocus();
                        browserRoot.activateCursor();
                    }
                }
            }
        }

        Text {
            width: parent.width
            visible: browserRoot.listTruncated
            text: "Showing the first 5,000 entries only — open a subfolder to see the rest."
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
                if (browserRoot.listBusy || browserRoot.listError !== "") return "";
                if (browserRoot.entries.length === 0)
                    return browserRoot.currentPath === "" ? "" : "This folder is empty in this snapshot.";
                if (browserRoot.visibleEntries.length === 0) return "Nothing here matches the filter.";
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
            visible: browserRoot.selected !== null && !browserRoot.restoreBusy
            label: browserRoot.selected
                ? "Restore \u201C" + String(browserRoot.selected.name) + "\u201D" : ""
            onClicked: browserRoot.requestRestore(
                String(browserRoot.selected.path), String(browserRoot.selected.name))
        }

        MenuRow {
            width: parent.width
            visible: browserRoot.currentPath !== ""
                && browserRoot.currentPath !== "/" && !browserRoot.restoreBusy
            label: "Restore this folder (" + browserRoot.currentFolderName + ")"
            onClicked: browserRoot.requestRestore(browserRoot.currentPath, browserRoot.currentFolderName)
        }

        Text {
            width: parent.width
            visible: browserRoot.restoreBusy
            text: "Restoring…"
            textFormat: Text.PlainText
            color: Theme.base04
            font.family: Theme.font
            font.pixelSize: 11
        }

        Text {
            width: parent.width
            visible: browserRoot.restoreTarget !== "" || browserRoot.restoreError !== ""
            text: browserRoot.restoreError !== ""
                ? browserRoot.restoreError
                : "Restored into " + browserRoot.restoreTarget
            textFormat: Text.PlainText
            wrapMode: Text.WrapAnywhere
            color: browserRoot.restoreError !== "" ? Theme.base08 : Theme.base0D
            font.family: Theme.font
            font.pixelSize: 10
        }

        ConfirmPrompt {
            id: restoreConfirm
            width: parent.width
            opened: browserRoot.confirmOpen
            message: browserRoot.restoreTargetName !== ""
                ? "Restore \u201C" + Model.plain(browserRoot.restoreTargetName)
                    + "\u201D into ~/Restored? Nothing outside that folder is touched."
                : ""
            confirmText: "Restore"
            cancelText: "Cancel"
            onConfirmed: browserRoot.confirmAccept()
            onCanceled: browserRoot.confirmCancel()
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
