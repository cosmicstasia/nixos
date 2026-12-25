{ pkgs, ... }:
# Minimize a Hyprland window to the dock's special:minimized workspace and
# remember the workspace it came from, so the dock can bring it back. The
# restore-all subcommand returns every parked window after the dock is turned
# off or hidden.
pkgs.writeShellApplication {
  name = "dotfiles-window-minimize";
  runtimeInputs = with pkgs; [
    hyprland
    jq
    coreutils
  ];
  text = ''
    set -u

    tag_prefix="dotfiles-minimized-from-"

    restore_all() {
      local clients address workspace
      clients=$(hyprctl clients -j 2>/dev/null) || return 0
      while IFS=$'\t' read -r address workspace; do
        [[ -n $address ]] || continue
        workspace="''${workspace:-1}"
        hyprctl dispatch "hl.dsp.window.move({ workspace = \"$workspace\", follow = false, window = \"address:$address\" })" >/dev/null 2>&1 || true
      done < <(jq -r --arg prefix "$tag_prefix" '
        .[] | select(.workspace.name == "special:minimized")
        | [.address,
           (first((.tags // [])[] | select(startswith($prefix)) | ltrimstr($prefix)) // "1")]
        | @tsv
      ' <<<"$clients")
    }

    if [[ ''${1:-} == "restore-all" ]]; then
      restore_all
      exit 0
    fi

    if [[ -n ''${1:-} ]]; then
      address=$1
      workspace=$(hyprctl clients -j 2>/dev/null | jq -r --arg address "$address" 'first(.[] | select(.address == $address) | .workspace.id) // empty')
    else
      read -r address workspace < <(hyprctl activewindow -j 2>/dev/null | jq -r '"\(.address // "") \(.workspace.id // "")"')
    fi

    [[ -n $address && $workspace =~ ^[0-9]+$ ]] || exit 1

    if clients=$(hyprctl clients -j 2>/dev/null); then
      while IFS= read -r tag; do
        [[ $tag == "$tag_prefix"* ]] || continue
        [[ $tag == "$tag_prefix$workspace" ]] && continue
        hyprctl dispatch "hl.dsp.window.tag({ tag = \"-$tag\", window = \"address:$address\" })" >/dev/null 2>&1 || true
      done < <(jq -r --arg address "$address" '.[] | select(.address == $address) | (.tags // [])[]' <<<"$clients")
    fi

    hyprctl dispatch "hl.dsp.window.tag({ tag = \"+$tag_prefix$workspace\", window = \"address:$address\" })" >/dev/null
    hyprctl dispatch "hl.dsp.window.move({ workspace = \"special:minimized\", follow = false, window = \"address:$address\" })" >/dev/null

    # Return focus to the original workspace without moving the pointer.
    hyprctl eval "
      local focus = hl.dsp.focus({ workspace = \"$workspace\" })
      if hl.get_config('cursor.no_warps') then
        return hl.dispatch(focus)
      end
      hl.config({ cursor = { no_warps = true } })
      local ok, result = pcall(hl.dispatch, focus)
      hl.config({ cursor = { no_warps = false } })
      if not ok then
        error(result)
      end
      return result
    " >/dev/null 2>&1 || true
  '';
}
