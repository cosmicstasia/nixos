// Pure helpers for the Time Machine bar widget and panel: status/list JSON
// normalization and the human formatting shared by both.
function trim(value) {
  return String(value === undefined || value === null ? "" : value).replace(/^\s+|\s+$/g, "");
}

function num(value) {
  var n = Number(value);
  return isFinite(n) ? n : 0;
}

function plain(value) {
  return String(value === undefined || value === null ? "" : value).replace(/[<>]/g, "");
}

function normalizeRun(raw) {
  if (!raw || typeof raw !== "object") return null;
  return {
    result: String(raw.result || ""),
    started_at: String(raw.started_at || ""),
    finished_at: String(raw.finished_at || ""),
    snapshot_id: String(raw.snapshot_id || ""),
    data_added_bytes: raw.data_added_bytes === null || raw.data_added_bytes === undefined
      ? null : num(raw.data_added_bytes),
    total_files: raw.total_files === null || raw.total_files === undefined
      ? null : num(raw.total_files),
    error: String(raw.error || "")
  };
}

function normalizeProgress(raw) {
  if (!raw || typeof raw !== "object") return null;
  var percent = raw.percent === null || raw.percent === undefined ? null : Number(raw.percent);
  return {
    phase: String(raw.phase || "backup"),
    percent: percent !== null && isFinite(percent) ? percent : null,
    bytes_done: raw.bytes_done === null || raw.bytes_done === undefined ? null : num(raw.bytes_done),
    total_bytes: raw.total_bytes === null || raw.total_bytes === undefined ? null : num(raw.total_bytes),
    files_done: raw.files_done === null || raw.files_done === undefined ? null : num(raw.files_done),
    total_files: raw.total_files === null || raw.total_files === undefined ? null : num(raw.total_files)
  };
}

function normalizeDestination(raw) {
  if (!raw || typeof raw !== "object") return null;
  return {
    name: String(raw.name || "backup"),
    display_name: String(raw.display_name || raw.name || "Backup"),
    repository_display: String(raw.repository_display || ""),
    schedule: String(raw.schedule || ""),
    running: raw.running === true,
    progress: normalizeProgress(raw.progress),
    last_run: normalizeRun(raw.last_run),
    last_success_at: String(raw.last_success_at || ""),
    next_run: String(raw.next_run || ""),
    mount_active: raw.mount_active === true
  };
}

function parseStatus(raw) {
  var fallback = {
    ok: false, configured: false, units_installed: false, invalid: false,
    error: "", destinations: []
  };
  try {
    var data = JSON.parse(String(raw || ""));
    if (!data || typeof data !== "object") return fallback;
    var destinations = [];
    if (Array.isArray(data.destinations)) {
      for (var i = 0; i < data.destinations.length; i++) {
        var destination = normalizeDestination(data.destinations[i]);
        if (destination) destinations.push(destination);
      }
    }
    return {
      ok: data.ok === true,
      configured: data.configured === true,
      units_installed: data.units_installed === true,
      invalid: data.invalid === true,
      error: String(data.error || ""),
      destinations: destinations
    };
  } catch (e) {
    return fallback;
  }
}

function firstDestination(status) {
  return status && Array.isArray(status.destinations) && status.destinations.length > 0
    ? status.destinations[0] : null;
}

function parseSnapshotList(raw) {
  var fallback = { ok: false, error: "", snapshots: [] };
  try {
    var data = JSON.parse(String(raw || ""));
    if (!data || typeof data !== "object") return fallback;
    var snapshots = [];
    if (Array.isArray(data.snapshots)) {
      for (var i = 0; i < data.snapshots.length; i++) {
        var item = data.snapshots[i];
        if (!item || typeof item !== "object" || !item.id) continue;
        var paths = [];
        if (Array.isArray(item.paths)) {
          for (var p = 0; p < item.paths.length; p++)
            paths.push(String(item.paths[p]));
        }
        snapshots.push({
          id: String(item.id),
          short_id: String(item.short_id || item.id),
          time: String(item.time || ""),
          paths: paths,
          summary: item.summary && typeof item.summary === "object" ? item.summary : {}
        });
      }
    }
    return {
      ok: data.ok === true,
      error: String(data.error || ""),
      snapshots: snapshots
    };
  } catch (e) {
    return fallback;
  }
}

