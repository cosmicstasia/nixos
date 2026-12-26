{ pkgs, ... }:
# Runtime display controls for Hyprland 0.57 (Lua config). Applies changes with
# `hyprctl eval 'hl.monitor({...})'` and persists per-monitor choices (by EDID
# description when available, else connector) in
# ~/.local/state/dotfiles/monitors/settings, which home/gui/hyprland.nix reads
# on config load and hotplug.
#
# State line format (tab separated):
#   mode  position  scale  transform  mirror  identity
pkgs.writeShellApplication {
  name = "monitor-ctl";
  runtimeInputs = with pkgs; [
    hyprland
    jq
    brightnessctl
    ddcutil
    coreutils
    gawk
    gnugrep
  ];
  text = ''
    export LC_ALL=C

    state_file="''${XDG_STATE_HOME:-$HOME/.local/state}/dotfiles/monitors/settings"
    pending_file="$state_file.pending"
    trying=0
    # Where a tried change puts the display itself, and the rules that move the
    # others out of its way.
    try_position=""
    beside=""

    usage() {
      cat <<'EOF'
    Usage:
      monitor-ctl list
      monitor-ctl brightness <output>
      monitor-ctl set-brightness <output> <percent>
      monitor-ctl scale <output> <scale>
      monitor-ctl mode <output> <WxH[@rate]>
      monitor-ctl rotate <output> <0|90|180|270>
      monitor-ctl position <output> <XxY>
      monitor-ctl layout <name=XxY>...
      monitor-ctl mirror <output> <source|off>
      monitor-ctl try <scale|mode|rotate> <output> <value> [name=XxY]...
                                                             apply without saving
      monitor-ctl keep                                       save the tried change
      monitor-ctl revert                                     go back to saved settings
    EOF
    }

    active_json() {
      hyprctl monitors -j 2>/dev/null
    }

    all_monitors() {
      hyprctl monitors all -j 2>/dev/null
    }

    monitor_json() {
      local output=$1 json
      json=$(active_json) || return 1
      jq -ce --arg name "$output" '.[] | select(.name == $name)' <<<"$json"
    }

    monitor_identity() {
      local output=$1 json
      json=$(all_monitors) || return 1
      jq -r --arg name "$output" '
        .[] | select(.name == $name)
        | ((.description // "") | gsub("[\t\n]"; " ")) as $d
        | if ($d | length) > 0 then $d else .name end
      ' <<<"$json" | head -n 1
    }

    clean_scale() {
      awk -v scale="$1" -v width="$2" -v height="$3" '
        function gcd(a, b, t) { while (b) { t = a % b; a = b; b = t } return a }
        BEGIN {
          g = gcd(width * 120, height * 120)
          k = int(scale * 120 + 0.5)
          if (k < 1) k = 1
          if (k > g) k = g
          while (g % k != 0) k++
          printf "%g\n", k / 120
        }'
    }

    valid_scale() {
      [[ $1 =~ ^[0-9]+([.][0-9]+)?$ ]]
    }

    persist() {
      local output=$1 mode=$2 position=$3 scale=$4 transform=$5 mirror=$6 identity tmp
      identity=$(monitor_identity "$output")
      [[ -n $identity ]] || { echo "No such monitor: $output" >&2; return 1; }
      if [[ ! $mode =~ ^[0-9]+x[0-9]+(@[0-9.]+)?$ ||
            ! $position =~ ^(auto|-?[0-9]+x-?[0-9]+)$ ||
            ! $scale =~ ^[0-9]+([.][0-9]+)?$ ||
            ! $transform =~ ^[0-7]$ ||
            ! $mirror =~ ^([A-Za-z0-9._-]*)$ ]]; then
        echo "Refusing to save unsafe monitor setting" >&2
        return 1
      fi
      mkdir -p "''${state_file%/*}"
      if ((trying)); then
        printf '%s\n' "$output" "$mode" "$position" "$scale" "$transform" "$mirror" >"$pending_file"
        return 0
      fi
      touch "$state_file"
      tmp=$(mktemp "$state_file.XXXXXX")
      awk -F'\t' -v OFS='\t' -v identity="$identity" -v mode="$mode" \
        -v position="$position" -v scale="$scale" -v transform="$transform" -v mirror="$mirror" '
        $NF == identity { next }
        { print }
        END { print mode, position, scale, transform, mirror, identity }
      ' "$state_file" >"$tmp"
      mv "$tmp" "$state_file"
    }

    lua_rule() {
      local output=$1 mode=$2 position=$3 scale=$4 transform=$5 mirror=$6 extra=""
      if [[ -n $mirror ]]; then
        extra=", mirror = \"$mirror\""
      fi
      printf 'hl.monitor({ output = "%s", mode = "%s", position = "%s", scale = %s, transform = %s%s })' \
        "$output" "$mode" "$position" "$scale" "$transform" "$extra"
    }

    safe_output() {
      [[ $1 =~ ^[A-Za-z0-9._-]+$ ]] || { echo "Refusing unsafe monitor name" >&2; return 1; }
    }

    saved_monitor_fields() {
      local output=$1 identity line
      local -a fields=()
      saved_mode=""; saved_position=""; saved_scale=""; saved_transform=""
      [[ -f $state_file ]] || return 1
      identity=$(monitor_identity "$output") || return 1
      [[ -n $identity ]] || return 1
      line=$(awk -F'\t' -v id="$identity" 'NF >= 5 && $NF == id { print; exit }' "$state_file" 2>/dev/null || true)
      [[ -n $line ]] || return 1
      IFS=$'\t' read -r -a fields <<<"$line"
      saved_mode="''${fields[0]:-}"
      saved_position="''${fields[1]:-}"
      saved_scale="''${fields[2]:-}"
      saved_transform="''${fields[3]:-}"
      return 0
    }

    apply_fields() {
      local output=$1 mode=$2 position=$3 scale=$4 transform=$5 mirror=$6 expr
      safe_output "$output"
      expr=$(lua_rule "$output" "$mode" "$position" "$scale" "$transform" "$mirror")
      # In one go: Hyprland warns when displays overlap even for a moment.
      hyprctl eval "$expr $beside" >/dev/null
    }

    cmd_brightness() {
      local output=$1
      safe_output "$output"
      if [[ $output =~ ^(eDP|LVDS|DSI)- ]]; then
        local raw pct
        raw=$(brightnessctl -m -c backlight 2>/dev/null | head -n 1 || true)
        pct=$(awk -F, '{ print $4 }' <<<"$raw" | tr -d '%')
        if [[ $pct =~ ^[0-9]+$ ]]; then
          printf '%s\n' "$pct"
        else
          printf 'unavailable\n'
        fi
        return 0
      fi

      local disp
      disp=$(timeout 3 ddcutil detect --brief 2>/dev/null | awk -v conn="$output" '
        /^Display [0-9]+/ { disp = $2 }
        /DRM connector:/ {
          line = $0
          sub(/.*card[0-9]+-/, "", line)
          gsub(/[[:space:]]+/, "", line)
          if (line == conn) { print disp; exit }
        }
      ' || true)
      if [[ -z $disp ]]; then
        printf 'unavailable\n'
        return 0
      fi
      local value
      value=$(timeout 3 ddcutil --display "$disp" --brief getvcp 10 2>/dev/null |
        awk '$1 == "VCP" && $2 == "10" { print $4; exit }' || true)
      if [[ $value =~ ^[0-9]+$ ]] && ((value > 0)); then
        printf '%s\n' "$value"
      else
        printf 'unavailable\n'
      fi
    }

    cmd_set_brightness() {
      local output=$1 percent=$2
      safe_output "$output"
      if [[ ! $percent =~ ^[0-9]+$ ]] || ((percent < 1 || percent > 100)); then
        echo "Brightness must be between 1 and 100" >&2
        exit 2
      fi
      if [[ $output =~ ^(eDP|LVDS|DSI)- ]]; then
        if brightnessctl -q -c backlight set "''${percent}%" 2>/dev/null; then
          exit 0
        fi
        echo "Backlight is not controllable" >&2
        exit 1
      fi
      local disp
      disp=$(timeout 3 ddcutil detect --brief 2>/dev/null | awk -v conn="$output" '
        /^Display [0-9]+/ { disp = $2 }
        /DRM connector:/ {
          line = $0
          sub(/.*card[0-9]+-/, "", line)
          gsub(/[[:space:]]+/, "", line)
          if (line == conn) { print disp; exit }
        }
      ' || true)
      if [[ -z $disp ]]; then
        echo "No DDC/CI display found for $output" >&2
        exit 1
      fi
      if ! timeout 5 ddcutil --display "$disp" setvcp 10 "$percent" >/dev/null 2>&1; then
        echo "DDC/CI brightness failed for $output" >&2
        exit 1
      fi
    }

    cmd_scale() {
      local output=$1 requested=$2 info width height refresh position transform mirror new_scale mode
      safe_output "$output"
      valid_scale "$requested" || { echo "Invalid scale: $requested" >&2; exit 2; }
      info=$(monitor_json "$output") || { echo "No such monitor: $output" >&2; exit 1; }
      width=$(jq -r '.width' <<<"$info")
      height=$(jq -r '.height' <<<"$info")
      refresh=$(jq -r '.refreshRate | tonumber | . * 100 | round / 100' <<<"$info")
      position="''${try_position:-$(jq -r '"\(.x)x\(.y)"' <<<"$info")}"
      transform=$(jq -r '.transform // 0' <<<"$info")
      mirror=$(jq -r 'if (.mirrorOf // "none") != "none" then .mirrorOf else "" end' <<<"$info")
      new_scale=$(clean_scale "$requested" "$width" "$height")
      mode="''${width}x''${height}@''${refresh}"
      apply_fields "$output" "$mode" "$position" "$new_scale" "$transform" "$mirror"
      persist "$output" "$mode" "$position" "$new_scale" "$transform" "$mirror"
    }

    cmd_mode() {
      local output=$1 requested=$2 info current_scale position transform mirror mode new_width new_height new_scale size rate
      safe_output "$output"
      if [[ ! $requested =~ ^([0-9]+x[0-9]+)(@([0-9]+([.][0-9]+)?))?$ ]]; then
        echo "Invalid mode: $requested" >&2
        exit 2
      fi
      size="''${BASH_REMATCH[1]}"
      rate="''${BASH_REMATCH[3]}"
      info=$(monitor_json "$output") || { echo "No such monitor: $output" >&2; exit 1; }
      mode=$(jq -r --arg size "$size" --arg rate "$rate" '
        [.availableModes[]
          | capture("^(?<size>[0-9]+x[0-9]+)@(?<rate>[0-9.]+)Hz$")
          | select(.size == $size)
          | select($rate == "" or ((.rate | tonumber) - ($rate | tonumber) | fabs) < 0.01)]
        | max_by(.rate | tonumber) // empty
        | "\(.size)@\(.rate | tonumber | . * 100 | round / 100)"
      ' <<<"$info")
      if [[ -z $mode ]]; then
        echo "$output does not support $requested" >&2
        exit 1
      fi
      new_width="''${mode%@*}"
      new_height="''${new_width#*x}"
      new_width="''${new_width%x*}"
      current_scale=$(jq -r '.scale' <<<"$info")
      position="''${try_position:-$(jq -r '"\(.x)x\(.y)"' <<<"$info")}"
      transform=$(jq -r '.transform // 0' <<<"$info")
      mirror=$(jq -r 'if (.mirrorOf // "none") != "none" then .mirrorOf else "" end' <<<"$info")
      new_scale=$(clean_scale "$current_scale" "$new_width" "$new_height")
      apply_fields "$output" "$mode" "$position" "$new_scale" "$transform" "$mirror"
      persist "$output" "$mode" "$position" "$new_scale" "$transform" "$mirror"
    }

    cmd_rotate() {
      local output=$1 degrees=$2 info mode position scale mirror new_transform
      safe_output "$output"
      case "$degrees" in
        0) new_transform=0 ;;
        90) new_transform=1 ;;
        180) new_transform=2 ;;
        270) new_transform=3 ;;
        *) echo "Rotation must be 0, 90, 180 or 270" >&2; exit 2 ;;
      esac
      info=$(monitor_json "$output") || { echo "No such monitor: $output" >&2; exit 1; }
      mode=$(jq -r '"\(.width)x\(.height)@\(.refreshRate | tonumber | . * 100 | round / 100)"' <<<"$info")
      position="''${try_position:-$(jq -r '"\(.x)x\(.y)"' <<<"$info")}"
      scale=$(jq -r '.scale | tonumber | . * 100 | round / 100' <<<"$info")
      mirror=$(jq -r 'if (.mirrorOf // "none") != "none" then .mirrorOf else "" end' <<<"$info")
      apply_fields "$output" "$mode" "$position" "$scale" "$new_transform" "$mirror"
      persist "$output" "$mode" "$position" "$scale" "$new_transform" "$mirror"
    }

    cmd_position() {
      local output=$1 position=$2 info mode scale transform mirror
      safe_output "$output"
      [[ $position =~ ^-?[0-9]+x-?[0-9]+$ ]] || { echo "Invalid position: $position" >&2; exit 2; }
      info=$(monitor_json "$output") || { echo "No such monitor: $output" >&2; exit 1; }
      mode=$(jq -r '"\(.width)x\(.height)@\(.refreshRate | tonumber | . * 100 | round / 100)"' <<<"$info")
      scale=$(jq -r '.scale | tonumber | . * 100 | round / 100' <<<"$info")
      transform=$(jq -r '.transform // 0' <<<"$info")
      mirror=$(jq -r 'if (.mirrorOf // "none") != "none" then .mirrorOf else "" end' <<<"$info")
      apply_fields "$output" "$mode" "$position" "$scale" "$transform" "$mirror"
      persist "$output" "$mode" "$position" "$scale" "$transform" "$mirror"
    }

    cmd_layout() {
      local arg name position info mode scale transform mirror expr="" names=() positions=()
      local json
      json=$(active_json) || exit 1
      (( $# > 0 )) || { usage >&2; exit 2; }
      for arg in "$@"; do
        if [[ ! $arg =~ ^([A-Za-z0-9._-]+)=(-?[0-9]+x-?[0-9]+)$ ]]; then
          echo "Invalid layout entry: $arg" >&2
          exit 2
        fi
        name="''${BASH_REMATCH[1]}"
        position="''${BASH_REMATCH[2]}"
        if ! jq -e --arg name "$name" 'any(.[]; .name == $name)' <<<"$json" >/dev/null; then
          echo "No such monitor: $name" >&2
          exit 1
        fi
        names+=("$name")
        positions+=("$position")
        expr+="hl.monitor({ output = \"$name\", position = \"$position\" }) "
      done
      hyprctl eval "$expr" >/dev/null
      # Save using the pre-eval geometry so a slow state refresh cannot write
      # the old position back over the new one.
      for i in "''${!names[@]}"; do
        name="''${names[i]}"
        position="''${positions[i]}"
        info=$(jq -ce --arg name "$name" '.[] | select(.name == $name)' <<<"$json") || continue
        mode=$(jq -r '"\(.width)x\(.height)@\(.refreshRate | tonumber | . * 100 | round / 100)"' <<<"$info")
        scale=$(jq -r '.scale | tonumber | . * 100 | round / 100' <<<"$info")
        transform=$(jq -r '.transform // 0' <<<"$info")
        mirror=$(jq -r 'if (.mirrorOf // "none") != "none" then .mirrorOf else "" end' <<<"$info")
        persist "$name" "$mode" "$position" "$scale" "$transform" "$mirror"
      done
    }

    cmd_mirror() {
      local output=$1 source=$2 info mode position scale transform mirror=""
      safe_output "$output"
      if [[ $source != off ]]; then
        safe_output "$source"
        if ! jq -e --arg name "$source" 'any(.[]; .name == $name)' <<<"$(active_json)" >/dev/null; then
          echo "No such source monitor: $source" >&2
          exit 1
        fi
        mirror=$source
      fi
      # Keep the monitor's own saved geometry when toggling mirroring, so
      # Extend restores the mode/position/scale it had before the mirror.
      if saved_monitor_fields "$output" && [[ -n $saved_mode && -n $saved_position &&
            -n $saved_scale && -n $saved_transform ]]; then
        mode=$saved_mode
        position=$saved_position
        scale=$saved_scale
        transform=$saved_transform
      else
        info=$(monitor_json "$output") || { echo "No such monitor: $output" >&2; exit 1; }
        mode=$(jq -r '"\(.width)x\(.height)@\(.refreshRate | tonumber | . * 100 | round / 100)"' <<<"$info")
        position=$(jq -r '"\(.x)x\(.y)"' <<<"$info")
        scale=$(jq -r '.scale | tonumber | . * 100 | round / 100' <<<"$info")
        transform=$(jq -r '.transform // 0' <<<"$info")
      fi
      persist "$output" "$mode" "$position" "$scale" "$transform" "$mirror"
      # A config reload rebuilds monitor rules cleanly, so clearing a mirror
      # rule does not leave the old mirror field merged into the active rule.
      hyprctl reload >/dev/null
    }

    cmd_keep() {
      local -a fields=()
      [[ -f $pending_file ]] || { echo "No display change to keep" >&2; exit 1; }
      mapfile -t fields <"$pending_file"
      persist "''${fields[0]}" "''${fields[1]}" "''${fields[2]}" "''${fields[3]}" "''${fields[4]}" "''${fields[5]:-}"
      rm -f "$pending_file"
    }

    cmd_revert() {
      rm -f "$pending_file"
      # Reloading rebuilds the monitor rules from the saved settings.
      hyprctl reload >/dev/null
    }

    command="''${1:-}"
    if [[ $command == try ]]; then
      shift
      command="''${1:-}"
      case "$command" in
        scale|mode|rotate) trying=1 ;;
        *) usage >&2; exit 2 ;;
      esac
      for arg in "''${@:4}"; do
        if [[ ! $arg =~ ^([A-Za-z0-9._-]+)=(-?[0-9]+x-?[0-9]+)$ ]]; then
          echo "Invalid layout entry: $arg" >&2
          exit 2
        fi
        if [[ ''${BASH_REMATCH[1]} == "$2" ]]; then
          try_position="''${BASH_REMATCH[2]}"
        else
          beside+="hl.monitor({ output = \"''${BASH_REMATCH[1]}\", position = \"''${BASH_REMATCH[2]}\" }) "
        fi
      done
      set -- "''${@:1:3}"
    fi
    case "$command" in
      keep) cmd_keep ;;
      revert) cmd_revert ;;
      list)
        all_monitors
        ;;
      brightness)
        [[ $# -eq 2 ]] || { usage >&2; exit 2; }
        cmd_brightness "$2"
        ;;
      set-brightness)
        [[ $# -eq 3 ]] || { usage >&2; exit 2; }
        cmd_set_brightness "$2" "$3"
        ;;
      scale)
        [[ $# -eq 3 ]] || { usage >&2; exit 2; }
        cmd_scale "$2" "$3"
        ;;
      mode)
        [[ $# -eq 3 ]] || { usage >&2; exit 2; }
        cmd_mode "$2" "$3"
        ;;
      rotate)
        [[ $# -eq 3 ]] || { usage >&2; exit 2; }
        cmd_rotate "$2" "$3"
        ;;
      position)
        [[ $# -eq 3 ]] || { usage >&2; exit 2; }
        cmd_position "$2" "$3"
        ;;
      layout)
        shift
        cmd_layout "$@"
        ;;
      mirror)
        [[ $# -eq 3 ]] || { usage >&2; exit 2; }
        cmd_mirror "$2" "$3"
        ;;
      -h|--help|"") usage; [[ -n $command ]] || exit 2 ;;
      *) usage >&2; exit 2 ;;
    esac
  '';
}
