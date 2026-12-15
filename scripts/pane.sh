#!/usr/bin/env bash
# Pane picker. switch/join get a session ▸ window › pane tree with per-pane
# agent status; kill/swap/break/resize keep the flat target list.
#
# The lists themselves are rendered by scripts/.pane-render: the tree for the
# idle board, the pickable pane rows once the user types, and the flat list
# for the structural actions. The tree picker reloads that renderer while it
# is open, so the board keeps up with the panes and searching shows only rows
# that jump somewhere.

CURRENT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$CURRENT_DIR/.envs"

current_pane_origin=$(tmux display-message -p $TMUX_FZF_CLIENT_ARG '#S:#{window_index}.#{pane_index}: #{window_name}')

sep=$'\x1f'

# The renderer caches the rendered lists in a temp dir the picker owns: the
# live refresh and the keystroke that swaps the tree for the pickable rows
# both go through it, so the swap costs a file read instead of a fresh tmux
# round trip.
pane_cache="$(mktemp -d "${TMPDIR:-/tmp}/tmux-fzf-pane.XXXXXX")"
trap 'rm -rf "$pane_cache"' EXIT
export TMUX_FZF_PANE_CACHE="$pane_cache"

if [ "${TMUX_FZF_MRU:-1}" != "0" ] && [ -x "$CURRENT_DIR/mru.sh" ]; then
    "$CURRENT_DIR/mru.sh" prune >/dev/null 2>&1 || true
fi

