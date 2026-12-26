// Pure helpers for the weather widget/panel: state file parsing, IP location
// parsing, Open-Meteo geocoding and forecast normalization, WMO condition
// icons, and unit conversion.
function trim(value) {
  return String(value === undefined || value === null ? "" : value).replace(/^\s+|\s+$/g, "")
}

function countryCode(value) {
  var code = trim(value).toUpperCase()
  return /^[A-Z]{2}$/.test(code) ? code : ""
}

function validCoordinates(latitude, longitude) {
  var lat = parseFloat(String(latitude))
  var lon = parseFloat(String(longitude))
  if (!isFinite(lat) || !isFinite(lon)) return null
  if (Math.abs(lat) > 90 || Math.abs(lon) > 180) return null
  return { latitude: lat, longitude: lon }
}

function normalizeLocation(value) {
  if (!value || typeof value !== "object") return null
  var name = trim(value.name !== undefined ? value.name : value.city)
  var coords = validCoordinates(value.latitude, value.longitude)
  if (name === "" && !coords) return null
  return {
    name: name,
    latitude: coords ? coords.latitude : null,
    longitude: coords ? coords.longitude : null,
    country: countryCode(value.country || value.country_code || value.countryCode)
  }
}

function parseState(raw) {
  var fallback = { location: null, unit: "" }
  try {
    var data = JSON.parse(String(raw || ""))
    if (!data || typeof data !== "object") return fallback
    var unit = trim(data.unit).toLowerCase()
    if (unit !== "metric" && unit !== "imperial") unit = ""
    return {
      location: normalizeLocation(data.location),
      unit: unit
    }
  } catch (e) {
    return fallback
  }
}

function serializeState(location, unit) {
  var state = {
    location: normalizeLocation(location),
    unit: unit === "imperial" ? "imperial" : "metric"
  }
  return JSON.stringify(state, null, 2)
}

function parseIpLocation(raw) {
  try {
    var data = JSON.parse(String(raw || ""))
    if (!data || typeof data !== "object") return null
    if (data.success === false) return null
    if (data.error) return null
    return normalizeLocation({
      name: data.city || data.region || data.country || "",
      latitude: data.latitude,
      longitude: data.longitude,
      country_code: data.country_code || data.countryCode || ""
    })
  } catch (e) {
    return null
  }
}

function parseGeocodingResults(raw) {
  try {
    var data = JSON.parse(String(raw || "{}"))
    var results = data.results
    if (!Array.isArray(results) || results.length === 0) return []
    var out = []
    for (var i = 0; i < results.length; i++) {
      var r = results[i]
      if (!r || !r.name || r.latitude === undefined || r.longitude === undefined) continue
      var region = [r.admin1, r.country].filter(function(part) { return !!part }).join(", ")
      out.push({
        name: String(r.name),
        description: region,
        latitude: r.latitude,
        longitude: r.longitude,
        country: countryCode(r.country_code)
      })
    }
    return out
  } catch (e) {
    return []
  }
}

function buildGeocodeUrl(query) {
  return "https://geocoding-api.open-meteo.com/v1/search?name="
    + encodeURIComponent(String(query || "")) + "&count=5&language=en&format=json"
}

function buildForecastUrl(location) {
  if (!location || location.latitude === null || location.longitude === null)
    return ""
  return "https://api.open-meteo.com/v1/forecast"
    + "?latitude=" + encodeURIComponent(String(location.latitude))
    + "&longitude=" + encodeURIComponent(String(location.longitude))
    + "&current=temperature_2m,apparent_temperature,relative_humidity_2m,wind_speed_10m,weather_code,is_day"
    + "&hourly=temperature_2m,weather_code,precipitation_probability,is_day"
    + "&daily=weather_code,temperature_2m_max,temperature_2m_min"
    + "&forecast_days=4&hourly_forecast_days=2&timezone=auto"
}

function hourLabel(isoTime) {
  var match = /T(\d{2}):/.exec(String(isoTime || ""))
  if (!match) return String(isoTime || "")
  var hour = Number(match[1])
  return (hour % 12 || 12) + (hour < 12 ? " AM" : " PM")
}

function clockTime(isoTime) {
  var match = /T(\d{2}):(\d{2})/.exec(String(isoTime || ""))
  if (!match) return ""
  var hour = Number(match[1])
  return (hour % 12 || 12) + ":" + match[2] + (hour < 12 ? " AM" : " PM")
}

