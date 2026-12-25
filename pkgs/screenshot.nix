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
    tesseract
    hyprpicker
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
      text)
        region=$(slurp) || exit 0
        tmp=$(mktemp --suffix=.png)
        trap 'rm -f -- "$tmp"' EXIT
        grim -g "$region" "$tmp" || exit 1
        if ! text=$(tesseract "$tmp" stdout --oem 1 --psm 6 \
          -l "''${SCREENSHOT_OCR_LANGS:-eng}" --dpi 300 \
          -c preserve_interword_spaces=1 2>/dev/null); then
          notify-send -a Screenshot -u low "OCR failed" "Could not recognise text in the selected region"
          exit 1
        fi
        if [[ -n $text ]]; then
          printf '%s' "$text" | wl-copy
          notify-send -a Screenshot "Text copied" "Recognised text copied to clipboard"
        else
          notify-send -a Screenshot -u low "No text found" "Nothing recognisable in the selected region"
        fi
        exit 0
        ;;
      color)
        color=$(hyprpicker -a -b 2>/dev/null) || exit 0
        if [[ -n $color ]]; then
          notify-send -a Screenshot "Color copied" "$color"
        fi
        exit 0
        ;;
      *) echo "usage: screenshot [edit|region|screen|text|color]" >&2; exit 2 ;;
    esac
    if [ -f "$file" ]; then
      wl-copy --type image/png < "$file"
      notify-send -a Screenshot -h "string:image-path:$file" \
        "Screenshot saved" "''${file/#$HOME/\~} · copied to clipboard"
    fi
  '';
}