# fzf version gates: the live board needs the timer event (0.73), the
# identity tracking that keeps the cursor on the same pane across a reload
# needs --id-nth (0.71). Older fzf keeps the static tree.
fzf_version=$(fzf --version 2>/dev/null | head -1 | awk '{print $1}')
fzf_major=${fzf_version%%.*}
fzf_minor=${fzf_version#*.}
fzf_minor=${fzf_minor%%.*}
[[ "$fzf_major" =~ ^[0-9]+$ ]] || fzf_major=0
[[ "$fzf_minor" =~ ^[0-9]+$ ]] || fzf_minor=0
have_timer=0
have_identity=0
have_spinner=0
if (( fzf_major > 0 || fzf_minor >= 73 )); then have_timer=1; fi
if (( fzf_major > 0 || fzf_minor >= 71 )); then have_identity=1; fi
if (( fzf_major > 0 || fzf_minor >= 76 )); then have_spinner=1; fi

# Seconds between two live refreshes of the board (0 turns it off).
refresh_secs="${TMUX_FZF_PANE_REFRESH:-2}"
[[ "$refresh_secs" =~ ^[0-9]+$ ]] || refresh_secs=2

# Seconds between two frames of the busy spinner (0 freezes it). The frames
# are cheap — the cached list with the spinner moved on — so this can run
# several times a second while the board itself refreshes on its own pace.
# The interval may be fractional, which the shell's arithmetic cannot
# compare, so "is it zero" is a pattern match.
spin_secs="${TMUX_FZF_PANE_SPINNER:-0.1}"
[[ "$spin_secs" =~ ^[0-9]+(\.[0-9]+)?$ ]] || spin_secs=0.1
spin_on=1
[[ "$spin_secs" =~ ^0+(\.0+)?$ ]] && spin_on=0

if [[ -z "$1" ]]; then
    action=$(printf "switch\nbreak\njoin\nswap\nlayout\nkill\nresize\n[cancel]" | fzf --header 'Select an action.')
else
    action="$1"
fi

[[ "$action" == "[cancel]" || -z "$action" ]] && exit
if [[ "$action" == "layout" ]]; then
    target_origin=$(printf "even-horizontal\neven-vertical\nmain-horizontal\nmain-vertical\ntiled\n[cancel]" | fzf --header 'Select a layout.')
    [[ "$target_origin" == "[cancel]" || -z "$target_origin" ]] && exit
    tmux select-layout "$target_origin"
elif [[ "$action" == "resize" ]]; then
    target_origin=$(printf "left\nright\nup\ndown\n[cancel]" | fzf --header 'Select direction.')
    [[ "$target_origin" == "[cancel]" || -z "$target_origin" ]] && exit
    if [[ "$target_origin" == "left" || "$target_origin" == "right" ]]; then
        size=$(printf "1\n2\n3\n5\n10\n20\n30\n[cancel]" | fzf --header 'Cells to be adjusted.')
        [[ "$size" == "[cancel]" || -z "$size" ]] && exit
        if [[ "$target_origin" == "left" ]]; then
            tmux resize-pane -L "$size"
        else
            tmux resize-pane -R "$size"
        fi
    elif [[ "$target_origin" == "up" || "$target_origin" == "down" ]]; then
        size=$(printf "1\n2\n3\n5\n10\n15\n20\n30\n[cancel]" | fzf --header 'Lines to be adjusted.')
        [[ "$size" == "[cancel]" || -z "$size" ]] && exit
        if [[ "$target_origin" == "up" ]]; then
            tmux resize-pane -U "$size"
        else
            tmux resize-pane -D "$size"
        fi
    fi
else
    if [[ "$action" == "kill" || "$action" == "join" ]]; then
        fzf_header=(--header 'Select target pane(s). Press TAB to mark multiple items.')
    else
        fzf_header=(--header 'Select target pane.')
    fi
    if [[ "$action" == "switch" || "$action" == "join" ]]; then
        # The tree leads; ANSI/delimiter/with-nth only affect how fzf shows and
        # searches field 2 — returned lines are still "target<sep>display".
        # The header carries the glyph legend on a second line; the popup
        # geometry (when the user did not pin one) fits the tree's height.
        tree="$("$CURRENT_DIR/.pane-render" refresh)"
        legend=""
        [[ -f "$pane_cache/legend" ]] && legend="$(cat "$pane_cache/legend")"
        tree_header='Select target pane.'
        [[ "$action" == "join" ]] && tree_header='Select target pane(s). Press TAB to mark multiple items.'
        [[ -n "$legend" ]] && tree_header="$tree_header"$'\n'"$legend"

        # The pane you came from — the most recently used pane that is not the
        # current one — is marked in the tree; the picker opens with the
        # cursor on its row, so Enter goes straight back to it.
        cursor_row=0
        [[ -f "$pane_cache/index" ]] && cursor_row="$(cat "$pane_cache/index" 2>/dev/null)"
        [[ "$cursor_row" =~ ^[0-9]+$ ]] || cursor_row=0

        # Content-fit popup: the desktop default (38% height) scrolls a tall
        # tree and wastes space on a short one, so the tree asks for as many
        # rows as it has lines. It only ever grows past the default —
        # shrinking below the familiar box is not worth the surprise — and it
        # stays out of the way when the user pinned a --tmux/--popup geometry
        # or the compact layout owns the popup.
        popup_geom=()
        if [[ "${TMUX_FZF_POPUP_PINNED:-0}" == "0" && "${TMUX_FZF_COMPACT:-0}" != "1" ]]; then
            client_h="${TMUX_FZF_CLIENT_HEIGHT:-}"
            [[ "$client_h" =~ ^[0-9]+$ ]] ||
                client_h=$(tmux display-message -p $TMUX_FZF_CLIENT_ARG '#{client_height}' 2>/dev/null)
            if [[ "$client_h" =~ ^[0-9]+$ ]] && (( client_h > 0 )); then
                # Rows the popup needs beyond the list itself: input line,
                # header, the legend when shown, plus whatever chrome the
                # effective options add — border (2), footer (1, +1 with its
                # own border) and the vertical padding. Slight over-estimates
                # are harmless; an under-estimate would hide the last tree
                # line.
                chrome=4
                [[ -n "$legend" ]] && chrome=$((chrome + 1))
                [[ "$FZF_DEFAULT_OPTS" == *--border* ]] && chrome=$((chrome + 2))
                if [[ "$FZF_DEFAULT_OPTS" == *--footer=* ]]; then
                    chrome=$((chrome + 1))
                    [[ "$FZF_DEFAULT_OPTS" == *--footer-border* ]] && chrome=$((chrome + 1))
                fi
                pad=$(printf '%s' "$FZF_DEFAULT_OPTS" | sed -n 's/.*--padding=\([0-9][0-9]*\).*/\1/p')
                [[ "$pad" =~ ^[0-9]+$ ]] && chrome=$((chrome + pad * 2))
                rows=$(( $(printf '%s\n' "$tree" | wc -l) + chrome ))
                floor=$(( client_h * 38 / 100 ))
                (( rows < floor )) && rows=$floor
                cap=$(( client_h * 88 / 100 ))
                (( rows > cap )) && rows=cap
                popup_geom=(--tmux "center,${TMUX_FZF_POPUP_WIDTH:-62}%,$rows")
            fi
        fi

        # Binds:
        #   start:pos(N)      open with the cursor on the pane you came from
        #   change:reload     a query turns the tree into the pickable rows
        #   every(N):reload   the board keeps up with the panes
        #
        # The reload comes in two flavours, and the action decides which one
        # gets which bind. The plain reload runs the renderer in the
        # background: the list lands a moment later and no keystroke is ever
        # swallowed by a render in flight — the switch picker wants that,
        # because it reloads on every keystroke. The synchronous one waits
        # for the renderer, which is what keeps the marked rows of a
        # multi-select alive across the reload — so join takes it, and join
        # keeps its tree static while you type (a filtered reload would drop
        # the rows you marked).
        render_cmd="'$CURRENT_DIR/.pane-render'"
        binds=()
        (( cursor_row > 0 )) && binds+=(--bind "start:pos($cursor_row)")
        if [[ "$action" == "switch" ]]; then
            binds+=(--bind "change:reload($render_cmd auto {q})")
            if (( have_timer )) && (( refresh_secs > 0 )); then
                binds+=(--bind "every($refresh_secs):reload($render_cmd refresh {q})")
            fi
            # The animation: one frame of the busy spinner between two board
            # refreshes. It reads the cached list and moves the spinner, so it
            # costs no tmux call.
            if (( have_timer )) && (( spin_on )); then
                binds+=(--bind "every($spin_secs):reload($render_cmd tick {q})")
            fi
        elif (( have_identity )) && (( have_timer )) && (( refresh_secs > 0 )); then
            binds+=(--bind "every($refresh_secs):reload-sync($render_cmd refresh {q})")
        fi
        # --track keeps the cursor on the same row when the board reloads.
        # --id-nth makes that tracking by identity (the row id), which is
        # what keeps the marked rows of a multi-select alive across a
        # reload — but fzf swallows the keystrokes that arrive while a
        # reload with identity tracking is in flight, so it is only used
        # where a reload is rare: the join picker, whose tree reloads on a
        # timer and never while you type.
        track=(--track)
        if [[ "$action" == "join" ]] && (( have_identity )); then
            track+=(--id-nth=3)
        fi
        # fzf >= 0.76 can animate its own loading indicator; the picker
        # lends it the same glyphs the tree spins, so the two agree.
        spinner=()
        (( have_spinner )) && spinner=(--spinner="${TMUX_FZF_SPINNER_CHARS// /}")

        target_origin=$(printf '%s\n' "$tree" | fzf --header "$tree_header" --sync --ansi --delimiter="$sep" --with-nth=2 \
            "${track[@]}" "${binds[@]}" "${spinner[@]}" \
            "${popup_geom[@]}" "${TMUX_FZF_PREVIEW_OPTIONS[@]}")
        target=${target_origin%%"$sep"*}
    else
        panes="$("$CURRENT_DIR/.pane-render" flat)"
        target_origin=$(printf "[current]\n%s\n[cancel]" "$panes" | fzf "${fzf_header[@]}" "${TMUX_FZF_PREVIEW_OPTIONS[@]}")
        target_origin=${target_origin/\[current\]/$current_pane_origin}
        target=$(echo "$target_origin" | sed 's/: .*//')
    fi
    [[ "$target_origin" == "[cancel]" || -z "$target_origin" ]] && exit
    if [[ "$action" == "switch" ]]; then
        # [cancel] is a row like any other in the list, but it is not a pane:
        # enter on it must not reach tmux as a target. Anything whose field 1
        # is not a pane target (".<index>" suffix) is decoration — leave.
        [[ "$target" =~ \.[0-9]+$ ]] || exit 0
        zoom_active=$(tmux display-message -p $TMUX_FZF_CLIENT_ARG '#{window_zoomed_flag}')
        echo "$target" | sed -E 's/:.*//g' | xargs -I{} tmux switch-client $TMUX_FZF_CLIENT_ARG -t {}
        echo "$target" | sed -E 's/\..*//g' | xargs -I{} tmux select-window -t {}
        echo "$target" | xargs -I{} tmux select-pane -t {}
        # Record the pick even when the hooks from main.tmux are not installed
        # (scripts invoked directly, e.g. a custom key binding). Recording is
        # an idempotent append, so a double call from both paths is harmless.
        if [ "${TMUX_FZF_MRU:-1}" != "0" ] && [ -x "$CURRENT_DIR/mru.sh" ]; then
            mru_id=""
            if [[ -f "$pane_cache/ids" ]]; then
                mru_id=$(awk -v FS="$sep" -v r="$target" '$1 == r { print $2; exit }' "$pane_cache/ids")
            fi
            [ -n "$mru_id" ] && "$CURRENT_DIR/mru.sh" record "$mru_id" >/dev/null 2>&1
        fi
        if [[ "$zoom_active" == "1" ]]; then
            target_win=$(echo "$target" | sed -E 's/\..*//g')
            target_win_zoomed=$(tmux display-message -p $TMUX_FZF_CLIENT_ARG -t "$target_win" '#{window_zoomed_flag}')
            if [[ "$target_win_zoomed" == "0" ]]; then
                tmux resize-pane -Z -t "$target"
            fi
        fi
    elif [[ "$action" == "kill" ]]; then
        echo "$target" | sort -r | xargs -I{} tmux kill-pane -t {}
    elif [[ "$action" == "swap" ]]; then
        panes=$(echo "$panes" | grep -v "^$target")
        target_swap_origin=$(printf "%s\n[cancel]" "$panes" | fzf --header 'Select another target pane.' "${TMUX_FZF_PREVIEW_OPTIONS[@]}")
        [[ "$target_swap_origin" == "[cancel]" || -z "$target_swap_origin" ]] && exit
        target_swap=$(echo "$target_swap_origin" | sed 's/: .*//')
        tmux swap-pane -s "$target" -t "$target_swap"
    elif [[ "$action" == "join" ]]; then
        # Keep only pane targets: [cancel] is not somewhere to move a pane
        # to, and when it was the only pick move-pane must not run at all.
        printf '%s\n' "$target" | grep -E '\.[0-9]+$' | sort -r | xargs -I{} tmux move-pane -s {}
    elif [[ "$action" == "break" ]]; then
        cur_ses=$(tmux display-message -p $TMUX_FZF_CLIENT_ARG | sed -e 's/^.//' -e 's/].*//')
        last_win_num=$(tmux list-windows | sort -nr | head -1 | sed 's/:.*//')
        ((last_win_num_after = last_win_num + 1))
        tmux break-pane -s "$target" -t "$cur_ses":"$last_win_num_after"
    fi
fi
