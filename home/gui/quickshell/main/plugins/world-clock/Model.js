// Pure helpers for the world-clock panel: state persistence, timezone probing,
// clock formatting, and the bundled city catalogue. Kept free of QML so the
// same code runs under Node for tests.

var ZONE_ID = /^[A-Za-z0-9_+\-\/]+$/
var DAY_MINUTES = 1440
var MONTHS = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
var WEEKDAYS = ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"]

var FALLBACK_CITIES = [
  { name: "Los Angeles", zone: "America/Los_Angeles", lat: 34.05, lon: -118.24 },
  { name: "London", zone: "Europe/London", lat: 51.51, lon: -0.13 },
  { name: "Tokyo", zone: "Asia/Tokyo", lat: 35.68, lon: 139.69 }
]

function trim(value) {
  return String(value === undefined || value === null ? "" : value).replace(/^\s+|\s+$/g, "")
}

function labelForZoneId(id) {
  return String(id || "").split("/").pop().replace(/_/g, " ")
}

function validCoordinate(lat, lon) {
  var a = Number(lat)
  var b = Number(lon)
  if (!isFinite(a) || !isFinite(b)) return null
  if (Math.abs(a) > 90 || Math.abs(b) > 180) return null
  return { lat: a, lon: b }
}

function normalizeCity(value) {
  if (!value || typeof value !== "object") return null
  var zone = trim(value.zone || value.id)
  if (zone === "" || !ZONE_ID.test(zone)) return null
  var name = trim(value.name || value.label)
  if (name === "") name = labelForZoneId(zone)
  var coords = validCoordinate(value.lat, value.lon)
  var out = { name: name, zone: zone }
  if (coords) {
    out.lat = coords.lat
    out.lon = coords.lon
  }
  return out
}

function parseState(raw) {
  var fallback = { cities: [], hour24: null }
  try {
    var data = JSON.parse(String(raw || ""))
    if (!data || typeof data !== "object") return fallback
    var cities = []
    if (Array.isArray(data.cities)) {
      for (var i = 0; i < data.cities.length; i++) {
        var city = normalizeCity(data.cities[i])
        if (city) cities.push(city)
      }
    } else if (typeof data.zones === "string" && data.zones.trim() !== "") {
      var parts = data.zones.split(",")
      for (var j = 0; j < parts.length; j++) {
        var fields = parts[j].split("|")
        var zone = trim(fields.length > 1 ? fields[1] : fields[0])
        var name = trim(fields.length > 1 ? fields[0] : labelForZoneId(zone))
        var entry = normalizeCity({ name: name, zone: zone })
        if (entry) cities.push(entry)
      }
    }
    var hour24 = typeof data.hour24 === "boolean" ? data.hour24 : null
    return { cities: cities, hour24: hour24 }
  } catch (e) {
    return fallback
  }
}

function serializeState(cities, hour24) {
  var out = []
  for (var i = 0; i < (cities || []).length; i++) {
    var city = normalizeCity(cities[i])
    if (city) out.push(city)
  }
  var state = { version: 1, cities: out }
  if (typeof hour24 === "boolean") state.hour24 = hour24
  return JSON.stringify(state, null, 2)
}

function cityKey(city) {
  if (!city) return ""
  return String(city.name || "") + "\u0000" + String(city.zone || "")
}

function normalizeCatalog(raw) {
  var out = []
  if (!Array.isArray(raw)) return out
  for (var i = 0; i < raw.length; i++) {
    var row = raw[i]
    if (!Array.isArray(row) || row.length < 4) continue
    var zone = trim(row[1])
    if (zone === "" || !ZONE_ID.test(zone)) continue
    out.push({
      name: trim(row[0]) || labelForZoneId(zone),
      zone: zone,
      lat: Number(row[2]),
      lon: Number(row[3]),
      rank: Number(row[4] || 3)
    })
  }
  return out
}

function cityInCatalog(catalog, zone, name) {
  var list = catalog || []
  var wantedZone = String(zone || "")
  var wantedName = String(name || "").toLowerCase()
  for (var i = 0; i < list.length; i++) {
    if (list[i].zone === wantedZone && (!wantedName || list[i].name.toLowerCase() === wantedName))
      return list[i]
  }
  for (var j = 0; j < list.length; j++)
    if (list[j].zone === wantedZone) return list[j]
  return null
}

