#!/usr/bin/env bash

set -euo pipefail

for dependency in herdr jq fzf; do
  if ! command -v "$dependency" >/dev/null 2>&1; then
    printf 'herdr-sesh: missing dependency: %s\n' "$dependency" >&2
    exit 1
  fi
done

workspace_json="$(herdr workspace list)"
rows="$({
  jq -r '
    .result.workspaces[] |
    [
      .workspace_id,
      (if .focused then "●" else " " end),
      (.label // .workspace_id),
      ("#" + (.number | tostring)),
      ((.tab_count | tostring) + if .tab_count == 1 then " tab" else " tabs" end),
      ((.pane_count | tostring) + if .pane_count == 1 then " pane" else " panes" end),
      (.agent_status // "idle")
    ] | @tsv
  ' <<<"$workspace_json"
} )"

[[ -n "$rows" ]] || exit 0

selection="$({
  printf '%s\n' "$rows" |
    fzf \
      --ansi \
      --cycle \
      --delimiter=$'\t' \
      --with-nth=2.. \
      --nth=2.. \
      --layout=reverse \
      --info=inline-right \
      --prompt='⚡  ' \
      --pointer='▶' \
      --header='Search Herdr workspaces · Enter to switch · Esc to close' \
      --border=rounded \
      --color='fg:-1,bg:-1,fg+:-1:bold,bg+:-1,hl:1,hl+:1,header:-1:dim,info:5,prompt:5,pointer:4,marker:4,spinner:4'
} )" || exit 0

workspace_id="${selection%%$'\t'*}"
[[ -n "$workspace_id" ]] || exit 0

herdr workspace focus "$workspace_id" >/dev/null
