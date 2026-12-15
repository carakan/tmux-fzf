#!/usr/bin/env bash

CURRENT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$CURRENT_DIR/.envs"

if ! [ -x "$(command -v copyq)" ]; then
    action="buffer"
elif [ -z "$1" ]; then
    action="system"
else
    action="$1"
fi

if [[ "$action" == "system" ]]; then
    item_numbers=$(copyq count)
    # Real newlines in the string, not \n literals the printf format would
    # expand: the old printf "$contents" also let a % in the clipboard text
    # act as a format spec (%s eating an argument, %d printing 0, …).
    contents=$'[cancel]\n'
    index=0
    while [ "$index" -lt "$item_numbers" ]; do
        _content=$(copyq read "$index")
        _content=${_content//$'\n'/ }   # flatten to one line in bash —
        _content=${_content//\\n/ }     # two tr forks per entry is too many
        contents+="copy${index}: ${_content}"$'\n'
        index=$((index + 1))
    done
    # The preview command goes to fzf as a single argument — fzf runs it in a
    # shell itself, no eval here.
    copyq_pick=$(printf '%s' "$contents" | fzf --header 'Select clipboard history. Press TAB to mark multiple items.' \
        --preview "copyq read \"\$(echo \"{}\" | sed -e 's/^copy//' -e 's/: .*//')\"")
    [[ "$copyq_pick" == "[cancel]" || -z "$copyq_pick" ]] && exit
    # per-line bash strips, not a sed fork; TAB-marked picks paste in order
    while IFS= read -r line; do
        [ -n "$line" ] || continue
        idx=${line#copy}
        idx=${idx%%: *}
        [ "$idx" = "$line" ] && continue   # no "copyN: " prefix -> not an entry
        tmux set-buffer -b _temp_tmux_fzf "$(copyq read "$idx")" &&
            tmux paste-buffer -b _temp_tmux_fzf &&
            tmux delete-buffer -b _temp_tmux_fzf
    done <<< "$copyq_pick"
elif [[ "$action" == "buffer" ]]; then
    selected_buffer=$(tmux list-buffers | sed -e 's/:.*bytes//' -e '1s/^/[cancel]\n/' -e 's/: "/: /' -e 's/"$//' | fzf --header 'Select clipboard history. Press TAB to mark multiple items.' \
        --preview "tmux show-buffer -b \"\$(echo \"{}\" | sed -e 's/\[cancel\]//' -e 's/:.*//')\"")
    [[ "$selected_buffer" == "[cancel]" || -z "$selected_buffer" ]] && exit
    while IFS= read -r line; do
        [ -n "$line" ] || continue
        tmux paste-buffer -b "${line%%:*}"
    done <<< "$selected_buffer"
fi
