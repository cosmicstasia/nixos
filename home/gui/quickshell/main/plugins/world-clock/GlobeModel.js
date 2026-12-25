.pragma library

// Orthographic globe math: projection, the day/night terminator, the moon and
// label decluttering. Pure functions, shared by Globe.qml and Node tests.

var DEG = Math.PI / 180
var AXIAL_TILT = 23.44

function cross(u, v) {
  return [u[1] * v[2] - u[2] * v[1], u[2] * v[0] - u[0] * v[2], u[0] * v[1] - u[1] * v[0]]
}

function dot(u, v) {
  return u[0] * v[0] + u[1] * v[1] + u[2] * v[2]
}

function norm(v) {
  var m = Math.hypot(v[0], v[1], v[2]) || 1
  return [v[0] / m, v[1] / m, v[2] / m]
}

function xyz(lat, lon) {
  var phi = lat * DEG
  var lam = lon * DEG
  return [Math.cos(phi) * Math.cos(lam), Math.cos(phi) * Math.sin(lam), Math.sin(phi)]
}

function decimateRing(ring, keepEvery, minPoints) {
  var step = keepEvery === undefined ? 2 : keepEvery
  var floor = minPoints === undefined ? 8 : minPoints
  var n = ring.length / 2
  if (step < 2 || n <= floor) return ring
  var out = []
  for (var i = 0; i < n; i += step) out.push(ring[i * 2], ring[i * 2 + 1])
  var last = (n - 1) * 2
  if (out[out.length - 2] !== ring[last] || out[out.length - 1] !== ring[last + 1])
    out.push(ring[last], ring[last + 1])
  return out
}

function project(lat, lon, spin, viewLat, r) {
  var phi = lat * DEG
  var lam = (lon - spin) * DEG
  var p0 = viewLat * DEG
  var cosc = Math.sin(p0) * Math.sin(phi) + Math.cos(p0) * Math.cos(phi) * Math.cos(lam)
  return {
    x: r * Math.cos(phi) * Math.sin(lam),
    y: -r * (Math.cos(p0) * Math.sin(phi) - Math.sin(p0) * Math.cos(phi) * Math.cos(lam)),
    visible: cosc > 0,
    cosc: cosc
  }
}

function subsolarPoint(ms) {
  var d = new Date(ms)
  var jd = ms / 86400000 + 2440587.5
  var n = jd - 2451545.0
  var L = (280.460 + 0.9856474 * n) % 360
  var g = ((357.528 + 0.9856003 * n) % 360) * DEG
  var lambda = (L + 1.915 * Math.sin(g) + 0.020 * Math.sin(2 * g)) * DEG
  var eps = (AXIAL_TILT - 0.0000004 * n) * DEG
  var decl = Math.asin(Math.sin(eps) * Math.sin(lambda)) / DEG
  var alpha = Math.atan2(Math.cos(eps) * Math.sin(lambda), Math.cos(lambda)) / DEG
  var eot = (L - alpha + 540) % 360 - 180
  var utcHours = d.getUTCHours() + d.getUTCMinutes() / 60 + d.getUTCSeconds() / 3600
  var lon = -15 * (utcHours - 12) - eot
  lon = ((lon + 540) % 360) - 180
  return { lat: decl, lon: lon }
}

function solarElevation(lat, lon, sub) {
  var cosz = Math.sin(lat * DEG) * Math.sin(sub.lat * DEG)
    + Math.cos(lat * DEG) * Math.cos(sub.lat * DEG) * Math.cos((lon - sub.lon) * DEG)
  return Math.asin(Math.max(-1, Math.min(1, cosz))) / DEG
}

function isDaylight(lat, lon, sub) {
  return solarElevation(lat, lon, sub) > -0.833
}

function terminator(sub, steps) {
  var n = steps || 180
  var out = []
  var s = xyz(sub.lat, sub.lon)
  var up = Math.abs(s[2]) < 0.9 ? [0, 0, 1] : [1, 0, 0]
  var a = norm(cross(up, s))
  var b = norm(cross(s, a))
  for (var i = 0; i <= n; i++) {
    var t = i / n * 2 * Math.PI
    var v = [
      a[0] * Math.cos(t) + b[0] * Math.sin(t),
      a[1] * Math.cos(t) + b[1] * Math.sin(t),
      a[2] * Math.cos(t) + b[2] * Math.sin(t)
    ]
    out.push([Math.asin(v[2]) / DEG, Math.atan2(v[1], v[0]) / DEG])
  }
  return out
}

