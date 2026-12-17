#!/usr/bin/env bash
# Tests for scripts/window.sh — link/move through the merged branch, the
# current-window exclusion, kill/rename/swap/switch dispatch, and the
# [current] replacement. The format branch is exercised via
# TMUX_FZF_WINDOW_FORMAT so rows carry the session prefix.
. "$(dirname "${BASH_SOURCE[0]}")/../lib.sh"

cat > "$STUB_BIN/tmux" <<'STUB'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "${STUB_TMUX_LOG:-/dev/null}"
case "$*" in
  *"display-message -p -t"*) echo "vim" ;;
  *"#S:#I: #{window_name}"*) echo "dev:2: vim" ;;
  *"#S:#I:"*) echo "dev:2:" ;;
  *"display-message -p"*) echo "[dev] 1:tmux, current pane 2 - (12:00 01-Jan-26)" ;;
  "list-windows -a -F "*) printf 'dev:0: zsh\ndev:1: htop\ndev:2: vim\nother:0: nano\n' ;;
  "list-windows -a") printf '0: zsh*\n1: htop\n2: vim\n' ;;
esac
exit 0
STUB
chmod +x "$STUB_BIN/tmux"
export STUB_TMUX_LOG="$SANDBOX/tmux.log"
export TMUX_FZF_WINDOW_FORMAT='#{window_name}'

# 1. link: current session's windows excluded, source and target correct
stub_fzf_pick "$SANDBOX/fzf-dump" 1
"$REPO_ROOT/scripts/window.sh" link >/dev/null 2>&1
STDIN=$(sed -n '/== STDIN/,$p' "$SANDBOX/fzf-dump" | sed 1d)
assert_eq "link excludes the current session" $'other:0: nano\n[cancel]' "$STDIN"
assert_eq "link-window gets source and target" "link-window -a -s other:0 -t dev" \
"$(tail -1 "$STUB_TMUX_LOG")"

# 2. move: same plumbing, other subcommand
: > "$STUB_TMUX_LOG"
"$REPO_ROOT/scripts/window.sh" move >/dev/null 2>&1
assert_eq "move-window same plumbing" "move-window -a -s other:0 -t dev" "$(tail -1 "$STUB_TMUX_LOG")"

# 3. switch: current window excluded, switch-client then select-window
: > "$STUB_TMUX_LOG"
stub_fzf_pick "$SANDBOX/fzf-dump" 1
"$REPO_ROOT/scripts/window.sh" switch >/dev/null 2>&1
STDIN=$(sed -n '/== STDIN/,$p' "$SANDBOX/fzf-dump" | sed 1d)
assert_eq "switch excludes the current window" \
$'dev:0: zsh\ndev:1: htop\nother:0: nano\n[cancel]' "$STDIN"
assert_eq "switch-client gets the session" "switch-client -t dev" "$(grep 'switch-client' "$STUB_TMUX_LOG")"
assert_eq "select-window gets the target" "select-window -t dev:0" "$(grep 'select-window' "$STUB_TMUX_LOG")"

# 4. rename: [current] resolves, the name is looked up and prefilled
: > "$STUB_TMUX_LOG"
export STUB_FZF_PICK_GREP='^\[current\]$'
"$REPO_ROOT/scripts/window.sh" rename >/dev/null 2>&1
assert_contains "rename prefills the current name" "-I vim" "$(cat "$STUB_TMUX_LOG")"
assert_contains "rename template renames" "rename-window -t 'dev:2'" "$(cat "$STUB_TMUX_LOG")"

# 5. kill: [current] resolves, unlink-window -k
: > "$STUB_TMUX_LOG"
"$REPO_ROOT/scripts/window.sh" kill >/dev/null 2>&1
assert_eq "kill unlinks the window" "unlink-window -k -t dev:2" "$(grep 'unlink-window' "$STUB_TMUX_LOG")"

# 6. swap: first pick is the source, second the target
: > "$STUB_TMUX_LOG"
unset STUB_FZF_PICK_GREP
stub_fzf_pick "$SANDBOX/fzf-dump" 1
"$REPO_ROOT/scripts/window.sh" swap >/dev/null 2>&1
assert_eq "swap uses both targets" "swap-window -s dev:2 -t dev:0" "$(grep 'swap-window' "$STUB_TMUX_LOG")"

# 7. [cancel] switches nothing (list-windows and display-message are expected)
: > "$STUB_TMUX_LOG"
export STUB_FZF_PICK_GREP='^\[cancel\]$'
"$REPO_ROOT/scripts/window.sh" switch >/dev/null 2>&1
assert_eq "cancel exits clean" "0" "$?"
assert_eq "cancel switches nothing" "" "$(grep 'switch-client' "$STUB_TMUX_LOG")"

# 8. SWITCH_CURRENT_WINDOW=1 (global unset): the per-entity override
# re-includes the current window in the switch list
unset STUB_FZF_PICK_GREP
stub_fzf_pick "$SANDBOX/fzf-dump-w1" 1
TMUX_FZF_SWITCH_CURRENT_WINDOW=1 "$REPO_ROOT/scripts/window.sh" switch >/dev/null 2>&1
assert_eq "SWITCH_CURRENT_WINDOW=1 includes the current window" \
$'dev:0: zsh\ndev:1: htop\ndev:2: vim\nother:0: nano\n[cancel]' \
"$(sed -n '/== STDIN/,$p' "$SANDBOX/fzf-dump-w1" | sed 1d)"

# 9. SWITCH_CURRENT_WINDOW=0 overrides the global: excluded even with global=1
stub_fzf_pick "$SANDBOX/fzf-dump-w2" 1
TMUX_FZF_SWITCH_CURRENT=1 TMUX_FZF_SWITCH_CURRENT_WINDOW=0 "$REPO_ROOT/scripts/window.sh" switch >/dev/null 2>&1
assert_eq "SWITCH_CURRENT_WINDOW=0 overrides the global" \
$'dev:0: zsh\ndev:1: htop\nother:0: nano\n[cancel]' \
"$(sed -n '/== STDIN/,$p' "$SANDBOX/fzf-dump-w2" | sed 1d)"

finish "window.sh"