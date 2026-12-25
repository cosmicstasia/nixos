// Weather panel: current conditions, hourly and daily forecast from
// Open-Meteo, editable location with geocoding suggestions, IP auto-detect,
// unit toggle and refresh. State persists in
// ~/.local/state/dotfiles/weather.json.
import QtQuick
import Quickshell
import Quickshell.Io
import "../../Ui"
import "../.."
import "Model.js" as Model

Panel {
    id: root

    readonly property string statePath: (Quickshell.env("XDG_STATE_HOME")
        || Quickshell.env("HOME") + "/.local/state") + "/dotfiles/weather.json"

    property var configuredLocation: null
    property var detectedLocation: null
    property var forecast: null
    property string unit: "metric"
    property bool unitInitialized: false
    property bool loading: false
    property bool locating: false
    property int locationAttempt: 0
    property var pendingForecastLocation: null
    property string errorText: ""

    property bool editingLocation: false
    property string locationInputText: ""
    property var suggestions: []
    property int suggestionIndex: 0
    property string geocodePendingQuery: ""
    property string geocodeActiveQuery: ""
    property string geocodeError: ""

    readonly property bool useImperial: root.unit === "imperial"
    readonly property var effectiveLocation: root.configuredLocation || root.detectedLocation
    readonly property string locationName: root.effectiveLocation && root.effectiveLocation.name
        ? root.effectiveLocation.name : "Detecting location…"
    readonly property string todayKey: Qt.formatDate(new Date(), "yyyy-MM-dd")

    function tint(color, alpha) {
        return Qt.rgba(color.r, color.g, color.b, alpha);
    }

    function defaultUnit() {
        const configured = String(root.setting("unit", "")).toLowerCase();
        if (configured === "f" || configured === "imperial")
            return "imperial";
        if (configured === "c" || configured === "metric")
            return "metric";
        return Model.localeUsesImperial(Quickshell.env("LANG") || Qt.locale().name) ? "imperial" : "metric";
    }

    function applyState(raw) {
        const state = Model.parseState(raw);
        const previous = JSON.stringify(root.configuredLocation);
        root.configuredLocation = state.location;
        if (state.unit.length > 0) {
            root.unit = state.unit;
            root.unitInitialized = true;
        } else if (!root.unitInitialized) {
            root.unit = root.defaultUnit();
            root.unitInitialized = true;
        }
        if (root.opened && JSON.stringify(state.location) !== previous)
            root.refresh();
    }

    function saveState() {
        Quickshell.execDetached(["mkdir", "-p", root.statePath.replace(/\/[^/]*$/, "")]);
        stateFile.setText(Model.serializeState(root.configuredLocation, root.unit));
    }

    function toggleUnit() {
        root.unit = root.useImperial ? "metric" : "imperial";
        root.unitInitialized = true;
        root.saveState();
    }

    function refresh() {
        if (root.configuredLocation && root.configuredLocation.latitude !== null
                && root.configuredLocation.longitude !== null) {
            root.fetchForecast(root.configuredLocation);
            return;
        }
        if (root.configuredLocation && root.configuredLocation.name.length > 0) {
            root.geocodeConfigured();
            return;
        }
        if (root.detectedLocation && root.detectedLocation.latitude !== null)
            root.fetchForecast(root.detectedLocation);
        else
            root.detectLocation();
    }

    function detectLocation() {
        if (root.locating)
            return;
        root.locating = true;
        root.locationAttempt = 1;
        root.startLocationRequest("https://ipwho.is/");
    }

    function startLocationRequest(url) {
        locationProc.running = false;
        locationProc.command = ["curl", "-fsS", "--max-time", "6", url];
        locationProc.running = true;
    }

    function handleLocation(raw, code) {
        const parsed = code === 0 ? Model.parseIpLocation(raw) : null;
        if (parsed && parsed.latitude !== null) {
            root.locating = false;
            if (root.configuredLocation && root.configuredLocation.latitude !== null)
                return;
            root.detectedLocation = parsed;
            root.fetchForecast(parsed);
            return;
        }
        if (root.locationAttempt === 1) {
            root.locationAttempt = 2;
            root.startLocationRequest("https://ipapi.co/json/");
            return;
        }
        root.locating = false;
        root.errorText = "Could not detect location";
    }

    function fetchForecast(location) {
        const url = Model.buildForecastUrl(location);
        if (url.length === 0)
            return;
        if (forecastProc.running) {
            root.pendingForecastLocation = location;
            return;
        }
        root.pendingForecastLocation = null;
        root.loading = true;
        forecastProc.command = ["curl", "-fsS", "--max-time", "8",
            "-A", "dotfiles-quickshell-weather/1.0", url];
        forecastProc.running = true;
    }

    function geocodeConfigured() {
        if (geocodeProc.running)
            return;
        const name = root.configuredLocation ? root.configuredLocation.name : "";
        if (name.length === 0)
            return;
        root.geocodeActiveQuery = name;
        geocodeProc.command = ["curl", "-fsS", "--max-time", "6",
            "-A", "dotfiles-quickshell-weather/1.0", Model.buildGeocodeUrl(name)];
        geocodeProc.running = true;
    }

    function startEditingLocation() {
        root.editingLocation = true;
        root.geocodeError = "";
        root.suggestions = [];
        root.suggestionIndex = 0;
        root.locationInputText = root.configuredLocation && root.configuredLocation.name
            ? root.configuredLocation.name : "";
        locationInput.text = root.locationInputText;
        Qt.callLater(function() {
            locationInput.selectAll();
            locationInput.forceActiveFocus();
        });
    }

    function cancelEditingLocation() {
        root.editingLocation = false;
        root.suggestions = [];
        root.geocodeError = "";
        root.locationInputText = "";
        geocodeDebounce.stop();
    }

    function clearLocation() {
        root.configuredLocation = null;
        root.detectedLocation = null;
        root.editingLocation = false;
        root.suggestions = [];
        root.locationInputText = "";
        root.saveState();
        root.refresh();
    }

    function commitSuggestion(suggestion) {
        if (!suggestion)
            return;
        root.configuredLocation = {
            name: suggestion.name,
            latitude: suggestion.latitude,
            longitude: suggestion.longitude,
            country: suggestion.country || ""
        };
        root.detectedLocation = null;
        root.editingLocation = false;
        root.suggestions = [];
        root.geocodeError = "";
        root.saveState();
        root.refresh();
    }

    function commitLocation() {
        if (root.locationInputText.trim().length === 0) {
            root.clearLocation();
            return;
        }
        if (root.suggestions.length > 0) {
            const index = Math.max(0, Math.min(root.suggestionIndex, root.suggestions.length - 1));
            root.commitSuggestion(root.suggestions[index]);
            return;
        }
        root.geocodeError = "No matching location yet — type a city name and pick a result";
    }

    function requestGeocode() {
        const query = locationInput.text.trim();
        if (query.length < 2) {
            root.suggestions = [];
            return;
        }
        root.geocodePendingQuery = query;
        if (!geocodeProc.running)
            root.startGeocode();
    }

    function startGeocode() {
        root.geocodeActiveQuery = root.geocodePendingQuery;
        root.geocodeError = "";
        geocodeProc.command = ["curl", "-fsS", "--max-time", "6",
            "-A", "dotfiles-quickshell-weather/1.0", Model.buildGeocodeUrl(root.geocodeActiveQuery)];
        geocodeProc.running = true;
    }

    function dayLabel(dateString) {
        return Model.dayName(dateString, root.todayKey);
    }

    Component.onCompleted: {
        Quickshell.execDetached(["mkdir", "-p", root.statePath.replace(/\/[^/]*$/, "")]);
        stateFile.reload();
        if (!root.unitInitialized) {
            root.unit = root.defaultUnit();
            root.unitInitialized = true;
        }
    }

    onOpenedChanged: {
        if (root.opened) {
            root.errorText = "";
            root.geocodeError = "";
            stateFile.reload();
            root.refresh();
        } else {
            root.cancelEditingLocation();
        }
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

    Timer {
        id: refreshTimer
        interval: 15 * 60 * 1000
        running: root.opened
        repeat: true
        onTriggered: root.refresh()
    }

    Timer {
        id: geocodeDebounce
        interval: 320
        repeat: false
        onTriggered: root.requestGeocode()
    }

    Process {
        id: locationProc
        stdout: StdioCollector {
            waitForEnd: true
            onStreamFinished: {
                const raw = String(text || "");
                root.handleLocation(raw, raw.length > 0 ? 0 : 1);
            }
        }
    }

    Process {
        id: forecastProc
        stdout: StdioCollector {
            waitForEnd: true
            onStreamFinished: {
                const parsed = Model.parseForecast(text);
                root.loading = false;
                if (parsed) {
                    root.forecast = parsed;
                    root.errorText = "";
                } else if (root.errorText.length === 0) {
                    root.errorText = "Weather data unavailable";
                }
            }
        }
        onExited: function(code) {
            root.loading = false;
            if (code !== 0 && root.forecast === null && root.errorText.length === 0)
                root.errorText = "Weather data unavailable";
            if (root.pendingForecastLocation !== null) {
                const pending = root.pendingForecastLocation;
                root.pendingForecastLocation = null;
                Qt.callLater(function() { root.fetchForecast(pending); });
            }
        }
    }

    Process {
        id: geocodeProc
        stdout: StdioCollector {
            waitForEnd: true
            onStreamFinished: {
                if (root.editingLocation)
                    root.suggestions = Model.parseGeocodingResults(text);
                else if (root.configuredLocation && root.configuredLocation.name === root.geocodeActiveQuery) {
                    const results = Model.parseGeocodingResults(text);
                    if (results.length > 0) {
                        const hit = results[0];
                        root.detectedLocation = {
                            name: hit.name,
                            latitude: hit.latitude,
                            longitude: hit.longitude,
                            country: hit.country || ""
                        };
                        root.fetchForecast(root.detectedLocation);
                    }
                }
                if (root.geocodePendingQuery !== root.geocodeActiveQuery && root.editingLocation) {
                    Qt.callLater(root.startGeocode);
                } else if (root.editingLocation) {
                    root.suggestionIndex = 0;
                }
            }
        }
    }

    BarPopover {
        id: overlay
        shown: root.opened
        title: "Weather"
        cardWidth: 560
        popoverName: "weather-popover"
        anchorItem: Ui.popoverOwner === root.pluginId ? Ui.popoverAnchor : null
        onDismissed: root.close()

        Column {
            width: parent.width
            spacing: 12

            // ---- Hero / controls ---------------------------------------
            Item {
                width: parent.width
                height: Math.max(heroRow.implicitHeight, controlsRow.implicitHeight)

                Row {
                    id: heroRow
                    anchors.left: parent.left
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 14

                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: root.forecast !== null
                            ? Model.iconForOpenMeteoCode(root.forecast.current.code, !root.forecast.current.isDay)
                            : "—"
                        color: Theme.base0A
                        font.family: Theme.font
                        font.pixelSize: 54
                    }
                    Column {
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 1

                        Row {
                            spacing: 3
                            Text {
                                text: root.forecast !== null
                                    ? Model.formatTemp(root.forecast.current.tempC, root.useImperial)
                                    : "—"
                                color: Theme.base05
                                font.family: Theme.font
                                font.pixelSize: 40
                                font.bold: true
                            }
                            Text {
                                anchors.bottom: parent.bottom
                                anchors.bottomMargin: 8
                                text: root.useImperial ? "F" : "C"
                                color: Theme.base04
                                font.family: Theme.font
                                font.pixelSize: 14
                            }
                        }
                        Text {
                            visible: root.forecast !== null
                            text: root.forecast !== null
                                ? Model.describeCode(root.forecast.current.code)
                                    + " · Feels " + Model.formatTemp(root.forecast.current.feelsC, root.useImperial)
                                : ""
                            color: Theme.base04
                            font.family: Theme.font
                            font.pixelSize: 11
                        }
                    }
                }

                Row {
                    id: controlsRow
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 6

                    PillButton {
                        label: root.useImperial ? "°F → °C" : "°C → °F"
                        onClicked: root.toggleUnit()
                    }
                    PillButton {
                        label: root.loading ? "…" : "Refresh"
                        enabled: !root.loading
                        onClicked: root.refresh()
                    }
                }
            }

            // ---- Location row / editor ---------------------------------
            Rectangle {
                visible: !root.editingLocation
                width: parent.width
                height: locationRow.implicitHeight + 14
                radius: 6
                color: Theme.base01

                Row {
                    id: locationRow
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.margins: 8
                    spacing: 8

                    Text {
                        text: "\u{f041}"
                        color: Theme.base04
                        font.family: Theme.font
                        font.pixelSize: 13
                    }
                    Text {
                        width: parent.width - editButton.width - 80
                        elide: Text.ElideRight
                        text: root.locationName
                        color: Theme.base05
                        font.family: Theme.font
                        font.pixelSize: 12
                    }
                    Rectangle {
                        id: editButton
                        width: 58
                        height: 24
                        radius: 5
                        color: editArea.containsMouse ? Theme.base02 : Theme.base00
                        border.width: 1
                        border.color: Theme.base02
                        Text {
                            anchors.centerIn: parent
                            text: "Change"
                            color: Theme.base0D
                            font.family: Theme.font
                            font.pixelSize: 10
                        }
                        MouseArea {
                            id: editArea
                            anchors.fill: parent
                            hoverEnabled: true
                            onClicked: root.startEditingLocation()
                        }
                    }
                    Rectangle {
                        visible: root.configuredLocation !== null
                        width: 58
                        height: 24
                        radius: 5
                        color: autoArea.containsMouse ? Theme.base02 : Theme.base00
                        border.width: 1
                        border.color: Theme.base02
                        Text {
                            anchors.centerIn: parent
                            text: "Auto"
                            color: Theme.base05
                            font.family: Theme.font
                            font.pixelSize: 10
                        }
                        MouseArea {
                            id: autoArea
                            anchors.fill: parent
                            hoverEnabled: true
                            onClicked: root.clearLocation()
                        }
                    }
                }
            }

            Column {
                visible: root.editingLocation
                width: parent.width
                spacing: 6

                Rectangle {
                    width: parent.width
                    height: 36
                    radius: 6
                    color: Theme.base01
                    border.width: 1
                    border.color: locationInput.activeFocus ? Theme.base0D : Theme.base02

                    TextInput {
                        id: locationInput
                        anchors.fill: parent
                        anchors.leftMargin: 10
                        anchors.rightMargin: 10
                        verticalAlignment: TextInput.AlignVCenter
                        color: Theme.base05
                        selectionColor: root.tint(Theme.base0D, 0.35)
                        selectedTextColor: Theme.base05
                        font.family: Theme.font
                        font.pixelSize: 13
                        onTextChanged: {
                            root.locationInputText = text;
                            if (root.editingLocation)
                                geocodeDebounce.restart();
                        }
                        Keys.onPressed: function(event) {
                            if (event.key === Qt.Key_Escape) {
                                root.cancelEditingLocation();
                                event.accepted = true;
                            } else if (event.key === Qt.Key_Down) {
                                if (root.suggestionIndex < root.suggestions.length - 1)
                                    root.suggestionIndex++;
                                event.accepted = true;
                            } else if (event.key === Qt.Key_Up) {
                                if (root.suggestionIndex > 0)
                                    root.suggestionIndex--;
                                event.accepted = true;
                            } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                                root.commitLocation();
                                event.accepted = true;
                            }
                        }
                    }
                    Text {
                        anchors.left: parent.left
                        anchors.leftMargin: 10
                        anchors.verticalCenter: parent.verticalCenter
                        visible: locationInput.text.length === 0
                        text: "Search city…"
                        color: Theme.base03
                        font.family: Theme.font
                        font.pixelSize: 12
                    }
                }

                Row {
                    spacing: 8

                    PillButton {
                        label: "Use auto (IP)"
                        onClicked: root.clearLocation()
                    }
                    PillButton {
                        label: "Cancel"
                        onClicked: root.cancelEditingLocation()
                    }
                }

                Text {
                    visible: root.geocodeError.length > 0
                    width: parent.width
                    wrapMode: Text.WordWrap
                    text: root.geocodeError
                    color: Theme.base08
                    font.family: Theme.font
                    font.pixelSize: 10
                }

                Column {
                    visible: root.suggestions.length > 0
                    width: parent.width
                    spacing: 2

                    Repeater {
                        model: root.suggestions

                        Rectangle {
                            required property var modelData
                            required property int index
                            width: parent.width
                            height: 32
                            radius: 5
                            color: index === root.suggestionIndex ? Theme.base02 : Theme.base01
                            Text {
                                anchors.left: parent.left
                                anchors.leftMargin: 10
                                anchors.verticalCenter: parent.verticalCenter
                                width: parent.width - 20
                                elide: Text.ElideRight
                                text: modelData.name + (modelData.description ? "  ·  " + modelData.description : "")
                                color: index === root.suggestionIndex ? Theme.base0D : Theme.base05
                                font.family: Theme.font
                                font.pixelSize: 11
                            }
                            MouseArea {
                                anchors.fill: parent
                                hoverEnabled: true
                                onPositionChanged: root.suggestionIndex = index
                                onClicked: root.commitSuggestion(modelData)
                            }
                        }
                    }
                }
            }

            // ---- Current stats -----------------------------------------
            Row {
                visible: root.forecast !== null
                width: parent.width
                spacing: 28

                StatBlock {
                    label: "Wind"
                    value: root.forecast !== null
                        ? Model.formatWind(root.forecast.current.windKph, root.useImperial) : ""
                }
                StatBlock {
                    label: "Humidity"
                    value: root.forecast !== null ? Math.round(root.forecast.current.humidity) + "%" : ""
                }
                StatBlock {
                    label: "Updated"
                    value: root.loading ? "Refreshing…" : (root.forecast !== null && root.forecast.time
                        ? String(root.forecast.time).slice(11, 16) : "")
                }
            }

            Text {
                visible: root.errorText.length > 0
                width: parent.width
                wrapMode: Text.WordWrap
                text: root.errorText
                color: Theme.base08
                font.family: Theme.font
                font.pixelSize: 11
            }

            Text {
                visible: root.forecast === null && root.errorText.length === 0
                width: parent.width
                text: root.loading || root.locating ? "Fetching weather…" : "No forecast loaded"
                color: Theme.base03
                font.family: Theme.font
                font.pixelSize: 11
            }

            // ---- Hourly forecast ---------------------------------------
            Column {
                visible: root.forecast !== null && root.forecast.hourly.length > 0
                width: parent.width
                spacing: 6

                Rectangle {
                    width: parent.width
                    height: 1
                    color: root.tint(Theme.base05, 0.12)
                }
                SectionLabel { text: "Hourly" }

                Row {
                    width: parent.width
                    spacing: 4
                    Repeater {
                        model: root.forecast !== null ? root.forecast.hourly : []

                        Column {
                            required property var modelData
                            width: (parent.width - 28) / 8
                            spacing: 2
                            Text {
                                anchors.horizontalCenter: parent.horizontalCenter
                                text: modelData.label
                                color: Theme.base04
                                font.family: Theme.font
                                font.pixelSize: 9
                            }
                            Text {
                                anchors.horizontalCenter: parent.horizontalCenter
                                text: Model.iconForOpenMeteoCode(modelData.code, !root.forecast.current.isDay)
                                color: Theme.base0A
                                font.family: Theme.font
                                font.pixelSize: 18
                            }
                            Text {
                                anchors.horizontalCenter: parent.horizontalCenter
                                text: Model.formatTemp(modelData.tempC, root.useImperial)
                                color: Theme.base05
                                font.family: Theme.font
                                font.pixelSize: 11
                                font.bold: true
                            }
                            Text {
                                anchors.horizontalCenter: parent.horizontalCenter
                                visible: modelData.precip > 0
                                text: modelData.precip + "%"
                                color: Theme.base0C
                                font.family: Theme.font
                                font.pixelSize: 8
                            }
                        }
                    }
                }
            }

            // ---- Daily forecast ----------------------------------------
            Column {
                visible: root.forecast !== null && root.forecast.daily.length > 0
                width: parent.width
                spacing: 6

                Rectangle {
                    width: parent.width
                    height: 1
                    color: root.tint(Theme.base05, 0.12)
                }
                SectionLabel { text: "Daily forecast" }

                Row {
                    width: parent.width
                    spacing: 8
                    Repeater {
                        model: root.forecast !== null ? root.forecast.daily : []

                        Rectangle {
                            required property var modelData
                            width: (parent.width - 24) / 4
                            height: dailyRow.implicitHeight + 16
                            radius: 6
                            color: Theme.base01

                            Row {
                                id: dailyRow
                                anchors.centerIn: parent
                                spacing: 8
                                Text {
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: Model.iconForOpenMeteoCode(modelData.code, false)
                                    color: Theme.base0A
                                    font.family: Theme.font
                                    font.pixelSize: 22
                                }
                                Column {
                                    anchors.verticalCenter: parent.verticalCenter
                                    spacing: 1
                                    Text {
                                        text: root.dayLabel(modelData.date)
                                        color: Theme.base04
                                        font.family: Theme.font
                                        font.pixelSize: 10
                                        font.bold: true
                                    }
                                    Text {
                                        text: Model.formatTemp(modelData.maxC, root.useImperial)
                                            + " / " + Model.formatTemp(modelData.minC, root.useImperial)
                                        color: Theme.base05
                                        font.family: Theme.font
                                        font.pixelSize: 11
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    component SectionLabel: Text {
        color: Theme.base04
        font.family: Theme.font
        font.pixelSize: 10
        font.bold: true
        font.letterSpacing: 1.0
    }

    component StatBlock: Column {
        property string label: ""
        property string value: ""
        spacing: 1
        Text {
            text: label.toUpperCase()
            color: Theme.base03
            font.family: Theme.font
            font.pixelSize: 9
            font.bold: true
            font.letterSpacing: 1
        }
        Text {
            text: value
            color: Theme.base05
            font.family: Theme.font
            font.pixelSize: 12
        }
    }

    component PillButton: Rectangle {
        id: button
        property string label: ""
        signal clicked
        height: 26
        radius: 5
        implicitWidth: buttonLabel.implicitWidth + 18
        opacity: enabled ? 1 : 0.5
        color: buttonArea.containsMouse ? Theme.base02 : Theme.base01
        border.width: 1
        border.color: Theme.base02

        Text {
            id: buttonLabel
            anchors.centerIn: parent
            text: button.label
            color: Theme.base05
            font.family: Theme.font
            font.pixelSize: 10
        }
        MouseArea {
            id: buttonArea
            anchors.fill: parent
            hoverEnabled: true
            enabled: button.enabled
            onClicked: button.clicked()
        }
    }
}