// Screen-space polygon of the night part of the visible hemisphere (with a
// small refraction allowance), used for a subtle shading pass. Returns [] when
// the whole visible disc is in daylight and a full-disc polygon when it is all
// night.
function viewBasis(spin, viewLat) {
  var lat = viewLat * DEG
  var lon = spin * DEG
  return {
    v: xyz(viewLat, spin),
    right: [-Math.sin(lon), Math.cos(lon), 0],
    up: [-Math.sin(lat) * Math.cos(lon), -Math.sin(lat) * Math.sin(lon), Math.cos(lat)]
  }
}

function nightPolygon(sub, spin, viewLat, r, horizon) {
  var h = horizon === undefined ? -0.833 : horizon
  var c = Math.sin(h * DEG)
  var s = xyz(sub.lat, sub.lon)
  var basis = viewBasis(spin, viewLat)
  var sv = dot(s, basis.v)
  var edge = Math.sqrt(Math.max(0, 1 - sv * sv))
  var maxs = sv >= 0 ? 1 : edge
  var mins = sv <= 0 ? -1 : -edge
  if (maxs <= c) {
    var full = []
    for (var f = 0; f < 64; f++) {
      var fa = f / 64 * 2 * Math.PI
      full.push({ x: r * Math.cos(fa), y: r * Math.sin(fa) })
    }
    return full
  }
  if (mins >= c) return []

  var tmp = Math.abs(s[2]) < 0.9 ? [0, 0, 1] : [1, 0, 0]
  var a = norm(cross(tmp, s))
  var b = norm(cross(s, a))
  var k = Math.sqrt(Math.max(0, 1 - c * c))
  var pts = []
  var steps = 240
  for (var i = 0; i < steps; i++) {
    var t = i / steps * 2 * Math.PI
    var p = [
      c * s[0] + k * (a[0] * Math.cos(t) + b[0] * Math.sin(t)),
      c * s[1] + k * (a[1] * Math.cos(t) + b[1] * Math.sin(t)),
      c * s[2] + k * (a[2] * Math.cos(t) + b[2] * Math.sin(t))
    ]
    if (dot(p, basis.v) > 1e-6) {
      pts.push({
        x: dot(p, basis.right) * r,
        y: -dot(p, basis.up) * r
      })
    }
  }
  for (var j = 0; j < steps; j++) {
    var th = j / steps * 2 * Math.PI
    var px = Math.cos(th)
    var py = Math.sin(th)
    var pl = [
      basis.right[0] * px + basis.up[0] * py,
      basis.right[1] * px + basis.up[1] * py,
      basis.right[2] * px + basis.up[2] * py
    ]
    if (dot(pl, s) <= c)
      pts.push({ x: r * px, y: -r * py })
  }
  if (pts.length < 3) return []
  var cx = 0, cy = 0
  for (var q = 0; q < pts.length; q++) {
    cx += pts[q].x
    cy += pts[q].y
  }
  cx /= pts.length
  cy /= pts.length
  pts.sort(function(A, B) {
    return Math.atan2(A.y - cy, A.x - cx) - Math.atan2(B.y - cy, B.x - cx)
  })
  return pts
}

function declutter(points, minDist) {
  var kept = []
  for (var i = 0; i < points.length; i++) {
    var p = points[i]
    if (p.keep) {
      kept.push(p)
      continue
    }
    var clash = false
    for (var j = 0; j < kept.length; j++) {
      if (Math.hypot(p.x - kept[j].x, p.y - kept[j].y) < minDist) {
        clash = true
        break
      }
    }
    if (!clash) kept.push(p)
  }
  return kept
}

function moonPhase(ms) {
  var jd = Number(ms) / 86400000 + 2440587.5
  var p = ((jd - 2451550.1) / 29.530588853) % 1
  return p < 0 ? p + 1 : p
}

function limbCrossing(a, b, spin, viewLat, r) {
  if (Math.abs(b[1] - a[1]) > 180) return null
  var lo = 0, hi = 1
  for (var i = 0; i < 8; i++) {
    var m = (lo + hi) / 2
    var p = project(a[0] + (b[0] - a[0]) * m, a[1] + (b[1] - a[1]) * m, spin, viewLat, r)
    if (p.visible) lo = m
    else hi = m
  }
  return project(a[0] + (b[0] - a[0]) * lo, a[1] + (b[1] - a[1]) * lo, spin, viewLat, r)
}

