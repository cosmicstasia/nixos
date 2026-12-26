// Elsewhen-style world clock: a row per city with a daylight strip, a
// spinnable globe with the day/night terminator and city markers, city search
// over the bundled catalogue, add/remove, reorder and 24-hour toggle. State
// persists in ~/.local/state/dotfiles/elsewhen.json.
import QtQuick
import Quickshell
import Quickshell.Io
import "../../Ui"
import "../.."
import "Model.js" as Model

Panel {
    id: root

    readonly property string statePath: (Quickshell.env("XDG_STATE_HOME")
        || Quickshell.env("HOME") + "/.local/state") + "/dotfiles/elsewhen.json"
    readonly property string pluginDir: (Quickshell.shellDir || "") + "/plugins/world-clock"

    property var cities: []
    property var catalog: []
    property var probe: ({})
    property string localZone: ""
    property int localOffsetMinutes: -(new Date().getTimezoneOffset())
    property double nowMs: Date.now()
    property var stateHour24: null
    property string offsetMode: "home"
    property bool stateReady: false
    property bool catalogReady: false
    property bool started: false
    property bool probeQueued: false
    property string searchText: ""
    property int searchIndex: 0
    property string selectedKey: ""
    property string statusText: ""

    readonly property bool autoHour24: Qt.locale().timeFormat(Locale.ShortFormat).indexOf("H") >= 0
    readonly property bool use24: root.stateHour24 === null ? root.autoHour24 : root.stateHour24
    readonly property var clockRows: Model.rows(root.cities, root.probe, root.nowMs,
        root.localOffsetMinutes, root.use24, root.catalog)
    readonly property var searchResults: Model.searchCities(root.catalog, root.cities,
        root.searchText, 8)
    readonly property string localTimeText: {
        const here = Model.localParts(root.nowMs);
        const time = Model.formatTime(here, root.use24);
        return root.use24 ? time : time + " " + Model.meridiem(here);
    }
    readonly property string localDateText: {
        const here = Model.localParts(root.nowMs);
        return Model.formatDate(here);
    }

    function tint(color, alpha) {
        return Qt.rgba(color.r, color.g, color.b, alpha);
    }

    function enrichCities(list) {
        const out = [];
        for (let i = 0; i < list.length; i++) {
            const city = Model.withCatalogCoordinates(list[i], root.catalog);
            if (city)
                out.push(city);
        }
        return out;
    }

    function applyState(raw) {
        const parsed = Model.parseState(raw);
        root.stateHour24 = parsed.hour24;
        if (root.catalogReady) {
            const next = root.enrichCities(parsed.cities);
            if (JSON.stringify(next) !== JSON.stringify(root.cities))
                root.cities = next;
        } else if (parsed.cities.length > 0) {
            root.cities = parsed.cities;
        }
        root.stateReady = true;
        root.maybeStart();
    }

    function saveState() {
        Quickshell.execDetached(["mkdir", "-p", root.statePath.replace(/\/[^/]*$/, "")]);
        stateFile.setText(Model.serializeState(root.cities, root.stateHour24));
    }

    function maybeStart() {
        if (root.started || !root.stateReady || !root.catalogReady)
            return;
        root.started = true;
        root.tick();
        root.probeZones();
    }

    function probeZones() {
        if (!root.started)
            return;
        if (probeProc.running) {
            root.probeQueued = true;
            return;
        }
        const ids = [];
        for (let i = 0; i < root.cities.length; i++) {
            if (root.cities[i] && root.cities[i].zone)
                ids.push(root.cities[i].zone);
        }
        if (root.previewCity && root.previewCity.zone)
            ids.push(root.previewCity.zone);
        probeProc.command = Model.probeCommand(ids, true);
        probeProc.running = true;
    }

    function applyProbe(raw) {
        root.probe = Model.parseProbe(raw);
        const lz = Model.localZoneFromProbe(raw);
        if (lz.length > 0)
            root.localZone = lz;
        root.localOffsetMinutes = -(new Date().getTimezoneOffset());
        if (root.cities.length === 0) {
            root.cities = Model.seedCities(root.localZone, root.catalog);
            root.saveState();
            // These were not part of the lookup that has just finished.
            root.probeQueued = true;
        }
        root.tick();
        if (root.probeQueued) {
            root.probeQueued = false;
            Qt.callLater(root.probeZones);
        }
    }

    function tick() {
        root.nowMs = Date.now();
        root.localOffsetMinutes = -(new Date().getTimezoneOffset());
    }

    // A marker clicked on the globe that is not in the list.
    property var previewCity: null

    function selectCity(city) {
        if (!city)
            return;
        root.selectedKey = Model.cityKey(city);
        globe.focusCity(city);
    }

    function focusSelected() {
        for (let i = 0; i < root.cities.length; i++) {
            if (Model.cityKey(root.cities[i]) === root.selectedKey) {
                globe.focusCity(root.cities[i]);
                return;
            }
        }
    }

    function addCity(city) {
        const next = Model.addCity(root.cities, city);
        if (next.length === root.cities.length)
            return false;
        root.cities = next;
        root.saveState();
        root.probeZones();
        root.selectedKey = Model.cityKey(city);
        root.focusSelected();
        root.statusText = "Added " + (city.name || city.zone);
        searchInput.text = "";
        root.searchIndex = 0;
        return true;
    }

    function removeCityAt(index) {
        if (root.cities.length <= 1) {
            root.statusText = "Keep at least one city";
            return false;
        }
        const removed = root.cities[index];
        root.cities = Model.removeCityAt(root.cities, index);
        root.saveState();
        root.probeZones();
        if (removed && root.selectedKey === Model.cityKey(removed)) {
            root.selectedKey = "";
            if (root.cities.length > 0)
                root.selectCity(root.cities[Math.min(index, root.cities.length - 1)]);
        }
        return true;
    }

    function moveCity(from, to) {
        const next = Model.moveCity(root.cities, from, to);
        if (next === root.cities)
            return false;
        root.cities = next;
        root.saveState();
        return true;
    }

    function toggleHour24() {
        root.stateHour24 = !root.use24;
        root.saveState();
    }

    function toggleOffsetMode() {
        root.offsetMode = root.offsetMode === "utc" ? "home" : "utc";
    }

    function addCityByZone(arg) {
        const text = String(arg || "").trim();
        if (text.length === 0)
            return "missing zone";
        let name = "";
        let zone = text;
        if (text.indexOf("|") >= 0) {
            const parts = text.split("|");
            name = parts[0].trim();
            zone = parts[1].trim();
        }
        const found = Model.cityInCatalog(root.catalog, zone, name);
        const city = found
            ? { name: found.name, zone: found.zone, lat: found.lat, lon: found.lon }
            : { name: name || Model.labelForZoneId(zone), zone: zone };
        return root.addCity(city) ? "ok" : "exists";
    }

    function removeCityByZone(arg) {
        const key = String(arg || "").trim().toLowerCase();
        for (let i = 0; i < root.cities.length; i++) {
            const city = root.cities[i];
            if (city.zone.toLowerCase() === key || city.name.toLowerCase() === key)
                return root.removeCityAt(i) ? "ok" : "last";
        }
        return "unknown";
    }

    function resetCities() {
        root.cities = Model.seedCities(root.localZone, root.catalog);
        root.selectedKey = "";
        root.saveState();
        root.probeZones();
        if (root.cities.length > 0)
            root.selectCity(root.cities[0]);
        return "ok";
    }

    function times() {
        root.tick();
        return JSON.stringify(root.clockRows);
    }

    onOpenedChanged: {
        if (root.opened) {
            root.statusText = "";
            root.searchText = "";
            root.searchIndex = 0;
            root.tick();
            root.probeZones();
            if (root.selectedKey.length === 0 && root.cities.length > 0)
                root.selectCity(root.cities[0]);
            else
                Qt.callLater(root.focusSelected);
        }
    }

    Component.onCompleted: {
        Quickshell.execDetached(["mkdir", "-p", root.statePath.replace(/\/[^/]*$/, "")]);
        root.tick();
        stateFile.reload();
    }

    FileView {
        id: stateFile
        path: root.statePath
        watchChanges: true
        printErrors: false
        onLoaded: root.applyState(text())
        onLoadFailed: root.applyState("")
        onFileChanged: reload()
    }

    FileView {
        id: catalogFile
        path: root.pluginDir + "/cities.json"
        printErrors: false
        onLoaded: {
            try {
                root.catalog = Model.normalizeCatalog(JSON.parse(text()));
            } catch (e) {
                root.catalog = [];
            }
            root.catalogReady = true;
            if (root.stateReady) {
                const next = root.enrichCities(root.cities);
                if (JSON.stringify(next) !== JSON.stringify(root.cities))
                    root.cities = next;
            }
            root.maybeStart();
        }
        onLoadFailed: {
            root.catalog = [];
            root.catalogReady = true;
            root.maybeStart();
        }
    }

    Process {
        id: probeProc
        stdout: StdioCollector {
            waitForEnd: true
            onStreamFinished: root.applyProbe(text)
        }
        onExited: function(code) {
            if (code !== 0 && root.cities.length === 0) {
                root.cities = Model.seedCities(root.localZone, root.catalog);
                root.saveState();
                root.tick();
            }
        }
    }

    Timer {
        interval: 1000
        running: root.opened
        repeat: true
        onTriggered: root.tick()
    }

    Timer {
        interval: 300000
        running: root.opened
        repeat: true
        onTriggered: root.probeZones()
    }

    OverlayWindow {
        shown: root.opened
        title: "World clock"
        cardWidth: 820
        onDismissed: root.close()

        Column {
            width: parent.width
            spacing: 10

            // ---- local time header -----------------------------------
            Row {
                width: parent.width
                spacing: 12

                Column {
                    id: localColumn
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 1
                    Text {
                        textFormat: Text.PlainText
                        text: root.localTimeText
                        color: Theme.base05
                        font.family: Theme.font
                        font.pixelSize: 22
                        font.bold: true
                    }
                    Text {
                        textFormat: Text.PlainText
                        text: "Local" + (root.localZone.length > 0 ? " · " + root.localZone : "")
                            + " · " + root.localDateText
                        color: Theme.base04
                        font.family: Theme.font
                        font.pixelSize: 10
                    }
                }

                Item { width: Math.max(0, parent.width - localColumn.width - headerControls.width - 24); height: 1 }

                Row {
                    id: headerControls
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 6

                    PillButton {
                        label: root.use24 ? "24h" : "12h"
                        active: root.use24
                        onClicked: root.toggleHour24()
                    }
                    PillButton {
                        label: root.offsetMode === "utc" ? "UTC offsets" : "Home offsets"
                        onClicked: root.toggleOffsetMode()
                    }
                }
            }

            // ---- globe + selected city -------------------------------
            Row {
                width: parent.width
                spacing: 12

                Globe {
                    id: globe
                    width: Math.min(360, parent.width * 0.5)
                    height: 280
                    catalog: root.catalog
                    tracked: root.cities
                    selectedKey: root.selectedKey
                    onCitySelected: function(city) {
                        root.previewCity = city;
                        root.selectedKey = Model.cityKey(city);
                        root.probeZones();
                    }
                }

                Column {
                    width: parent.width - globe.width - 12
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 8

                    readonly property var selectedRow: {
                        for (let i = 0; i < root.clockRows.length; i++) {
                            const row = root.clockRows[i];
                            if (Model.cityKey(row) === root.selectedKey
                                    || (row.name + "\u0000" + row.zone) === root.selectedKey)
                                return row;
                        }
                        if (root.previewCity && Model.cityKey(root.previewCity) === root.selectedKey)
                            return Model.rowFor(root.previewCity, root.probe, root.nowMs,
                                root.localOffsetMinutes, root.use24, root.catalog);
                        return root.clockRows.length > 0 ? root.clockRows[0] : null;
                    }

                    Text {
                        textFormat: Text.PlainText
                        width: parent.width
                        elide: Text.ElideRight
                        text: parent.selectedRow ? parent.selectedRow.name : "Pick a city"
                        color: Theme.base0D
                        font.family: Theme.font
                        font.pixelSize: 16
                        font.bold: true
                    }
                    Text {
                        textFormat: Text.PlainText
                        width: parent.width
                        elide: Text.ElideRight
                        text: parent.selectedRow && parent.selectedRow.ready
                            ? parent.selectedRow.date
                                + (parent.selectedRow.dayLabel.length > 0
                                    ? " · " + parent.selectedRow.dayLabel : "")
                            : "Drag the globe to spin it · click a marker to select"
                        color: Theme.base04
                        font.family: Theme.font
                        font.pixelSize: 11
                    }
                    Text {
                        textFormat: Text.PlainText
                        visible: parent.selectedRow && parent.selectedRow.ready
                        text: parent.selectedRow && parent.selectedRow.ready
                            ? parent.selectedRow.time + (parent.selectedRow.meridiem.length > 0
                                ? " " + parent.selectedRow.meridiem : "")
                            : ""
                        color: Theme.base05
                        font.family: Theme.font
                        font.pixelSize: 34
                        font.bold: true
                    }
                    Text {
                        textFormat: Text.PlainText
                        visible: parent.selectedRow && parent.selectedRow.ready
                        text: parent.selectedRow && parent.selectedRow.ready
                            ? (parent.selectedRow.utcOffset
                                + (parent.selectedRow.relative.length > 0
                                    ? "  ·  " + parent.selectedRow.relative + " from here" : ""))
                            : ""
                        color: Theme.base04
                        font.family: Theme.font
                        font.pixelSize: 11
                    }
                    Text {
                        textFormat: Text.PlainText
                        width: parent.width
                        wrapMode: Text.WordWrap
                        visible: root.statusText.length > 0
                        text: root.statusText
                        color: Theme.base0B
                        font.family: Theme.font
                        font.pixelSize: 10
                    }
                    Text {
                        textFormat: Text.PlainText
                        width: parent.width
                        wrapMode: Text.WordWrap
                        text: root.cities.length + (root.cities.length === 1 ? " city" : " cities")
                            + " · ↑ ↓ reorder · ✕ remove"
                        color: Theme.base03
                        font.family: Theme.font
                        font.pixelSize: 10
                    }
                }
            }

            // ---- city rows -------------------------------------------
            Flickable {
                id: rowFlick
                width: parent.width
                height: Math.min(rowColumn.implicitHeight, 286)
                contentWidth: width
                contentHeight: rowColumn.implicitHeight
                clip: true
                boundsBehavior: Flickable.StopAtBounds

                Column {
                    id: rowColumn
                    width: rowFlick.width
                    spacing: 6

                    Repeater {
                        model: root.cities

                        CityRow {
                            required property var modelData
                            city: modelData
                            rowData: root.clockRows[index] || ({})
                            panel: root
                            count: root.cities.length
                            offsetMode: root.offsetMode
                            selected: Model.cityKey(modelData) === root.selectedKey
                            onSelectRequested: root.selectCity(modelData)
                            onRemoveRequested: root.removeCityAt(index)
                            onMoveUpRequested: root.moveCity(index, index - 1)
                            onMoveDownRequested: root.moveCity(index, index + 1)
                        }
                    }
                }
            }

            // ---- add city search -------------------------------------
            Column {
                width: parent.width
                spacing: 4

                Rectangle {
                    width: parent.width
                    height: 34
                    radius: 6
                    color: Theme.base01
                    border.width: 1
                    border.color: searchInput.activeFocus ? Theme.base0D : Theme.base02

                    TextInput {
                        id: searchInput
                        clip: true
                        anchors.fill: parent
                        anchors.leftMargin: 10
                        anchors.rightMargin: 10
                        verticalAlignment: TextInput.AlignVCenter
                        color: Theme.base05
                        selectionColor: root.tint(Theme.base0D, 0.35)
                        selectedTextColor: Theme.base05
                        font.family: Theme.font
                        font.pixelSize: 12
                        onTextChanged: {
                            if (root.searchText !== text)
                                root.searchText = text;
                            root.searchIndex = 0;
                        }
                        Keys.onPressed: function(event) {
                            if (event.key === Qt.Key_Down) {
                                if (root.searchResults.length > 0)
                                    root.searchIndex = Math.min(root.searchIndex + 1, root.searchResults.length - 1);
                                event.accepted = true;
                            } else if (event.key === Qt.Key_Up) {
                                root.searchIndex = Math.max(0, root.searchIndex - 1);
                                event.accepted = true;
                            } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                                if (root.searchText.trim().length > 0 && root.searchResults.length > 0)
                                    root.addCity(root.searchResults[Math.max(0, Math.min(root.searchIndex, root.searchResults.length - 1))]);
                                event.accepted = true;
                            } else if (event.key === Qt.Key_Escape) {
                                if (text.length > 0) {
                                    text = "";
                                    event.accepted = true;
                                }
                            }
                        }
                    }
                    Text {
                        anchors.left: parent.left
                        anchors.leftMargin: 10
                        anchors.verticalCenter: parent.verticalCenter
                        visible: searchInput.text.length === 0
                        text: "Add a city or timezone…"
                        color: Theme.base03
                        font.family: Theme.font
                        font.pixelSize: 11
                    }
                }

                Column {
                    width: parent.width
                    spacing: 2
                    visible: root.searchText.trim().length > 0

                    Repeater {
                        model: root.searchResults

                        Rectangle {
                            required property var modelData
                            required property int index
                            width: parent.width
                            height: 30
                            radius: 5
                            color: index === root.searchIndex ? Theme.base02 : Theme.base01
                            Text {
                                textFormat: Text.PlainText
                                anchors.left: parent.left
                                anchors.leftMargin: 10
                                anchors.verticalCenter: parent.verticalCenter
                                text: modelData.name + "  ·  " + modelData.zone
                                color: index === root.searchIndex ? Theme.base0D : Theme.base05
                                font.family: Theme.font
                                font.pixelSize: 11
                            }
                            MouseArea {
                                anchors.fill: parent
                                hoverEnabled: true
                                onPositionChanged: root.searchIndex = index
                                onClicked: root.addCity(modelData)
                            }
                        }
                    }

                    Text {
                        visible: root.searchResults.length === 0
                        text: "No matching city"
                        color: Theme.base03
                        font.family: Theme.font
                        font.pixelSize: 10
                    }
                }
            }
        }
    }

    component PillButton: Rectangle {
        id: button
        property string label: ""
        property bool active: false
        signal clicked
        height: 24
        radius: 5
        implicitWidth: buttonLabel.implicitWidth + 18
        color: button.active ? Theme.base0D
            : buttonArea.containsMouse ? Theme.base02 : Theme.base01
        border.width: 1
        border.color: button.active ? Theme.base0D : Theme.base02

        Text {
            textFormat: Text.PlainText
            id: buttonLabel
            anchors.centerIn: parent
            text: button.label
            color: button.active ? Theme.base00 : Theme.base05
            font.family: Theme.font
            font.pixelSize: 10
        }
        MouseArea {
            id: buttonArea
            anchors.fill: parent
            hoverEnabled: true
            onClicked: button.clicked()
        }
    }
}
