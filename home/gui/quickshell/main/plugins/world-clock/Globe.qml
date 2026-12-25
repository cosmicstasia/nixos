// Spinnable orthographic globe for the world-clock panel: coastlines, a
// day/night terminator with night shading, and city markers. Drag to rotate
// (with a short throw after release); click a marker to select its city.
import QtQuick
import Quickshell
import Quickshell.Io
import "../.."
import "GlobeModel.js" as Solar
import "Model.js" as Model

Item {
    id: root

    property var catalog: []
    property var tracked: []
    property string selectedKey: ""
    property var land: []
    property var landCoarse: []
    property real spin: 20
    property real viewLat: 18
    property real velocity: 0
    property double nowMs: Date.now()
    property bool dragging: false
    property bool transitioning: false

    readonly property real radius: Math.max(32, Math.min(width, height) / 2 - 10)
    readonly property var sub: Solar.subsolarPoint(nowMs)
    readonly property bool reduced: dragging || flight.running || transitioning || Math.abs(velocity) > 0.01
    readonly property string fontFamily: Theme.font
    readonly property color foreground: Theme.base05
    readonly property color accent: Theme.base0D
    readonly property color daylightMarker: Theme.base0A
    readonly property color serviceBase: Theme.base00

    signal citySelected(var city)

    // All tracked cities plus the bundled catalogue, tracked winning on a name
    // and zone collision. Entries are { name, zone, lat, lon, rank, tracked }.
    readonly property var markers: {
        var out = []
        var seen = {}
        for (var i = 0; i < tracked.length; i++) {
            var c = tracked[i]
            if (!c || c.lat === undefined || c.lat === null || c.lon === undefined || c.lon === null)
                continue
            var key = String(c.zone || "") + "\u0000" + String(c.name || "").toLowerCase()
            if (seen[key]) continue
            seen[key] = true
            out.push({ name: String(c.name || ""), zone: String(c.zone || ""),
                       lat: Number(c.lat), lon: Number(c.lon), rank: 0, tracked: true })
        }
        for (var j = 0; j < catalog.length; j++) {
            var cat = catalog[j]
            var catKey = String(cat.zone || "") + "\u0000" + String(cat.name || "").toLowerCase()
            if (seen[catKey]) continue
            seen[catKey] = true
            out.push({ name: String(cat.name || ""), zone: String(cat.zone || ""),
                       lat: Number(cat.lat), lon: Number(cat.lon),
                       rank: Number(cat.rank || 3), tracked: false })
        }
        return out
    }

    readonly property var plotted: {
        if (markers.length === 0 || radius <= 0) return []
        var candidates = []
        for (var i = 0; i < markers.length; i++) {
            var m = markers[i]
            var p = Solar.project(m.lat, m.lon, spin, viewLat, radius)
            if (!p.visible) continue
            var key = m.name + "\u0000" + m.zone
            var keep = m.tracked || key === selectedKey
            candidates.push({ index: i, x: p.x, y: p.y, cosc: p.cosc,
                              rank: m.rank, keep: keep })
        }
        candidates.sort(function(a, b) {
            if (a.keep !== b.keep) return a.keep ? -1 : 1
            if (a.rank !== b.rank) return a.rank - b.rank
            return b.cosc - a.cosc
        })
        return Solar.declutter(candidates, 17)
    }

    readonly property var labels: {
        if (reduced || radius <= 0) return []
        var candidates = []
        for (var i = 0; i < plotted.length; i++) {
            var p = plotted[i]
            var m = markers[p.index]
            if (!m) continue
            var key = m.name + "\u0000" + m.zone
            if (!m.tracked && key !== selectedKey) continue
            if (p.cosc < 0.12) continue
            candidates.push({ index: p.index, name: m.name, x: p.x, y: p.y,
                              rank: key === selectedKey ? 0 : 1, cosc: p.cosc })
        }
        return Solar.layoutLabels(candidates, 6.4, 14, 16, width / 2 - 6, 6)
    }

    function tint(color, alpha) {
        return "rgba(" + Math.round(color.r * 255) + ","
            + Math.round(color.g * 255) + ","
            + Math.round(color.b * 255) + "," + alpha + ")";
    }

    function mixCss(from, to, t) {
        var r = Math.round((from.r + (to.r - from.r) * t) * 255)
        var g = Math.round((from.g + (to.g - from.g) * t) * 255)
        var b = Math.round((from.b + (to.b - from.b) * t) * 255)
        return "rgb(" + r + "," + g + "," + b + ")";
    }

    function keyFor(city) {
        return String(city.name || "") + "\u0000" + String(city.zone || "");
    }

    function focusCity(city) {
        if (!city) return
        selectedKey = keyFor(city)
        if (city.lat !== undefined && city.lat !== null
                && city.lon !== undefined && city.lon !== null)
            goTo(Number(city.lat), Number(city.lon));
    }

    function goTo(lat, lon) {
        flight.stop()
        velocity = 0
        flightSpin.from = spin
        flightSpin.to = spin + Solar.shortestTurn(spin, lon)
        flightViewLat.from = viewLat
        flightViewLat.to = Math.max(-70, Math.min(70, lat))
        flight.restart()
    }

    function hitAt(px, py) {
        for (var i = 0; i < labels.length; i++) {
            var b = labels[i].box
            if (px >= b.x - 3 && px <= b.x + b.w + 3 && py >= b.y - 3 && py <= b.y + b.h + 3)
                return labels[i].index
        }
        var best = -1
        var bestD = 14
        for (var j = 0; j < plotted.length; j++) {
            var d = Math.hypot(px - plotted[j].x, py - plotted[j].y)
            if (d < bestD) {
                bestD = d
                best = plotted[j].index
            }
        }
        return best
    }

    readonly property string pluginDir: (Quickshell.shellDir || "") + "/plugins/world-clock"

    onPlottedChanged: canvas.requestPaint()
    onLabelsChanged: canvas.requestPaint()
    onMarkersChanged: canvas.requestPaint()
    onSelectedKeyChanged: canvas.requestPaint()
    onSpinChanged: canvas.requestPaint()
    onViewLatChanged: canvas.requestPaint()
    onNowMsChanged: canvas.requestPaint()

    FileView {
        path: root.pluginDir + "/world.json"
        printErrors: false
        onLoaded: {
            try {
                root.land = JSON.parse(text());
                var coarse = [];
                for (var i = 0; i < root.land.length; i++)
                    coarse.push(Solar.decimateRing(root.land[i], 2, 8));
                root.landCoarse = coarse;
                canvas.requestPaint();
            } catch (e) {
                root.land = [];
            }
        }
        onLoadFailed: root.land = []
    }

    Canvas {
        id: canvas
        anchors.fill: parent
        renderStrategy: Canvas.Cooperative

        function strokePath(ctx, pts) {
            var segs = Solar.visibleSegments(pts, root.spin, root.viewLat, root.radius)
            for (var i = 0; i < segs.length; i++) {
                ctx.moveTo(segs[i][0].x, segs[i][0].y)
                for (var j = 1; j < segs[i].length; j++) ctx.lineTo(segs[i][j].x, segs[i][j].y)
            }
        }

        onPaint: {
            var ctx = getContext("2d")
            ctx.reset()
            ctx.translate(width / 2, height / 2)
            var r = root.radius
            if (r <= 0) return

            // Ocean disc.
            ctx.beginPath()
            ctx.arc(0, 0, r, 0, Math.PI * 2)
            ctx.fillStyle = root.mixCss(Theme.base00, Theme.base0D, 0.16)
            ctx.fill()

            ctx.save()
            ctx.beginPath()
            ctx.arc(0, 0, r, 0, Math.PI * 2)
            ctx.clip()

            // Graticule every 30 degrees.
            ctx.beginPath()
            var lat, lon, pts, i
            for (lon = -180; lon < 180; lon += 30) {
                pts = []
                for (lat = -90; lat <= 90; lat += 3) pts.push([lat, lon])
                strokePath(ctx, pts)
            }
            for (lat = -60; lat <= 60; lat += 30) {
                pts = []
                for (lon = -180; lon <= 180; lon += 3) pts.push([lat, lon])
                strokePath(ctx, pts)
            }
            ctx.lineWidth = 1
            ctx.strokeStyle = root.tint(Theme.base05, 0.10)
            ctx.stroke()

            // Land.
            var rings = root.reduced && root.landCoarse.length > 0 ? root.landCoarse : root.land
            ctx.beginPath()
            for (i = 0; i < rings.length; i++) {
                var poly = Solar.clipRingToDisc(rings[i], root.spin, root.viewLat, root.radius)
                if (poly.length < 3) continue
                ctx.moveTo(poly[0].x, poly[0].y)
                for (var q = 1; q < poly.length; q++) ctx.lineTo(poly[q].x, poly[q].y)
                ctx.closePath()
            }
            ctx.fillStyle = root.mixCss(Theme.base00, Theme.base05, 0.68)
            ctx.fill()

            // Night side shading.
            var night = Solar.nightPolygon(root.sub, root.spin, root.viewLat, root.radius)
            if (night.length >= 3) {
                ctx.beginPath()
                ctx.moveTo(night[0].x, night[0].y)
                for (var n = 1; n < night.length; n++) ctx.lineTo(night[n].x, night[n].y)
                ctx.closePath()
                ctx.fillStyle = root.tint(Theme.base00, 0.48)
                ctx.fill()
            }

            // Terminator line.
            ctx.beginPath()
            strokePath(ctx, Solar.terminator(root.sub, 180))
            ctx.lineWidth = 1.2
            ctx.strokeStyle = root.tint(root.daylightMarker, 0.72)
            ctx.stroke()

            ctx.restore()

            // Rim.
            ctx.beginPath()
            ctx.arc(0, 0, r, 0, Math.PI * 2)
            ctx.lineWidth = 1.2
            ctx.strokeStyle = root.tint(Theme.base05, 0.28)
            ctx.stroke()

            // City markers.
            for (var pi = 0; pi < root.plotted.length; pi++) {
                var p = root.plotted[pi]
                var city = root.markers[p.index]
                if (!city) continue
                var day = Solar.isDaylight(city.lat, city.lon, root.sub)
                var selected = root.keyFor(city) === root.selectedKey
                ctx.beginPath()
                ctx.arc(p.x, p.y, selected ? 3.8 : (city.tracked ? 2.6 : 1.8), 0, Math.PI * 2)
                ctx.fillStyle = day ? root.tint(root.daylightMarker, 1) : root.tint(Theme.base00, 0.92)
                ctx.fill()
                ctx.lineWidth = 1.1
                ctx.strokeStyle = day ? root.tint(Theme.base00, 0.72) : root.tint(Theme.base05, 0.9)
                ctx.stroke()
                if (city.tracked) {
                    ctx.beginPath()
                    ctx.arc(p.x, p.y, selected ? 7.4 : 4.8, 0, Math.PI * 2)
                    ctx.lineWidth = 1.3
                    ctx.strokeStyle = root.tint(root.accent, selected ? 0.95 : 0.72)
                    ctx.stroke()
                }
                if (selected) {
                    ctx.beginPath()
                    ctx.arc(p.x, p.y, 8.6, 0, Math.PI * 2)
                    ctx.lineWidth = 1.2
                    ctx.strokeStyle = root.tint(Theme.base05, 0.72)
                    ctx.stroke()
                }
            }

            // Labels for tracked and selected cities.
            ctx.textBaseline = "middle"
            ctx.fillStyle = root.tint(Theme.base05, 0.95)
            ctx.font = '11px "' + root.fontFamily + '"'
            for (var li = 0; li < root.labels.length; li++) {
                var label = root.labels[li]
                var lc = root.markers[label.index]
                if (!lc) continue
                ctx.font = (root.keyFor(lc) === root.selectedKey ? "bold " : "") + '11px "' + root.fontFamily + '"'
                ctx.fillText(lc.name, label.box.x, label.box.y + label.box.h / 2)
            }
        }

        MouseArea {
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: pressed ? Qt.ClosedHandCursor
                : (containsMouse && root.hitAt(mouseX - canvas.width / 2, mouseY - canvas.height / 2) >= 0
                    ? Qt.PointingHandCursor : Qt.OpenHandCursor)
            property real lastX: 0
            property real lastY: 0
            property bool moved: false

            onPressed: function(mouse) {
                lastX = mouse.x
                lastY = mouse.y
                moved = false
                root.dragging = true
                root.velocity = 0
            }
            onPositionChanged: function(mouse) {
                if (!pressed) return
                var dx = mouse.x - lastX
                var dy = mouse.y - lastY
                if (Math.abs(dx) + Math.abs(dy) > 2) moved = true
                root.spin -= dx * 0.45
                root.viewLat = Math.max(-80, Math.min(80, root.viewLat + dy * 0.35))
                root.velocity = -dx * 0.45
                lastX = mouse.x
                lastY = mouse.y
            }
            onReleased: function(mouse) {
                root.dragging = false
                if (moved) return
                root.velocity = 0
                var hit = root.hitAt(mouse.x - canvas.width / 2, mouse.y - canvas.height / 2)
                if (hit >= 0 && root.markers[hit]) {
                    root.selectedKey = root.keyFor(root.markers[hit])
                    root.citySelected(root.markers[hit])
                }
            }
            onCanceled: root.dragging = false
        }
    }

    ParallelAnimation {
        id: flight
        NumberAnimation {
            id: flightSpin
            target: root
            property: "spin"
            duration: 620
            easing.type: Easing.OutCubic
        }
        NumberAnimation {
            id: flightViewLat
            target: root
            property: "viewLat"
            duration: 620
            easing.type: Easing.OutCubic
        }
        onFinished: root.velocity = 0
    }

    Timer {
        interval: 16
        repeat: true
        running: root.visible && !root.dragging && Math.abs(root.velocity) > 0.01
        onTriggered: {
            root.spin += root.velocity
            root.velocity *= 0.96
        }
    }

    Timer {
        interval: 20000
        repeat: true
        running: root.visible
        onTriggered: root.nowMs = Date.now()
    }

    onVisibleChanged: {
        if (visible) {
            nowMs = Date.now()
            canvas.requestPaint()
        } else {
            velocity = 0
        }
    }
}
