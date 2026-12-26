{ pkgs, ... }:
pkgs.writeShellApplication {
  name = "reminder";
  runtimeInputs = with pkgs; [
    systemd
    libnotify
    coreutils
    jq
    gawk
  ];
  text = ''
    reminder_dir="''${XDG_RUNTIME_DIR:-/tmp}/dotfiles-reminders"
    unit_prefix="dotfiles-reminder-"

    usage() {
      cat <<'EOF'
    Usage:
      reminder set <minutes> [message]
      reminder list [--json]
      reminder show
      reminder clear
      reminder now
      reminder fire <unit> <message-file>
    EOF
    }

    active_timers() {
      local now="''${1:-$(date +%s)}"
      systemctl --user list-timers --all --output=json "''${unit_prefix}*.timer" 2>/dev/null |
        jq -r --argjson now "$now" '
          .[]?
          | select(.next != null)
          | select((.next / 1000000 | floor) > $now)
          | [.unit, ((.next / 1000000) | floor | tostring)]
          | @tsv
        ' 2>/dev/null || true
    }

    format_duration() {
      local seconds=$1
      local minutes=$((seconds / 60))
      local remainder=$((seconds % 60))
      if ((minutes > 0 && remainder > 0)); then
        printf '%d min %d s' "$minutes" "$remainder"
      elif ((minutes > 0)); then
        printf '%d min' "$minutes"
      else
        printf '%d s' "$remainder"
      fi
    }

    unit_minutes() {
      local unit=$1
      local rest="''${unit#"''${unit_prefix}"}"
      rest="''${rest%.timer}"
      printf '%s' "''${rest%%m-*}"
    }

    message_for_unit() {
      local unit=$1
      local base="''${unit%.timer}"
      local minutes message_file
      message_file="$reminder_dir/$base.message"
      if [[ -f $message_file ]]; then
        cat "$message_file"
        return 0
      fi
      minutes=$(unit_minutes "$base")
      if [[ $minutes =~ ^[0-9]+$ ]]; then
        printf '%s minute reminder' "$minutes"
      else
        printf 'Reminder'
      fi
    }

    show_json() {
      local now unit next remaining minutes message items items_json
      now=$(date +%s)
      items=$(
        active_timers "$now" | while IFS=$'\t' read -r unit next; do
          [[ -n $unit && -n $next ]] || continue
          remaining=$((next - now))
          minutes=$(unit_minutes "$unit")
          [[ $minutes =~ ^[0-9]+$ ]] || minutes=0
          message=$(message_for_unit "$unit")
          jq -cn \
            --arg unit "$unit" \
            --arg label "$message" \
            --arg message "$message" \
            --arg remaining "$(format_duration "$remaining")" \
            --arg atTime "$(date -d "@$next" +"%-I:%M %p")" \
            --argjson minutes "$minutes" \
            --argjson at "$next" \
            --argjson remainingSeconds "$remaining" \
            '{unit:$unit,minutes:$minutes,message:$message,label:$label,remaining:$remaining,remainingSeconds:$remainingSeconds,at:$at,atTime:$atTime}'
        done
      )
      if [[ -z $items ]]; then
        items_json='[]'
      else
        items_json=$(printf '%s\n' "$items" | jq -s '.')
      fi
      jq -cn --argjson reminders "$items_json" '
        {
          count: ($reminders | length),
          active: (($reminders | length) > 0),
          tooltip: (if ($reminders | length) == 0 then "No pending reminders"
                    else ($reminders | map("• " + .label + " (in " + .remaining + ")") | join("\n"))
                    end),
          reminders: $reminders
        }'
    }

    show_list() {
      local now unit next remaining minutes message
      local found=0
      now=$(date +%s)
      while IFS=$'\t' read -r unit next; do
        [[ -n $unit && -n $next ]] || continue
        found=1
        remaining=$((next - now))
        minutes=$(unit_minutes "$unit")
        message=$(message_for_unit "$unit")
        printf '%s — in %s (at %s)\n' "$message" "$(format_duration "$remaining")" "$(date -d "@$next" +"%-I:%M %p")"
      done < <(active_timers "$now")
      if ((found == 0)); then
        printf 'No pending reminders\n'
      fi
    }

    show_reminders() {
      local body
      body=$(show_list)
      notify-send -a Reminders -u low -- "Upcoming reminders" "$body"
    }

    set_reminder() {
      local minutes="''${1:-}"
      shift || true
      local message="$*"
      if [[ ! $minutes =~ ^[0-9]+$ ]] || ((10#$minutes == 0)); then
        usage >&2
        exit 2
      fi
      minutes=$((10#$minutes))

      local custom=0
      if [[ -z $message ]]; then
        message="$minutes minute reminder"
      else
        custom=1
      fi

      mkdir -p "$reminder_dir"
      local set_at due_at unit message_file self remind_at
      set_at=$(date +%s)
      due_at=$((set_at + minutes * 60))
      unit="''${unit_prefix}''${minutes}m-''${set_at}-$$"
      message_file="$reminder_dir/$unit.message"
      printf '%s' "$message" > "$message_file"

      self=$(command -v reminder || true)
      if [[ -z $self ]]; then
        self=$0
      fi
      self=$(readlink -f -- "$self")

      # A wall-clock timer: monotonic ones (--on-active) pause during suspend
      # and would fire late.
      if ! systemd-run --user --quiet --collect --on-calendar="@$due_at" \
        --timer-property=AccuracySec=1s --unit="$unit" \
        --description="Reminder: $message" "$self" fire "$unit" "$message_file"; then
        rm -f -- "$message_file"
        notify-send -a Reminders -u critical -- "Reminder not set" "Could not schedule the reminder timer"
        exit 1
      fi

      remind_at=$(date -d "@$due_at" +"%-I:%M %p")
      if ((custom == 1)); then
        notify-send -a Reminders -u low -- "Reminder set" "$message — in $minutes min at $remind_at"
      else
        notify-send -a Reminders -u low -- "Reminder set" "Will remind in $minutes min at $remind_at"
      fi
    }

    clear_reminders() {
      local unit cleared=0
      while IFS=$'\t' read -r unit _; do
        [[ -n $unit ]] || continue
        systemctl --user stop "$unit" "''${unit%.timer}.service" >/dev/null 2>&1 || true
        cleared=$((cleared + 1))
      done < <(active_timers "$(date +%s)")
      rm -f -- "$reminder_dir/$unit_prefix"*.message 2>/dev/null || true
      if ((cleared > 0)); then
        notify-send -a Reminders -u low -- "Reminders cleared" "Cancelled $cleared pending reminder(s)"
      fi
    }

    fire_reminder() {
      local unit="''${1:-}"
      local message_file="''${2:-}"
      local message="Reminder"
      if [[ -n $message_file && -f $message_file ]]; then
        message=$(cat "$message_file")
        rm -f -- "$message_file"
      elif [[ -n $unit ]]; then
        message=$(message_for_unit "$unit")
      fi
      notify-send -a Reminders -u normal -- "Reminder" "$message"
    }

    command="''${1:-}"
    case "$command" in
      set)
        shift
        set_reminder "$@"
        ;;
      list)
        case "''${2:-}" in
          --json|-j) show_json ;;
          "") show_list ;;
          *)
            usage >&2
            exit 2
            ;;
        esac
        ;;
      show) show_reminders ;;
      clear) clear_reminders ;;
      now)
        notify-send -a Reminders -u low -- "It's $(date '+%A %-I:%M %p')" \
          "$(date '+%d %B %Y') · week $(date '+%V')"
        ;;
      fire)
        shift
        fire_reminder "$@"
        ;;
      *)
        usage >&2
        exit 2
        ;;
    esac
  '';
}