function visibleSegments(pts, spin, viewLat, r) {
  var out = [], run = [], prev = null, prevVis = false
  function flush() {
    if (run.length > 1) out.push(run)
    run = []
  }
  for (var i = 0; i < pts.length; i++) {
    var p = project(pts[i][0], pts[i][1], spin, viewLat, r)
    if (p.visible) {
      if (run.length === 0 && prev !== null && !prevVis) {
        var enter = limbCrossing(pts[i], prev, spin, viewLat, r)
        if (enter) run.push(enter)
      }
      run.push(p)
    } else {
      if (run.length > 0 && prev !== null) {
        var exit = limbCrossing(prev, pts[i], spin, viewLat, r)
        if (exit) run.push(exit)
      }
      flush()
    }
    prev = pts[i]
    prevVis = p.visible
  }
  flush()
  return out
}

function clipRingToDisc(ring, spin, viewLat, r) {
  var pts = []
  for (var k = 0; k < ring.length; k += 2) pts.push([ring[k + 1], ring[k]])
  var out = []
  for (var i = 0; i < pts.length; i++) {
    var A = pts[i], B = pts[(i + 1) % pts.length]
    var pa = project(A[0], A[1], spin, viewLat, r)
    var pb = project(B[0], B[1], spin, viewLat, r)
    if (pa.visible && pb.visible) out.push({ p: pb, limb: false })
    else if (pa.visible) {
      var ex = limbCrossing(A, B, spin, viewLat, r)
      if (ex) out.push({ p: ex, limb: true })
    } else if (pb.visible) {
      var en = limbCrossing(B, A, spin, viewLat, r)
      if (en) out.push({ p: en, limb: true })
      out.push({ p: pb, limb: false })
    }
  }
  if (out.length < 3) return []
  var res = []
  for (var j = 0; j < out.length; j++) {
    res.push(out[j].p)
    var nx = out[(j + 1) % out.length]
    if (!out[j].limb || !nx.limb) continue
    var a0 = Math.atan2(out[j].p.y, out[j].p.x)
    var a1 = Math.atan2(nx.p.y, nx.p.x)
    var d = a1 - a0
    while (d > Math.PI) d -= 2 * Math.PI
    while (d < -Math.PI) d += 2 * Math.PI
    var steps = Math.max(1, Math.round(Math.abs(d) / 0.15))
    for (var t = 1; t < steps; t++) {
      var a = a0 + d * t / steps
      res.push({ x: r * Math.cos(a), y: r * Math.sin(a) })
    }
  }
  return res
}

function layoutLabels(candidates, charWidth, lineHeight, limit, maxX, gap) {
  var g = typeof gap === "number" && gap > 0 ? gap : 6
  var placed = []
  var sorted = candidates.slice().sort(function(p, q) {
    if (p.rank !== q.rank) return p.rank - q.rank
    return q.cosc - p.cosc
  })
  for (var i = 0; i < sorted.length; i++) {
    var c = sorted[i]
    var w = c.name.length * charWidth
    var x = c.x + g
    if (maxX !== undefined && x + w > maxX) x = c.x - g - w
    var box = { x: x, y: c.y - lineHeight / 2, w: w, h: lineHeight }
    var clash = false
    for (var j = 0; j < placed.length; j++) {
      var o = placed[j].box
      if (box.x < o.x + o.w && box.x + box.w > o.x && box.y < o.y + o.h && box.y + box.h > o.y) {
        clash = true
        break
      }
    }
    if (clash) continue
    placed.push({ index: c.index, box: box })
    if (limit && placed.length >= limit) break
  }
  return placed
}

function shortestTurn(from, to) {
  var d = ((to - from) % 360 + 360) % 360
  return d > 180 ? d - 360 : d
}

if (typeof module !== "undefined") {
  module.exports = {
    AXIAL_TILT: AXIAL_TILT,
    decimateRing: decimateRing,
    project: project,
    subsolarPoint: subsolarPoint,
    solarElevation: solarElevation,
    isDaylight: isDaylight,
    terminator: terminator,
    viewBasis: viewBasis,
    nightPolygon: nightPolygon,
    declutter: declutter,
    moonPhase: moonPhase,
    limbCrossing: limbCrossing,
    visibleSegments: visibleSegments,
    clipRingToDisc: clipRingToDisc,
    layoutLabels: layoutLabels,
    shortestTurn: shortestTurn
  }
}