function withCatalogCoordinates(city, catalog) {
  var normalized = normalizeCity(city)
  if (!normalized) return null
  if (normalized.lat !== undefined && normalized.lon !== undefined)
    return normalized
  var found = cityInCatalog(catalog, normalized.zone, normalized.name)
  if (found) {
    normalized.lat = found.lat
    normalized.lon = found.lon
  }
  return normalized
}

function seedCities(localZone, catalog) {
  var out = []
  var used = {}
  function push(city) {
    var normalized = withCatalogCoordinates(city, catalog)
    if (!normalized || used[normalized.zone]) return
    used[normalized.zone] = true
    out.push(normalized)
  }
  var zone = trim(localZone)
  if (zone !== "" && ZONE_ID.test(zone)) {
    var local = cityInCatalog(catalog, zone, "")
    if (local) push({ name: local.name, zone: zone, lat: local.lat, lon: local.lon })
    else push({ name: labelForZoneId(zone), zone: zone })
  }
  for (var i = 0; i < FALLBACK_CITIES.length; i++)
    push(FALLBACK_CITIES[i])
  return out
}

function searchCities(catalog, existing, query, limit) {
  var max = limit === undefined ? 8 : limit
  var q = trim(query).toLowerCase()
  var list = catalog || []
  var present = {}
  for (var p = 0; p < (existing || []).length; p++) {
    var key = String(existing[p].zone || "") + "\u0000" + String(existing[p].name || "").toLowerCase()
    present[key] = true
  }
  var matches = []
  for (var i = 0; i < list.length; i++) {
    var city = list[i]
    if (present[city.zone + "\u0000" + city.name.toLowerCase()]) continue
    var name = city.name.toLowerCase()
    var zone = city.zone.toLowerCase()
    var score = 0
    if (q === "") {
      score = 1
    } else if (name === q) {
      score = 1000
    } else if (name.indexOf(q) === 0) {
      score = 800 - name.length
    } else if (name.indexOf(q) !== -1) {
      score = 600 - name.indexOf(q)
    } else if (zone.indexOf(q) !== -1) {
      score = 400 - zone.indexOf(q)
    } else {
      var words = name.split(/[\s\-_./()]+/)
      var initials = ""
      var wordHit = false
      for (var w = 0; w < words.length; w++) {
        if (words[w].length > 0 && words[w].indexOf(q) === 0) wordHit = true
        if (words[w].length > 0) initials += words[w][0]
      }
      if (wordHit) score = 300
      else if (initials.indexOf(q) === 0) score = 200
    }
    if (score > 0) matches.push({ city: city, score: score })
  }
  matches.sort(function(a, b) {
    var diff = b.score - a.score
    if (diff !== 0) return diff
    var rank = (a.city.rank || 3) - (b.city.rank || 3)
    if (rank !== 0) return rank
    return a.city.name.localeCompare(b.city.name)
  })
  var out = []
  for (var m = 0; m < matches.length && out.length < max; m++) {
    var c = matches[m].city
    out.push({ name: c.name, zone: c.zone, lat: c.lat, lon: c.lon })
  }
  return out
}

function addCity(cities, city) {
  var list = (cities || []).slice()
  var normalized = withCatalogCoordinates(city, [])
  if (!normalized) return list
  // Coordinates may be supplied directly; callers take them from the catalogue.
  if (city && city.lat !== undefined && city.lon !== undefined) {
    var coords = validCoordinate(city.lat, city.lon)
    if (coords) {
      normalized.lat = coords.lat
      normalized.lon = coords.lon
    }
  }
  for (var i = 0; i < list.length; i++) {
    if (list[i].zone === normalized.zone && list[i].name === normalized.name)
      return list
  }
  list.push(normalized)
  return list
}

function removeCityAt(cities, index) {
  var list = (cities || []).slice()
  if (list.length <= 1 || index < 0 || index >= list.length) return list
  list.splice(index, 1)
  return list
}

