// Pure helpers for the AI agent usage panel and bar widget: parsing the
// collector report, compact summaries and human formatting. No credentials
// ever pass through this data: the collector only emits usage/limit numbers.

function num(value) {
  var n = Number(value)
  return isFinite(n) ? n : 0
}

function emptyUsage() {
  var bucket = { input: 0, output: 0, cacheRead: 0, cacheWrite: 0, total: 0 }
  return {
    todayTokens: 0, weekTokens: 0, monthTokens: 0, totalTokens: 0,
    today: bucket, week: bucket, month: bucket, total: bucket
  }
}

function normalizeLimit(raw) {
  if (!raw || typeof raw !== "object") return null
  var percent = num(raw.percent)
  if (percent < 0) percent = 0
  if (percent > 100) percent = 100
  return {
    id: String(raw.id || raw.label || "limit"),
    label: String(raw.label || raw.title || "Limit"),
    percent: percent,
    resetsAt: String(raw.resetsAt || "")
  }
}

function normalizeProvider(raw) {
  if (!raw || typeof raw !== "object") return null
  var limits = []
  if (Array.isArray(raw.limits)) {
    for (var i = 0; i < raw.limits.length; i++) {
      var limit = normalizeLimit(raw.limits[i])
      if (limit) limits.push(limit)
    }
  }
  var usage = raw.usage && typeof raw.usage === "object" ? raw.usage : emptyUsage()
  var spendRaw = raw.spend && typeof raw.spend === "object" ? raw.spend : {}
  var spend = {
    todayUsd: num(spendRaw.todayUsd),
    monthUsd: num(spendRaw.monthUsd),
    totalUsd: num(spendRaw.totalUsd),
    currency: String(spendRaw.currency || "USD"),
    estimated: spendRaw.estimated === true
  }
  var balance = null
  if (raw.balance && typeof raw.balance === "object") {
    var amount = Number(raw.balance.amount)
    if (isFinite(amount)) {
      balance = {
        amount: amount,
        currency: String(raw.balance.currency || "USD"),
        label: String(raw.balance.label || "Balance")
      }
    }
  }
  return {
    id: String(raw.id || ""),
    name: String(raw.name || raw.id || "Agent"),
    status: String(raw.status || "no_data"),
    installed: raw.installed === true,
    configured: raw.configured === true,
    plan: String(raw.plan || ""),
    message: String(raw.message || ""),
    limits: limits,
    usage: {
      todayTokens: num(usage.todayTokens),
      weekTokens: num(usage.weekTokens),
      monthTokens: num(usage.monthTokens),
      totalTokens: num(usage.totalTokens),
      today: usage.today || emptyUsage().today,
      week: usage.week || emptyUsage().week,
      month: usage.month || emptyUsage().month,
      total: usage.total || emptyUsage().total
    },
    spend: spend,
    balance: balance
  }
}

function parseReport(raw) {
  var fallback = { schemaVersion: 1, generatedAt: "", generatedAtMs: 0, providers: [] }
  try {
    var data = JSON.parse(String(raw || ""))
    if (!data || typeof data !== "object") return fallback
    var providers = []
    if (Array.isArray(data.providers)) {
      for (var i = 0; i < data.providers.length; i++) {
        var provider = normalizeProvider(data.providers[i])
        if (provider) providers.push(provider)
      }
    }
    return {
      schemaVersion: num(data.schemaVersion) || 1,
      generatedAt: String(data.generatedAt || ""),
      generatedAtMs: num(data.generatedAtMs),
      providers: providers
    }
  } catch (e) {
    return fallback
  }
}

function providerHasData(provider) {
  if (!provider) return false
  if (provider.limits && provider.limits.length > 0) return true
  if (provider.usage && provider.usage.totalTokens > 0) return true
  if (provider.spend && provider.spend.totalUsd > 0) return true
  if (provider.balance !== null && provider.balance !== undefined) return true
  return false
}

function hasData(report) {
  if (!report || !Array.isArray(report.providers)) return false
  for (var i = 0; i < report.providers.length; i++) {
    var p = report.providers[i]
    if (p && p.status === "ok" && providerHasData(p))
      return true
  }
  return false
}

function formatTokens(value) {
  var n = Math.max(0, Number(value) || 0)
  if (n >= 1e9) return (n / 1e9).toFixed(n >= 1e10 ? 0 : 1) + "B"
  if (n >= 1e6) return (n / 1e6).toFixed(n >= 1e7 ? 0 : 1) + "M"
  if (n >= 1e3) return (n / 1e3).toFixed(n >= 1e4 ? 0 : 1) + "k"
  return String(Math.round(n))
}

function formatUsd(value) {
  var n = Math.max(0, Number(value) || 0)
  if (n >= 1000) return "$" + Math.round(n)
  if (n >= 10) return "$" + n.toFixed(1)
  if (n >= 0.01) return "$" + n.toFixed(2)
  if (n > 0) return "$" + n.toFixed(3)
  return "$0.00"
}

function formatReset(resetsAt, nowMs) {
  if (!resetsAt) return ""
  var when = Date.parse(String(resetsAt))
  if (!isFinite(when)) return ""
  var diff = when - (nowMs || Date.now())
  if (diff <= 0) return "resets now"
  var minutes = Math.round(diff / 60000)
  if (minutes < 1) return "resets soon"
  var hours = Math.floor(minutes / 60)
  var mins = minutes % 60
  var days = Math.floor(hours / 24)
  if (days >= 1) return "resets in " + days + "d" + (hours % 24 > 0 ? " " + (hours % 24) + "h" : "")
  if (hours >= 1) return "resets in " + hours + "h" + (mins > 0 ? " " + mins + "m" : "")
  return "resets in " + mins + "m"
}

function limitColor(percent) {
  if (percent >= 90) return "urgent"
  if (percent >= 75) return "warn"
  return "accent"
}

// Compact bar summary: the fullest limit, else today's tokens across agents.
function summary(report) {
  if (!hasData(report)) return ""
  var bestProvider = ""
  var bestPercent = -1
  var bestLabel = ""
  var totalToday = 0
  for (var i = 0; i < report.providers.length; i++) {
    var provider = report.providers[i]
    if (!provider || provider.status !== "ok") continue
    totalToday += provider.usage ? provider.usage.todayTokens : 0
    var limits = provider.limits || []
    for (var j = 0; j < limits.length; j++) {
      if (limits[j].percent > bestPercent) {
        bestPercent = limits[j].percent
        bestProvider = provider.name
        bestLabel = limits[j].label
      }
    }
  }
  if (bestPercent >= 0) {
    var shortName = bestProvider.split(" ")[0]
    return shortName + " " + Math.round(bestPercent) + "%"
  }
  if (totalToday > 0)
    return formatTokens(totalToday) + " today"
  return "Agents"
}

function statusText(provider) {
  if (!provider) return ""
  if (provider.status === "not_configured") return "Not configured"
  if (provider.status === "no_data") return "No data"
  if (provider.status === "error") return "Read error"
  return provider.plan && provider.plan.length > 0 ? provider.plan : "Connected"
}

if (typeof module !== "undefined") {
  module.exports = {
    parseReport: parseReport,
    hasData: hasData,
    providerHasData: providerHasData,
    formatTokens: formatTokens,
    formatUsd: formatUsd,
    formatReset: formatReset,
    limitColor: limitColor,
    summary: summary,
    statusText: statusText
  }
}
