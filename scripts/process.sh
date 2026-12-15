#!/usr/bin/env bash

CURRENT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$CURRENT_DIR/.envs"

if [[ -z "$1" ]]; then
    if [ -x "$(command -v pstree)" ]; then
        action=$(printf "display\ntree\nterminate\nkill\ninterrupt\ncontinue\nstop\nquit\nhangup\n[cancel]" | fzf --header 'Select an action.')
    else
        action=$(printf "display\nterminate\nkill\ninterrupt\ncontinue\nstop\nquit\nhangup\n[cancel]" | fzf --header 'Select an action.')
    fi
else
    action="$1"
fi

[[ "$action" == "[cancel]" || -z "$action" ]] && exit

content_raw="$(ps aux)"
# bash strips, not head+sed — two fewer forks on every open
header=${content_raw%%$'\n'*}
content=${content_raw#*$'\n'}
ps_selected=$(printf "[cancel]\n$content" | fzf --header "$header")
[[ "$ps_selected" == "[cancel]" || -z "$ps_selected" ]] && exit
# ps aux line: USER PID %CPU ... — one builtin read instead of two awk forks
read -r user pid _rest <<< "$ps_selected"
_kill() { #{{{ _kill SIG PID USER
    if [[ "$3" == "$(whoami)" ]]; then
        kill -s $1 $2
    else
        if [ -x "$(command -v sudo)" ]; then
            tmux split-window -v -l 30% -b -c '#{pane_current_path}' "bash -c 'sudo kill -s $1 $2'"
        elif [ -x "$(command -v doas)" ]; then
            tmux split-window -v -l 30% -b -c '#{pane_current_path}' "bash -c 'doas kill -s $1 $2'"
        fi
    fi
} #}}}
case "$action" in
    display)
        # htop takes -p on both Linux and macOS; only the top fallback needs
        # the platform-specific flag (Linux: -p, BSD/macOS: -pid).
        if [ -x "$(command -v htop)" ]; then
            tmux split-window -v -l 50% -b -c '#{pane_current_path}' "htop -p $pid"
        elif [[ "$(uname)" == "Linux" ]]; then
            tmux split-window -v -l 50% -b -c '#{pane_current_path}' "top -p $pid"
        else
            tmux split-window -v -l 50% -b -c '#{pane_current_path}' "top -pid $pid"
        fi
        ;;
    tree)
        pstree -p "$pid"
        ;;
    *)
        # the signal actions differ only in the signal: one map, one call
        case "$action" in
            terminate) sig=TERM ;;
            kill)      sig=KILL ;;
            interrupt) sig=INT ;;
            continue)  sig=CONT ;;
            stop)      sig=STOP ;;
            quit)      sig=QUIT ;;
            hangup)    sig=HUP ;;
            *)         exit 0 ;;
        esac
        _kill "$sig" "$pid" "$user"
        ;;
esac
