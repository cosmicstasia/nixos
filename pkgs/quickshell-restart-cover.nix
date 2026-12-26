{ pkgs }:
# Start the restart cover before quickshell.service stops. The main shell's
# shell.qml touches ~/.runtime/quickshell-main.ready once it is up, which
# makes the cover fade out; the cover also has its own 4s timeout.
pkgs.writeShellApplication {
  name = "quickshell-restart-cover";
  runtimeInputs = [
    pkgs.bash
    pkgs.coreutils
    pkgs.procps
    pkgs.quickshell
    pkgs.systemd
    pkgs.util-linux
  ];
  text = ''
    if [ "''${1:-start}" != "start" ]; then
      echo "usage: quickshell-restart-cover start" >&2
      exit 2
    fi

    runtime="''${XDG_RUNTIME_DIR:-/run/user/$(id -u)}"
    export XDG_RUNTIME_DIR="$runtime"

    # Covers are started with setsid so the service stop leaves them running;
    # clear any leftovers from a previous restart before starting another.
    pkill -KILL -u "$(id -u)" -f -- '(^|/)(qs|quickshell) --config cover( |$)' >/dev/null 2>&1 || true

    display="''${WAYLAND_DISPLAY:-}"
    if [ -z "$display" ]; then
      # Hyprland's home-manager systemd integration imports WAYLAND_DISPLAY
      # into the user manager environment, but fall back to the runtime
      # socket if this service was started without it.
      for sock in "$runtime"/wayland-*; do
        if [ -S "$sock" ]; then
          display="''${sock##*/}"
          break
        fi
      done
    fi
    if [ -z "$display" ]; then
      exit 0
    fi
    case "$display" in
      /*) [ -S "$display" ] || exit 0 ;;
      *) [ -S "$runtime/$display" ] || exit 0 ;;
    esac
    export WAYLAND_DISPLAY="$display"

    # Only cover a live Hyprland session, and never cover the lock screen.
    if ! systemctl --user is-active --quiet hyprland-session.target; then
      exit 0
    fi
    if systemctl --user is-active --quiet lock-screen.service \
      || systemctl --user is-active --quiet lock-screen-fallback.service; then
      exit 0
    fi
    if [ -e "$runtime/quickshell-lock.ready" ]; then
      exit 0
    fi

    # ExecStop= also runs for logout, shutdown, and manual `systemctl stop`.
    # Only run the cover for a restart job so those paths never leave a still
    # of a shell that is not coming back.
    job_type=""
    while read -r _job unit type _state; do
      if [ "$unit" = "quickshell.service" ]; then
        job_type="$type"
        break
      fi
    done < <(systemctl --user list-jobs --no-legend quickshell.service 2>/dev/null || true)
    case "$job_type" in
      *restart*) ;;
      *) exit 0 ;;
    esac

    mkdir -p "$runtime"
    rm -f "$runtime/quickshell-main.ready" "$runtime/quickshell-cover.ready"

    QT_QPA_PLATFORM=wayland \
      QS_DISABLE_FILE_WATCHER=1 \
      QS_NO_RELOAD_POPUP=1 \
      QS_DISABLE_CRASH_HANDLER=1 \
      setsid qs --config cover >/dev/null 2>&1 &
    cover_pid=$!

    # Give the cover a chance to map and capture before the old shell exits.
    i=0
    while [ "$i" -lt 40 ]; do
      if [ -e "$runtime/quickshell-cover.ready" ]; then
        break
      fi
      if ! kill -0 "$cover_pid" 2>/dev/null; then
        break
      fi
      sleep 0.05
      i=$((i + 1))
    done

    # Stop the main process explicitly so ExecStop returns promptly. SIGTERM
    # is a clean exit for systemd, so the service is not marked failed and the
    # restart job proceeds to start the fresh shell while the cover holds the
    # still.
    main_pid="''${MAINPID:-}"
    if [ -z "$main_pid" ]; then
      main_pid="$(systemctl --user show --property=MainPID --value quickshell.service 2>/dev/null || true)"
    fi
    if [ -z "$main_pid" ]; then
      main_pid="$(pgrep -f -- '(^|/)(qs|quickshell) --config main( |$)' | head -n 1 || true)"
    fi
    if [ -n "$main_pid" ] && [ "$main_pid" -gt 1 ] 2>/dev/null; then
      kill -TERM "$main_pid" 2>/dev/null || true
    else
      systemctl --user kill --signal=TERM --kill-whom=main quickshell.service >/dev/null 2>&1 || true
    fi
    exit 0
  '';
}
