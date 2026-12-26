#!/usr/bin/env python3
"""Backend for the Quickshell Time Machine widget.

The widget talks only to this helper. Status reads systemd and the journal, so
an idle poll never touches the network or a repository password. Snapshots are
read from the read-only restic FUSE mount at /run/restic-mount/repository, which
is started on demand through restic-backup-ctl. Restores copy out of that
read-only tree into a fresh directory under ~/Restored.
"""

import json
import os
import posixpath
import re
import stat
import subprocess
import sys
import time
from datetime import datetime, timezone

UNIT = "restic-backups-daily.service"
TIMER = "restic-backups-daily.timer"
MOUNT_ROOT = os.environ.get("RESTIC_TIME_MACHINE_MOUNT_ROOT", "/run/restic-mount/repository")
SNAPSHOT_ROOT = os.path.join(MOUNT_ROOT, "snapshots")
MAX_ENTRIES = 5000


def emit(payload):
    sys.stdout.write(json.dumps(payload, separators=(",", ":")) + "\n")


def run(cmd, timeout=5):
    try:
        return subprocess.run(cmd, capture_output=True, text=True, timeout=timeout)
    except Exception:
        return None


def parse_epoch(value):
    """Parse a systemd @epoch timestamp."""
    if not value:
        return 0
    value = str(value).strip()
    if value.startswith("@"):
        value = value[1:]
    try:
        return int(float(value))
    except ValueError:
        return 0


def epoch_to_iso(epoch):
    if not epoch:
        return ""
    try:
        return datetime.fromtimestamp(epoch).astimezone().isoformat(timespec="seconds")
    except Exception:
        return ""


def normalize_iso(value):
    if not value:
        return ""
    text = str(value).strip()
    if not text:
        return ""
    # Restic stores nanosecond timestamps; the shell only needs seconds.
    text = re.sub(r"(\.\d{6})\d+", r"\1", text)
    try:
        dt = datetime.fromisoformat(text.replace("Z", "+00:00"))
        return dt.isoformat(timespec="seconds")
    except Exception:
        return text


def show_unit(unit):
    res = run(
        [
            "systemctl",
            "show",
            unit,
            "--timestamp=unix",
            "-p",
            "LoadState",
            "-p",
            "ActiveState",
            "-p",
            "SubState",
            "-p",
            "Result",
            "-p",
            "ExecMainStatus",
            "-p",
            "ExecMainStartTimestamp",
            "-p",
            "ExecMainExitTimestamp",
            "-p",
            "InactiveEnterTimestamp",
            "-p",
            "NextElapseUSecRealtime",
        ]
    )
    if not res or res.returncode != 0:
        return {}
    props = {}
    for line in res.stdout.splitlines():
        if "=" in line:
            key, value = line.split("=", 1)
            props[key] = value
    return props


def journal_json(args):
    res = run(
        ["journalctl", "-u", UNIT, "-o", "cat", "--no-pager"]
        + args,
        timeout=5,
    )
    if not res or res.returncode != 0:
        return None
    text = res.stdout.strip()
    if not text:
        return None
    try:
        return json.loads(text.splitlines()[-1])
    except Exception:
        return None


def latest_summary():
    return journal_json(["--grep", '"message_type":"summary"', "-r", "-n", "1"])


def summary_since(epoch):
    if not epoch:
        return None
    return journal_json(
        ["--grep", '"message_type":"summary"', "-r", "-n", "1", "--since", f"@{epoch}"]
    )


def status_since(epoch):
    if not epoch:
        return None
    return journal_json(
        ["--grep", '"message_type":"status"', "-r", "-n", "1", "--since", f"@{epoch}"]
    )


def latest_run_start():
    res = run(
        [
            "journalctl",
            "-u",
            UNIT,
            "-o",
            "short-unix",
            "--no-pager",
            "--grep",
            "Starting restic-backups-daily.service",
            "-r",
            "-n",
            "1",
        ]
    )
    if not res or res.returncode != 0 or not res.stdout.strip():
        return 0
    first = res.stdout.strip().splitlines()[0].split(None, 1)[0]
    try:
        return int(float(first))
    except ValueError:
        return 0


