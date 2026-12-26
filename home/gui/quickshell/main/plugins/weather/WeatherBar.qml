// Compact bar weather widget: icon + temperature from Open-Meteo. Click opens
// the forecast panel, right-click sends the current conditions as a
// notification, middle-click refreshes. Location and unit live in
// ~/.local/state/dotfiles/weather.json (shared with the panel).
import QtQuick
import Quickshell
import Quickshell.Io
import "../../Ui"
import "../.."
import "Model.js" as Model

BarWidget {
    id: root

    readonly property string statePath: (Quickshell.env("XDG_STATE_HOME")
        || Quickshell.env("HOME") + "/.local/state") + "/dotfiles/weather.json"

    property string stateRaw: ""
    property var configuredLocation: null
    property var detectedLocation: null
    property var forecast: null
    property string unit: "metric"
    property bool unitInitialized: false
    property bool stateLoaded: false
    property bool loading: false
    property bool locating: false
    property int locationAttempt: 0
    property var pendingForecastLocation: null
    property string errorText: ""

    readonly property bool useImperial: root.unit === "imperial"
    readonly property var effectiveLocation: root.configuredLocation || root.detectedLocation
    readonly property string label: root.forecast !== null
        ? Model.iconForOpenMeteoCode(root.forecast.current.code, !root.forecast.current.isDay)
            + " " + Model.formatTemp(root.forecast.current.tempC, root.useImperial)
        : ""
    readonly property string statusText: root.forecast !== null
        ? (root.effectiveLocation && root.effectiveLocation.name
            ? root.effectiveLocation.name + " · " : "")
            + Model.formatTemp(root.forecast.current.tempC, root.useImperial)
            + " · " + Model.describeCode(root.forecast.current.code)
            + " · " + Model.formatWind(root.forecast.current.windKph, root.useImperial)
        : "Weather unavailable"

    visible: root.forecast !== null && root.label.length > 0
    implicitWidth: chip.implicitWidth
    implicitHeight: 22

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
        const hadConfigured = root.configuredLocation !== null;
        const changed = !root.stateLoaded || JSON.stringify(state.location) !== previous;
        root.configuredLocation = state.location;
        root.stateLoaded = true;
        if (state.unit.length > 0) {
            root.unit = state.unit;
            root.unitInitialized = true;
        } else if (!root.unitInitialized) {
            root.unit = root.defaultUnit();
            root.unitInitialized = true;
        }
        if (changed) {
            if (state.location === null && hadConfigured)
                root.detectedLocation = null;
            root.refresh();
        }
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
            root.errorText = "";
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
        geocodeProc.command = ["curl", "-fsS", "--max-time", "6",
            "-A", "dotfiles-quickshell-weather/1.0", Model.buildGeocodeUrl(name)];
        geocodeProc.running = true;
    }

    Component.onCompleted: {
        Quickshell.execDetached(["mkdir", "-p", root.statePath.replace(/\/[^/]*$/, "")]);
        stateFile.reload();
        if (!root.unitInitialized) {
            root.unit = root.defaultUnit();
            root.unitInitialized = true;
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
        // The network is often not up yet at login.
        interval: root.forecast === null ? 30000 : 15 * 60 * 1000
        running: true
        repeat: true
        onTriggered: root.refresh()
    }

    Timer {
        id: stateReloadKick
        interval: 1500
        running: true
        repeat: false
        onTriggered: stateFile.reload()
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
                } else {
                    root.errorText = "No matching location";
                }
            }
        }
    }

    Rectangle {
        id: chip
        anchors.fill: parent
        radius: 6
        color: root.hovered || root.panelOpen ? Theme.base01 : "transparent"
        implicitWidth: chipRow.implicitWidth + 14
        implicitHeight: 22

        Behavior on color {
            ColorAnimation { duration: 120 }
        }

        Row {
            id: chipRow
            anchors.centerIn: parent
            spacing: 5

            Text {
                textFormat: Text.PlainText
                text: root.forecast !== null
                    ? Model.iconForOpenMeteoCode(root.forecast.current.code, !root.forecast.current.isDay)
                    : ""
                color: Theme.base0A
                font.family: Theme.font
                font.pixelSize: 14
                verticalAlignment: Text.AlignVCenter
            }
            Text {
                textFormat: Text.PlainText
                text: root.forecast !== null
                    ? Model.formatTemp(root.forecast.current.tempC, root.useImperial)
                    : ""
                color: Theme.base05
                font.family: Theme.font
                font.pixelSize: 12
                verticalAlignment: Text.AlignVCenter
            }
        }
    }

    onClicked: function(mouse) {
        if (mouse.button === Qt.RightButton)
            Quickshell.execDetached(["notify-send", "-a", "Weather", "Weather", root.statusText]);
        else if (mouse.button === Qt.MiddleButton)
            root.refresh();
        else
            root.openPanel();
    }
}
