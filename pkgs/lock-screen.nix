{ pkgs }:
# Launch the Quickshell lock screen once; harmless if it is already up.
# --wait blocks until ext-session-lock has actually secured every output.
# --resume also wakes the running lock screen's auth/clock state after sleep.
pkgs.writeShellScriptBin "lock-screen" ''
  set -u

  pgrep="${pkgs.procps}/bin/pgrep"
  flock="${pkgs.util-linux}/bin/flock"
  sleep="${pkgs.coreutils}/bin/sleep"
  rm="${pkgs.coreutils}/bin/rm"
  date="${pkgs.coreutils}/bin/date"
  qs="${pkgs.quickshell}/bin/qs"

  runtime="''${XDG_RUNTIME_DIR:-/tmp}"
  ready="$runtime/quickshell-lock.ready"
  resume="$runtime/quickshell-lock.resume"
  startup="$runtime/quickshell-lock.lock"

  wait_ready=0
  resume_wake=0
  for arg in "$@"; do
    case "$arg" in
      --wait) wait_ready=1 ;;
      --resume) resume_wake=1; wait_ready=1 ;;
      *)
        echo "lock-screen: unknown option: $arg" >&2
        exit 2
        ;;
    esac
  done

  is_running() {
    "$pgrep" -f -- '(^|/)(qs|quickshell) --config lock( |$)' >/dev/null 2>&1
  }

  mark_resumed() {
    printf '%s\n' "$("$date" +%s%N)" > "$resume" 2>/dev/null || true
  }

  wait_for_lock() {
    # Give a freshly started Quickshell time to map its ext-session-lock
    # surfaces. The compositor reports secure only once every screen is covered.
    i=0
    while [ "$i" -lt 160 ]; do
      if [ -e "$ready" ]; then
        return 0
      fi
      if ! is_running; then
        return 1
      fi
      "$sleep" 0.05
      i=$((i + 1))
    done
    return 1
  }

  # Serialize concurrent triggers (idle timeout, lid close / suspend, power menu).
  exec 9>"$startup"
  if ! "$flock" -w 5 9; then
    echo "lock-screen: timed out waiting for another lock-screen" >&2
    exit 1
  fi

  if is_running; then
    if [ ! -e "$ready" ]; then
      # Another instance is still mapping its surfaces or fading out after an
      # unlock. Wait for it to settle so a lock requested mid-fade is not lost.
      if ! wait_for_lock && is_running; then
        echo "lock-screen: existing lock screen did not become ready" >&2
        exit 1
      fi
    fi
    if is_running && [ -e "$ready" ]; then
      if [ "$resume_wake" -eq 1 ]; then
        mark_resumed
      fi
      exit 0
    fi
  fi

  # Not locked (or the previous instance just exited): start a fresh lock screen.
  "$rm" -f "$ready"
  printf '0\n' > "$resume" 2>/dev/null || true
  "$qs" --config lock 9>&- &

  # Wait until the new process is visible to pgrep before releasing the flock,
  # closing the tiny window where a second trigger could launch a duplicate.
  i=0
  while [ "$i" -lt 40 ] && ! is_running; do
    "$sleep" 0.05
    i=$((i + 1))
  done

  if [ "$wait_ready" -eq 1 ]; then
    if wait_for_lock; then
      if [ "$resume_wake" -eq 1 ]; then
        mark_resumed
      fi
      exit 0
    fi
    echo "lock-screen: timed out waiting for the lock surface" >&2
    exit 1
  fi

  exit 0
''
