{ pkgs, lib, ... }:
pkgs.writeShellApplication {
  name = "screenshot";
  runtimeInputs = with pkgs; [
    grim
    slurp
    satty
    wl-clipboard
    libnotify
    xdg-user-dirs
    coreutils
  ];
  text = ''
    dir="$(xdg-user-dir PICTURES 2>/dev/null || echo "$HOME/Pictures")/Screenshots"
    mkdir -p "$dir"
    file="$dir/$(date +%Y-%m-%d_%H-%M-%S).png"
    case "''${1:-edit}" in
      edit)
        region=$(slurp) || exit 0
        grim -g "$region" - | satty --filename - --output-filename "$file" \
          --early-exit --copy-command wl-copy ;;
      region)
        region=$(slurp) || exit 0
        grim -g "$region" "$file" ;;
      screen)
        grim "$file" ;;
      *) echo "usage: screenshot [edit|region|screen]" >&2; exit 2 ;;
    esac
    if [ -f "$file" ]; then
      wl-copy --type image/png < "$file"
      notify-send -a Screenshot -h "string:image-path:$file" \
        "Screenshot saved" "''${file/#$HOME/\~} · copied to clipboard"
    fi
  '';
}
