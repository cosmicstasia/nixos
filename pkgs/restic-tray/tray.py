#!/usr/bin/env python3
"""Tray indicator for the Restic backup service.

Shows backup progress from the systemd journal (restic --json), lets you run a
backup now, mount snapshots for restoring files, and unmount them.
"""
import json
import os
import subprocess
import threading
import time

import gi

gi.require_version("Gtk", "3.0")
gi.require_version("AppIndicator3", "0.1")
from gi.repository import AppIndicator3, GLib, Gtk

SERVICE = "restic-backups-daily.service"
MOUNT_UNIT = "restic-mount.service"
MOUNT_PATH = "/run/restic-mount/snapshots"
CTL = "/run/current-system/sw/bin/restic-backup-ctl"
SUDO = "/run/wrappers/bin/sudo"

state = {
    "percent": None,
    "files_done": None,
    "total_files": None,
    "bytes_done": None,
    "total_bytes": None,
    "summary": None,
    "summary_seen": False,
}


def run(cmd, timeout=5):
    try:
        return subprocess.run(cmd, capture_output=True, text=True, timeout=timeout)
    except Exception:
        return None


def handle_journal_line(line):
    line = line.strip()
    if not line.startswith("{"):
        return
    try:
        msg = json.loads(line)
    except Exception:
        return
    kind = msg.get("message_type")
    if kind == "status":
        state["summary_seen"] = False
        state["percent"] = msg.get("percent_done")
        state["files_done"] = msg.get("files_done")
        state["total_files"] = msg.get("total_files")
        state["bytes_done"] = msg.get("bytes_done")
        state["total_bytes"] = msg.get("total_bytes")
    elif kind == "summary":
        state["summary"] = msg
        state["summary_seen"] = True


def journal_thread():
    initial = run(["journalctl", "-u", SERVICE, "-n", "500", "--no-pager", "-o", "cat"], timeout=10)
    if initial:
        for line in initial.stdout.splitlines():
            handle_journal_line(line)
    try:
        proc = subprocess.Popen(
            ["journalctl", "-u", SERVICE, "-f", "-n", "0", "--no-pager", "-o", "cat"],
            stdout=subprocess.PIPE,
            stderr=subprocess.DEVNULL,
            text=True,
            bufsize=1,
        )
    except Exception:
        return
    for line in proc.stdout:
        if state.get("summary_seen") and '"status"' not in line:
            # A new run started once another line appears after a summary?
            pass
        handle_journal_line(line)


def human_bytes(n):
    if n is None:
        return "?"
    n = float(n)
    for unit in ("B", "KiB", "MiB", "GiB", "TiB"):
        if n < 1024 or unit == "TiB":
            return f"{n:.0f} {unit}" if unit == "B" else f"{n:.1f} {unit}"
        n /= 1024
    return str(n)


def service_state():
    res = run(
        [
            "systemctl",
            "show",
            SERVICE,
            "-p",
            "ActiveState",
            "-p",
            "SubState",
            "-p",
            "Result",
        ]
    )
    if not res or res.returncode != 0:
        return "unknown", "unknown", "unknown"
    props = {}
    for line in res.stdout.splitlines():
        if "=" in line:
            k, v = line.split("=", 1)
            props[k] = v
    return props.get("ActiveState", "unknown"), props.get("SubState", "unknown"), props.get("Result", "unknown")


def mount_active():
    res = run(["systemctl", "is-active", "--quiet", MOUNT_UNIT])
    return bool(res and res.returncode == 0)


