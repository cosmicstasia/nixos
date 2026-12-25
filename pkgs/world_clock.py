"""Probe IANA timezones for the Quickshell world-clock panel.

Output is tab separated:
  LOCAL\t<IANA zone>
  <zone>\t<abbr>\t<offset minutes east of UTC>

No network access and no tracing of local timezone files beyond the usual
/etc/localtime and /etc/timezone symlinks.
"""
from __future__ import annotations

import datetime as dt
import os
import sys
from pathlib import Path
from zoneinfo import ZoneInfo, ZoneInfoNotFoundError


def valid_zone(name: str) -> bool:
    if not name:
        return False
    try:
        ZoneInfo(name)
        return True
    except (ZoneInfoNotFoundError, ValueError):
        return False


def local_zone() -> str:
    env = os.environ.get("TZ", "").strip().lstrip(":")
    if env and valid_zone(env):
        return env
    try:
        text = Path("/etc/timezone").read_text(encoding="utf-8").strip()
        if text and valid_zone(text):
            return text
    except OSError:
        pass
    try:
        link = os.readlink("/etc/localtime")
        if "/zoneinfo/" in link:
            candidate = link.split("/zoneinfo/", 1)[1]
            if valid_zone(candidate):
                return candidate
    except OSError:
        pass
    tz = dt.datetime.now().astimezone().tzinfo
    key = getattr(tz, "key", None)
    if isinstance(key, str) and valid_zone(key):
        return key
    return ""


def probe(zone: str) -> tuple[str, int] | None:
    try:
        info = ZoneInfo(zone)
    except (ZoneInfoNotFoundError, ValueError):
        return None
    now = dt.datetime.now(dt.timezone.utc)
    local = now.astimezone(info)
    offset = local.utcoffset() or dt.timedelta(0)
    minutes = int(offset.total_seconds() // 60)
    abbr = local.tzname() or ""
    return abbr, minutes


def main(argv: list[str]) -> int:
    with_local = "--local" in argv
    zones = [arg for arg in argv if not arg.startswith("--")]
    if with_local:
        zone = local_zone()
        if zone:
            print(f"LOCAL\t{zone}")
    seen: set[str] = set()
    for zone in zones:
        if zone in seen:
            continue
        seen.add(zone)
        result = probe(zone)
        if result is None:
            continue
        abbr, minutes = result
        print(f"{zone}\t{abbr}\t{minutes}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))