function moveCity(cities, from, to) {
  var list = (cities || []).slice()
  var n = list.length
  if (from === to || from < 0 || from >= n || to < 0 || to >= n) return list
  list.splice(to, 0, list.splice(from, 1)[0])
  return list
}

// ---- probing --------------------------------------------------------------

function probeCommand(ids, withLocal) {
  var command = ["world-clock-probe"]
  if (withLocal) command.push("--local")
  for (var i = 0; i < (ids || []).length; i++) {
    var id = String(ids[i] || "").trim()
    if (id !== "" && ZONE_ID.test(id) && command.indexOf(id) === -1)
      command.push(id)
  }
  return command
}

function parseOffsetMinutes(text) {
  var value = String(text === undefined || text === null ? "" : text).trim()
  if (/^[+-]?[0-9]+$/.test(value)) {
    var n = parseInt(value, 10)
    return isFinite(n) ? n : null
  }
  var m = /^([+-])(\d{2})(\d{2})$/.exec(value)
  if (!m) return null
  var minutes = parseInt(m[2], 10) * 60 + parseInt(m[3], 10)
  return m[1] === "-" ? -minutes : minutes
}

function parseProbeLine(line) {
  var fields = String(line || "").split("\t")
  if (fields.length < 3) return null
  var id = trim(fields[0])
  if (id === "" || id === "LOCAL" || !ZONE_ID.test(id)) return null
  var offset = parseOffsetMinutes(fields[2])
  if (offset === null) return null
  return { id: id, abbr: trim(fields[1]), offsetMinutes: offset }
}

function parseProbe(text) {
  var map = {}
  var lines = String(text || "").split("\n")
  for (var i = 0; i < lines.length; i++) {
    var parsed = parseProbeLine(lines[i])
    if (parsed) map[parsed.id] = { abbr: parsed.abbr, offsetMinutes: parsed.offsetMinutes }
  }
  return map
}

function localZoneFromProbe(text) {
  var lines = String(text || "").split("\n")
  for (var i = 0; i < lines.length; i++) {
    var fields = lines[i].split("\t")
    if (fields.length >= 2 && trim(fields[0]) === "LOCAL") {
      var zone = trim(fields[1])
      if (zone !== "" && ZONE_ID.test(zone)) return zone
    }
  }
  return ""
}

// ---- labels and clocks ----------------------------------------------------

function pad2(n) {
  return (n < 10 ? "0" : "") + n
}

function utcOffsetLabel(minutes) {
  if (minutes === undefined || minutes === null) return ""
  var total = Number(minutes)
  if (!isFinite(total)) return ""
  total = Math.round(total)
  if (total === 0) return "UTC"
  var abs = Math.abs(total)
  var hours = Math.floor(abs / 60)
  var mins = abs % 60
  return "UTC" + (total < 0 ? "-" : "+") + hours + (mins === 0 ? "" : ":" + pad2(mins))
}

function relativeOffsetLabel(zoneOffsetMinutes, localOffsetMinutes) {
  var diff = Number(zoneOffsetMinutes) - Number(localOffsetMinutes)
  if (!isFinite(diff) || diff === 0) return ""
  var hours = Math.round(diff / 60 * 10) / 10
  return (diff > 0 ? "+" : "") + hours + "h"
}

function zoneParts(nowMs, offsetMinutes) {
  var d = new Date(Number(nowMs) + Number(offsetMinutes) * 60000)
  return {
    year: d.getUTCFullYear(),
    month: d.getUTCMonth(),
    day: d.getUTCDate(),
    weekday: d.getUTCDay(),
    hour: d.getUTCHours(),
    minute: d.getUTCMinutes()
  }
}

function localParts(nowMs) {
  var d = new Date(Number(nowMs))
  return {
    year: d.getFullYear(),
    month: d.getMonth(),
    day: d.getDate(),
    weekday: d.getDay(),
    hour: d.getHours(),
    minute: d.getMinutes()
  }
}

function dayDelta(parts, reference) {
  var a = Date.UTC(parts.year, parts.month, parts.day)
  var b = Date.UTC(reference.year, reference.month, reference.day)
  return Math.round((a - b) / 86400000)
}