def latest_run_end():
    """(epoch, verb) of the last finished run, from systemd's own messages.

    The unit's timestamps and Result are lost at reboot; the journal is not.
    """
    res = run(
        [
            "journalctl",
            "-u",
            UNIT,
            "-o",
            "json",
            "--no-pager",
            "--grep",
            "^(Finished|Failed to start|Stopped) restic-backups-daily",
            "-r",
            "-n",
            "1",
        ]
    )
    if not res or res.returncode != 0 or not res.stdout.strip():
        return 0, ""
    try:
        entry = json.loads(res.stdout.splitlines()[0])
        epoch = int(entry["__REALTIME_TIMESTAMP"]) // 1000000
        return epoch, str(entry["MESSAGE"]).split(None, 1)[0]
    except (ValueError, KeyError, IndexError):
        return 0, ""


def last_error(start_epoch):
    if not start_epoch:
        return ""
    res = run(
        [
            "journalctl",
            "-u",
            UNIT,
            "-o",
            "cat",
            "--no-pager",
            "-r",
            "-n",
            "200",
            "--since",
            f"@{start_epoch}",
        ],
        timeout=5,
    )
    if not res or res.returncode != 0:
        return ""
    for raw in res.stdout.splitlines():
        line = raw.strip()
        if not line:
            continue
        if line.startswith("{"):
            try:
                payload = json.loads(line)
            except Exception:
                continue
            if payload.get("message_type") == "error":
                error = payload.get("error")
                if isinstance(error, dict) and error.get("message"):
                    return str(error["message"])[:300]
            if payload.get("message_type") == "fatal":
                error = payload.get("error") or payload.get("message")
                if error:
                    return str(error)[:300]
        if line.startswith("Fatal:") or "fatal error" in line.lower():
            return line[:300]
    return ""


def mount_available():
    try:
        return os.path.isdir(SNAPSHOT_ROOT)
    except Exception:
        return False


def normalize_progress(raw, phase):
    if phase == "finish":
        return {"phase": "finish", "percent": 1.0}
    if phase == "start":
        return {"phase": "start", "percent": None}
    if not isinstance(raw, dict):
        return {"phase": "start", "percent": None}
    return {
        "phase": "backup",
        "percent": raw.get("percent_done"),
        "bytes_done": raw.get("bytes_done"),
        "total_bytes": raw.get("total_bytes"),
        "files_done": raw.get("files_done"),
        "total_files": raw.get("total_files"),
    }


def cmd_status():
    unit = show_unit(UNIT)
    configured = unit.get("LoadState") in ("loaded", "masked")
    if not configured:
        emit(
            {
                "ok": True,
                "configured": False,
                "units_installed": False,
                "invalid": False,
                "error": "",
                "destinations": [],
            }
        )
        return

    timer = show_unit(TIMER)
    next_run = epoch_to_iso(parse_epoch(timer.get("NextElapseUSecRealtime")))

    active = unit.get("ActiveState", "")
    running = active in ("activating", "active", "reloading")
    result = unit.get("Result", "")
    run_start = latest_run_start() or parse_epoch(unit.get("ExecMainStartTimestamp"))
    run_end = parse_epoch(unit.get("InactiveEnterTimestamp")) or parse_epoch(
        unit.get("ExecMainExitTimestamp")
    )
    summary = latest_summary()

    progress = None
    if running:
        if summary_since(run_start):
            progress = normalize_progress(None, "finish")
        else:
            progress = normalize_progress(status_since(run_start), "backup")

    last_run = None
    if not running and run_start:
        end_epoch, verb = latest_run_end()
        if end_epoch >= run_start:
            run_end = end_epoch
            outcome = {"Finished": "ok", "Stopped": "stopped"}.get(verb, "failed")
        elif run_end >= run_start:
            outcome = "ok" if result in ("success", "") else "failed"
        else:
            # Started but never ended: the machine went down mid-run.
            run_end = run_start
            outcome = "interrupted"
        run_summary = summary_since(run_start) or {}
        last_run = {
            "result": "failed" if outcome == "interrupted" else outcome,
            "started_at": epoch_to_iso(run_start),
            "finished_at": epoch_to_iso(run_end),
            "snapshot_id": str(run_summary.get("snapshot_id") or ""),
            "data_added_bytes": run_summary.get("data_added"),
            "total_files": run_summary.get("total_files_processed"),
            "error": "",
        }
        if outcome == "interrupted":
            last_run["error"] = "The backup was interrupted before it finished"
        elif outcome == "failed":
            reason = last_error(run_start)
            if not reason:
                exit_status = unit.get("ExecMainStatus", "")
                reason = (
                    f"restic-backups-daily.service exited with status {exit_status}"
                    if exit_status and exit_status != "0"
                    else "restic-backups-daily.service failed"
                )
            last_run["error"] = reason

    destination = {
        "name": "s3",
        "display_name": "S3 Backup",
        "repository_display": "s3://brookmimir/dell-xps-nixos-backups",
        "schedule": "Nightly · 02:00",
        "running": running,
        "progress": progress if running else None,
        "last_run": last_run,
        "last_success_at": normalize_iso(summary.get("backup_end"))
        if summary
        else "",
        "next_run": next_run,
        "mount_active": mount_available(),
    }
    emit(
        {
            "ok": True,
            "configured": True,
            "units_installed": True,
            "invalid": False,
            "error": "",
            "destinations": [destination],
        }
    )


