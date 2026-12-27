// Raycast-style launcher (SUPER+Space), clipboard history (SUPER+Shift+V) and
// theme picker (SUPER+Ctrl+T). One root search covers apps, files, system
// commands, calculator, themes, emoji, clipboard history and web fallbacks. Ranking
// learns frecency plus query aliases; Ctrl+K opens a per-result action panel.
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland

Scope {
    id: root

    property bool open: false
    property string mode: "all" // "all" | "files" | "clipboard" | "themes" | "emoji"
    property string query: ""
    property var clipItems: []

    // ---- persisted learning state ----------------------------------------
    readonly property string statsPath: (Quickshell.env("XDG_STATE_HOME") || Quickshell.env("HOME") + "/.local/state") + "/dotfiles/launcher.json"
    property var statsData: ({ apps: {}, terms: {}, pinned: [], history: [] })
    property int revision: 0

    FileView {
        id: stats
        printErrors: false
        path: root.statsPath
        onLoaded: {
            try {
                const raw = JSON.parse(text());
                if (raw && raw.apps) {
                    root.statsData = {
                        apps: raw.apps || {},
                        terms: raw.terms || {},
                        pinned: raw.pinned || [],
                        history: raw.history || []
                    };
                } else {
                    const apps = {};
                    for (const k in raw) {
                        if (typeof raw[k] === "number")
                            apps[k] = { count: raw[k], last: 0 };
                    }
                    root.statsData = { apps: apps, terms: {}, pinned: [], history: [] };
                }
            } catch (e) {
                root.statsData = { apps: {}, terms: {}, pinned: [], history: [] };
            }
            root.revision += 1;
        }
    }

    Component.onCompleted: Quickshell.execDetached(["mkdir", "-p", root.statsPath.replace(/\/[^/]*$/, "")])

    function cloneStats() {
        const s = root.statsData || {};
        return {
            apps: JSON.parse(JSON.stringify(s.apps || {})),
            terms: JSON.parse(JSON.stringify(s.terms || {})),
            pinned: (s.pinned || []).slice(),
            history: (s.history || []).slice()
        };
    }

    function saveStats() {
        stats.setText(JSON.stringify(root.statsData));
        root.revision += 1;
    }

    function bump(id, q) {
        if (!id)
            return;
        const data = root.cloneStats();
        const rec = data.apps[id] || { count: 0, last: 0 };
        rec.count += 1;
        rec.last = Date.now();
        data.apps[id] = rec;
        const term = String(q || "").trim().toLowerCase();
        if (term.length >= 2 && term !== "actions") {
            data.terms[term] = data.terms[term] || {};
            data.terms[term][id] = (data.terms[term][id] || 0) + 1;
            if (data.history[0] !== term)
                data.history = [term].concat(data.history.filter(h => h !== term)).slice(0, 20);
        }
        root.statsData = data;
        root.saveStats();
    }

    function isPinned(id) {
        return (root.statsData.pinned || []).indexOf(id) !== -1;
    }

    function togglePin(id) {
        if (!id)
            return;
        const data = root.cloneStats();
        const next = data.pinned.filter(x => x !== id);
        const pinning = next.length === data.pinned.length;
        if (pinning)
            next.push(id);
        data.pinned = next;
        root.statsData = data;
        root.saveStats();
        root.notice = (pinning ? "Pinned " : "Unpinned ") + String(id).replace(/^cmd:/, "");
        noticeTimer.restart();
    }

    function frecency(id) {
        const rec = root.statsData.apps ? root.statsData.apps[id] : null;
        if (!rec)
            return 0;
        const days = rec.last ? (Date.now() - rec.last) / 86400000 : 30;
        const recent = days < 1 ? 120 : days < 7 ? 60 : days < 30 ? 18 : 0;
        return Math.min(rec.count, 40) * 12 + recent;
    }

    function learnedBoost(id, q) {
        const terms = root.statsData.terms || {};
        const t = terms[q];
        return t && t[id] ? Math.min(t[id], 10) * 90 : 0;
    }

    // ---- fuzzy ranking ----------------------------------------------------
    function fuzzyScore(text, query) {
        const haystack = String(text || "").toLowerCase();
        const q = String(query || "").toLowerCase();
        if (q.length === 0)
            return 1;
        if (haystack === q)
            return 1000;
        if (haystack.startsWith(q))
            return 850 - Math.min(120, haystack.length - q.length);
        const words = haystack.split(/[\s\-_./()]+/).filter(w => w.length > 0);
        let initials = "";
        for (let i = 0; i < words.length; i++) {
            if (words[i].startsWith(q))
                return 700 - Math.min(120, i * 8 + words[i].length - q.length);
            initials += words[i][0];
        }
        if (initials.startsWith(q))
            return 620;
        // subsequence match with streak bonus
        let pos = 0;
        let score = 0;
        let streak = 0;
        for (let i = 0; i < q.length; i++) {
            const at = haystack.indexOf(q[i], pos);
            if (at === -1)
                return 0;
            if (at === pos) {
                streak += 1;
                score += 14 + streak * 4;
            } else {
                streak = 0;
                score += 5;
            }
            pos = at + 1;
        }
        return Math.min(520, score);
    }

    function scoreItem(item, query) {
        let score = root.fuzzyScore(item.name, query);
        if (score === 0 && item.keywords)
            score = root.fuzzyScore(item.keywords, query) * 0.72;
        if (score === 0 && item.subtitle)
            score = root.fuzzyScore(item.subtitle, query) * 0.45;
        if (score === 0)
            return 0;
        score += root.frecency(item.id) + root.learnedBoost(item.id, query);
        if (root.isPinned(item.id))
            score += 70;
        return score;
    }

    function withHeaders(list) {
        let lastSection = "";
        for (let i = 0; i < list.length; i++) {
            list[i].showHeader = list[i].section !== lastSection;
            lastSection = list[i].section;
        }
        return list;
    }

    // ---- files -------------------------------------------------------------
    // Names and text content are indexed by `fileindex` (safe-Rust daemon):
    // home folder minus hidden files, symlinks and heavy build folders. The
    // launcher asks it over a local socket, debounced while typing.
    readonly property string home: Quickshell.env("HOME") || ""
    property var nameHits: []
    property var contentHits: []
    property string _nameKey: ""
    property string _contentKey: ""

    Timer {
        id: nameSearchDebounce
        interval: 70
        onTriggered: root.runScheduledSearch()
    }

    Timer {
        id: contentSearchDebounce
        interval: 90
        onTriggered: root.runScheduledSearch()
    }

    Process {
        id: nameSearchProc
        stdout: StdioCollector {
            waitForEnd: true
            onStreamFinished: {
                if (root.actionOpen || root.query.trim().toLowerCase() !== root._nameKey)
                    return;
                root.keepSelection(() => root.nameHits = root.parseFileHits(text, false));
            }
        }
        onExited: (code, status) => root.fileSearchEnded(code, status)
    }

    Process {
        id: contentSearchProc
        stdout: StdioCollector {
            waitForEnd: true
            onStreamFinished: {
                if (root.actionOpen || root.mode !== "contents" || root.query.trim().toLowerCase() !== root._contentKey)
                    return;
                root.keepSelection(() => root.contentHits = root.parseFileHits(text, true));
            }
        }
        onExited: (code, status) => root.fileSearchEnded(code, status)
    }

    // Late file results rebuild the list, which would drop the selection back
    // to the top while the user is moving through it.
    function keepSelection(update) {
        const chosen = list.currentIndex > 0 ? root.results[list.currentIndex] : null;
        update();
        if (!chosen)
            return;
        const at = root.results.findIndex(item => item.id === chosen.id);
        if (at > 0)
            list.currentIndex = at;
    }

    // status is non-zero when the launcher itself stopped the search.
    property bool searchBroken: false
    function fileSearchEnded(code, status) {
        if (status === 0)
            root.searchBroken = code !== 0;
    }

    function parseFileHits(raw, content) {
        try {
            const doc = JSON.parse(raw);
            if (!doc.ok)
                return [];
            return (doc.results || []).map(r => {
                const folder = r.folder === true;
                const dir = String(r.dir || "");
                const rel = String(r.rel || "");
                const name = String(r.name || "");
                return {
                    kind: "file", id: "file:" + rel, name: name, folder: folder,
                    path: String(r.path || ""), rel: rel, dir: dir,
                    subtitle: content
                        ? (r.snippet || ("~/" + rel))
                        : ("~/" + dir),
                    glyph: root.fileGlyph({ folder: folder, lname: name.toLowerCase() }),
                    section: content ? "Contents" : "Files", showHeader: false,
                    baseScore: Number(r.score) || 0, content: content,
                    line: Number(r.line) || 0, snippet: String(r.snippet || "")
                };
            });
        } catch (e) {
            return [];
        }
    }

    function requestNameSearch(q) {
        root._nameKey = q;
        nameSearchProc.running = false;
        nameSearchProc.command = ["fileindex", "search", "--name", "--limit", "100", "--", q];
        nameSearchProc.running = true;
    }

    function requestContentSearch(q) {
        root._contentKey = q;
        contentSearchProc.running = false;
        contentSearchProc.command = ["fileindex", "search", "--content", "--limit", "80", "--", q];
        contentSearchProc.running = true;
    }

    function scheduleSearch() {
        const ql = root.query.trim().toLowerCase();
        if (root.actionOpen || !root.open) {
            nameSearchDebounce.stop();
            contentSearchDebounce.stop();
            return;
        }
        if (root.mode === "all" || root.mode === "files") {
            contentSearchDebounce.stop();
            contentSearchProc.running = false;
            root._contentKey = "";
            root.contentHits = [];
            const minLen = root.mode === "files" ? 1 : 2;
            if (ql.length < minLen) {
                nameSearchDebounce.stop();
                nameSearchProc.running = false;
                root._nameKey = "";
                root.nameHits = [];
                return;
            }
            nameSearchDebounce.restart();
        } else if (root.mode === "contents") {
            nameSearchDebounce.stop();
            nameSearchProc.running = false;
            root._nameKey = "";
            root.nameHits = [];
            if (ql.length < 2) {
                contentSearchDebounce.stop();
                contentSearchProc.running = false;
                root._contentKey = "";
                root.contentHits = [];
                return;
            }
            contentSearchDebounce.restart();
        } else {
            nameSearchDebounce.stop();
            contentSearchDebounce.stop();
            nameSearchProc.running = false;
            contentSearchProc.running = false;
            root._nameKey = "";
            root._contentKey = "";
            root.nameHits = [];
            root.contentHits = [];
        }
    }

    function runScheduledSearch() {
        if (!root.open || root.actionOpen)
            return;
        const q = root.query.trim();
        const ql = q.toLowerCase();
        if (root.mode === "all" || root.mode === "files") {
            if (ql.length === 0 || (root.mode === "all" && ql.length < 2))
                return;
            root.requestNameSearch(ql);
        } else if (root.mode === "contents") {
            if (ql.length < 2)
                return;
            root.requestContentSearch(ql);
        }
    }

    onQueryChanged: root.scheduleSearch()

    function fileGlyph(f) {
        if (f.folder)
            return "\u{f07b}";
        const ext = f.lname.slice(f.lname.lastIndexOf(".") + 1);
        if (/^(png|jpe?g|gif|webp|svg|bmp|avif|heic|ico)$/.test(ext))
            return "\u{f1c5}";
        if (/^(mp4|mkv|webm|mov|avi)$/.test(ext))
            return "\u{f1c8}";
        if (/^(mp3|flac|wav|ogg|m4a|opus)$/.test(ext))
            return "\u{f1c7}";
        if (/^(zip|tar|gz|xz|zst|7z|rar|bz2)$/.test(ext))
            return "\u{f1c6}";
        if (ext === "pdf")
            return "\u{f1c1}";
        if (/^(js|ts|tsx|jsx|py|rs|go|nix|lua|qml|c|h|cpp|java|sh|json|toml|ya?ml|html|css)$/.test(ext))
            return "\u{f1c9}";
        return "\u{f0f6}";
    }

    function fileUri(path) {
        return "file://" + path.split("/").map(encodeURIComponent).join("/");
    }

    function revealFile(item) {
        Quickshell.execDetached(["busctl", "--user", "call", "org.freedesktop.FileManager1",
            "/org/freedesktop/FileManager1", "org.freedesktop.FileManager1",
            "ShowItems", "ass", "1", root.fileUri(item.path), ""]);
        root.closeAndReset();
    }

    // Size, date and the first lines of text files for the detail pane.
    property string fileInfo: ""
    readonly property string previewPath: detailItem && detailItem.kind === "file" ? detailItem.path : ""
    onPreviewPathChanged: {
        root.fileInfo = "";
        fileInfoDelay.restart();
    }

    Timer {
        id: fileInfoDelay
        interval: 60
        onTriggered: {
            fileInfoProc.running = false;
            if (root.previewPath === "")
                return;
            fileInfoProc.command = ["sh", "-c",
                'if [ -d "$1" ]; then stat -c "%.16y" -- "$1"; ls -- "$1" | head -n 14; exit; fi; '
                + 'printf "%s · %s\n" "$(stat -c %s -- "$1" | numfmt --to=iec --suffix=B)" "$(stat -c %.16y -- "$1")"; '
                + 'head -c 1500 -- "$1" | grep -Iq . && head -c 700 -- "$1" | head -n 14',
                "sh", root.previewPath];
            fileInfoProc.running = true;
        }
    }

    Process {
        id: fileInfoProc
        stdout: StdioCollector {
            waitForEnd: true
            onStreamFinished: root.fileInfo = text.replace("\n", "\n\n").trim()
        }
    }

    // ---- calculator -------------------------------------------------------
    function formatNumber(v) {
        if (typeof v !== "number" || !isFinite(v))
            return null;
        if (Math.abs(v) < 1e-12)
            v = 0;
        if (Number.isInteger(v))
            return String(v);
        return String(parseFloat(v.toPrecision(10)));
    }

    function calcItem(expr, value, displayValue) {
        const out = displayValue !== undefined ? displayValue : root.formatNumber(value);
        if (out === null || out === undefined)
            return null;
        return {
            id: "calc",
            kind: "calc",
            name: "= " + out,
            value: String(out),
            expression: String(expr).trim(),
            subtitle: "Calculator · Enter copies result",
            glyph: "\u{f1ec}",
            section: "Calculator",
            showHeader: true
        };
    }

    readonly property var unitAlias: ({
        meter: "m", meters: "m", metre: "m", metres: "m",
        centimeter: "cm", centimeters: "cm", kilometer: "km", kilometers: "km", kilometre: "km", kilometres: "km",
        inch: "in", inches: "in", foot: "ft", feet: "ft", yard: "yd", yards: "yd", mile: "mi", miles: "mi",
        milligram: "mg", milligrams: "mg", gram: "g", grams: "g", kilogram: "kg", kilograms: "kg",
        ounce: "oz", ounces: "oz", pound: "lb", pounds: "lb",
        milliliter: "ml", milliliters: "ml", millilitre: "ml", litre: "l", liter: "l", liters: "l", litres: "l",
        cup: "cup", pint: "pt", pints: "pt", quart: "qt", quarts: "qt", gallon: "gal", gallons: "gal",
        byte: "b", bytes: "b", kilobyte: "kb", kilobytes: "kb", megabyte: "mb", megabytes: "mb",
        gigabyte: "gb", gigabytes: "gb", terabyte: "tb", terabytes: "tb",
        second: "s", seconds: "s", minute: "min", minutes: "min", hour: "h", hours: "h",
        day: "day", days: "day", week: "week", weeks: "week",
        mph: "mph", kmh: "km/h", "km/h": "km/h", "m/s": "m/s",
        celsius: "c", fahrenheit: "f", kelvin: "k"
    })

    readonly property var unitTable: ({
        mm: ["length", 0.001], cm: ["length", 0.01], m: ["length", 1], km: ["length", 1000],
        "in": ["length", 0.0254], ft: ["length", 0.3048], yd: ["length", 0.9144], mi: ["length", 1609.344],
        mg: ["mass", 0.000001], g: ["mass", 0.001], kg: ["mass", 1], oz: ["mass", 0.0283495], lb: ["mass", 0.453592],
        ml: ["volume", 0.001], l: ["volume", 1], cup: ["volume", 0.236588], pt: ["volume", 0.473176],
        qt: ["volume", 0.946353], gal: ["volume", 3.78541],
        b: ["data", 1], kb: ["data", 1e3], mb: ["data", 1e6], gb: ["data", 1e9], tb: ["data", 1e12],
        s: ["time", 1], min: ["time", 60], h: ["time", 3600], day: ["time", 86400], week: ["time", 604800],
        "km/h": ["speed", 0.2777778], mph: ["speed", 0.44704], "m/s": ["speed", 1],
        c: ["temp", 0], f: ["temp", 0], k: ["temp", 0]
    })

    function normalizeUnit(unit) {
        const u = String(unit || "").toLowerCase();
        return root.unitAlias[u] || u;
    }

    function convertTemp(value, from, to) {
        const c = from === "c" ? value : from === "f" ? (value - 32) * 5 / 9 : value - 273.15;
        return to === "c" ? c : to === "f" ? c * 9 / 5 + 32 : c + 273.15;
    }

    function evalMath(input) {
        let expr = String(input || "").trim();
        if (expr.length === 0)
            return null;
        expr = expr.replace(/×/g, "*").replace(/÷/g, "/").replace(/π/g, "pi").replace(/√/g, "sqrt");
        const allowed = { pi: 1, e: 1, sqrt: 1, sin: 1, cos: 1, tan: 1, asin: 1, acos: 1, atan: 1, abs: 1, round: 1, floor: 1, ceil: 1, log: 1, ln: 1, exp: 1 };
        const ids = expr.match(/[a-zA-Z]+/g) || [];
        for (let i = 0; i < ids.length; i++) {
            if (!allowed[ids[i].toLowerCase()])
                return null;
        }
        let js = expr.replace(/\bpi\b/gi, "Math.PI").replace(/\be\b/gi, "Math.E");
        js = js.replace(/\b(sqrt|sin|cos|tan|asin|acos|atan|abs|round|floor|ceil|log|ln|exp)\b/gi, function (m) {
            const f = m.toLowerCase();
            return "Math." + (f === "ln" ? "log" : f === "log" ? "log10" : f);
        });
        js = js.replace(/\^/g, "**");
        js = js.replace(/(\d)\s*(\()/g, "$1*$2");
        js = js.replace(/(\))\s*(\d)/g, "$1*$2");
        js = js.replace(/(\d)\s*(Math\.)/g, "$1*$2");
        js = js.replace(/(\))\s*(Math\.)/g, "$1*$2");
        js = js.replace(/(\d+(?:\.\d+)?)\s*%/g, "($1/100)");
        if (!/^[\d\s.+\-*\/%^()A-Za-z_]+$/.test(js))
            return null;
        try {
            const v = Function('"use strict"; return (' + js + ')')();
            if (typeof v !== "number" || !isFinite(v))
                return null;
            return v;
        } catch (e) {
            return null;
        }
    }

    function evaluateCalc(raw) {
        // "72 °F to C" and "1,200 * 3" as people write them.
        const q = String(raw || "").trim().replace(/\s*°\s*/g, " ").replace(/(\d),(?=\d{3}(\D|$))/g, "$1");
        if (q.length === 0)
            return null;

        let m = q.match(/^([\d.]+)\s*%\s*(of|off)\s+(.+)$/i);
        if (m) {
            const base = root.evalMath(m[3]);
            if (base !== null) {
                const p = parseFloat(m[1]);
                return root.calcItem(q, m[2].toLowerCase() === "of" ? base * p / 100 : base * (1 - p / 100));
            }
        }

        m = q.match(/^([0-9a-f]+|0x[0-9a-f]+|0b[01]+)\s+(?:to|in)\s+(hex|bin|oct|dec|decimal)$/i);
        if (m) {
            const rawNum = m[1].toLowerCase();
            const target = m[2].toLowerCase();
            let v;
            if (rawNum.startsWith("0x"))
                v = parseInt(rawNum.slice(2), 16);
            else if (rawNum.startsWith("0b"))
                v = parseInt(rawNum.slice(2), 2);
            else if (/^[0-9]+$/.test(rawNum))
                v = parseInt(rawNum, 10);
            else
                v = parseInt(rawNum, 16);
            if (!isNaN(v)) {
                const out = target === "hex" ? "0x" + v.toString(16)
                    : target === "bin" ? "0b" + v.toString(2)
                    : target === "oct" ? "0o" + v.toString(8)
                    : String(v);
                return root.calcItem(q, v, out);
            }
        }

        m = q.match(/^([-+]?\d+(?:\.\d+)?)\s*([a-zA-Z°]+(?:\/[a-zA-Z]+)?)\s+(?:to|in)\s+([a-zA-Z°]+(?:\/[a-zA-Z]+)?)$/);
        if (m) {
            const value = parseFloat(m[1]);
            const from = root.normalizeUnit(m[2]);
            const to = root.normalizeUnit(m[3]);
            const a = root.unitTable[from];
            const b = root.unitTable[to];
            if (a && b && a[0] === b[0]) {
                if (a[0] === "temp") {
                    const out = root.convertTemp(value, from, to);
                    return root.calcItem(q, out, root.formatNumber(out) + " " + to);
                }
                const out = value * a[1] / b[1];
                return root.calcItem(q, out, root.formatNumber(out) + " " + to);
            }
        }

        const v = root.evalMath(q);
        if (v !== null)
            return root.calcItem(q, v);
        return null;
    }

    readonly property var calc: root.mode === "all" && root.query.trim().length > 0
        ? root.evaluateCalc(root.query.trim()) : null

    // ---- command catalog --------------------------------------------------
    property var commandList: [
        { id: "cmd:search-files", name: "Search Files", subtitle: "Find files and folders in your home folder", glyph: "\u{f002}", keywords: "find file folder document search", action: "mode", arg: "files" },
        { id: "cmd:search-contents", name: "Search File Contents", subtitle: "Find text inside files in your home folder", glyph: "\u{f002}", keywords: "content grep text inside files search", action: "mode", arg: "contents" },
        { id: "cmd:clipboard", name: "Clipboard History", subtitle: "Search, preview and copy clipboard entries", glyph: "\u{f0ea}", keywords: "clipboard paste copy history", action: "mode", arg: "clipboard" },
        { id: "cmd:emoji", name: "Emoji & Symbols", subtitle: "Search emoji and copy one", glyph: "😀", keywords: "emoji symbols smile picker", action: "mode", arg: "emoji" },
        { id: "cmd:themes", name: "Switch Theme", subtitle: "Preview and apply a desktop theme", glyph: "\u{f043}", keywords: "theme color palette appearance look", action: "mode", arg: "themes" },
        { id: "cmd:next-wallpaper", name: "Next Wallpaper", subtitle: "Cycle wallpaper for the active theme", glyph: "\u{f03e}", keywords: "wallpaper background image next cycle desktop", action: "exec", exec: ["theme", "--next-wallpaper"] },
        { id: "cmd:quicksettings", name: "Quick Settings", subtitle: "Volume, brightness and system toggles", glyph: "\u{f013}", keywords: "settings control center volume brightness night light", action: "ipc", ipc: ["quicksettings", "toggle"] },
        { id: "cmd:wifi", name: "Wi-Fi", subtitle: "Open the Wi-Fi networks menu", glyph: "\u{f05a9}", keywords: "wifi wireless network internet nmtui", action: "detail", detail: "network" },
        { id: "cmd:bluetooth", name: "Bluetooth", subtitle: "Open the Bluetooth devices menu", glyph: "\u{f00af}", keywords: "bluetooth devices pair headset mouse keyboard", action: "detail", detail: "bluetooth" },
        { id: "cmd:tailscale", name: "Tailscale", subtitle: "Open the Tailscale menu", glyph: "\u{f1eb}", keywords: "tailscale vpn tailnet exit node", action: "detail", detail: "tailscale" },
        { id: "cmd:audio", name: "Audio", subtitle: "Output volume and mute", glyph: "\u{f057e}", keywords: "audio volume sound speaker mute", action: "detail", detail: "audio" },
        { id: "cmd:battery", name: "Battery", subtitle: "Battery health and charge details", glyph: "\u{f0079}", keywords: "battery power charge health", action: "detail", detail: "battery" },
        { id: "cmd:notifications", name: "Notification Centre", subtitle: "View notification history", glyph: "\u{f009a}", keywords: "notifications alerts messages centre", action: "ipc", ipc: ["notifications", "center"] },
        { id: "cmd:calendar", name: "Calendar", subtitle: "Open the calendar", glyph: "\u{f0154}", keywords: "calendar date month clock", action: "ipc", ipc: ["calendar", "toggle"] },
        { id: "cmd:world-clock", name: "World Clock", subtitle: "Multiple timezones with a day/night globe", glyph: "\u{f0b7}", keywords: "world clock timezone globe elsewhen city time", action: "ipc", ipc: ["plugins", "toggle", "world-clock"] },
        { id: "cmd:agents", name: "AI Agent Usage", subtitle: "Coding-agent limits, token usage and spend", glyph: "\u{f06a9}", keywords: "agents claude codex opencode openrouter usage limits spend tokens", action: "ipc", ipc: ["plugins", "toggle", "agents"] },
        { id: "cmd:app-grid", name: "App Grid", subtitle: "Show every application in a grid", glyph: "\u{f01d}", keywords: "apps grid dock launcher applications", action: "ipc", ipc: ["plugins", "toggle", "dock"] },
        { id: "cmd:dock-toggle", name: "Toggle Dock", subtitle: "Show or hide the bottom dock", glyph: "\u{f01d}", keywords: "dock bottom taskbar toggle show hide", action: "ipc", ipc: ["plugins", "call", "dock", "toggleEnabled"] },
        { id: "cmd:power", name: "Power Menu", subtitle: "Lock, suspend, log out, reboot or shut down", glyph: "\u{f0425}", keywords: "power menu shutdown reboot logout suspend", action: "ipc", ipc: ["power", "toggle"] },
        { id: "cmd:cheatsheet", name: "Keyboard Shortcuts", subtitle: "Open the keybind cheat sheet", glyph: "\u{f11c}", keywords: "keybinds shortcuts cheat sheet help", action: "ipc", ipc: ["cheatsheet", "toggle"] },
        { id: "cmd:terminal", name: "Terminal", subtitle: "Open Ghostty", glyph: "\u{f120}", keywords: "terminal shell console ghostty", action: "exec", exec: ["ghostty"] },
        { id: "cmd:files", name: "Files", subtitle: "Open Strata", glyph: "\u{f07b}", keywords: "files file manager strata folder", action: "exec", exec: ["strata"] },
        { id: "cmd:browser", name: "Browser", subtitle: "Open the default browser", glyph: "\u{f002}", keywords: "browser web zen firefox internet", action: "exec", exec: ["zen-beta"] },
        { id: "cmd:screenshot", name: "Screenshot", subtitle: "Capture, annotate and share with the screenshot overlay", glyph: "\u{f0104}", keywords: "screenshot capture region annotate overlay copy share", action: "exec", exec: ["screenshot"] },
        { id: "cmd:screenshot-region", name: "Screenshot Region", subtitle: "Select a region in the screenshot overlay", glyph: "\u{f0104}", keywords: "screenshot capture region select crop", action: "exec", exec: ["screenshot", "region"] },
        { id: "cmd:screenshot-screen", name: "Screenshot Whole Screen", subtitle: "Quick full-screen screenshot, save and copy", glyph: "\u{f0104}", keywords: "screenshot screen full capture", action: "exec", exec: ["screenshot", "screen"] },
        { id: "cmd:screenrec", name: "Screen Recording", subtitle: "Start or stop a region recording with no audio", glyph: "\u{f044a}", keywords: "record screenrec video capture", action: "exec", exec: ["screenrec"] },
        { id: "cmd:screenrec-mic", name: "Screen + Mic", subtitle: "Record the screen with desktop and microphone audio", glyph: "\u{f130}", keywords: "record screenrec audio microphone mic voice", action: "exec", exec: ["screenrec", "--with-desktop-audio", "--with-microphone-audio"] },
        { id: "cmd:screenrec-webcam", name: "Screen + Webcam", subtitle: "Record the screen with webcam overlay and audio", glyph: "\u{f03d}", keywords: "record screenrec webcam camera face video", action: "exec", exec: ["screenrec", "--with-desktop-audio", "--with-microphone-audio", "--with-webcam"] },
        { id: "cmd:screenrec-stop", name: "Stop Screen Recording", subtitle: "Stop and save the active screen recording", glyph: "\u{f04d}", keywords: "record screenrec stop save video", action: "exec", exec: ["screenrec", "--stop-recording"] },
        { id: "cmd:dnd", name: "Do Not Disturb", subtitle: "Toggle notification quiet mode", glyph: "\u{f009b}", keywords: "dnd quiet notifications focus", action: "ipc", ipc: ["notifications", "dnd"] },
        { id: "cmd:caffeine", name: "Keep Awake", subtitle: "Toggle idle lock / screen off inhibition", glyph: "\u{f0176}", keywords: "caffeine awake idle inhibit", action: "caffeine" },
        { id: "cmd:lock", name: "Lock Screen", subtitle: "Lock the desktop", glyph: "\u{f033e}", keywords: "lock screen away security", action: "exec", exec: ["lock-screen"] },
        { id: "cmd:suspend", name: "Suspend", subtitle: "Put the computer to sleep", glyph: "\u{f04b2}", keywords: "suspend sleep hibernate", action: "exec", exec: ["systemctl", "suspend"] },
        { id: "cmd:logout", name: "Log Out", subtitle: "End the Hyprland session", glyph: "\u{f0343}", keywords: "logout log out exit session", action: "exec", exec: ["sh", "-c", "sleep 1.2; exec hyprctl dispatch 'hl.dsp.exit()'"], confirm: true, confirmText: "Log out of this session?" },
        { id: "cmd:reboot", name: "Reboot", subtitle: "Restart the computer", glyph: "\u{f0709}", keywords: "reboot restart power", action: "exec", exec: ["systemctl", "reboot"], confirm: true, confirmText: "Restart the computer?" },
        { id: "cmd:shutdown", name: "Shut Down", subtitle: "Power off the computer", glyph: "\u{f0425}", keywords: "shutdown poweroff power off", action: "exec", exec: ["systemctl", "poweroff"], confirm: true, confirmText: "Shut down the computer?" },
        { id: "cmd:rebuild", name: "Rebuild NixOS", subtitle: "Open a terminal running the update command", glyph: "\u{f313}", keywords: "nixos rebuild update switch flake", action: "exec", exec: AppLaunch.rebuild }
    ]

    readonly property var allItems: {
        const apps = DesktopEntries.applications.values
            .filter(e => !e.noDisplay)
            .map(e => ({
                id: e.id,
                kind: "app",
                name: e.name,
                subtitle: e.genericName || e.comment || "",
                keywords: [e.genericName, e.comment, e.keywords, e.execString, e.id].filter(Boolean).join(" "),
                app: e,
                icon: e.icon || ""
            }));
        return apps.concat(root.commandList.map(c => Object.assign({ kind: "command" }, c)));
    }

    // ---- emoji list -------------------------------------------------------
    property var emojiList: [
        ["😀", "grinning face", "smile happy laugh"], ["😂", "joy tears laughing", "lol funny"],
        ["😊", "smiling eyes", "happy blush"], ["😍", "heart eyes", "love crush"],
        ["😘", "kiss", "love"], ["😎", "cool sunglasses", "awesome"],
        ["🤔", "thinking", "hmm ponder"], ["🙃", "upside down", "silly"],
        ["😅", "sweat smile", "phew"], ["😭", "loudly crying", "sad tears"],
        ["😡", "angry", "mad rage"], ["🥳", "partying face", "celebrate party"],
        ["🤯", "exploding head", "mind blown"], ["😴", "sleeping", "tired"],
        ["🤖", "robot", "ai bot"], ["👻", "ghost", "boo spooky"],
        ["💀", "skull", "dead"], ["🔥", "fire", "hot lit"],
        ["✨", "sparkles", "shiny magic"], ["⭐", "star", "favorite"],
        ["💡", "light bulb", "idea"], ["✅", "check mark", "done ok yes"],
        ["❌", "cross mark", "no error"], ["⚠️", "warning", "alert caution"],
        ["❤️", "red heart", "love"], ["💙", "blue heart", "love"], ["💜", "purple heart", "love"],
        ["👍", "thumbs up", "yes good like"], ["👎", "thumbs down", "no bad"],
        ["👏", "clapping hands", "applause"], ["🙏", "folded hands", "please thanks"],
        ["💪", "flexed biceps", "strong"], ["🤝", "handshake", "deal"],
        ["👀", "eyes", "look"], ["🧠", "brain", "think"],
        ["🚀", "rocket", "launch ship"], ["🎉", "party popper", "celebrate"],
        ["🎨", "artist palette", "art theme color"], ["🖥️", "desktop computer", "monitor screen"],
        ["💻", "laptop", "computer"], ["⌨️", "keyboard", "type"],
        ["📁", "file folder", "files"], ["📄", "page", "file document"],
        ["📝", "memo", "note write"], ["📅", "calendar", "date"],
        ["⏰", "alarm clock", "time"], ["🔒", "lock", "secure"],
        ["🔑", "key", "password"], ["🔧", "wrench", "fix tool settings"],
        ["⚙️", "gear", "settings cog"], ["🐛", "bug", "debug"],
        ["📦", "package", "box"], ["🎵", "music note", "song audio"],
        ["🔊", "speaker high volume", "sound audio"], ["🔇", "muted speaker", "mute"],
        ["📷", "camera", "photo screenshot"], ["🌙", "crescent moon", "night"],
        ["☀️", "sun", "day light"], ["☕", "hot beverage", "coffee tea"],
        ["🍕", "pizza", "food"], ["🍎", "red apple", "fruit food"],
        ["🌊", "water wave", "ocean sea"], ["🌈", "rainbow", "pride color"],
        ["🍀", "four leaf clover", "luck"], ["🎯", "direct hit", "target"],
        ["🏆", "trophy", "win"], ["💯", "hundred points", "perfect"],
        ["🙌", "raising hands", "yay"], ["🤷", "shrug", "dunno"],
        ["😉", "winking face", "wink"], ["🤓", "nerd face", "geek"],
        ["😇", "smiling halo", "angel"], ["🤩", "star struck", "wow"],
        ["🤔", "thinking face", "hmm"], ["😬", "grimacing", "yikes"]
    ]

    // ---- themes -----------------------------------------------------------
    function mixHex(a, b, t) {
        const pa = [parseInt(a.slice(0, 2), 16), parseInt(a.slice(2, 4), 16), parseInt(a.slice(4, 6), 16)];
        const pb = [parseInt(b.slice(0, 2), 16), parseInt(b.slice(2, 4), 16), parseInt(b.slice(4, 6), 16)];
        const ch = i => Math.max(0, Math.min(255, Math.round(pa[i] + (pb[i] - pa[i]) * t))).toString(16).padStart(2, "0");
        return ch(0) + ch(1) + ch(2);
    }

    readonly property var themes: {
        try {
            const doc = JSON.parse(themesFile.text());
            const active = currentThemeFile.loaded ? currentThemeFile.text().trim() : "";
            const home = Quickshell.env("HOME") || "";
            const hex = (c, k) => (c[k] || "#000000").replace("#", "");
            return Object.keys(doc.themes).sort().map(name => {
                const entry = doc.themes[name];
                const c = entry.colors;
                const light = entry.light === true;
                const bg = hex(c, "background");
                const fg = hex(c, "foreground");
                const walls = Array.isArray(entry.wallpapers) ? entry.wallpapers : [];
                const wp = walls.length > 0 ? (home + "/Pictures/Wallpapers/themes/" + name + "/" + walls[0]) : "";
                return {
                    name: name,
                    active: name === active,
                    light: light,
                    wallpaper: wp,
                    wallpaperCount: walls.length,
                    colors: {
                        base00: bg,
                        base01: root.mixHex(bg, fg, 0.09),
                        base02: root.mixHex(bg, fg, 0.18),
                        base03: root.mixHex(bg, fg, 0.44),
                        base04: root.mixHex(bg, fg, 0.68),
                        base05: fg,
                        base06: light ? fg : hex(c, "color15"),
                        base07: light ? fg : hex(c, "color15"),
                        base08: hex(c, "color1"),
                        base09: hex(c, "color3"),
                        base0A: hex(c, "color3"),
                        base0B: hex(c, "color2"),
                        base0C: hex(c, "color6"),
                        base0D: hex(c, "accent"),
                        base0E: hex(c, "color5"),
                        base0F: hex(c, "color9")
                    }
                };
            });
        } catch (e) {
            return [];
        }
    }

    FileView {
        id: themesFile
        path: (Quickshell.env("XDG_CONFIG_HOME") || Quickshell.env("HOME") + "/.config") + "/themes/themes.json"
        watchChanges: true
        onFileChanged: reload()
    }

    FileView {
        id: currentThemeFile
        path: (Quickshell.env("XDG_STATE_HOME") || Quickshell.env("HOME") + "/.local/state") + "/themes/current"
        watchChanges: true
        onFileChanged: reload()
    }

    function prettyName(n) {
        return n.split("-").map(w => w.charAt(0).toUpperCase() + w.slice(1)).join(" ");
    }

    // ---- action panel / confirmation -------------------------------------
    property bool actionOpen: false
    property var actionTarget: null
    property var actionItems: []
    property string savedQuery: ""
    property var confirmItem: null
    property string notice: ""

    Timer {
        id: noticeTimer
        interval: 2200
        repeat: false
        onTriggered: root.notice = ""
    }

    function makeAction(id, name, subtitle, glyph, run) {
        return { id: "act:" + id, actionRun: id, name: name, subtitle: subtitle || "", glyph: glyph || "\u{f054}", kind: "action" };
    }

    function buildActions(item) {
        const out = [];
        if (!item)
            return out;
        if (item.kind === "app") {
            out.push(root.makeAction("run", "Run", "Launch " + item.name, "\u{f00c}"));
            out.push(root.makeAction("copy-name", "Copy Name", item.name, "\u{f0ea}"));
            out.push(root.makeAction("copy-exec", "Copy Command", item.app ? (item.app.execString || item.app.command || item.id) : item.id, "\u{f0ea}"));
            out.push(root.makeAction("pin", root.isPinned(item.id) ? "Unpin" : "Pin to Top", "Toggle pinned favorite", "\u{f08d}"));
        } else if (item.kind === "command") {
            out.push(root.makeAction("run", "Run", item.subtitle || item.name, "\u{f00c}"));
            out.push(root.makeAction("copy-name", "Copy Name", item.name, "\u{f0ea}"));
            out.push(root.makeAction("copy-id", "Copy Command ID", item.id, "\u{f0ea}"));
            out.push(root.makeAction("pin", root.isPinned(item.id) ? "Unpin" : "Pin to Top", "Toggle pinned favorite", "\u{f08d}"));
        } else if (item.kind === "file") {
            out.push(root.makeAction("run", "Open", item.subtitle, "\u{f00c}"));
            out.push(root.makeAction("reveal", "Show in Strata", "Ctrl+Enter", "\u{f07b}"));
            out.push(root.makeAction("terminal", "Open Terminal Here", item.folder ? item.path : item.subtitle, "\u{f120}"));
            out.push(root.makeAction("copy-path", "Copy Path", item.path, "\u{f0ea}"));
            out.push(root.makeAction("copy-file", "Copy File", "Paste it into a file manager or chat", "\u{f0ea}"));
        } else if (item.kind === "calc") {
            out.push(root.makeAction("copy-calc", "Copy Result", item.value, "\u{f0ea}"));
            out.push(root.makeAction("copy-calc-both", "Copy Expression + Result", item.expression + " = " + item.value, "\u{f0ea}"));
        } else if (item.kind === "web") {
            out.push(root.makeAction("run", "Open in Browser", item.url, "\u{f0ac}"));
            out.push(root.makeAction("copy-url", "Copy URL", item.url, "\u{f0ea}"));
        } else if (item.kind === "clipboard") {
            out.push(root.makeAction("run", "Copy Entry", "Copy this clipboard entry", "\u{f0ea}"));
            out.push(root.makeAction("delete-clip", "Delete Entry", "Remove from clipboard history", "\u{f014}"));
        } else if (item.kind === "theme") {
            out.push(root.makeAction("run", "Apply Theme", item.name, "\u{f00c}"));
            if (item.theme && item.theme.wallpaperCount > 1)
                out.push(root.makeAction("next-wallpaper", "Next Wallpaper", "Cycle wallpaper for " + item.name, "\u{f03e}"));
            out.push(root.makeAction("copy-theme", "Copy Theme Name", item.theme ? item.theme.name : item.name, "\u{f0ea}"));
        } else if (item.kind === "emoji") {
            out.push(root.makeAction("run", "Copy Emoji", item.emoji, "\u{f0ea}"));
            out.push(root.makeAction("copy-name", "Copy Name", item.name, "\u{f0ea}"));
        }
        return out;
    }

    function openActions() {
        if (root.actionOpen || root.confirmItem)
            return;
        const item = root.results[root.selectedIndex()];
        if (!item || item.kind === "action")
            return;
        const actions = root.buildActions(item);
        if (actions.length === 0)
            return;
        root.actionTarget = item;
        root.actionItems = actions;
        root.savedQuery = root.query;
        root.actionOpen = true;
        root.query = "";
        input.text = "";
        list.currentIndex = 0;
        input.forceActiveFocus();
    }

    function closeActions() {
        if (!root.actionOpen)
            return;
        root.actionOpen = false;
        root.actionTarget = null;
        root.actionItems = [];
        root.query = root.savedQuery;
        input.text = root.savedQuery;
        list.currentIndex = 0;
        input.forceActiveFocus();
    }

    function selectedIndex() {
        const max = Math.max(0, root.results.length - 1);
        return Math.max(0, Math.min(max, list ? list.currentIndex : 0));
    }

    // ---- result building --------------------------------------------------
    readonly property var results: {
        const rev = root.revision;
        const q = root.query.trim();
        const ql = q.toLowerCase();

        if (root.actionOpen) {
            let list = root.actionItems;
            if (q.length > 0) {
                list = list.map(a => ({
                    item: a,
                    score: root.fuzzyScore(a.name + " " + (a.subtitle || ""), ql)
                })).filter(x => x.score > 0).sort((a, b) => b.score - a.score).map(x => x.item);
            }
            const header = "Actions · " + (root.actionTarget ? root.actionTarget.name : "");
            const out = list.map((a, i) => Object.assign({}, a, { section: header, showHeader: i === 0 }));
            return out;
        }

        if (root.mode === "clipboard") {
            const items = root.clipItems.map(line => {
                const tab = line.indexOf("\t");
                const id = tab >= 0 ? line.slice(0, tab) : line;
                const preview = tab >= 0 ? line.slice(tab + 1) : line;
                return { kind: "clipboard", id: "clip:" + id, line: line, name: preview || "(empty)", subtitle: "Clipboard", glyph: "\u{f0ea}", section: "Clipboard", showHeader: false };
            });
            const filtered = q.length === 0 ? items : items.filter(it => root.fuzzyScore(it.name, ql) > 0);
            return root.withHeaders(filtered.slice(0, 80));
        }

        if (root.mode === "themes") {
            const items = root.themes.map(t => ({
                kind: "theme", id: "theme:" + t.name, name: root.prettyName(t.name),
                subtitle: (t.active ? "Active · " : "") + (t.light ? "Light" : "Dark")
                    + (t.wallpaperCount > 1 ? " · " + t.wallpaperCount + " wallpapers" : ""),
                glyph: "\u{f043}", theme: t,
                section: "Themes", showHeader: false
            }));
            const filtered = q.length === 0 ? items : items.filter(it => root.fuzzyScore(it.name + " " + it.subtitle, ql) > 0);
            return root.withHeaders(filtered);
        }

        if (root.mode === "emoji") {
            const items = root.emojiList.map(e => ({
                kind: "emoji", id: "emoji:" + e[0], emoji: e[0], name: e[1],
                keywords: e[2], subtitle: e[2], glyph: e[0], section: "Emoji", showHeader: false
            }));
            const filtered = q.length === 0 ? items
                : items.filter(it => root.fuzzyScore(it.name + " " + it.keywords, ql) > 0)
                    .sort((a, b) => root.fuzzyScore(b.name + " " + b.keywords, ql) - root.fuzzyScore(a.name + " " + a.keywords, ql));
            return root.withHeaders(filtered.slice(0, 120));
        }

        if (root.mode === "files") {
            const list = root.nameHits.slice();
            list.sort((a, b) => (b.baseScore + root.frecency(b.id)) - (a.baseScore + root.frecency(a.id)));
            return root.withHeaders(list.slice(0, 100));
        }

        if (root.mode === "contents") {
            const list = root.contentHits.slice();
            list.sort((a, b) => (b.baseScore + root.frecency(b.id)) - (a.baseScore + root.frecency(a.id)));
            return root.withHeaders(list.map(x => Object.assign({}, x, { section: "Contents", showHeader: false })));
        }

        // ---- root "all" mode ---------------------------------------------
        if (ql.length === 0) {
            const list = [];
            const seen = {};
            const pinned = root.statsData.pinned || [];
            for (let i = 0; i < pinned.length; i++) {
                const found = root.allItems.find(x => x.id === pinned[i]);
                if (found && !seen[found.id]) {
                    list.push(Object.assign({}, found, { section: "Pinned", pinned: true }));
                    seen[found.id] = true;
                }
            }
            const suggestions = root.allItems
                .filter(x => x.kind === "app" && !seen[x.id] && root.frecency(x.id) > 0)
                .sort((a, b) => root.frecency(b.id) - root.frecency(a.id))
                .slice(0, 5);
            for (let i = 0; i < suggestions.length; i++) {
                list.push(Object.assign({}, suggestions[i], { section: "Suggestions" }));
                seen[suggestions[i].id] = true;
            }
            const commands = root.allItems.filter(x => x.kind === "command" && !seen[x.id]);
            for (let i = 0; i < commands.length; i++) {
                list.push(Object.assign({}, commands[i], { section: "Commands" }));
                seen[commands[i].id] = true;
            }
            const apps = root.allItems
                .filter(x => x.kind === "app" && !seen[x.id])
                .sort((a, b) => a.name.localeCompare(b.name))
                .slice(0, 80);
            for (let i = 0; i < apps.length; i++)
                list.push(Object.assign({}, apps[i], { section: "Applications", pinned: root.isPinned(apps[i].id) }));
            return root.withHeaders(list);
        }

        const list = [];
        if (root.calc)
            list.push(Object.assign({}, root.calc, { showHeader: true }));
        const matches = root.allItems
            .map(it => ({ item: it, score: root.scoreItem(it, ql) }))
            .filter(x => x.score > 0)
            .sort((a, b) => b.score - a.score || a.item.name.localeCompare(b.item.name))
            .slice(0, 80);
        // Files go below real app matches but above loose fuzzy ones.
        let found = ql.length >= 2 ? root.nameHits.slice() : [];
        if (found.length > 0) {
            found.sort((a, b) => (b.baseScore + root.frecency(b.id)) - (a.baseScore + root.frecency(a.id)));
            found = found.slice(0, 8);
        }
        const strong = found.length > 0 ? matches.filter(m => m.score >= 300).length : matches.length;
        const pushMatches = (from, to, section) => {
            for (let i = from; i < to; i++) {
                const it = matches[i].item;
                list.push(Object.assign({}, it, {
                    section: section, showHeader: i === from, score: matches[i].score,
                    pinned: root.isPinned(it.id)
                }));
            }
        };
        pushMatches(0, strong, "Results");
        for (let i = 0; i < found.length; i++)
            list.push(Object.assign(found[i], { showHeader: i === 0 }));
        pushMatches(strong, matches.length, "More Results");
        const enc = encodeURIComponent(q);
        list.push({
            kind: "web", id: "web:ddg", name: "Search DuckDuckGo for \"" + q + "\"",
            subtitle: "Web search", glyph: "\u{f002}", url: "https://duckduckgo.com/?q=" + enc,
            section: "Web Search", showHeader: true
        });
        list.push({
            kind: "web", id: "web:google", name: "Search Google for \"" + q + "\"",
            subtitle: "Web search", glyph: "\u{f002}", url: "https://www.google.com/search?q=" + enc,
            section: "Web Search", showHeader: false
        });
        return list;
    }

    readonly property var detailItem: root.actionOpen ? root.actionTarget
        : (root.results.length > 0 ? root.results[root.selectedIndex()] : null)

    readonly property string detailBody: {
        const it = root.detailItem;
        if (!it)
            return "";
        if (it.kind === "app") {
            const parts = [];
            if (it.app && it.app.genericName)
                parts.push(it.app.genericName);
            if (it.app && it.app.comment)
                parts.push(it.app.comment);
            if (it.app && it.app.execString)
                parts.push("Command: " + it.app.execString);
            return parts.join("\n\n");
        }
        if (it.kind === "command")
            return (it.subtitle || "") + (it.keywords ? "\n\nKeywords: " + it.keywords : "") + (it.confirmText ? "\n\nAsks for confirmation." : "");
        if (it.kind === "calc")
            return "Expression: " + it.expression + "\n\nEnter copies the result.";
        if (it.kind === "web")
            return it.url + "\n\nEnter opens it in your browser.";
        if (it.kind === "clipboard")
            return it.name + "\n\nEnter copies this entry. Ctrl+K for actions.";
        if (it.kind === "theme") {
            const t = it.theme;
            if (!t)
                return "";
            const tone = t.light ? "Light theme" : "Dark theme";
            const wp = t.wallpaperCount > 1 ? (t.wallpaperCount + " wallpapers (Ctrl+K to cycle)") : "1 wallpaper";
            return (t.active ? "Currently active · " : "") + tone + " · " + wp + "\n\nEnter applies this theme across the bar, lock screen, greeter, terminal, GTK and editors.";
        }
        if (it.kind === "emoji")
            return it.name + "\n\n" + it.keywords;
        if (it.kind === "file") {
            const match = it.content && it.snippet
                ? (it.line > 0 ? "Line " + it.line + ": " + it.snippet + "\n\n" : it.snippet + "\n\n")
                : "";
            return match + root.fileInfo;
        }
        return it.subtitle || "";
    }

    // ---- running things ---------------------------------------------------
    function copyText(text) {
        if (text === undefined || text === null || String(text).length === 0)
            return;
        Quickshell.execDetached(["wl-copy", "--", String(text)]);
    }

    function closeLauncher() {
        root.open = false;
        root.actionOpen = false;
        root.actionTarget = null;
        root.actionItems = [];
        root.confirmItem = null;
    }

    function closeAndReset() {
        root.closeLauncher();
        root.mode = "all";
        root.query = "";
        nameSearchDebounce.stop();
        contentSearchDebounce.stop();
        nameSearchProc.running = false;
        contentSearchProc.running = false;
        root._nameKey = "";
        root._contentKey = "";
        root.nameHits = [];
        root.contentHits = [];
    }

    function show(m) {
        root.mode = m;
        root.query = "";
        root.actionOpen = false;
        root.actionTarget = null;
        root.actionItems = [];
        root.confirmItem = null;
        root.notice = "";
        input.text = "";
        list.currentIndex = 0;
        if (m === "clipboard")
            clipList.running = true;
        Ui.resetPointer();
        Ui.closePopups("launcher");
        root.open = true;
        root.scheduleSearch();
        Qt.callLater(() => input.forceActiveFocus());
    }

    function runCommand(item, confirmed) {
        if (!item)
            return;
        if (item.confirm && !confirmed) {
            root.confirmItem = item;
            return;
        }
        if (item.action === "mode") {
            root.show(item.arg);
            return;
        }
        if (item.action === "detail") {
            root.closeLauncher();
            Ui.detail = item.detail;
            return;
        }
        if (item.action === "caffeine") {
            Ui.caffeine = !Ui.caffeine;
            root.notice = Ui.caffeine ? "Keep awake enabled" : "Keep awake disabled";
            noticeTimer.restart();
            root.closeLauncher();
            return;
        }
        if (item.action === "ipc") {
            Quickshell.execDetached(["qs", "-c", "main", "ipc", "call"].concat(item.ipc));
            root.closeAndReset();
            return;
        }
        if (item.action === "exec") {
            AppLaunch.run(item.exec);
            root.closeAndReset();
            return;
        }
    }

    function runItem(item) {
        if (!item)
            return;
        if (item.kind === "calc") {
            root.bump(item.id, root.query);
            root.copyText(item.value);
            root.closeAndReset();
        } else if (item.kind === "file") {
            root.bump(item.id, root.query);
            // gio, unlike xdg-open, opens terminal apps such as Neovim in a terminal.
            AppLaunch.run(["gio", "open", item.path]);
            root.closeAndReset();
        } else if (item.kind === "web") {
            AppLaunch.run(["xdg-open", item.url]);
            root.closeAndReset();
        } else if (item.kind === "app") {
            root.bump(item.id, root.query);
            AppLaunch.entry(item.app);
            root.closeAndReset();
        } else if (item.kind === "command") {
            root.bump(item.id, root.query);
            root.runCommand(item, false);
        } else if (item.kind === "clipboard") {
            root.copyClip(item);
            root.closeAndReset();
        } else if (item.kind === "theme") {
            root.bump(item.id, root.query);
            AppLaunch.run(["theme", item.theme.name]);
            root.closeAndReset();
        } else if (item.kind === "emoji") {
            root.bump(item.id, root.query);
            root.copyText(item.emoji);
            root.closeAndReset();
        }
    }

    function activate(i) {
        if (root.confirmItem || !root.open)
            return;
        const item = root.results[i];
        if (!item)
            return;
        if (root.actionOpen) {
            root.executeAction(item);
            return;
        }
        root.runItem(item);
    }

    function executeAction(action) {
        const t = root.actionTarget;
        if (!t || !action)
            return;
        const run = action.actionRun;
        if (run === "run") {
            root.closeActions();
            root.runItem(t);
        } else if (run === "copy-name") {
            root.copyText(t.name);
            root.closeAndReset();
        } else if (run === "copy-id") {
            root.copyText(t.id);
            root.closeAndReset();
        } else if (run === "copy-exec") {
            root.copyText(t.app ? (t.app.execString || t.app.command || t.id) : t.id);
            root.closeAndReset();
        } else if (run === "pin") {
            root.togglePin(t.id);
            root.closeActions();
        } else if (run === "copy-calc") {
            root.copyText(t.value);
            root.closeAndReset();
        } else if (run === "copy-calc-both") {
            root.copyText(t.expression + " = " + t.value);
            root.closeAndReset();
        } else if (run === "copy-url") {
            root.copyText(t.url);
            root.closeAndReset();
        } else if (run === "reveal") {
            root.revealFile(t);
        } else if (run === "terminal") {
            AppLaunch.run(["ghostty", "--working-directory=" + (t.folder ? t.path : t.path.replace(/\/[^/]*$/, ""))]);
            root.closeAndReset();
        } else if (run === "copy-path") {
            root.copyText(t.path);
            root.closeAndReset();
        } else if (run === "copy-file") {
            Quickshell.execDetached(["wl-copy", "--type", "text/uri-list", root.fileUri(t.path) + "\r\n"]);
            root.closeAndReset();
        } else if (run === "copy-theme") {
            root.copyText(t.theme ? t.theme.name : t.name);
            root.closeAndReset();
        } else if (run === "next-wallpaper") {
            AppLaunch.run(["theme", "--next-wallpaper", t.theme ? t.theme.name : ""]);
            root.closeAndReset();
        } else if (run === "delete-clip") {
            root.deleteClip(t);
            root.closeActions();
        }
    }

    function copySelected() {
        const item = root.results[root.selectedIndex()];
        if (!item)
            return;
        if (item.kind === "calc")
            root.copyText(item.value);
        else if (item.kind === "theme")
            root.copyText(item.theme ? item.theme.name : item.name);
        else if (item.kind === "emoji")
            root.copyText(item.emoji);
        else if (item.kind === "app")
            root.copyText(item.app ? (item.app.execString || item.name) : item.name);
        else if (item.kind === "clipboard")
            return;
        else if (item.kind === "web")
            root.copyText(item.url);
        else if (item.kind === "file")
            root.copyText(item.path);
        else
            root.copyText(item.id || item.name);
        root.notice = "Copied";
        noticeTimer.restart();
    }

    function togglePinSelected() {
        const item = root.results[root.selectedIndex()];
        if (item && item.id && (item.kind === "app" || item.kind === "command" || item.kind === "theme" || item.kind === "emoji"))
            root.togglePin(item.id);
    }

    function moveSelection(delta) {
        if (root.results.length === 0)
            return;
        let i = list.currentIndex + delta;
        i = Math.max(0, Math.min(root.results.length - 1, i));
        list.currentIndex = i;
        list.positionViewAtIndex(i, ListView.Contain);
    }

    function handleEnter() {
        // The window still gets keys while it fades out.
        if (!root.open)
            return;
        if (root.confirmItem) {
            const item = root.confirmItem;
            root.confirmItem = null;
            root.runCommand(item, true);
            return;
        }
        root.activate(root.selectedIndex());
    }

    function handleEscape() {
        if (root.confirmItem) {
            root.confirmItem = null;
            return;
        }
        if (root.actionOpen) {
            root.closeActions();
            return;
        }
        if (root.mode !== "all" && root.query.length === 0) {
            root.show("all");
            return;
        }
        root.closeAndReset();
    }

    IpcHandler {
        target: "launcher"
        function toggle(): void {
            root.open ? root.closeAndReset() : root.show("all");
        }
        function files(): void {
            root.open && root.mode === "files" ? root.closeAndReset() : root.show("files");
        }
        function contents(): void {
            root.open && root.mode === "contents" ? root.closeAndReset() : root.show("contents");
        }
        function clipboard(): void {
            root.open && root.mode === "clipboard" ? root.closeAndReset() : root.show("clipboard");
        }
        function themes(): void {
            root.open && root.mode === "themes" ? root.closeAndReset() : root.show("themes");
        }
        function emoji(): void {
            root.open && root.mode === "emoji" ? root.closeAndReset() : root.show("emoji");
        }
    }

    // ---- clipboard --------------------------------------------------------
    Process {
        id: clipList
        command: ["clipboard-ctl", "list"]
        stdout: StdioCollector {
            waitForEnd: true
            onStreamFinished: {
                let items = [];
                try {
                    const parsed = JSON.parse(String(text || "[]"));
                    if (Array.isArray(parsed)) {
                        items = parsed.map(entry =>
                            String(entry.id) + "\t" + String(entry.preview || ""));
                    }
                } catch (e) {
                    items = [];
                }
                root.clipItems = items;
            }
        }
    }

    Process {
        id: clipCopy
    }

    Process {
        id: clipDelete
        onExited: {
            clipList.running = true;
        }
    }

    Timer {
        id: clipDeleteRefresh
        interval: 350
        repeat: false
        onTriggered: clipList.running = true
    }

    function copyClip(item) {
        clipCopy.command = ["sh", "-c", "printf '%s' \"$1\" | cliphist decode | wl-copy", "sh", item.line];
        clipCopy.running = true;
    }

    function deleteClip(item) {
        clipDelete.command = ["sh", "-c", "printf '%s\\n' \"$1\" | cliphist delete", "sh", item.line];
        clipDelete.running = true;
        root.notice = "Entry deleted";
        noticeTimer.restart();
        clipDeleteRefresh.restart();
    }

    // ---- UI ---------------------------------------------------------------
    PanelWindow {
        id: win
        property real amount: root.open ? 1 : 0
        Behavior on amount {
            NumberAnimation { duration: 150; easing.type: Easing.OutCubic }
        }
        visible: root.open || amount > 0
        color: "transparent"
        anchors {
            top: true
            bottom: true
            left: true
            right: true
        }
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.namespace: "launcher"
        WlrLayershell.keyboardFocus: root.open ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

        onVisibleChanged: if (visible) {
            input.forceActiveFocus();
        }

        MouseArea {
            anchors.fill: parent
            onClicked: root.closeAndReset()
        }

        Rectangle {
            id: card
            width: 760
            height: 480
            anchors.centerIn: parent
            opacity: win.amount
            scale: 0.96 + 0.04 * win.amount
            radius: 8
            color: Theme.base00
            border.color: Theme.base0D
            border.width: 2

            MouseArea { anchors.fill: parent }

            Column {
                anchors.fill: parent
                anchors.margins: 14
                spacing: 10

                // ---- search bar -------------------------------------------
                Rectangle {
                    width: parent.width
                    height: 42
                    radius: 6
                    color: Theme.base01
                    border.width: 1
                    border.color: input.activeFocus ? Theme.base0D : Theme.base02

                    Text {
                        textFormat: Text.PlainText
                        id: searchGlyph
                        anchors.left: parent.left
                        anchors.leftMargin: 12
                        anchors.verticalCenter: parent.verticalCenter
                        text: root.actionOpen ? "\u{f013}" : "\u{f002}"
                        color: Theme.base0D
                        font.family: Theme.font
                        font.pixelSize: 15
                    }

                    TextInput {
                        id: input
                        anchors.left: searchGlyph.right
                        anchors.leftMargin: 10
                        anchors.right: modeBadge.left
                        anchors.rightMargin: 10
                        anchors.top: parent.top
                        anchors.bottom: parent.bottom
                        verticalAlignment: TextInput.AlignVCenter
                        color: Theme.base05
                        selectionColor: Theme.base02
                        font.family: Theme.font
                        font.pixelSize: 15
                        onTextChanged: {
                            if (root.query !== text)
                                root.query = text;
                            if (!root.confirmItem)
                                list.currentIndex = 0;
                        }
                        Keys.onEscapePressed: root.handleEscape()
                        // Ctrl+Enter falls through to onPressed below.
                        Keys.onReturnPressed: event => {
                            if (event.modifiers & Qt.ControlModifier)
                                event.accepted = false;
                            else
                                root.handleEnter();
                        }
                        Keys.onEnterPressed: root.handleEnter()
                        Keys.onUpPressed: {
                            if (list.currentIndex === 0 && input.text.length === 0 && !root.actionOpen && root.mode === "all"
                                && root.statsData.history && root.statsData.history.length > 0) {
                                input.text = root.statsData.history[0];
                            } else {
                                root.moveSelection(-1);
                            }
                        }
                        Keys.onDownPressed: root.moveSelection(1)
                        Keys.onPressed: event => {
                            const ctrl = event.modifiers & Qt.ControlModifier;
                            const shift = event.modifiers & Qt.ShiftModifier;
                            if (ctrl && (event.key === Qt.Key_Return || event.key === Qt.Key_Enter)) {
                                const item = root.results[root.selectedIndex()];
                                if (item && item.kind === "file")
                                    root.revealFile(item);
                                event.accepted = true;
                                return;
                            }
                            if (ctrl && event.key === Qt.Key_K) {
                                if (root.actionOpen)
                                    root.closeActions();
                                else
                                    root.openActions();
                                event.accepted = true;
                                return;
                            }
                            if (ctrl && shift && event.key === Qt.Key_F) {
                                root.togglePinSelected();
                                event.accepted = true;
                                return;
                            }
                            if (ctrl && shift && event.key === Qt.Key_C) {
                                root.copySelected();
                                event.accepted = true;
                                return;
                            }
                            if (ctrl && event.key === Qt.Key_N) {
                                root.moveSelection(1);
                                event.accepted = true;
                                return;
                            }
                            if (ctrl && event.key === Qt.Key_P) {
                                root.moveSelection(-1);
                                event.accepted = true;
                                return;
                            }
                            if (ctrl && event.key >= Qt.Key_1 && event.key <= Qt.Key_9) {
                                const idx = event.key - Qt.Key_1;
                                if (idx < root.results.length)
                                    root.activate(idx);
                                event.accepted = true;
                                return;
                            }
                            if (event.key === Qt.Key_PageDown) {
                                root.moveSelection(8);
                                event.accepted = true;
                                return;
                            }
                            if (event.key === Qt.Key_PageUp) {
                                root.moveSelection(-8);
                                event.accepted = true;
                                return;
                            }
                        }
                    }

                    Text {
                        textFormat: Text.PlainText
                        anchors.left: searchGlyph.right
                        anchors.leftMargin: 10
                        anchors.verticalCenter: parent.verticalCenter
                        visible: input.text.length === 0
                        color: Theme.base03
                        font.family: Theme.font
                        font.pixelSize: 15
                        text: root.actionOpen ? "Search actions…"
                            : root.mode === "files" ? "Search files…"
                            : root.mode === "contents" ? "Search file contents…"
                            : root.mode === "clipboard" ? "Search clipboard…"
                            : root.mode === "themes" ? "Switch theme…"
                            : root.mode === "emoji" ? "Search emoji…"
                            : "Search apps, files, commands, math, web…"
                    }

                    Rectangle {
                        id: modeBadge
                        anchors.right: parent.right
                        anchors.rightMargin: 10
                        anchors.verticalCenter: parent.verticalCenter
                        width: badgeText.implicitWidth + 18
                        height: 24
                        radius: 12
                        color: Theme.base02

                        Text {
                            textFormat: Text.PlainText
                            id: badgeText
                            anchors.centerIn: parent
                            text: root.actionOpen ? "Actions"
                                : root.mode === "all" ? "All"
                                : root.mode === "files" ? "Files"
                                : root.mode === "contents" ? "Contents"
                                : root.mode === "clipboard" ? "Clipboard"
                                : root.mode === "themes" ? "Themes" : "Emoji"
                            color: Theme.base05
                            font.family: Theme.font
                            font.pixelSize: 10
                            font.bold: true
                        }
                    }
                }

                // ---- body: results + detail pane --------------------------
                Row {
                    width: parent.width
                    height: parent.height - 42 - 20 - 20
                    spacing: 10

                    Text {
                        visible: root.results.length === 0
                        width: parent.width
                        height: parent.height
                        horizontalAlignment: Text.AlignHCenter
                        verticalAlignment: Text.AlignVCenter
                        wrapMode: Text.WordWrap
                        color: Theme.base04
                        font.family: Theme.font
                        font.pixelSize: 13
                        text: root.mode === "clipboard" && clipList.running ? "Loading…"
                            : (root.mode === "files" || root.mode === "contents") && root.searchBroken
                                ? "File search is not running.\nStart it with: systemctl --user restart fileindex"
                            : root.query.trim() !== "" ? "No results for “" + root.query.trim() + "”"
                            : root.mode === "files" ? "Type to find files and folders by name"
                            : root.mode === "contents" ? "Type to search inside your files"
                            : root.mode === "clipboard" ? "Clipboard history is empty"
                            : "Nothing here"
                        textFormat: Text.PlainText
                    }

                    ListView {
                        id: list
                        visible: root.results.length > 0
                        width: parent.width - 270
                        height: parent.height
                        clip: true
                        model: root.results
                        highlightMoveDuration: 0
                        boundsBehavior: Flickable.StopAtBounds
                        onCountChanged: {
                            if (currentIndex >= count)
                                currentIndex = Math.max(0, count - 1);
                        }

                        delegate: Item {
                            id: resultDelegate
                            required property var modelData
                            required property int index
                            readonly property bool current: ListView.isCurrentItem
                            width: ListView.view.width
                            height: (modelData.showHeader ? 24 : 0) + 40

                            Text {
                                textFormat: Text.PlainText
                                visible: resultDelegate.modelData.showHeader
                                anchors.left: parent.left
                                anchors.leftMargin: 10
                                anchors.top: parent.top
                                height: 24
                                verticalAlignment: Text.AlignBottom
                                text: resultDelegate.modelData.section
                                color: Theme.base04
                                font.family: Theme.font
                                font.pixelSize: 10
                                font.bold: true
                                font.letterSpacing: 1
                            }

                            Rectangle {
                                id: rowCard
                                y: resultDelegate.modelData.showHeader ? 24 : 0
                                width: parent.width
                                height: 40
                                radius: 6
                                color: resultDelegate.current ? Theme.base02
                                    : rowMouse.containsMouse ? Theme.base01 : "transparent"

                                Item {
                                    anchors.fill: parent
                                    anchors.leftMargin: 10
                                    anchors.rightMargin: 10

                                    Image {
                                        visible: resultDelegate.modelData.kind === "app"
                                        anchors.left: parent.left
                                        anchors.verticalCenter: parent.verticalCenter
                                        width: 22
                                        height: 22
                                        sourceSize.width: 22
                                        sourceSize.height: 22
                                        source: resultDelegate.modelData.kind === "app"
                                            ? Quickshell.iconPath(resultDelegate.modelData.icon || "", "application-x-executable") : ""
                                    }

                                    Text {
                                        textFormat: Text.PlainText
                                        id: rowGlyph
                                        visible: resultDelegate.modelData.kind !== "app"
                                        anchors.left: parent.left
                                        anchors.verticalCenter: parent.verticalCenter
                                        width: 22
                                        horizontalAlignment: Text.AlignHCenter
                                        text: resultDelegate.modelData.kind === "emoji"
                                            ? resultDelegate.modelData.emoji
                                            : (resultDelegate.modelData.glyph || "\u{f054}")
                                        color: resultDelegate.current ? Theme.base0D : Theme.base05
                                        font.family: Theme.font
                                        font.pixelSize: resultDelegate.modelData.kind === "emoji" ? 17 : 15
                                    }

                                    Column {
                                        anchors.left: parent.left
                                        anchors.leftMargin: 32
                                        anchors.right: rowRight.left
                                        anchors.rightMargin: 8
                                        anchors.verticalCenter: parent.verticalCenter
                                        spacing: 1

                                        Text {
                                            textFormat: Text.PlainText
                                            width: parent.width
                                            elide: Text.ElideRight
                                            text: resultDelegate.modelData.name
                                            color: resultDelegate.current ? Theme.base0D : Theme.base05
                                            font.family: Theme.font
                                            font.pixelSize: 13
                                            font.bold: resultDelegate.current
                                        }
                                        Text {
                                            textFormat: Text.PlainText
                                            visible: text.length > 0
                                            width: parent.width
                                            elide: Text.ElideRight
                                            text: resultDelegate.modelData.subtitle || ""
                                            color: Theme.base03
                                            font.family: Theme.font
                                            font.pixelSize: 10
                                        }
                                    }

                                    Row {
                                        id: rowRight
                                        anchors.right: parent.right
                                        anchors.verticalCenter: parent.verticalCenter
                                        spacing: 6

                                        Text {
                                            anchors.verticalCenter: parent.verticalCenter
                                            visible: resultDelegate.modelData.pinned === true
                                            text: "\u{f08d}"
                                            color: Theme.base0A
                                            font.family: Theme.font
                                            font.pixelSize: 10
                                        }
                                        Text {
                                            anchors.verticalCenter: parent.verticalCenter
                                            visible: root.isPinned(resultDelegate.modelData.id)
                                                && resultDelegate.modelData.pinned !== true
                                            text: "\u{f08d}"
                                            color: Theme.base0A
                                            font.family: Theme.font
                                            font.pixelSize: 10
                                        }
                                        Text {
                                            textFormat: Text.PlainText
                                            anchors.verticalCenter: parent.verticalCenter
                                            text: { const k = resultDelegate.modelData.kind; return k === "app" ? "App" : k === "command" ? "Command" : k === "calc" ? "Calc" : k === "web" ? "Web" : k === "clipboard" ? "Clip" : k === "theme" ? "Theme" : k === "emoji" ? "Emoji" : k === "action" ? "Action" : k === "file" ? (resultDelegate.modelData.content ? "Content" : resultDelegate.modelData.folder ? "Folder" : "File") : ""; }
                                            color: Theme.base03
                                            font.family: Theme.font
                                            font.pixelSize: 9
                                        }
                                    }
                                }
                            }

                            MouseArea {
                                id: rowMouse
                                x: rowCard.x
                                y: rowCard.y
                                width: rowCard.width
                                height: rowCard.height
                                hoverEnabled: true
                                onPositionChanged: mouse => {
                                    if (Ui.pointerMoved(rowMouse, mouse))
                                        list.currentIndex = resultDelegate.index;
                                }
                                onClicked: root.activate(resultDelegate.index)
                            }
                        }
                    }

                    // ---- detail pane --------------------------------------
                    Rectangle {
                        visible: root.results.length > 0
                        width: 260
                        height: parent.height
                        radius: 6
                        color: Theme.base01
                        border.width: 1
                        border.color: Theme.base02

                        Column {
                            anchors.fill: parent
                            anchors.margins: 14
                            spacing: 10

                            Row {
                                width: parent.width
                                spacing: 12

                                Image {
                                    visible: root.detailItem !== null && root.detailItem.kind === "app"
                                    width: 42
                                    height: 42
                                    sourceSize.width: 42
                                    sourceSize.height: 42
                                    source: root.detailItem !== null && root.detailItem.kind === "app"
                                        ? Quickshell.iconPath(root.detailItem.icon || "", "application-x-executable") : ""
                                }

                                Text {
                                    textFormat: Text.PlainText
                                    visible: root.detailItem !== null && root.detailItem.kind !== "app"
                                    width: 46
                                    horizontalAlignment: Text.AlignHCenter
                                    text: root.detailItem === null ? "" : root.detailItem.kind === "emoji" ? root.detailItem.emoji : (root.detailItem.glyph || "\u{f054}")
                                    color: Theme.base0D
                                    font.family: Theme.font
                                    font.pixelSize: root.detailItem !== null && root.detailItem.kind === "emoji" ? 32 : 28
                                }

                                Column {
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: parent.width - 60
                                    spacing: 2

                                    Text {
                                        textFormat: Text.PlainText
                                        width: parent.width
                                        elide: Text.ElideRight
                                        text: root.detailItem ? root.detailItem.name : ""
                                        color: Theme.base05
                                        font.family: Theme.font
                                        font.pixelSize: 15
                                        font.bold: true
                                    }
                                    Text {
                                        textFormat: Text.PlainText
                                        visible: text.length > 0
                                        width: parent.width
                                        elide: Text.ElideRight
                                        text: root.detailItem ? (root.detailItem.subtitle || "") : ""
                                        color: Theme.base04
                                        font.family: Theme.font
                                        font.pixelSize: 11
                                    }
                                    Text {
                                        visible: root.detailItem !== null && root.isPinned(root.detailItem.id)
                                        text: "\u{f08d}  Pinned"
                                        color: Theme.base0A
                                        font.family: Theme.font
                                        font.pixelSize: 10
                                    }
                                }
                            }

                            Rectangle {
                                width: parent.width
                                height: 1
                                color: Theme.base02
                            }

                            Text {
                                textFormat: Text.PlainText
                                visible: root.detailItem !== null && root.detailItem.kind === "calc"
                                width: parent.width
                                wrapMode: Text.Wrap
                                text: root.detailItem !== null && root.detailItem.kind === "calc" ? root.detailItem.name : ""
                                color: Theme.base0D
                                font.family: Theme.font
                                font.pixelSize: 28
                                font.bold: true
                            }

                            Text {
                                textFormat: Text.PlainText
                                visible: root.detailItem !== null && root.detailItem.kind === "emoji"
                                anchors.horizontalCenter: parent.horizontalCenter
                                text: root.detailItem !== null && root.detailItem.kind === "emoji" ? root.detailItem.emoji : ""
                                font.pixelSize: 72
                            }

                            Image {
                                visible: root.previewPath !== "" && status === Image.Ready
                                width: parent.width
                                height: 150
                                fillMode: Image.PreserveAspectFit
                                asynchronous: true
                                sourceSize.width: 480
                                source: /\.(png|jpe?g|gif|webp|svg|bmp)$/i.test(root.previewPath) ? root.fileUri(root.previewPath) : ""
                            }

                            // Rich theme preview: wallpaper thumbnail, mini desktop card and swatches.
                            Column {
                                id: themePreview
                                visible: root.detailItem !== null && root.detailItem.kind === "theme"
                                width: parent.width
                                spacing: 10
                                readonly property var themeObj: root.detailItem && root.detailItem.theme ? root.detailItem.theme : null

                                // Wallpaper + mini bar / window mock rendered in the theme's palette.
                                Rectangle {
                                    width: parent.width
                                    height: Math.round(width * 0.58)
                                    radius: 8
                                    clip: true
                                    color: themePreview.themeObj ? "#" + themePreview.themeObj.colors.base00 : Theme.base01
                                    border.width: 1
                                    border.color: themePreview.themeObj ? "#" + themePreview.themeObj.colors.base0D : Theme.base02

                                    Image {
                                        anchors.fill: parent
                                        fillMode: Image.PreserveAspectCrop
                                        asynchronous: true
                                        sourceSize.width: 480
                                        source: themePreview.themeObj && themePreview.themeObj.wallpaper
                                            ? "file://" + themePreview.themeObj.wallpaper : ""
                                    }

                                    // Mini top bar strip.
                                    Rectangle {
                                        anchors.top: parent.top
                                        anchors.left: parent.left
                                        anchors.right: parent.right
                                        height: 16
                                        color: themePreview.themeObj
                                            ? Qt.alpha("#" + themePreview.themeObj.colors.base00, 0.78)
                                            : Theme.base00

                                        Row {
                                            anchors.left: parent.left
                                            anchors.leftMargin: 6
                                            anchors.verticalCenter: parent.verticalCenter
                                            spacing: 4

                                            Rectangle {
                                                width: 12
                                                height: 8
                                                radius: 2
                                                color: themePreview.themeObj
                                                    ? "#" + themePreview.themeObj.colors.base0D : Theme.base0D
                                            }
                                            Rectangle {
                                                width: 8
                                                height: 8
                                                radius: 2
                                                color: themePreview.themeObj
                                                    ? "#" + themePreview.themeObj.colors.base02 : Theme.base02
                                            }
                                        }
                                    }

                                    // Mini floating window card.
                                    Rectangle {
                                        anchors.centerIn: parent
                                        anchors.verticalCenterOffset: 8
                                        width: parent.width * 0.68
                                        height: parent.height * 0.56
                                        radius: 6
                                        color: themePreview.themeObj
                                            ? Qt.alpha("#" + themePreview.themeObj.colors.base00, 0.90)
                                            : Theme.base00
                                        border.width: 1.5
                                        border.color: themePreview.themeObj
                                            ? "#" + themePreview.themeObj.colors.base0D : Theme.base0D

                                        Column {
                                            anchors.fill: parent
                                            anchors.margins: 8
                                            spacing: 5

                                            Rectangle {
                                                width: parent.width * 0.55
                                                height: 6
                                                radius: 3
                                                color: themePreview.themeObj
                                                    ? "#" + themePreview.themeObj.colors.base0D : Theme.base0D
                                            }
                                            Rectangle {
                                                width: parent.width * 0.88
                                                height: 5
                                                radius: 2
                                                color: themePreview.themeObj
                                                    ? "#" + themePreview.themeObj.colors.base05 : Theme.base05
                                                opacity: 0.85
                                            }
                                            Rectangle {
                                                width: parent.width * 0.65
                                                height: 5
                                                radius: 2
                                                color: themePreview.themeObj
                                                    ? "#" + themePreview.themeObj.colors.base0B : Theme.base0B
                                            }
                                            Rectangle {
                                                width: parent.width * 0.48
                                                height: 5
                                                radius: 2
                                                color: themePreview.themeObj
                                                    ? "#" + themePreview.themeObj.colors.base0E : Theme.base0E
                                            }
                                        }
                                    }
                                }

                                // 8-colour palette strip.
                                Row {
                                    spacing: 5
                                    Repeater {
                                        model: themePreview.themeObj
                                            ? ["base00", "base01", "base05", "base08", "base0A", "base0B", "base0D", "base0E"] : []
                                        Rectangle {
                                            required property string modelData
                                            width: 24
                                            height: 24
                                            radius: 5
                                            color: themePreview.themeObj ? "#" + themePreview.themeObj.colors[modelData] : Theme.base02
                                            border.width: 1
                                            border.color: Theme.base03
                                        }
                                    }
                                }
                            }

                            Text {
                                width: parent.width
                                wrapMode: Text.Wrap
                                textFormat: Text.PlainText
                                maximumLineCount: 18
                                elide: Text.ElideRight
                                text: root.detailBody
                                color: Theme.base04
                                font.family: Theme.font
                                font.pixelSize: 11
                                lineHeight: 1.25
                            }
                        }
                    }
                }

                // ---- footer -----------------------------------------------
                Item {
                    width: parent.width
                    height: 20

                    Text {
                        textFormat: Text.PlainText
                        anchors.left: parent.left
                        anchors.verticalCenter: parent.verticalCenter
                        width: parent.width - 90
                        elide: Text.ElideRight
                        text: root.notice.length > 0 ? root.notice
                            : root.confirmItem !== null ? "Enter confirms · Esc cancels"
                            : root.actionOpen ? "↑↓ Actions · Enter Run · Esc Back"
                            : root.previewPath !== "" ? "Enter Open · Ctrl+Enter Show in Strata · Ctrl+K Actions · Esc Close"
                            : "↑↓ Navigate · Enter Run · Ctrl+K Actions · Ctrl+Shift+F Pin · Esc Close"
                        color: root.notice.length > 0 ? Theme.base0B : Theme.base03
                        font.family: Theme.font
                        font.pixelSize: 10
                        font.bold: root.notice.length > 0
                    }

                    Text {
                        textFormat: Text.PlainText
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        text: root.results.length + (root.results.length === 1 ? " result" : " results")
                        color: Theme.base03
                        font.family: Theme.font
                        font.pixelSize: 10
                    }
                }
            }

            // ---- confirmation overlay ------------------------------------
            Rectangle {
                visible: root.confirmItem !== null
                anchors.fill: parent
                radius: 8
                color: Qt.rgba(0, 0, 0, 0.55)

                // Clicks beside the question cancel it; they must never reach
                // the result underneath.
                MouseArea {
                    anchors.fill: parent
                    hoverEnabled: true
                    acceptedButtons: Qt.AllButtons
                    onClicked: root.confirmItem = null
                }

                Rectangle {
                    anchors.centerIn: parent
                    width: 380
                    height: confirmColumn.implicitHeight + 32

                    MouseArea {
                        anchors.fill: parent
                    }

                    radius: 8
                    color: Theme.base00
                    border.width: 2
                    border.color: Theme.base08

                    Column {
                        id: confirmColumn
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.top: parent.top
                        anchors.margins: 16
                        spacing: 12

                        Text {
                            textFormat: Text.PlainText
                            width: parent.width
                            horizontalAlignment: Text.AlignHCenter
                            text: root.confirmItem ? (root.confirmItem.confirmText || ("Run " + root.confirmItem.name + "?")) : ""
                            color: Theme.base05
                            font.family: Theme.font
                            font.pixelSize: 14
                            font.bold: true
                            wrapMode: Text.Wrap
                        }

                        Row {
                            anchors.horizontalCenter: parent.horizontalCenter
                            spacing: 10

                            Rectangle {
                                width: 96
                                height: 30
                                radius: 5
                                color: cancelConfirmArea.containsMouse ? Theme.base02 : Theme.base01
                                border.width: 1
                                border.color: Theme.base02

                                Text {
                                    anchors.centerIn: parent
                                    text: "Cancel"
                                    color: Theme.base05
                                    font.family: Theme.font
                                    font.pixelSize: 12
                                }
                                MouseArea {
                                    id: cancelConfirmArea
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    onClicked: root.confirmItem = null
                                }
                            }
                            Rectangle {
                                width: 96
                                height: 30
                                radius: 5
                                color: confirmArea.containsMouse ? Theme.base02 : Theme.base08

                                Text {
                                    anchors.centerIn: parent
                                    text: "Confirm"
                                    color: confirmArea.containsMouse ? Theme.base08 : Theme.base00
                                    font.family: Theme.font
                                    font.pixelSize: 12
                                    font.bold: true
                                }
                                MouseArea {
                                    id: confirmArea
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    onClicked: {
                                        const item = root.confirmItem;
                                        root.confirmItem = null;
                                        if (item)
                                            root.runCommand(item, true);
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
