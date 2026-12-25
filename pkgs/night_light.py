#!/usr/bin/env python3
"""Control the desktop night light.

The automatic wlsunset service follows sunrise/sunset. During the day it sits
at the cool temperature, so using "service is active" as the indicator state
made the toggle look stuck and did not warm the display when clicked. This
helper keeps those two ideas separate:

  status  reports whether the screen is warm right now, plus the mode
  toggle  turns warm immediately (manual override) or turns it off
  on/off  explicit versions of the same controls
  auto    restore the automatic sunrise/sunset schedule

A manual override stops the scheduled service while on and starts a second
warm wlsunset unit. If the scheduled service had been running, turning the
manual override off on a daytime screen restores the automatic schedule.
"""

import json
import os
import subprocess
import sys
from datetime import datetime

AUTO_UNIT = "wlsunset.service"
WARM_UNIT = "wlsunset-warm.service"
SUNRISE = os.environ.get("NIGHT_LIGHT_SUNRISE", "07:00")
SUNSET = os.environ.get("NIGHT_LIGHT_SUNSET", "19:30")
TEMPERATURE = os.environ.get("NIGHT_LIGHT_TEMP", "4000")


def run(cmd, timeout=15):
    try:
        return subprocess.run(cmd, capture_output=True, text=True, timeout=timeout)
    except Exception:
        return None


def state_path():
    base = os.environ.get("XDG_STATE_HOME") or os.path.join(
        os.environ.get("HOME", ""), ".local", "state"
    )
    return os.path.join(base, "dotfiles", "night-light-auto")


def read_flag():
    try:
        with open(state_path(), "r", encoding="utf-8") as handle:
            return handle.read().strip() == "1"
    except OSError:
        return False


def write_flag(value):
    path = state_path()
    try:
        os.makedirs(os.path.dirname(path), exist_ok=True)
        temporary = path + ".tmp"
        with open(temporary, "w", encoding="utf-8") as handle:
            handle.write("1" if value else "0")
        os.replace(temporary, path)
        os.chmod(path, 0o600)
    except OSError:
        pass


def parse_hm(value):
    try:
        hour, minute = str(value).split(":", 1)
        return (int(hour) % 24) * 60 + (int(minute) % 60)
    except Exception:
        return 0


def minutes_now():
    override = os.environ.get("NIGHT_LIGHT_NOW")
    if override:
        return parse_hm(override)
    now = datetime.now()
    return now.hour * 60 + now.minute


def is_night(minutes=None):
    now = minutes_now() if minutes is None else minutes
    sunrise = parse_hm(SUNRISE)
    sunset = parse_hm(SUNSET)
    if sunrise == sunset:
        return False
    if sunset > sunrise:
        return now >= sunset or now < sunrise
    return now >= sunset and now < sunrise


def is_active(unit):
    result = run(["systemctl", "--user", "is-active", "--quiet", unit], timeout=5)
    return bool(result and result.returncode == 0)


def control(action, unit):
    result = run(["systemctl", "--user", action, unit], timeout=15)
    return bool(result and result.returncode == 0)


def collect_status():
    auto = is_active(AUTO_UNIT)
    warm = is_active(WARM_UNIT)
    night = is_night()
    if warm:
        mode = "manual"
    elif auto and night:
        mode = "auto"
    elif auto:
        mode = "auto-waiting"
    else:
        mode = "off"
    return {
        "on": bool(warm or (auto and night)),
        "mode": mode,
        "night": night,
        "auto_active": auto,
        "warm_active": warm,
        "sunrise": SUNRISE,
        "sunset": SUNSET,
        "temperature": int(TEMPERATURE),
    }


def turn_on():
    auto = is_active(AUTO_UNIT)
    if auto:
        write_flag(True)
        control("stop", AUTO_UNIT)
    else:
        write_flag(False)
    control("start", WARM_UNIT)


def turn_off():
    warm = is_active(WARM_UNIT)
    if warm:
        control("stop", WARM_UNIT)
        if read_flag() and not is_night():
            control("start", AUTO_UNIT)
        else:
            control("stop", AUTO_UNIT)
    else:
        control("stop", AUTO_UNIT)
    write_flag(False)


def toggle():
    status = collect_status()
    if status["on"]:
        turn_off()
    else:
        turn_on()
    return collect_status()


def restore_auto():
    control("stop", WARM_UNIT)
    write_flag(False)
    control("start", AUTO_UNIT)
    return collect_status()


def emit(payload):
    sys.stdout.write(json.dumps(payload, separators=(",", ":")) + "\n")


def main(argv):
    if len(argv) < 2:
        sys.stderr.write("usage: night-light {status|toggle|on|off|auto} [--json]\n")
        return 2
    command = argv[1]
    json_output = "--json" in argv[2:]
    try:
        if command == "status":
            status = collect_status()
            if json_output:
                emit(status)
            else:
                sys.stdout.write("on\n" if status["on"] else "off\n")
            return 0
        if command == "toggle":
            emit(toggle())
            return 0
        if command == "on":
            if not collect_status()["on"]:
                turn_on()
            emit(collect_status())
            return 0
        if command == "off":
            turn_off()
            emit(collect_status())
            return 0
        if command == "auto":
            emit(restore_auto())
            return 0
        sys.stderr.write("unknown command: " + command + "\n")
        return 2
    except Exception as exc:
        sys.stderr.write(str(exc) + "\n")
        if json_output or command in ("toggle", "on", "off", "auto"):
            emit({"on": False, "mode": "off", "error": str(exc)[:200]})
        return 1


if __name__ == "__main__":
    sys.exit(main(sys.argv))