def clean_snapshot_id(value):
    value = str(value or "")
    if value in ("", ".", "..") or "/" in value or "\\" in value or "\x00" in value:
        raise ValueError("invalid snapshot")
    return value


def clean_path(value):
    path = str(value or "")
    if path == "":
        path = "/"
    if not path.startswith("/") or "\x00" in path:
        raise ValueError("path must be absolute")
    if any(part == ".." for part in path.split("/")):
        raise ValueError("path may not contain ..")
    return posixpath.normpath(path)


def snapshot_directory(snapshot_id):
    snapshot_id = clean_snapshot_id(snapshot_id)
    path = os.path.join(SNAPSHOT_ROOT, snapshot_id)
    if os.path.islink(path) or not os.path.isdir(path):
        raise FileNotFoundError("snapshot not found")
    return path


def discover_roots(snapshot_path):
    roots = []
    try:
        top = os.listdir(snapshot_path)
    except OSError:
        return roots
    for name in top:
        child = os.path.join(snapshot_path, name)
        if name == "etc":
            roots.append("/etc")
        elif name == "home":
            try:
                homes = os.listdir(child)
            except OSError:
                homes = []
            for account in homes:
                if os.path.isdir(os.path.join(child, account)):
                    roots.append("/home/" + account)
        elif name == "root":
            roots.append("/root")
        elif os.path.isdir(child):
            roots.append("/" + name)
    roots.sort(key=lambda p: (not p.startswith("/home/"), p))
    return roots


def snapshot_time(name, fallback_epoch):
    text = re.sub(r"(\.\d{6})\d+", r"\1", name)
    try:
        return datetime.fromisoformat(text).isoformat(timespec="seconds")
    except Exception:
        return epoch_to_iso(fallback_epoch)


def cmd_snapshots():
    if not mount_available():
        emit({"ok": False, "error": "snapshots are not mounted", "snapshots": []})
        return
    try:
        names = os.listdir(SNAPSHOT_ROOT)
    except PermissionError:
        emit(
            {
                "ok": False,
                "error": "cannot read the snapshot mount",
                "snapshots": [],
            }
        )
        return
    except OSError:
        emit({"ok": False, "error": "snapshots are not mounted", "snapshots": []})
        return

    snapshots = []
    for name in names:
        if name == "latest":
            continue
        full = os.path.join(SNAPSHOT_ROOT, name)
        try:
            if os.path.islink(full) or not os.path.isdir(full):
                continue
            info = os.stat(full)
        except OSError:
            continue
        snapshots.append(
            (
                info.st_mtime,
                {
                    "id": name,
                    "short_id": name,
                    "time": snapshot_time(name, info.st_mtime),
                    "paths": discover_roots(full),
                    "summary": {},
                },
            )
        )
    snapshots.sort(key=lambda item: item[0], reverse=True)
    emit({"ok": True, "snapshots": [item[1] for item in snapshots]})


