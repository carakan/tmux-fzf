#!/usr/bin/env bash

CURRENT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$CURRENT_DIR/.envs"

# get front end list — TMUX_FZF_MENU is a list of item/command pairs
# separated by \n: odd lines are the choices, the line after each is the
# command it runs. One awk pass reads the choices; the old head/tail/wc loop
# forked four processes per pair.
tmux_fzf_menu_origin=$TMUX_FZF_MENU
front_end_list=$(echo -e "$tmux_fzf_menu_origin" | awk 'NR % 2 == 1')

target=$(printf "%s\n[cancel]" "$front_end_list" | fzf)

[[ "$target" == "[cancel]" || -z "$target" ]] && exit
# get the next line in $TMUX_FZF_MENU and execute — exact match on the item
# line (the old sed "/$target/" treated the item as a regex, so an item with
# . or / could pick the wrong command), and the line after it is the command
menu_cmd=$(echo -e "$tmux_fzf_menu_origin" | awk -v t="$target" '$0 == t { if ((getline) > 0) print; exit }')

# menu_cmd is exactly one line (the awk getline above); xargs -I{} only ever
# passed that single line as one argument — call it directly
if [[ -n "$menu_cmd" ]]; then
    if [[ -z "$TMUX_FZF_MENU_POPUP" ]]; then
        tmux -c "$menu_cmd"
    else
        tmux popup \
            -xC \
            -yC \
            -w"${TMUX_FZF_MENU_POPUP_WIDTH:-50%}" \
            -h"${TMUX_FZF_MENU_POPUP_HEIGHT:-50%}" \
            "$menu_cmd" || true
    fi
fi
