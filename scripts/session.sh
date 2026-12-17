#!/usr/bin/env bash

CURRENT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$CURRENT_DIR/.envs"

if [[ -z "$TMUX_FZF_SESSION_FORMAT" ]]; then
    sessions=$(tmux list-sessions)
else
    sessions=$(tmux list-sessions -F "#S: $TMUX_FZF_SESSION_FORMAT")
fi

# The default display format is "[session] …" — strip it in bash. Computed
# unconditionally: the [current] row splice below needs it even when the
# current session stays in the list.
current_session=$(tmux display-message -p $TMUX_FZF_CLIENT_ARG)
current_session="${current_session#\[}"
current_session="${current_session%%]*}"
if [ "$(tmux_fzf_include_current "$TMUX_FZF_SWITCH_CURRENT_SESSION")" = "0" ]; then
    sessions=$(echo "$sessions" | grep -v "^$current_session: ")
fi

if [[ -z "$1" ]]; then
    action=$(printf "switch\nnew\nrename\ndetach\nkill\n[cancel]" | fzf --header 'Select an action.')
else
    action="$1"
fi

[[ "$action" == "[cancel]" || -z "$action" ]] && exit
# command-prompt pins the client with -t (not the -c TMUX_FZF_CLIENT_ARG
# carries) and replaces the mkfifo+split-window apparatus whose fixed /tmp
# path collided across tmux servers and users.
cp_client=""
[ -n "$TMUX_FZF_CLIENT" ] && cp_client="-t $TMUX_FZF_CLIENT"
if [[ "$action" != "detach" ]]; then
    if [[ "$action" == "kill" ]]; then
        fzf_header=(--header 'Select target session(s). Press TAB to mark multiple items.')
    else
        fzf_header=(--header 'Select target session.')
    fi
    if [[ "$action" == "switch" ]]; then
        target_origin=$(printf "%s\n[cancel]" "$sessions" | fzf "${fzf_header[@]}" "${TMUX_FZF_PREVIEW_SESSION_OPTIONS[@]}")
    elif [[ "$action" != "new" ]]; then
        target_origin=$(printf "[current]\n%s\n[cancel]" "$sessions" | fzf "${fzf_header[@]}" "${TMUX_FZF_PREVIEW_SESSION_OPTIONS[@]}")
        # prefix splice, not a pattern replacement: & in a session name is
        # the matched text in BOTH sed and ${var/pat/repl}, so only a literal
        # splice is immune
        if [[ "$target_origin" == "[current]"* ]]; then
            target_origin="$current_session:${target_origin#\[current\]}"
        fi
    fi
    if [[ "$action" == "new" ]]; then
        # the ; chain runs switch-client only when new-session succeeds,
        # matching the old && behavior
        tmux command-prompt $cp_client -p "Session name: " \
            "new-session -d -s '%%' ; switch-client -t '%%'"
        exit
    fi
else
    # one -F pass instead of list-sessions | grep | grep -o | sed — and the
    # old grep "^$multi-line-list" only ever matched a single attached name
    tmux_attached_sessions=$(tmux list-sessions -F '#{session_name} #{session_attached}' |
        awk '$2 + 0 > 0 { print $1 }')
    sessions=$(printf '%s\n' "$sessions" | awk -v keep="$tmux_attached_sessions" '
        BEGIN { n = split(keep, K, "\n"); for (i = 1; i <= n; i++) if (K[i] != "") k[K[i]] = 1 }
        { name = $0; sub(/:.*$/, "", name); if (name in k) print }')
    target_origin=$(printf "[current]\n%s\n[cancel]" "$sessions" | fzf --header 'Select target session(s). Press TAB to mark multiple items.' "${TMUX_FZF_PREVIEW_SESSION_OPTIONS[@]}")
    if [[ "$target_origin" == "[current]"* ]]; then
        target_origin="$current_session:${target_origin#\[current\]}"
    fi
fi
[[ "$target_origin" == "[cancel]" || -z "$target_origin" ]] && exit
target=$(echo "$target_origin" | sed -e 's/:.*$//')
if [[ "$action" == "switch" ]]; then
    tmux switch-client $TMUX_FZF_CLIENT_ARG -t "$target"
elif [[ "$action" == "detach" ]]; then
    echo "$target" | xargs -I{} tmux detach -s "{}"
elif [[ "$action" == "kill" ]]; then
    echo "$target" | sort -r | xargs -I{} tmux kill-session -t "{}"
elif [[ "$action" == "rename" ]]; then
    tmux command-prompt $cp_client -I "$target" -p "New name: " \
        "rename-session -t '$target' '%%'"
fi
