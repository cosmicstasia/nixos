{ pkgs, lib, ... }:
pkgs.writeShellApplication {
  name = "screenrec";
  runtimeInputs = with pkgs; [
    wf-recorder
    slurp
    libnotify
    procps
    xdg-user-dirs
    coreutils
  ];
  text = ''
    last="''${XDG_RUNTIME_DIR:-/tmp}/screenrec-last"
    if pkill -INT -x wf-recorder; then
      notify-send -a "Screen recording" "Recording saved" "$(cat "$last" 2>/dev/null || echo)"
      exit 0
    fi
    dir="$(xdg-user-dir VIDEOS 2>/dev/null || echo "$HOME/Videos")/Recordings"
    mkdir -p "$dir"
    file="$dir/$(date +%Y-%m-%d_%H-%M-%S).mp4"
    region=$(slurp) || exit 0
    echo "''${file/#$HOME/\~}" > "$last"
    notify-send -a "Screen recording" "Recording…" "SUPER+Shift+R to stop"
    exec wf-recorder -g "$region" -f "$file"
  '';
}