function parseListing(raw) {
  var fallback = { ok: false, error: "", path: "", truncated: false, entries: [] };
  try {
    var data = JSON.parse(String(raw || ""));
    if (!data || typeof data !== "object") return fallback;
    var entries = [];
    if (Array.isArray(data.entries)) {
      for (var i = 0; i < data.entries.length; i++) {
        var entry = data.entries[i];
        if (!entry || typeof entry !== "object" || !entry.name) continue;
        entries.push({
          name: String(entry.name),
          type: String(entry.type || "file"),
          path: String(entry.path || ""),
          size: entry.size === null || entry.size === undefined ? null : num(entry.size),
          mtime: entry.mtime === null || entry.mtime === undefined ? null : num(entry.mtime)
        });
      }
    }
    return {
      ok: data.ok === true,
      error: String(data.error || ""),
      path: String(data.path || ""),
      truncated: data.truncated === true,
      entries: entries
    };
  } catch (e) {
    return fallback;
  }
}

function parseRestore(raw) {
  try {
    var data = JSON.parse(String(raw || ""));
    if (!data || typeof data !== "object")
      return { ok: false, target: "", restored: "", error: "unexpected response" };
    return {
      ok: data.ok === true,
      target: String(data.target || ""),
      restored: String(data.restored || ""),
      error: String(data.error || "")
    };
  } catch (e) {
    return { ok: false, target: "", restored: "", error: "unexpected response" };
  }
}

function destinationLabel(destination) {
  return destination && destination.display_name
    ? String(destination.display_name) : "Backup";
}

function destinationFailed(destination) {
  return !!(destination && destination.last_run
    && destination.last_run.result === "failed");
}

function destinationStopped(destination) {
  return !!(destination && destination.last_run
    && destination.last_run.result === "stopped");
}

function parseTime(value) {
  if (!value) return null;
  var date = new Date(String(value));
  return isNaN(date.getTime()) ? null : date;
}

function relativeTime(value) {
  var date = parseTime(value);
  if (!date) return "never";
  var seconds = Math.floor((Date.now() - date.getTime()) / 1000);
  if (seconds < 0) seconds = 0;
  if (seconds < 60) return "just now";
  var minutes = Math.floor(seconds / 60);
  if (minutes < 60) return minutes + (minutes === 1 ? " minute ago" : " minutes ago");
  var hours = Math.floor(minutes / 60);
  if (hours < 24) return hours + (hours === 1 ? " hour ago" : " hours ago");
  var days = Math.floor(hours / 24);
  if (days < 30) return days + (days === 1 ? " day ago" : " days ago");
  var months = Math.floor(days / 30);
  if (months < 12) return months + (months === 1 ? " month ago" : " months ago");
  var years = Math.floor(days / 365);
  return years + (years === 1 ? " year ago" : " years ago");
}

function shortDate(value) {
  var date = parseTime(value);
  if (!date) return "";
  return Qt.formatDateTime(date, "d MMM, h:mm AP");
}

function menuDate(value) {
  var date = parseTime(value);
  if (!date) return "Never";
  var now = new Date();
  var midnight = new Date(now.getFullYear(), now.getMonth(), now.getDate());
  var tomorrow = new Date(midnight.getTime() + 86400000);
  var dayAfter = new Date(midnight.getTime() + 2 * 86400000);
  var time = Qt.formatDateTime(date, "h:mm AP");
  if (date >= dayAfter) return Qt.formatDateTime(date, "d MMM") + ", " + time;
  if (date >= tomorrow) return "Tomorrow, " + time;
  if (date >= midnight) return "Today, " + time;
  if (date >= new Date(midnight.getTime() - 86400000)) return "Yesterday, " + time;
  return Qt.formatDateTime(date, "d MMM") + ", " + time;
}

