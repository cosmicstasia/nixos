#!/usr/bin/env python3
"""Control the desktop night light.

wlsunset.service follows sunrise/sunset. During the day it sits at the cool
temperature, so "service is active" does not mean the screen is warm:

  status  reports whether the screen is warm right now, plus the mode
  toggle  flips warm/cool until the next sunrise or sunset
  on/off  explicit versions of the same controls
  auto    restore the automatic sunrise/sunset schedule

Overrides are temporary: night-light-auto.timer runs `night-light auto` at
sunrise and sunset. wlsunset-warm.service conflicts with wlsunset.service, so
starting either one stops the other.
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
    # After sunset the schedule itself is warm; by day use the fixed override.
    control("start", AUTO_UNIT if is_night() else WARM_UNIT)


def turn_off():
    if is_night():
        control("stop", WARM_UNIT)
        control("stop", AUTO_UNIT)
    else:
        control("start", AUTO_UNIT)


def toggle():
    status = collect_status()
    if status["on"]:
        turn_off()
    else:
        turn_on()
    return collect_status()


def restore_auto():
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
