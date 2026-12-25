{ pkgs, ... }:
pkgs.writeShellApplication {
  name = "clipboard-ctl";
  runtimeInputs = with pkgs; [
    cliphist
    wl-clipboard
    coreutils
    jq
    gawk
    gnugrep
  ];
  text = ''
    cache_dir="''${XDG_CACHE_HOME:-$HOME/.cache}/dotfiles-clipboard"
    tmp_dir=""

    cleanup() {
      if [[ -n $tmp_dir ]]; then
        rm -rf -- "$tmp_dir"
      fi
    }
    trap cleanup EXIT

    usage() {
      cat <<'EOF'
    Usage:
      clipboard-ctl list
      clipboard-ctl preview <id>
      clipboard-ctl text <id>
      clipboard-ctl copy <id>
      clipboard-ctl delete <id>
      clipboard-ctl clear
    EOF
    }

    ensure_tmp() {
      if [[ -z $tmp_dir ]]; then
        tmp_dir=$(mktemp -d)
      fi
    }

    format_mime() {
      case "$1" in
        png) printf 'image/png' ;;
        jpeg|jpg) printf 'image/jpeg' ;;
        gif) printf 'image/gif' ;;
        bmp) printf 'image/bmp' ;;
        tiff|tif) printf 'image/tiff' ;;
        *) printf 'application/octet-stream' ;;
      esac
    }

    format_ext() {
      case "$1" in
        png) printf 'png' ;;
        jpeg|jpg) printf 'jpg' ;;
        gif) printf 'gif' ;;
        bmp) printf 'bmp' ;;
        tiff|tif) printf 'tiff' ;;
        *) printf 'bin' ;;
      esac
    }

    entry_format=""
    entry_line() {
      local wanted=$1
      local id rest
      entry_format=""
      while IFS=$'\t' read -r id rest; do
        if [[ $id == "$wanted" ]]; then
          if [[ $rest =~ ^\[\[[[:space:]]binary[[:space:]]data[[:space:]]+.*[[:space:]]([A-Za-z0-9]+)[[:space:]]+[0-9]+x[0-9]+[[:space:]]\]\]$ ]]; then
            entry_format="''${BASH_REMATCH[1]}"
          fi
          return 0
        fi
      done < <(cliphist list 2>/dev/null)
      return 1
    }

    remove_cache() {
      local id=$1
      if [[ -d $cache_dir ]]; then
        local files=()
        shopt -s nullglob
        files=("$cache_dir/$id".*)
        shopt -u nullglob
        if (( ''${#files[@]} > 0 )); then
          rm -f -- "''${files[@]}"
        fi
      fi
    }

    hide_id() {
      ensure_tmp
      printf '%s\n' "$1" >> "$tmp_dir/hidden"
    }

    remove_entry() {
      local id=$1
      hide_id "$id"
      printf '%s\n' "$id" | cliphist delete >/dev/null 2>&1 || true
      remove_cache "$id"
    }

    filter_sensitive() {
      local types current candidate
      types=$(timeout 2s wl-paste --list-types 2>/dev/null || true)
      if ! grep -q '^x-kde-passwordManagerHint' <<<"$types"; then
        return 0
      fi

      ensure_tmp
      current="$tmp_dir/current"
      candidate="$tmp_dir/candidate"
      local is_image=false mime=""
      if grep -q '^image/' <<<"$types"; then
        is_image=true
        mime=$(grep -m1 '^image/' <<<"$types")
        timeout 2s wl-paste --type "$mime" > "$current" 2>/dev/null || return 0
      else
        timeout 2s wl-paste --type text --no-newline > "$current" 2>/dev/null || return 0
      fi
      if [[ ! -s $current ]]; then
        return 0
      fi

      local current_text
      current_text=$(cat "$current" 2>/dev/null || true)
      local id rest candidate_text
      while IFS=$'\t' read -r id rest; do
        [[ -n $id ]] || continue
        if [[ $is_image == true ]]; then
          if cliphist decode "$id" 2>/dev/null | cmp -s - "$current"; then
            remove_entry "$id"
          fi
        elif cliphist decode "$id" > "$candidate" 2>/dev/null; then
          if cmp -s "$candidate" "$current"; then
            remove_entry "$id"
          else
            candidate_text=$(cat "$candidate" 2>/dev/null || true)
            if [[ -n $current_text && $candidate_text == "$current_text" ]]; then
              remove_entry "$id"
            fi
          fi
        fi
      done < <(cliphist list 2>/dev/null)
    }

    list_entries() {
      filter_sensitive
      ensure_tmp
      local hidden_file="$tmp_dir/hidden"
      local lines_file="$tmp_dir/list"
      local id preview format mime
      cliphist list 2>/dev/null > "$lines_file" || true
      {
        while IFS=$'\t' read -r id preview; do
          [[ -n $id ]] || continue
          if [[ -f $hidden_file ]] && grep -qx "$id" "$hidden_file"; then
            continue
          fi
          if [[ $preview =~ ^\[\[[[:space:]]binary[[:space:]]data[[:space:]]+.*[[:space:]]([A-Za-z0-9]+)[[:space:]]+[0-9]+x[0-9]+[[:space:]]\]\]$ ]]; then
            format="''${BASH_REMATCH[1]}"
            mime=$(format_mime "$format")
            jq -cn \
              --arg id "$id" \
              --arg kind "image" \
              --arg preview "$preview" \
              --arg mime "$mime" \
              '{id:$id,kind:$kind,preview:$preview,mime:$mime}'
          else
            jq -cn \
              --arg id "$id" \
              --arg kind "text" \
              --arg preview "$preview" \
              '{id:$id,kind:$kind,preview:$preview}'
          fi
        done < "$lines_file"
      } | jq -s '.'
    }

    preview_entry() {
      local id="''${1:-}"
      [[ -n $id ]] || {
        usage >&2
        exit 2
      }
      entry_line "$id" || {
        echo "Clipboard entry not found" >&2
        exit 1
      }
      [[ -n $entry_format ]] || {
        echo "Clipboard entry is not an image" >&2
        exit 1
      }
      local ext target tmp
      ext=$(format_ext "$entry_format")
      mkdir -p "$cache_dir"
      target="$cache_dir/$id.$ext"
      if [[ ! -s $target ]]; then
        ensure_tmp
        tmp=$(mktemp "$cache_dir/.tmp.XXXXXX")
        if ! cliphist decode "$id" > "$tmp" 2>/dev/null; then
          rm -f -- "$tmp"
          echo "Could not decode clipboard entry" >&2
          exit 1
        fi
        mv -f -- "$tmp" "$target"
      fi
      printf '%s\n' "$target"
    }

    text_entry() {
      local id="''${1:-}"
      [[ -n $id ]] || {
        usage >&2
        exit 2
      }
      cliphist decode "$id" 2>/dev/null
    }

    copy_entry() {
      local id="''${1:-}"
      [[ -n $id ]] || {
        usage >&2
        exit 2
      }
      entry_line "$id" || {
        echo "Clipboard entry not found" >&2
        exit 1
      }
      if [[ -n $entry_format ]]; then
        local mime
        mime=$(format_mime "$entry_format")
        cliphist decode "$id" 2>/dev/null | wl-copy --type "$mime"
      else
        cliphist decode "$id" 2>/dev/null | wl-copy
      fi
    }

    delete_entry() {
      local id="''${1:-}"
      [[ -n $id ]] || {
        usage >&2
        exit 2
      }
      printf '%s\n' "$id" | cliphist delete
      remove_cache "$id"
    }

    clear_all() {
      cliphist wipe
      if [[ -d $cache_dir ]]; then
        local files=()
        shopt -s nullglob
        files=("$cache_dir"/* "$cache_dir"/.[!.]* "$cache_dir"/..?*)
        shopt -u nullglob
        if (( ''${#files[@]} > 0 )); then
          rm -rf -- "''${files[@]}"
        fi
      fi
    }

    case "''${1:-}" in
      list) list_entries ;;
      preview)
        shift
        preview_entry "$@"
        ;;
      text)
        shift
        text_entry "$@"
        ;;
      copy)
        shift
        copy_entry "$@"
        ;;
      delete)
        shift
        delete_entry "$@"
        ;;
      clear) clear_all ;;
      *)
        usage >&2
        exit 2
        ;;
    esac
  '';
}
