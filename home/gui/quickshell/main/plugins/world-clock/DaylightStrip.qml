// A city's 24 hours, midnight to midnight: real daylight lit, and a marker at
// the current local time (gold by day, muted at night). Falls back to a fixed
// 06:00-18:00 band when coordinates are unknown.
import QtQuick
import "../.."
import "Sun.js" as Sun

Item {
    id: strip

    property bool ready: false
    property int offsetMinutes: 0
    property real progress: 0
    property real lat: 0
    property real lon: 0
    property bool hasPlace: false
    property double nowMs: 0

    readonly property var sun: {
        if (!ready || !hasPlace)
            return null;
        const midnight = Sun.localMidnightMs(nowMs, offsetMinutes);
        return Sun.sunTimes(lat, lon, midnight + 43200000, offsetMinutes);
    }
    readonly property var spans: sun ? Sun.litSpans(sun) : [{ x0: 0.25, x1: 0.75 }]
    readonly property bool litNow: sun ? Sun.litAt(sun, progress * 1440)
        : (ready && progress >= 0.25 && progress < 0.75)
    readonly property color daylightColor: Theme.base0A

    height: 16

    Rectangle {
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        height: 3
        radius: 2
        color: Qt.rgba(Theme.base05.r, Theme.base05.g, Theme.base05.b, 0.12)

        Repeater {
            model: strip.ready ? strip.spans : []

            Rectangle {
                required property var modelData
                x: parent.width * modelData.x0
                width: Math.max(1, parent.width * (modelData.x1 - modelData.x0))
                height: parent.height
                radius: 2
                color: Qt.rgba(Theme.base0A.r, Theme.base0A.g, Theme.base0A.b, 0.42)
            }
        }

        Rectangle {
            width: 10
            height: 10
            radius: 5
            x: Math.max(0, Math.min(parent.width - width,
                Math.round(parent.width * (strip.ready ? strip.progress : 0) - width / 2)))
            anchors.verticalCenter: parent.verticalCenter
            color: strip.litNow ? Theme.base0A : Theme.base00
            border.width: 2
            border.color: strip.litNow ? Theme.base0A : Theme.base05
        }
    }
}