class Tray:
    def __init__(self):
        self.indicator = AppIndicator3.Indicator.new(
            "restic-backup",
            "drive-harddisk-symbolic",
            AppIndicator3.IndicatorCategory.APPLICATION_STATUS,
        )
        self.indicator.set_status(AppIndicator3.IndicatorStatus.ACTIVE)
        self.indicator.set_title("Restic backup")

        self.menu = Gtk.Menu()
        self.status_item = Gtk.MenuItem(label="Restic backup: loading…")
        self.status_item.set_sensitive(False)
        self.menu.append(self.status_item)

        self.menu.append(Gtk.SeparatorMenuItem())

        self.backup_item = Gtk.MenuItem(label="Back up now")
        self.backup_item.connect("activate", self.on_backup)
        self.menu.append(self.backup_item)

        self.restore_item = Gtk.MenuItem(label="Restore files…")
        self.restore_item.connect("activate", self.on_restore)
        self.menu.append(self.restore_item)

        self.unmount_item = Gtk.MenuItem(label="Unmount snapshots")
        self.unmount_item.connect("activate", self.on_unmount)
        self.menu.append(self.unmount_item)

        self.menu.append(Gtk.SeparatorMenuItem())
        quit_item = Gtk.MenuItem(label="Quit")
        quit_item.connect("activate", lambda _: Gtk.main_quit())
        self.menu.append(quit_item)
        self.menu.show_all()
        self.indicator.set_menu(self.menu)

        self.mounted = False
        self.last_state = None
        self.was_running = False
        self.poll()

    def notify(self, title, body):
        run(["notify-send", "-a", "Restic", title, body])

    def ctl(self, action):
        try:
            subprocess.Popen([SUDO, "-n", CTL, action])
        except Exception as exc:
            self.notify("Restic", f"Failed: {exc}")

    def on_backup(self, _item):
        self.ctl("backup-now")

    def on_restore(self, _item):
        if mount_active():
            self.open_mount()
            return
        self.ctl("mount")
        self.poll_mount(0)

    def poll_mount(self, tries):
        if mount_active() and os.path.isdir(MOUNT_PATH):
            self.open_mount()
            return False
        if tries > 20:
            self.notify("Restic", "Snapshots did not mount in time")
            return False
        GLib.timeout_add(500, lambda: self.poll_mount(tries + 1))
        return False

    def open_mount(self):
        run(["xdg-open", MOUNT_PATH], timeout=5)

    def on_unmount(self, _item):
        self.ctl("unmount")

    def poll(self):
        active, substate, result = service_state()
        running = active in ("activating", "active")
        if running and not self.was_running:
            state.update(
                percent=None,
                files_done=None,
                total_files=None,
                bytes_done=None,
                total_bytes=None,
                summary_seen=False,
            )
        self.was_running = running

        if running:
            pct = state.get("percent")
            if pct is None and state.get("bytes_done") and state.get("total_bytes"):
                pct = state["bytes_done"] / state["total_bytes"]
            if state.get("summary_seen"):
                text = "Finishing backup (prune/check)…"
                label = "…"
            elif pct is not None:
                pct_int = max(0, min(100, int(round(pct * 100))))
                parts = [f"Backing up… {pct_int}%"]
                if state.get("files_done") is not None and state.get("total_files"):
                    parts.append(f"{state['files_done']}/{state['total_files']} files")
                if state.get("bytes_done") is not None and state.get("total_bytes"):
                    parts.append(f"{human_bytes(state['bytes_done'])}/{human_bytes(state['total_bytes'])}")
                text = " — ".join([parts[0], ", ".join(parts[1:])]) if len(parts) > 1 else parts[0]
                label = f"{pct_int}%"
            else:
                text = "Backing up… (scanning)"
                label = "…"
            icon = "emblem-synchronizing-symbolic"
            tip = text
        elif active == "failed" or result not in ("success", "unknown"):
            text = "Last backup failed"
            icon = "dialog-error-symbolic"
            label = "!"
            tip = text
        else:
            summary = state.get("summary")
            if summary:
                when = (summary.get("backup_end") or "")[:16].replace("T", " ")
                sid = (summary.get("snapshot_id") or "")[:8]
                text = f"Last backup: {when} ({sid})"
            else:
                text = "Restic backup: idle"
            icon = "drive-harddisk-symbolic"
            label = ""
            tip = text

        if mount_active() != self.mounted:
            self.mounted = mount_active()
            self.restore_item.set_label(
                "Restore files… (open mounted snapshots)" if self.mounted else "Restore files…"
            )
            self.unmount_item.set_sensitive(self.mounted)
        if not self.mounted:
            self.unmount_item.set_sensitive(False)

        self.status_item.set_label(text)
        self.backup_item.set_sensitive(not running)
        self.indicator.set_icon_full(icon, tip)
        self.indicator.set_label(label, label)

        if (active, text) != self.last_state:
            self.last_state = (active, text)
        GLib.timeout_add(1000, self.poll)


def main():
    threading.Thread(target=journal_thread, daemon=True).start()
    Tray()
    Gtk.main()


if __name__ == "__main__":
    main()
