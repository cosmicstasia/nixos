{ pkgs, lib, ... }:
# Screen recording with optional desktop audio, microphone audio and a live
# webcam overlay. The default command toggles a region recording with no audio;
# flags add audio/webcam for the Capture menu entries and launcher commands.
# State lives under the user runtime directory so stop/status always act on the
# recorder this script started.
pkgs.writeShellApplication {
  name = "screenrec";
  runtimeInputs = with pkgs; [
    wf-recorder
    slurp
    libnotify
    procps
    xdg-user-dirs
    coreutils
    jq
    hyprland
    mpv
    pulseaudio
    v4l-utils
    gawk
    gnugrep
  ];
  text = ''
    set +e

    desktop_audio=false
    microphone_audio=false
    webcam=false
    webcam_device=""
    webcam_size="medium"
    fullscreen=false
    stop_recording=false
    status=false

    usage() {
      cat <<'EOF'
    Usage: screenrec [options]

      --with-desktop-audio       Include desktop playback audio
      --with-microphone-audio    Include microphone audio
      --with-webcam              Show a webcam overlay in the recording
      --webcam-device=DEVICE     Webcam device (default: first capture device)
      --webcam-size=SIZE         Overlay size: small, medium (default), large
      --fullscreen               Record the focused monitor instead of a region
      --stop-recording           Stop and save the active recording
      --status                   Exit 0 while a recording is running
      -h, --help                 Show this help
    EOF
    }

    for arg in "$@"; do
      case "$arg" in
        --with-desktop-audio) desktop_audio=true ;;
        --with-microphone-audio|--with-mic|--mic) microphone_audio=true ;;
        --with-webcam|--webcam) webcam=true ;;
        --webcam-device=*) webcam_device="''${arg#*=}" ;;
        --webcam-size=*) webcam_size="''${arg#*=}" ;;
        --fullscreen) fullscreen=true ;;
        --stop-recording|--stop) stop_recording=true ;;
        --status) status=true ;;
        -h|--help) usage; exit 0 ;;
        *) echo "screenrec: unknown option: $arg" >&2; usage >&2; exit 2 ;;
      esac
    done

    case "$webcam_size" in
      small|medium|large) ;;
      *) echo "screenrec: invalid webcam size: $webcam_size" >&2; exit 2 ;;
    esac

    runtime_dir="''${SCREENREC_RUNTIME_DIR:-''${XDG_RUNTIME_DIR:-''${XDG_STATE_HOME:-$HOME/.local/state}/dotfiles}}/screenrec"
    mkdir -p "$runtime_dir" || exit 1
    pid_file="$runtime_dir/recorder.pid"
    file_state="$runtime_dir/current-file"
    last_file="$runtime_dir/last-file"
    webcam_pid_file="$runtime_dir/webcam.pid"
    pa_modules_file="$runtime_dir/pa-modules"
    sink_name="dotfiles_screenrec_$$"

    recorder_pid() {
      local pid=""
      if [[ -r $pid_file ]]; then
        IFS= read -r pid < "$pid_file"
      fi
      if [[ $pid =~ ^[0-9]+$ ]] && [[ -r /proc/$pid/comm ]]; then
        local comm=""
        IFS= read -r comm < "/proc/$pid/comm"
        if [[ $comm == "wf-recorder" ]]; then
          printf '%s\n' "$pid"
          return 0
        fi
      fi
      pid=$(pgrep -x wf-recorder 2>/dev/null | head -n 1)
      if [[ -n $pid ]]; then
        printf '%s\n' "$pid"
        return 0
      fi
      return 1
    }

    cleanup_audio() {
      if [[ -f $pa_modules_file ]]; then
        local m
        while IFS= read -r m; do
          [[ -n $m ]] && pactl unload-module "$m" >/dev/null 2>&1
        done < <(tac "$pa_modules_file")
        rm -f "$pa_modules_file"
      fi
    }

    cleanup_webcam() {
      if [[ -f $webcam_pid_file ]]; then
        local pid=""
        IFS= read -r pid < "$webcam_pid_file"
        if [[ $pid =~ ^[0-9]+$ ]]; then
          kill "$pid" >/dev/null 2>&1
        fi
        rm -f "$webcam_pid_file"
      fi
    }

    clear_state() {
      rm -f "$pid_file" "$file_state"
    }

    stop_active() {
      local pid=""
      pid=$(recorder_pid)
      if [[ -z $pid ]]; then
        cleanup_webcam
        cleanup_audio
        clear_state
        return 0
      fi

      kill -INT "$pid" >/dev/null 2>&1
      local waited=0
      while (( waited < 50 )); do
        kill -0 "$pid" >/dev/null 2>&1 || break
        sleep 0.1
        waited=$((waited + 1))
      done
      if kill -0 "$pid" >/dev/null 2>&1; then
        kill -KILL "$pid" >/dev/null 2>&1
      fi

      local file=""
      if [[ -f $file_state ]]; then
        IFS= read -r file < "$file_state"
      fi
      cleanup_webcam
      cleanup_audio
      clear_state

      if [[ -n $file && -f $file ]]; then
        printf '%s\n' "$file" > "$last_file"
        notify-send -a "Screen recording" "Recording saved" "''${file/#$HOME/\~}"
      fi
      return 0
    }

    if [[ $status == true ]]; then
      if recorder_pid >/dev/null; then
        exit 0
      fi
      exit 1
    fi

    if [[ $stop_recording == true ]]; then
      stop_active
      exit 0
    fi

    if recorder_pid >/dev/null; then
      stop_active
      exit 0
    fi

    videos="$(xdg-user-dir VIDEOS 2>/dev/null || echo "$HOME/Videos")"
    output_dir="''${SCREENREC_DIR:-$videos/Recordings}"
    if ! mkdir -p "$output_dir"; then
      notify-send -u critical -a "Screen recording" "Recording directory unavailable" "$output_dir"
      exit 1
    fi

    anchor_x=0
    anchor_y=0
    anchor_width=0
    anchor_height=0
    target_args=()

    if [[ $fullscreen == true ]]; then
      monitor_json=$(hyprctl monitors -j 2>/dev/null | jq -cer 'first(.[] | select(.focused == true)) // empty' 2>/dev/null)
      if [[ -z $monitor_json ]]; then
        notify-send -u critical -a "Screen recording" "No focused display" "Could not find the active monitor"
        exit 1
      fi
      monitor_name=$(jq -r '.name' <<<"$monitor_json")
      read -r anchor_x anchor_y anchor_width anchor_height < <(
        jq -r '[.x, .y, ((.width / (.scale // 1)) | floor), ((.height / (.scale // 1)) | floor)] | @tsv' <<<"$monitor_json"
      )
      target_args=(-o "$monitor_name")
    else
      region=$(slurp 2>/dev/null) || exit 0
      [[ -n $region ]] || exit 0
      if [[ ! $region =~ ^-?[0-9]+,-?[0-9]+[[:space:]][0-9]+x[0-9]+$ ]]; then
        notify-send -u critical -a "Screen recording" "Invalid selection" "Could not use the selected screen region"
        exit 1
      fi
      read -r anchor_x anchor_y anchor_width anchor_height < <(
        awk -F'[ ,x]+' '{print $1, $2, $3, $4}' <<<"$region"
      )
      target_args=(-g "$region")
    fi

    find_webcam() {
      if [[ -n $webcam_device ]]; then
        if [[ -e $webcam_device ]]; then
          printf '%s\n' "$webcam_device"
          return 0
        fi
        return 1
      fi
      local device info caps
      for device in /dev/video*; do
        [[ -e $device ]] || continue
        info=$(v4l2-ctl --device "$device" --info 2>/dev/null) || continue
        caps=$(awk '/Device Caps/{inspect=1; next} inspect' <<<"$info")
        if grep -q 'Video Capture' <<<"$caps" && ! grep -q 'I/O MC' <<<"$caps"; then
          printf '%s\n' "$device"
          return 0
        fi
      done
      return 1
    }

    start_webcam_overlay() {
      local device=""
      device=$(find_webcam)
      if [[ -z $device ]]; then
        notify-send -u critical -a "Screen recording" "No webcam found" "No capture-capable /dev/video device is available"
        return 1
      fi

      mpv --no-config --no-audio --no-osc --no-input-default-bindings \
        --force-window=yes --title=WebcamOverlay --border=no \
        --really-quiet --profile=low-latency \
        '--vf=lavfi=[crop=ih*8/9:ih]' "av://v4l2:$device" >/dev/null 2>&1 &
      local webcam_pid=$!
      printf '%s\n' "$webcam_pid" > "$webcam_pid_file"

      local client_json="" address="" attempt=0
      while (( attempt < 40 )); do
        client_json=$(hyprctl clients -j 2>/dev/null | jq -cer 'first(.[] | select(.title == "WebcamOverlay")) // empty' 2>/dev/null)
        [[ -n $client_json ]] && break
        kill -0 "$webcam_pid" >/dev/null 2>&1 || break
        sleep 0.05
        attempt=$((attempt + 1))
      done
      if [[ -z $client_json ]]; then
        cleanup_webcam
        notify-send -u critical -a "Screen recording" "Could not start webcam overlay" "The webcam preview window did not open"
        return 1
      fi

      address=$(jq -r '.address' <<<"$client_json")
      local margin=32
      local scale_height=$anchor_height
      local available_width=$((anchor_width - 2 * margin))
      if (( available_width > 0 && scale_height * 3 / 10 > available_width )); then
        scale_height=$((available_width * 10 / 3))
      fi

      local target_height target_width
      case "$webcam_size" in
        small) target_height=$(((scale_height * 9 + 25) / 50)) ;;
        large) target_height=$(((scale_height * 27 + 40) / 80)) ;;
        *) target_height=$(((scale_height + 2) / 4)) ;;
      esac
      target_width=$(((target_height * 8 + 4) / 9))
      local target_x=$((anchor_x + anchor_width - target_width - margin))
      local target_y=$((anchor_y + anchor_height - target_height - margin))
      (( target_x < anchor_x + margin )) && target_x=$((anchor_x + margin))
      (( target_y < anchor_y + margin )) && target_y=$((anchor_y + margin))

      local window="address:$address"
      hyprctl dispatch "hl.dsp.window.resize({ window = \"$window\", x = $target_width, y = $target_height })" >/dev/null 2>&1
      hyprctl dispatch "hl.dsp.window.move({ window = \"$window\", x = $target_x, y = $target_y })" >/dev/null 2>&1
      sleep 0.4
      return 0
    }

    audio_device=""
    resolve_audio() {
      local sink="" source=""
      [[ $desktop_audio == true ]] && sink=$(pactl get-default-sink 2>/dev/null)
      [[ $microphone_audio == true ]] && source=$(pactl get-default-source 2>/dev/null)
      [[ $source == "@DEFAULT_SOURCE@" ]] && source=""

      if [[ $desktop_audio == true && -z $sink ]]; then
        notify-send -u critical -a "Screen recording" "Desktop audio unavailable" "Could not find the default audio sink"
        desktop_audio=false
      fi
      if [[ $microphone_audio == true && -z $source ]]; then
        notify-send -u critical -a "Screen recording" "Microphone unavailable" "Could not find the default microphone"
        microphone_audio=false
      fi

      if [[ $desktop_audio == true && $microphone_audio == true ]]; then
        local m=""
        if m=$(pactl load-module module-null-sink sink_name="$sink_name" sink_properties="device.description=Screen_recording" 2>/dev/null); then
          printf '%s\n' "$m" >> "$pa_modules_file"
          if m=$(pactl load-module module-loopback source="$sink.monitor" sink="$sink_name" latency_msec=20 2>/dev/null); then
            printf '%s\n' "$m" >> "$pa_modules_file"
          else
            sink=""
          fi
          if m=$(pactl load-module module-loopback source="$source" sink="$sink_name" latency_msec=20 2>/dev/null); then
            printf '%s\n' "$m" >> "$pa_modules_file"
          else
            source=""
          fi
          if [[ -n $sink && -n $source ]]; then
            audio_device="$sink_name.monitor"
            return 0
          fi
          cleanup_audio
        fi
      fi

      if [[ -n $source ]]; then
        audio_device="$source"
      elif [[ -n $sink ]]; then
        audio_device="$sink.monitor"
      fi
      return 0
    }

    resolve_audio

    if [[ $webcam == true ]]; then
      start_webcam_overlay || { cleanup_audio; exit 1; }
    fi

    file="$output_dir/screenrecording-$(date +%Y-%m-%d_%H-%M-%S).mp4"
    rec_args=(-D -r 60 -R 48000)
    if [[ -n $audio_device ]]; then
      rec_args+=("--audio=$audio_device")
    fi

    wf-recorder "''${rec_args[@]}" "''${target_args[@]}" -f "$file" >/dev/null 2>&1 &
    rec_pid=$!

    started=false
    local_i=0
    while (( local_i < 75 )); do
      kill -0 "$rec_pid" >/dev/null 2>&1 || break
      if [[ -f $file ]]; then
        started=true
        break
      fi
      sleep 0.1
      ((local_i++))
    done

    if [[ $started != true ]] || ! kill -0 "$rec_pid" >/dev/null 2>&1; then
      kill -KILL "$rec_pid" >/dev/null 2>&1
      cleanup_webcam
      cleanup_audio
      rm -f "$file"
      notify-send -u critical -a "Screen recording" "Recording failed" "wf-recorder could not start"
      exit 1
    fi

    printf '%s\n' "$rec_pid" > "$pid_file"
    printf '%s\n' "$file" > "$file_state"

    detail="Screen"
    if [[ $webcam == true ]]; then
      detail="$detail + webcam"
    fi
    if [[ $microphone_audio == true ]]; then
      detail="$detail + mic"
    elif [[ $desktop_audio == true ]]; then
      detail="$detail + audio"
    fi
    notify-send -a "Screen recording" "Recording…" "$detail · SUPER+Shift+R to stop"
  '';
}
