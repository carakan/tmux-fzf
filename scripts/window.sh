#!/usr/bin/env bash

CURRENT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$CURRENT_DIR/.envs"

current_window_origin=$(tmux display-message -p $TMUX_FZF_CLIENT_ARG '#S:#I: #{window_name}')
current_window=$(tmux display-message -p $TMUX_FZF_CLIENT_ARG '#S:#I:')

if [[ -z  "$TMUX_FZF_WINDOW_FILTER" ]]; then
  window_filter="-a"
else
  window_filter="-f \"$TMUX_FZF_WINDOW_FILTER\""
fi

if [[ -z "$TMUX_FZF_WINDOW_FORMAT" ]]; then
    windows=$(tmux list-windows $window_filter)
else
    windows=$(tmux list-windows $window_filter -F "#S:#{window_index}: $TMUX_FZF_WINDOW_FORMAT")
fi

if [[ -z "$1" ]]; then
    action=$(printf "switch\nlink\nmove\nswap\nrename\nkill\n[cancel]" | fzf --header 'Select an action.')
else
    action="$1"
fi

[[ "$action" == "[cancel]" || -z "$action" ]] && exit
if [[ "$action" == "link" || "$action" == "move" ]]; then
    # link-window and move-window differ only in the tmux subcommand: one
    # picker pass, then "$action"-window. (The old branches each computed a
    # last_win_num that nothing ever read.)
    # the default display format is "[session] …" — strip it in bash
    cur_ses=$(tmux display-message -p $TMUX_FZF_CLIENT_ARG)
    cur_ses="${cur_ses#\[}"
    cur_ses="${cur_ses%%]*}"
    windows=$(echo "$windows" | grep -v "^$cur_ses")
    src_win_origin=$(printf "%s\n[cancel]" "$windows" | fzf --header 'Select source window.' "${TMUX_FZF_PREVIEW_OPTIONS[@]}")
    [[ "$src_win_origin" == "[cancel]" || -z "$src_win_origin" ]] && exit
    src_win="${src_win_origin%%: *}"
    tmux "$action"-window -a -s "$src_win" -t "$cur_ses"
else
    if [[ "$action" == "kill" ]]; then
        fzf_header=(--header 'Select target window(s). Press TAB to mark multiple items.')
    else
        fzf_header=(--header 'Select target window.')
    fi
    if [[ "$action" != "switch" ]]; then
        target_origin=$(printf "[current]\n%s\n[cancel]" "$windows" | fzf "${fzf_header[@]}" "${TMUX_FZF_PREVIEW_OPTIONS[@]}")
        # prefix splice: & in a window name is the matched text in both sed
        # and ${var/pat/repl}
        if [[ "$target_origin" == "[current]"* ]]; then
            target_origin="$current_window_origin${target_origin#\[current\]}"
        fi
    else
        if [ "$(tmux_fzf_include_current "$TMUX_FZF_SWITCH_CURRENT_WINDOW")" = "0" ]; then
            windows=$(echo "$windows" | grep -v "^$current_window")
        fi
        target_origin=$(printf "%s\n[cancel]" "$windows" | fzf "${fzf_header[@]}" "${TMUX_FZF_PREVIEW_OPTIONS[@]}")
    fi
    [[ "$target_origin" == "[cancel]" || -z "$target_origin" ]] && exit
    target=$(echo "$target_origin" | sed 's/: .*//')
    if [[ "$action" == "kill" ]]; then
        echo "$target" | sort -r | while IFS= read -r w; do tmux unlink-window -k -t "$w"; done
    elif [[ "$action" == "rename" ]]; then
        # command-prompt replaces the mkfifo+split-window apparatus: the fixed
        # /tmp path collided across tmux servers and users, and a stale fifo
        # misbehaved. command-prompt pins the client with -t (not the -c that
        # TMUX_FZF_CLIENT_ARG carries) and pre-fills the current name.
        cur_name=$(tmux display-message -p $TMUX_FZF_CLIENT_ARG -t "$target" '#{window_name}')
        cp_client=""
        [ -n "$TMUX_FZF_CLIENT" ] && cp_client="-t $TMUX_FZF_CLIENT"
        tmux command-prompt $cp_client -I "$cur_name" -p "Window name: " \
            "rename-window -t '$target' '%%'"
    elif [[ "$action" == "swap" ]]; then
        windows=$(echo "$windows" | grep -v "^$target")
        target_swap_origin=$(printf "%s\n[cancel]" "$windows" | fzf --header 'Select another target window.' "${TMUX_FZF_PREVIEW_OPTIONS[@]}")
        [[ "$target_swap_origin" == "[cancel]" || -z "$target_swap_origin" ]] && exit
        target_swap="${target_swap_origin%%: *}"
        tmux swap-window -s "$target" -t "$target_swap"
    elif [[ "$action" == "switch" ]]; then
        switch_session=${target%%:*}
        tmux switch-client $TMUX_FZF_CLIENT_ARG -t "$switch_session"
        tmux select-window -t "$target"
    fi
fi