def cmd_ls(snapshot_id, path):
    try:
        base = snapshot_directory(snapshot_id)
        norm = clean_path(path)
    except Exception as exc:
        emit({"ok": False, "error": str(exc), "path": str(path or ""), "entries": []})
        return
    source = os.path.join(base, norm.lstrip("/"))
    if not os.path.isdir(source):
        emit({"ok": False, "error": "not a folder", "path": norm, "entries": []})
        return
    entries = []
    try:
        with os.scandir(source) as iterator:
            for entry in iterator:
                try:
                    info = entry.stat(follow_symlinks=False)
                except OSError:
                    continue
                is_dir = stat.S_ISDIR(info.st_mode)
                entry_path = posixpath.join(norm, entry.name)
                entries.append(
                    {
                        "name": entry.name,
                        "type": "dir" if is_dir else "file",
                        "path": entry_path,
                        "size": None if is_dir else int(info.st_size),
                        "mtime": int(info.st_mtime),
                    }
                )
    except PermissionError:
        emit({"ok": False, "error": "permission denied", "path": norm, "entries": []})
        return
    except OSError:
        emit(
            {
                "ok": False,
                "error": "could not read this folder",
                "path": norm,
                "entries": [],
            }
        )
        return

    # Sort before capping, so what is cut is always the end of the list.
    entries.sort(key=lambda e: (e["type"] != "dir", e["name"].lower()))
    truncated = len(entries) > MAX_ENTRIES
    entries = entries[:MAX_ENTRIES]
    emit({"ok": True, "path": norm, "truncated": truncated, "entries": entries})


def cmd_restore(snapshot_id, path):
    try:
        base = snapshot_directory(snapshot_id)
        norm = clean_path(path)
    except Exception as exc:
        emit({"ok": False, "error": str(exc)})
        return
    if norm == "/":
        emit({"ok": False, "error": "choose a file or folder to restore"})
        return
    source = os.path.join(base, norm.lstrip("/"))
    if not os.path.lexists(source):
        emit({"ok": False, "error": "that item is not in this snapshot"})
        return

    home = os.environ.get("HOME") or os.path.expanduser("~")
    restored_root = os.path.join(home, "Restored")
    try:
        os.makedirs(restored_root, exist_ok=True)
    except OSError:
        emit({"ok": False, "error": "could not create ~/Restored"})
        return

    stamp = time.strftime("%Y-%m-%d-%H%M", time.localtime())
    target = os.path.join(restored_root, stamp)
    suffix = 2
    while os.path.exists(target):
        target = os.path.join(restored_root, f"{stamp}-{suffix}")
        suffix += 1
    rel = norm.lstrip("/")
    destination = os.path.join(target, *rel.split("/"))
    try:
        os.makedirs(os.path.dirname(destination), exist_ok=True)
    except OSError:
        emit({"ok": False, "error": "could not create the restore folder"})
        return

    result = run(
        [
            "cp",
            "-a",
            "--no-preserve=ownership",
            "--",
            source,
            destination,
        ],
        timeout=None,
    )
    if not result or result.returncode != 0:
        detail = ""
        if result and result.stderr:
            detail = result.stderr.strip().splitlines()[0]
        # Some files may still have copied; say where rather than hide them.
        message = detail or "copy failed"
        if os.path.lexists(destination):
            message = f"Incomplete restore in {target}: {message}"
        emit({"ok": False, "error": message, "target": target})
        return
    emit({"ok": True, "target": target, "restored": destination})


def cmd_notify_restore(target, restored):
    target = str(target or "")
    if not target:
        return
    result = run(
        [
            "notify-send",
            "-a",
            "Time Machine",
            "-u",
            "normal",
            "-A",
            "default=Show in Files",
            "--wait",
            "Restore complete",
            "Restored into " + target,
        ],
        timeout=300,
    )
    if result and result.returncode == 0 and result.stdout.strip() == "default":
        location = str(restored or target)
        if os.path.isfile(location):
            location = os.path.dirname(location)
        run(["xdg-open", location], timeout=10)


def option(args, name):
    try:
        index = args.index(name)
        return args[index + 1]
    except (ValueError, IndexError):
        return ""


def main(argv):
    if len(argv) < 2:
        sys.stderr.write(
            "usage: restic-time-machine {status|snapshots|ls|restore|notify-restore} [--json]\n"
        )
        return 2
    command = argv[1]
    args = argv[2:]
    try:
        if command == "status":
            cmd_status()
        elif command == "snapshots":
            cmd_snapshots()
        elif command == "ls":
            cmd_ls(option(args, "--snapshot"), option(args, "--path"))
        elif command == "restore":
            cmd_restore(option(args, "--snapshot"), option(args, "--path"))
        elif command == "notify-restore":
            cmd_notify_restore(option(args, "--target"), option(args, "--restored"))
        else:
            emit({"ok": False, "error": "unknown command"})
            return 1
    except Exception as exc:
        emit({"ok": False, "error": str(exc)[:200]})
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
