#!/usr/bin/env bash
# Tests for scripts/keybinding.sh — the [cancel] prepend, the copy-mode
# trigger condition, and the field-stripping that turns a list-keys row into
# the command tmux runs.
. "$(dirname "${BASH_SOURCE[0]}")/../lib.sh"

cat > "$STUB_BIN/tmux" <<'STUB'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "${STUB_TMUX_LOG:-/dev/null}"
case "$1" in
  list-keys)
      printf 'bind-key -T prefix c   select-pane -D\n'
      printf 'bind-key -T root  C-g  copy-mode\n'
      printf 'bind-key -T prefix m   copy-mode\n'
      ;;
esac
exit 0
STUB
chmod +x "$STUB_BIN/tmux"
export STUB_TMUX_LOG="$SANDBOX/tmux.log"

# 1. [cancel] leads the list fzf sees; the keys follow verbatim
stub_fzf_pick "$SANDBOX/fzf-dump" 1
"$REPO_ROOT/scripts/keybinding.sh" >/dev/null 2>&1
STDIN=$(sed -n '/== STDIN/,$p' "$SANDBOX/fzf-dump" | sed 1d)
assert_eq "cancel leads the key list" "[cancel]" "$(printf '%s\n' "$STDIN" | sed -n 1p)"
assert_contains "keys reach fzf" "select-pane -D" "$STDIN"

# 2. a root copy-mode binding enters copy-mode (explicit call) AND the
#    stripped remainder runs — two tmux invocations
: > "$STUB_TMUX_LOG"
export STUB_FZF_PICK_GREP='root  C-g  copy-mode'
"$REPO_ROOT/scripts/keybinding.sh" >/dev/null 2>&1
n=$(grep -c '^copy-mode$' "$STUB_TMUX_LOG")
assert_eq "root copy-mode binding calls tmux copy-mode twice" "2" "$n"

# 3. a prefix binding containing copy-mode does NOT trigger the explicit
#    call (the condition excludes lines mentioning "prefix"); the stripped
#    remainder still runs
: > "$STUB_TMUX_LOG"
export STUB_FZF_PICK_GREP='prefix m'
"$REPO_ROOT/scripts/keybinding.sh" >/dev/null 2>&1
assert_eq "prefix copy-mode row runs the remainder only" "copy-mode" "$(tail -1 "$STUB_TMUX_LOG")"

# 4. a normal binding: first four list-keys fields and the leading spaces
#    are dropped, the rest runs as the tmux command
: > "$STUB_TMUX_LOG"
export STUB_FZF_PICK_GREP='prefix c'
"$REPO_ROOT/scripts/keybinding.sh" >/dev/null 2>&1
assert_eq "binding remainder runs verbatim" "select-pane -D" "$(tail -1 "$STUB_TMUX_LOG")"

# 5. [cancel] exits without touching tmux beyond list-keys
: > "$STUB_TMUX_LOG"
export STUB_FZF_PICK_GREP='^\[cancel\]$'
"$REPO_ROOT/scripts/keybinding.sh" >/dev/null 2>&1
assert_eq "cancel exits clean" "0" "$?"
assert_eq "cancel runs no tmux command" "" "$(grep -v '^list-keys$' "$STUB_TMUX_LOG")"

finish "keybinding.sh"