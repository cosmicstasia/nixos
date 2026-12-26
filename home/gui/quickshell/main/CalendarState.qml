// Shared Google Calendar state backed by `gcalcli`.
// Loads events for the currently visible date range on demand and every
// 10 minutes once authenticated (`gcalcli init`).
pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: root

    property bool configured: false
    property bool loading: false
    property bool adding: false
    property string error: ""
    property string actionStatus: ""
    property string lastSync: ""
    property var eventsByDay: ({})

    property string _rangeStart: ""
    property string _rangeEnd: ""
    property bool _pendingFetch: false
    property string _nextStart: ""
    property string _nextEnd: ""

    function dateKey(d) {
        const y = d.getFullYear();
        const m = String(d.getMonth() + 1).padStart(2, "0");
        const day = String(d.getDate()).padStart(2, "0");
        return y + "-" + m + "-" + day;
    }

    function parseKey(s) {
        const parts = String(s || "").split("-");
        if (parts.length !== 3)
            return null;
        return new Date(parseInt(parts[0], 10), parseInt(parts[1], 10) - 1, parseInt(parts[2], 10));
    }

    function formatTime12(hhmm) {
        const parts = String(hhmm || "").split(":");
        if (parts.length < 2)
            return "";
        const h24 = parseInt(parts[0], 10);
        const min = String(parts[1]).padStart(2, "0");
        if (isNaN(h24))
            return "";
        const suffix = h24 >= 12 ? "PM" : "AM";
        const h12 = h24 % 12 === 0 ? 12 : h24 % 12;
        return h12 + ":" + min + " " + suffix;
    }

    function eventTimeLabel(ev) {
        if (!ev || ev.allDay)
            return "All day";
        const s = formatTime12(ev.startTime);
        const e = formatTime12(ev.endTime);
        if (s && e && s !== e)
            return s + " – " + e;
        return s || "All day";
    }

    function eventsForDate(d) {
        const list = root.eventsByDay[root.dateKey(d)];
        return Array.isArray(list) ? list : [];
    }

    function eventCountForDate(d) {
        return root.eventsForDate(d).length;
    }

    function parseTsv(raw) {
        const lines = String(raw || "").split(/\r?\n/).filter(l => l.length > 0);
        const map = {};
        if (lines.length < 2)
            return map;
        const headers = lines[0].split("\t");
        const idx = {};
        for (let i = 0; i < headers.length; i++)
            idx[headers[i].trim()] = i;

        function field(cols, name) {
            const i = idx[name];
            return (i !== undefined && i < cols.length) ? cols[i].trim() : "";
        }

        for (let r = 1; r < lines.length; r++) {
            const cols = lines[r].split("\t");
            const startDateStr = field(cols, "start_date");
            if (!startDateStr)
                continue;
            const endDateStr = field(cols, "end_date") || startDateStr;
            const startTime = field(cols, "start_time");
            const endTime = field(cols, "end_time");
            const allDay = startTime === "";
            const confUri = field(cols, "conference_uri");
            const hangout = field(cols, "hangout_link");
            const htmlLink = field(cols, "html_link");
            const ev = {
                startDate: startDateStr,
                endDate: endDateStr,
                startTime: startTime,
                endTime: endTime,
                allDay: allDay,
                title: field(cols, "title").replace(/\\n/g, " ") || "(No title)",
                location: field(cols, "location").replace(/\\n/g, ", "),
                calendar: field(cols, "calendar"),
                joinUrl: confUri || hangout,
                url: htmlLink,
                sortKey: allDay ? "00:00" : startTime
            };

            const sd = parseKey(startDateStr);
            const ed = parseKey(endDateStr) || sd;
            if (!sd)
                continue;
            // Google Calendar all-day end_date is exclusive.
            const last = new Date(ed.getFullYear(), ed.getMonth(), ed.getDate());
            // So is a timed event's when it ends at midnight.
            if ((allDay || endTime === "00:00") && last > sd)
                last.setDate(last.getDate() - 1);
            // Long events start at the first day asked for, not at their own
            // beginning, which can be months back.
            const from = parseKey(root._rangeStart);
            const first = from && from > sd ? from : sd;
            const cur = new Date(first.getFullYear(), first.getMonth(), first.getDate());
            let span = 0;
            while (cur <= last && span < 62) {
                const k = dateKey(cur);
                if (!map[k])
                    map[k] = [];
                map[k].push(ev);
                cur.setDate(cur.getDate() + 1);
                span += 1;
            }
        }

        for (const k in map) {
            map[k].sort((a, b) => {
                if (a.allDay !== b.allDay)
                    return a.allDay ? -1 : 1;
                return a.sortKey.localeCompare(b.sortKey) || a.title.localeCompare(b.title);
            });
        }
        return map;
    }

    function checkAuthAndFetch(startKey, endKey, force) {
        if (startKey && endKey) {
            root._rangeStart = startKey;
            root._rangeEnd = endKey;
        }
        if (authCheck.running || fetchProc.running) {
            if (force) {
                root._pendingFetch = true;
                root._nextStart = root._rangeStart;
                root._nextEnd = root._rangeEnd;
            }
            return;
        }
        root._pendingFetch = false;
        authCheck.command = [
            "sh", "-c",
            "test -s \"${XDG_DATA_HOME:-$HOME/.local/share}/gcalcli/oauth\" || test -s \"${XDG_CONFIG_HOME:-$HOME/.config}/gcalcli/oauth\""
        ];
        authCheck.running = true;
    }

    function startFetch() {
        if (!root.configured || !root._rangeStart || !root._rangeEnd || fetchProc.running)
            return;
        root.loading = true;
        root.error = "";
        fetchProc.command = [
            "gcalcli", "--nocolor", "agenda",
            "--tsv", "--nodeclined",
            "--details", "time",
            "--details", "url",
            "--details", "conference",
            "--details", "title",
            "--details", "location",
            "--details", "calendar",
            root._rangeStart,
            root._rangeEnd
        ];
        fetchProc.running = true;
    }

    function refresh(startDate, endDate) {
        if (startDate && endDate)
            root.checkAuthAndFetch(dateKey(startDate), dateKey(endDate), true);
        else
            root.checkAuthAndFetch(root._rangeStart, root._rangeEnd, true);
    }

    function connectGoogleCalendar() {
        AppLaunch.run([
            "ghostty", "-e", "bash", "-lc",
            "echo '=== Connect Google Calendar ==='; echo; gcalcli init; echo; echo 'Done! Press Enter to close.'; read -r _"
        ]);
    }

    signal added()

    function quickAdd(text) {
        const cleaned = String(text || "").trim();
        if (!cleaned || addProc.running || !root.configured)
            return;
        root.adding = true;
        root.actionStatus = "Adding event…";
        root.error = "";
        // With several calendars gcalcli asks which one; the first it offers is
        // the account's own.
        addProc.command = ["sh", "-c", "printf '0\\n' | gcalcli --nocolor quick -- \"$1\"", "sh", cleaned];
        addProc.running = true;
    }

    Timer {
        id: statusTimer
        interval: 2600
        repeat: false
        onTriggered: root.actionStatus = ""
    }

    Timer {
        interval: 600000
        repeat: true
        running: root.configured
        onTriggered: root.refresh()
    }

    Process {
        id: authCheck
        command: []
        onExited: code => {
            root.configured = code === 0;
            if (!root.configured) {
                root.loading = false;
                root.error = "";
                root.eventsByDay = ({});
                return;
            }
            root.startFetch();
        }
    }

    Process {
        id: fetchProc
        command: []
        stdout: StdioCollector {
            id: fetchOut
            waitForEnd: true
        }
        stderr: StdioCollector {
            id: fetchErr
            waitForEnd: true
        }
        onExited: code => {
            root.loading = false;
            if (code === 0) {
                root.eventsByDay = root.parseTsv(fetchOut.text);
                root.error = "";
                root.lastSync = Qt.formatDateTime(new Date(), "h:mm AP");
            } else {
                const msg = String(fetchErr.text || "").trim().split(/\r?\n/).filter(l => l.trim().length > 0);
                root.error = msg.length > 0 ? msg[msg.length - 1].slice(0, 140) : "Could not sync Google Calendar";
            }
            if (root._pendingFetch) {
                root._pendingFetch = false;
                root.checkAuthAndFetch(root._nextStart, root._nextEnd, false);
            }
        }
    }

    Process {
        id: addProc
        command: []
        stderr: StdioCollector {
            id: addErr
            waitForEnd: true
        }
        onExited: code => {
            root.adding = false;
            if (code === 0) {
                root.added();
                root.actionStatus = "Event added";
                statusTimer.restart();
                root.refresh();
            } else {
                const msg = String(addErr.text || "").trim().split(/\r?\n/).filter(l => l.trim().length > 0);
                root.actionStatus = "";
                root.error = msg.length > 0 ? msg[msg.length - 1].slice(0, 140) : "Could not add event";
            }
        }
    }
}