function parseForecast(raw) {
  var data
  try {
    data = JSON.parse(String(raw || ""))
  } catch (e) {
    return null
  }
  if (!data || typeof data !== "object" || !data.current) return null
  var current = data.current
  if (current.temperature_2m === undefined || current.temperature_2m === null) return null

  var hourly = []
  var rawHourly = data.hourly || {}
  if (Array.isArray(rawHourly.time)) {
    var cutoff = String(current.time || "").slice(0, 13)
    var start = 0
    for (var i = 0; i < rawHourly.time.length; i++) {
      if (cutoff !== "" && String(rawHourly.time[i]).slice(0, 13) >= cutoff) {
        start = i
        break
      }
    }
    for (var j = start; j < rawHourly.time.length && hourly.length < 8; j++) {
      hourly.push({
        time: rawHourly.time[j],
        label: hourLabel(rawHourly.time[j]),
        tempC: Number(rawHourly.temperature_2m ? rawHourly.temperature_2m[j] : 0),
        code: Number(rawHourly.weather_code ? rawHourly.weather_code[j] : 0),
        isDay: rawHourly.is_day ? Number(rawHourly.is_day[j]) === 1 : Number(current.is_day) === 1,
        precip: Number(rawHourly.precipitation_probability ? rawHourly.precipitation_probability[j] : 0)
      })
    }
  }

  var daily = []
  var rawDaily = data.daily || {}
  if (Array.isArray(rawDaily.time)) {
    for (var k = 0; k < rawDaily.time.length && daily.length < 4; k++) {
      daily.push({
        date: rawDaily.time[k],
        maxC: Number(rawDaily.temperature_2m_max ? rawDaily.temperature_2m_max[k] : 0),
        minC: Number(rawDaily.temperature_2m_min ? rawDaily.temperature_2m_min[k] : 0),
        code: Number(rawDaily.weather_code ? rawDaily.weather_code[k] : 0)
      })
    }
  }

  return {
    time: String(current.time || ""),
    current: {
      tempC: Number(current.temperature_2m),
      feelsC: Number(current.apparent_temperature !== undefined ? current.apparent_temperature : current.temperature_2m),
      humidity: Number(current.relative_humidity_2m || 0),
      windKph: Number(current.wind_speed_10m || 0),
      code: Number(current.weather_code || 0),
      isDay: Number(current.is_day !== undefined ? current.is_day : 1) !== 0
    },
    hourly: hourly,
    daily: daily
  }
}

function toDisplayTemp(celsius, imperial) {
  var n = Number(celsius)
  if (!isFinite(n)) return 0
  return imperial ? (n * 9 / 5) + 32 : n
}

function formatTemp(celsius, imperial) {
  return String(Math.round(toDisplayTemp(celsius, imperial))) + "°"
}

function formatWind(kph, imperial) {
  var n = Number(kph)
  if (!isFinite(n)) return ""
  return imperial ? Math.round(n * 0.621371) + " mph" : Math.round(n) + " km/h"
}

function dayName(dateString, todayString) {
  if (!dateString) return ""
  if (todayString && String(dateString) === String(todayString)) return "Today"
  var d = new Date(String(dateString) + "T12:00:00")
  if (isNaN(d.getTime())) return String(dateString)
  return ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"][d.getDay()]
}

function localeUsesImperial(localeName) {
  var name = String(localeName || "").replace(".", "_")
  return /^[a-z]{2,3}[_-](US|LR|MM)($|[_.-])/i.test(name)
}

function describeCode(code) {
  var c = Number(code)
  if (c === 0) return "Clear"
  if (c === 1) return "Mainly clear"
  if (c === 2) return "Partly cloudy"
  if (c === 3) return "Overcast"
  if (c === 45 || c === 48) return "Fog"
  if (c >= 51 && c <= 57) return "Drizzle"
  if (c >= 61 && c <= 67) return "Rain"
  if (c >= 71 && c <= 77) return "Snow"
  if (c >= 80 && c <= 82) return "Rain showers"
  if (c >= 85 && c <= 86) return "Snow showers"
  if (c === 95) return "Thunderstorm"
  if (c === 96 || c === 99) return "Thunderstorm with hail"
  return "Weather"
}

function iconForOpenMeteoCode(code, night) {
  var c = parseInt(String(code || "0"), 10)
  if (c === 0) return night ? "" : ""
  if (c === 1 || c === 2) return night ? "" : ""
  if (c === 3) return ""
  if (c === 45 || c === 48) return night ? "\ue346" : "\ue313"
  if (c >= 51 && c <= 57) return night ? "" : ""
  if (c === 61 || c === 80) return night ? "" : ""
  if (c >= 63 && c <= 82) return ""
  if (c >= 71 && c <= 77) return ""
  if (c === 85 || c === 86) return ""
  if (c >= 95) return ""
  return ""
}

if (typeof module !== "undefined") {
  module.exports = {
    countryCode: countryCode,
    normalizeLocation: normalizeLocation,
    parseState: parseState,
    serializeState: serializeState,
    parseIpLocation: parseIpLocation,
    parseGeocodingResults: parseGeocodingResults,
    buildGeocodeUrl: buildGeocodeUrl,
    buildForecastUrl: buildForecastUrl,
    parseForecast: parseForecast,
    toDisplayTemp: toDisplayTemp,
    formatTemp: formatTemp,
    formatWind: formatWind,
    dayName: dayName,
    localeUsesImperial: localeUsesImperial,
    describeCode: describeCode,
    iconForOpenMeteoCode: iconForOpenMeteoCode
  }
}
