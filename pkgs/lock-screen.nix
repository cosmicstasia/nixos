{ writeShellApplication, coreutils, libnotify, systemd, util-linux }:
# Lock the session and only return once every screen is covered.
#
# The lock screen runs as lock-screen.service (home/gui/session.nix), so systemd
# knows whether it is up, restarts it after a crash, and nothing that asked for
# the lock can take it down again. If it cannot start, lock-screen-fallback
# (swaylock) locks instead. --resume also refreshes a running lock after sleep.
writeShellApplication {
  name = "lock-screen";
  runtimeInputs = [ coreutils libnotify systemd util-linux ];
  text = ''
    runtime="''${XDG_RUNTIME_DIR:-/run/user/$(id -u)}"
    # Written once the compositor confirms the lock, removed when it ends.
    ready="$runtime/quickshell-lock.ready"
    resume="$runtime/quickshell-lock.resume"
    main=lock-screen.service
    fallback=lock-screen-fallback.service

    wake=0
    for arg in "$@"; do
      case "$arg" in
        --wait) ;; # always waits; kept for existing callers
        --resume) wake=1 ;;
        *)
          echo "lock-screen: unknown option: $arg" >&2
          exit 2
          ;;
      esac
    done

    state() { systemctl --user show -P ActiveState "$1"; }

    locked() {
      [ -e "$ready" ] || return 1
      systemctl --user is-active --quiet "$main" || systemctl --user is-active --quiet "$fallback"
    }

    finish() {
      if [ "$wake" = 1 ]; then date +%s%N >"$resume" || true; fi
      exit 0
    }

    # Up to four seconds: locked, or the lock screen has ended.
    settle() {
      local _
      for _ in $(seq 80); do
        if locked; then return 0; fi
        case "$(state "$main")" in
          inactive|failed) return 1 ;;
        esac
        sleep 0.05
      done
      return 1
    }

    # One request at a time (idle timeout, lid, power menu).
    exec 9>"$runtime/quickshell-lock.lock"
    flock -w 5 9 || echo "lock-screen: another request is still running" >&2

    # An active service without the ready file is starting, or fading out after
    # an unlock. Let that finish so a lock requested mid-fade is not lost.
    if settle; then finish; fi

    systemctl --user reset-failed "$main" "$fallback" 2>/dev/null || true
    if systemctl --user start "$main" && settle; then finish; fi

    echo "lock-screen: the lock screen did not start, using the fallback" >&2
    if systemctl --user start "$fallback" && locked; then
      notify-send -u critical "Lock screen problem" \
        "The backup lock screen was used. See: journalctl --user -u lock-screen" || true
      finish
    fi
    notify-send -u critical "The screen is NOT locked" \
      "Neither lock screen could start. See: journalctl --user -u lock-screen" || true
    exit 1
  '';
}
