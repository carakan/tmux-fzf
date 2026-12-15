#!/usr/bin/env bash
# Tests for scripts/session.sh — current-session exclusion, action
# dispatch, the detach attached-only filter, and the [current] replacement
# for session names containing / and & (the sed it replaced broke on both).
. "$(dirname "${BASH_SOURCE[0]}")/../lib.sh"

cat > "$STUB_BIN/tmux" <<'STUB'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "${STUB_TMUX_LOG:-/dev/null}"
case "$1" in
  list-sessions)
      if [ "$2" = "-F" ]; then
          printf 'dev/x 0\nwork 1\nhome 0\n'
      else
          printf 'dev/x: 2 windows (created Mon Jan  5 00:00:00 2026)\n'
          printf 'work: 1 window (created Tue Jan  6 00:00:00 2026)\n'
          printf 'home/x: 1 window (created Wed Jan  7 00:00:00 2026)\n'
      fi ;;
  display-message) echo "[${STUB_CURSES:-dev/x}] 3:tmux, current pane 2 - (12:00 01-Jan-26)" ;;
esac
exit 0
STUB
chmod +x "$STUB_BIN/tmux"
export STUB_TMUX_LOG="$SANDBOX/tmux.log"

# 1. the current session (dev/x — slash in the name) is excluded
stub_fzf_pick "$SANDBOX/fzf-dump" 1
"$REPO_ROOT/scripts/session.sh" switch >/dev/null 2>&1
STDIN=$(sed -n '/== STDIN/,$p' "$SANDBOX/fzf-dump" | sed 1d)
assert_eq "current session excluded" \
$'work: 1 window (created Tue Jan  6 00:00:00 2026)\nhome/x: 1 window (created Wed Jan  7 00:00:00 2026)\n[cancel]' \
"$STDIN"

# 2. switch -> switch-client with the bare name
: > "$STUB_TMUX_LOG"
export STUB_FZF_PICK_GREP='^work:'
"$REPO_ROOT/scripts/session.sh" switch >/dev/null 2>&1
assert_eq "switch-client gets the bare name" "switch-client -t work" "$(grep 'switch-client' "$STUB_TMUX_LOG")"

# 3. rename -> command-prompt prefilled with the target
: > "$STUB_TMUX_LOG"
"$REPO_ROOT/scripts/session.sh" rename >/dev/null 2>&1
assert_contains "rename prefills the target" "-I work" "$(cat "$STUB_TMUX_LOG")"
assert_contains "rename template renames" "rename-session -t 'work'" "$(cat "$STUB_TMUX_LOG")"

# 4. [current] resolves to the live session — slash name, sed would break
: > "$STUB_TMUX_LOG"
export STUB_FZF_PICK_GREP='^\[current\]$'
"$REPO_ROOT/scripts/session.sh" rename >/dev/null 2>&1
assert_contains "slash name survives [current]" "-I dev/x" "$(cat "$STUB_TMUX_LOG")"

# 5. & in the session name (sed replacement would eat it)
: > "$STUB_TMUX_LOG"
STUB_CURSES='a&b' "$REPO_ROOT/scripts/session.sh" rename >/dev/null 2>&1
assert_contains "ampersand name survives [current]" "-I a&b" "$(cat "$STUB_TMUX_LOG")"

# 6. new -> command-prompt with the new-session template
: > "$STUB_TMUX_LOG"
"$REPO_ROOT/scripts/session.sh" new >/dev/null 2>&1
assert_contains "new prompts for a name" "-p Session name:" "$(cat "$STUB_TMUX_LOG")"
assert_contains "new template chains switch-client" "new-session -d -s" "$(cat "$STUB_TMUX_LOG")"

# 7. detach lists only attached sessions; [current] detaches the live one
: > "$STUB_TMUX_LOG"
stub_fzf_pick "$SANDBOX/fzf-dump" 1
"$REPO_ROOT/scripts/session.sh" detach >/dev/null 2>&1
STDIN=$(sed -n '/== STDIN/,$p' "$SANDBOX/fzf-dump" | sed 1d)
assert_eq "detach sees attached only" \
$'[current]\nwork: 1 window (created Tue Jan  6 00:00:00 2026)\n[cancel]' "$STDIN"
: > "$STUB_TMUX_LOG"
export STUB_FZF_PICK_GREP='^\[current\]$'
"$REPO_ROOT/scripts/session.sh" detach >/dev/null 2>&1
assert_eq "detach current session" "detach -s dev/x" "$(grep 'detach' "$STUB_TMUX_LOG")"

# 8. kill -> kill-session with the bare name
: > "$STUB_TMUX_LOG"
export STUB_FZF_PICK_GREP='^work:'
"$REPO_ROOT/scripts/session.sh" kill >/dev/null 2>&1
assert_eq "kill gets the bare name" "kill-session -t work" "$(grep 'kill-session' "$STUB_TMUX_LOG")"

# 9. [cancel] switches nothing
: > "$STUB_TMUX_LOG"
export STUB_FZF_PICK_GREP='^\[cancel\]$'
"$REPO_ROOT/scripts/session.sh" switch >/dev/null 2>&1
assert_eq "cancel exits clean" "0" "$?"
assert_eq "cancel switches nothing" "" "$(grep 'switch-client' "$STUB_TMUX_LOG")"

finish "session.sh"