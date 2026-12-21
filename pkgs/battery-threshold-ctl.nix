# Read, apply, and persist battery charge thresholds safely across reboots.
# Ordering matters on Dell/Lenovo ECs: write end before start when raising,
# and start before end when lowering, retrying until readback matches.
{ writeShellApplication, coreutils }:
writeShellApplication {
  name = "battery-threshold-ctl";
  runtimeInputs = [ coreutils ];
  text = ''
    STATE_FILE="/var/lib/battery-thresholds/state"
    DEFAULT_START=90
    DEFAULT_END=100

    find_battery() {
      for b in /sys/class/power_supply/BAT*; do
        if [ -r "$b/charge_control_end_threshold" ]; then
          echo "$b"
          return 0
        fi
      done
      return 1
    }

    is_uint() {
      case "$1" in
        ""|*[!0-9]*) return 1 ;;
        *) return 0 ;;
      esac
    }

    validate_pair() {
      s="$1"
      e="$2"
      if ! is_uint "$s" || ! is_uint "$e"; then
        echo "Thresholds must be integers between 0 and 100." >&2
        exit 2
      fi
      if [ "$e" -lt 50 ] || [ "$e" -gt 100 ]; then
        echo "End threshold must be between 50 and 100." >&2
        exit 2
      fi
      if [ "$s" -lt 0 ] || [ "$s" -gt 95 ] || [ "$s" -gt $((e - 5)) ]; then
        echo "Start threshold must be between 0 and end - 5." >&2
        exit 2
      fi
    }

    write_battery() {
      b="$1"
      new_s="$2"
      new_e="$3"
      has_start=0
      [ -e "$b/charge_control_start_threshold" ] && has_start=1

      for _ in 1 2 3 4 5; do
        if [ "$has_start" -eq 1 ]; then
          cur_e=$(cat "$b/charge_control_end_threshold" 2>/dev/null || echo 100)
          if ! is_uint "$cur_e"; then cur_e=100; fi
          if [ "$new_s" -ge "$cur_e" ]; then
            printf '%s\n' "$new_e" > "$b/charge_control_end_threshold" 2>/dev/null || true
            printf '%s\n' "$new_s" > "$b/charge_control_start_threshold" 2>/dev/null || true
          else
            printf '%s\n' "$new_s" > "$b/charge_control_start_threshold" 2>/dev/null || true
            printf '%s\n' "$new_e" > "$b/charge_control_end_threshold" 2>/dev/null || true
          fi
          got_s=$(cat "$b/charge_control_start_threshold" 2>/dev/null || true)
          got_e=$(cat "$b/charge_control_end_threshold" 2>/dev/null || true)
          if [ "$got_s" = "$new_s" ] && [ "$got_e" = "$new_e" ]; then
            return 0
          fi
        else
          printf '%s\n' "$new_e" > "$b/charge_control_end_threshold" 2>/dev/null || true
          got_e=$(cat "$b/charge_control_end_threshold" 2>/dev/null || true)
          if [ "$got_e" = "$new_e" ]; then
            return 0
          fi
        fi
        sleep 1
      done
      echo "Failed to apply thresholds ($new_s-$new_e%) to $b" >&2
      return 1
    }

    apply_all() {
      new_s="$1"
      new_e="$2"
      found=0
      for b in /sys/class/power_supply/BAT*; do
        [ -w "$b/charge_control_end_threshold" ] || continue
        found=1
        write_battery "$b" "$new_s" "$new_e"
      done
      if [ "$found" -eq 0 ]; then
        return 0
      fi
    }

    save_state() {
      mkdir -p "$(dirname "$STATE_FILE")"
      tmp="''${STATE_FILE}.tmp.$$"
      printf '%s %s\n' "$1" "$2" > "$tmp"
      mv -f "$tmp" "$STATE_FILE"
    }

    cmd="''${1:-get}"
    case "$cmd" in
      get)
        if b=$(find_battery); then
          got_e=$(cat "$b/charge_control_end_threshold" 2>/dev/null || echo "")
          if [ -r "$b/charge_control_start_threshold" ]; then
            got_s=$(cat "$b/charge_control_start_threshold" 2>/dev/null || echo "")
            printf '{"supported":true,"hasStart":true,"start":%s,"end":%s,"path":"%s"}\n' \
              "$got_s" "$got_e" "$b"
          else
            printf '{"supported":true,"hasStart":false,"start":0,"end":%s,"path":"%s"}\n' \
              "$got_e" "$b"
          fi
        else
          printf '{"supported":false,"hasStart":false,"start":0,"end":100,"path":""}\n'
        fi
        ;;
      apply)
        s="$DEFAULT_START"
        e="$DEFAULT_END"
        if [ -r "$STATE_FILE" ]; then
          read -r rs re < "$STATE_FILE" || true
          if is_uint "''${rs:-}" && is_uint "''${re:-}"; then
            if [ "$re" -ge 50 ] && [ "$re" -le 100 ] && [ "$rs" -le $((re - 5)) ]; then
              s="$rs"
              e="$re"
            fi
          fi
        fi
        apply_all "$s" "$e"
        ;;
      set)
        if [ "$#" -eq 2 ]; then
          arg="$2"
          case "$arg" in
            *-*)
              s="''${arg%%-*}"
              e="''${arg#*-}"
              ;;
            *)
              echo "usage: battery-threshold-ctl set {<start> <end>|<start>-<end>}" >&2
              exit 2
              ;;
          esac
        elif [ "$#" -eq 3 ]; then
          s="$2"
          e="$3"
        else
          echo "usage: battery-threshold-ctl set {<start> <end>|<start>-<end>}" >&2
          exit 2
        fi
        validate_pair "$s" "$e"
        apply_all "$s" "$e"
        save_state "$s" "$e"
        ;;
      *)
        echo "usage: battery-threshold-ctl {get|apply|set <start> <end>}" >&2
        exit 2
        ;;
    esac
  '';
}
