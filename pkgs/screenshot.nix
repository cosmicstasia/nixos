{ pkgs, lib, omasnap }:
pkgs.writeShellApplication {
  name = "screenshot";
  runtimeInputs = with pkgs; [
    omasnap
    grim
    slurp
    wl-clipboard
    libnotify
    xdg-user-dirs
    coreutils
    findutils
    tesseract
    hyprpicker
  ];
  text = ''
    pictures="$(xdg-user-dir PICTURES 2>/dev/null || echo "$HOME/Pictures")/Screenshots"
    export OMASNAP_SCREENSHOT_DIR="''${OMASNAP_SCREENSHOT_DIR:-$pictures}"

    newest_png() {
      find "$1" -maxdepth 1 -type f -name '*.png' -printf '%T@ %p\n' 2>/dev/null \
        | sort -nr | head -n 1 | cut -d' ' -f2- || true
    }

    case "''${1:-smart}" in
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
      edit)
        shift || true
        exec omasnap --editor=overlay "$@"
        ;;
      region)
        shift || true
        exec omasnap --capture-region "$@"
        ;;
      screen)
        shift || true
        dir="$OMASNAP_SCREENSHOT_DIR"
        mkdir -p "$dir"
        before="$(newest_png "$dir")"
        code=0
        omasnap --capture-fullscreen --copy --save "$@" || code=$?
        if [[ $code -eq 0 ]]; then
          latest="$(newest_png "$dir")"
          if [[ -n $latest && $latest != "$before" ]]; then
            notify-send -a Screenshot -h "string:image-path:$latest" \
              "Screenshot saved" "''${latest/#$HOME/\~} · copied to clipboard"
          fi
        fi
        exit "$code"
        ;;
      window|windows)
        shift || true
        exec omasnap --capture-window "$@"
        ;;
      scroll)
        shift || true
        exec omasnap --scroll "$@"
        ;;
      smart)
        shift || true
        exec omasnap "$@"
        ;;
      *)
        exec omasnap "$@"
        ;;
    esac
  '';
}