function humanBytes(value) {
  var bytes = Number(value);
  if (!isFinite(bytes) || bytes <= 0) return "0 B";
  var units = ["B", "KB", "MB", "GB", "TB"];
  var unit = 0;
  while (bytes >= 1024 && unit < units.length - 1) { bytes /= 1024; unit++; }
  return (bytes >= 100 || unit === 0 ? Math.round(bytes) : bytes.toFixed(1)) + " " + units[unit];
}

function humanCount(value) {
  var n = Math.round(Number(value));
  if (!isFinite(n) || n <= 0) return "0";
  return String(n).replace(/\B(?=(\d{3})+(?!\d))/g, ",");
}

function destinationState(destination) {
  if (!destination) return "";
  if (destination.running) {
    var progress = destination.progress;
    if (progress && progress.phase === "finish") return "Finishing\u2026";
    if (progress && progress.percent !== null)
      return Math.max(0, Math.min(100, Math.round(progress.percent * 100))) + "%";
    return "Working\u2026";
  }
  if (!destination.last_run) return "Never";
  if (destinationFailed(destination)) {
    return "Failed " + menuDate(destination.last_run.finished_at)
      .replace(/^Today/, "today").replace(/^Yesterday/, "yesterday");
  }
  if (destinationStopped(destination)) {
    return "Stopped " + menuDate(destination.last_run.finished_at)
      .replace(/^Today/, "today").replace(/^Yesterday/, "yesterday");
  }
  return menuDate(destination.last_run.finished_at);
}

function destinationDetail(destination) {
  if (!destination) return "";
  if (destination.running) {
    var progress = destination.progress;
    if (!progress || progress.phase === "start") return "Preparing backup\u2026";
    if (progress.phase === "finish") return "Finishing backup (prune/check)\u2026";
    if (!progress.total_bytes) return "Backing up\u2026";
    return "Backing up\u2026 " + humanBytes(progress.bytes_done)
      + " of " + humanBytes(progress.total_bytes);
  }
  if (destinationFailed(destination) || destinationStopped(destination)) {
    if (destination.last_success_at)
      return "Last good backup: " + menuDate(destination.last_success_at);
    return "No successful backup yet";
  }
  if (!destination.last_run) return "";
  var parts = [];
  if (destination.last_run.data_added_bytes !== null)
    parts.push(humanBytes(destination.last_run.data_added_bytes) + " added");
  if (destination.last_run.total_files !== null)
    parts.push(humanCount(destination.last_run.total_files) + " files");
  return parts.join(" \u00b7 ");
}

function destinationFailureReason(destination) {
  if (!destinationFailed(destination) || !destination || !destination.last_run) return "";
  return destination.last_run.error ? String(destination.last_run.error) : "";
}

function tooltip(status) {
  if (!status || !status.configured) return "Time Machine \u2014 not configured";
  var destination = firstDestination(status);
  if (!destination) return "Time Machine \u2014 no backups";
  if (destination.running)
    return destinationLabel(destination) + ": " + destinationDetail(destination);
  if (destinationFailed(destination)) {
    var when = menuDate(destination.last_run.finished_at);
    var since = destination.last_success_at
      ? ", last good one " + relativeTime(destination.last_success_at) : "";
    return "Backup failed " + when.charAt(0).toLowerCase() + when.slice(1) + since;
  }
  if (!destination.last_run) return "Time Machine \u2014 no backup yet";
  if (destinationStopped(destination))
    return "Last backup was stopped" + (destination.last_success_at
      ? ", last good one " + relativeTime(destination.last_success_at) : "");
  return "Last backup: " + relativeTime(destination.last_run.finished_at);
}
