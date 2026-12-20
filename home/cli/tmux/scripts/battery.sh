#!/usr/bin/env bash
# Battery icon / percentage for the tmux status bar.
mode="${1:-text}"
for d in /sys/class/power_supply/BAT*; do
  [ -r "$d/capacity" ] || continue
  cap="$(cat "$d/capacity")"
  status="$(cat "$d/status" 2>/dev/null || true)"
  if [ "$mode" = "icon" ]; then
    if [ "$status" = "Charging" ]; then
      printf '󰂄'
    elif [ "$cap" -ge 90 ]; then
      printf '󰁹'
    elif [ "$cap" -ge 60 ]; then
      printf '󰁿'
    elif [ "$cap" -ge 35 ]; then
      printf '󰁾'
    elif [ "$cap" -ge 15 ]; then
      printf '󰁻'
    else
      printf '󰁺'
    fi
  else
    printf '%s%%' "$cap"
  fi
  exit 0
done