function dayLabel(delta) {
  if (delta === 0) return ""
  if (delta === 1) return "Tomorrow"
  if (delta === -1) return "Yesterday"
  return delta > 0 ? "+" + delta + " days" : delta + " days"
}

function formatTime(parts, hour24) {
  if (hour24) return pad2(parts.hour) + ":" + pad2(parts.minute)
  var h = parts.hour % 12
  if (h === 0) h = 12
  return h + ":" + pad2(parts.minute)
}

function meridiem(parts) {
  return parts.hour < 12 ? "AM" : "PM"
}

function formatClock(nowMs, offsetMinutes, hour24) {
  if (offsetMinutes === undefined || offsetMinutes === null) return ""
  var parts = zoneParts(nowMs, offsetMinutes)
  var text = formatTime(parts, hour24)
  return hour24 ? text : text + " " + meridiem(parts)
}

function formatDate(parts) {
  return WEEKDAYS[parts.weekday].slice(0, 3) + " " + MONTHS[parts.month] + " " + parts.day
}

function dayProgress(parts) {
  return (parts.hour * 60 + parts.minute) / 1440
}

function rowFor(city, probe, nowMs, localOffsetMinutes, hour24, catalog) {
  var info = probe ? probe[city.zone] : null
  var coords = city.lat !== undefined && city.lon !== undefined
    ? { lat: city.lat, lon: city.lon }
    : null
  if (!coords) {
    var found = cityInCatalog(catalog, city.zone, city.name)
    if (found) coords = { lat: found.lat, lon: found.lon }
  }
  if (!info) {
    return {
      name: city.name, zone: city.zone, lat: coords ? coords.lat : null,
      lon: coords ? coords.lon : null, ready: false, label: city.name
    }
  }
  var parts = zoneParts(nowMs, info.offsetMinutes)
  var here = localParts(nowMs)
  return {
    name: city.name,
    label: city.name,
    zone: city.zone,
    ready: true,
    abbr: info.abbr,
    offsetMinutes: info.offsetMinutes,
    time: formatTime(parts, hour24),
    hour: parts.hour,
    meridiem: hour24 ? "" : meridiem(parts),
    date: formatDate(parts),
    dayLabel: dayLabel(dayDelta(parts, here)),
    progress: dayProgress(parts),
    daytime: parts.hour >= 6 && parts.hour < 18,
    relative: relativeOffsetLabel(info.offsetMinutes, localOffsetMinutes),
    utcOffset: utcOffsetLabel(info.offsetMinutes),
    lat: coords ? coords.lat : null,
    lon: coords ? coords.lon : null
  }
}

function rows(cities, probe, nowMs, localOffsetMinutes, hour24, catalog) {
  var out = []
  for (var i = 0; i < (cities || []).length; i++)
    out.push(rowFor(cities[i], probe, nowMs, localOffsetMinutes, hour24, catalog))
  return out
}

if (typeof module !== "undefined") {
  module.exports = {
    ZONE_ID: ZONE_ID,
    parseState: parseState,
    serializeState: serializeState,
    normalizeCity: normalizeCity,
    normalizeCatalog: normalizeCatalog,
    cityInCatalog: cityInCatalog,
    withCatalogCoordinates: withCatalogCoordinates,
    seedCities: seedCities,
    searchCities: searchCities,
    addCity: addCity,
    removeCityAt: removeCityAt,
    moveCity: moveCity,
    cityKey: cityKey,
    labelForZoneId: labelForZoneId,
    probeCommand: probeCommand,
    parseOffsetMinutes: parseOffsetMinutes,
    parseProbe: parseProbe,
    localZoneFromProbe: localZoneFromProbe,
    utcOffsetLabel: utcOffsetLabel,
    relativeOffsetLabel: relativeOffsetLabel,
    zoneParts: zoneParts,
    localParts: localParts,
    dayDelta: dayDelta,
    dayLabel: dayLabel,
    formatTime: formatTime,
    meridiem: meridiem,
    formatClock: formatClock,
    formatDate: formatDate,
    dayProgress: dayProgress,
    rowFor: rowFor,
    rows: rows
  }
}
