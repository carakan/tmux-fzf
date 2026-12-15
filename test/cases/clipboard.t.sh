#!/usr/bin/env bash
# Tests for scripts/clipboard.sh — copyq history listing (one flattened line
# per entry, % and quotes safe — the old printf "$contents" turned a % in
# the clipboard text into a format spec), the paste sequence, and the
# tmux-buffer fallback branch.
. "$(dirname "${BASH_SOURCE[0]}")/../lib.sh"

cat > "$STUB_BIN/tmux" <<'STUB'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "${STUB_TMUX_LOG:-/dev/null}"
case "$1" in
  list-buffers)
      printf 'b0: 11 bytes: "hello world"\n'
      printf 'b1: 7 bytes: "scratch"\n'
      ;;
esac
exit 0
STUB
chmod +x "$STUB_BIN/tmux"
export STUB_TMUX_LOG="$SANDBOX/tmux.log"

# copyq fixture: entry 0 carries a %, quotes, a real newline AND a literal
# \n sequence; entries 1-2 are plain
cat > "$STUB_BIN/copyq" <<'STUB'
#!/usr/bin/env bash
case "$1" in
  count) echo 3 ;;
  read)
      case "$2" in
          0) printf '100%% done "q"\nline two\\nmore\n' ;;
          1) printf 'plain text\n' ;;
          2) printf 'tail\n' ;;
      esac ;;
esac
STUB
chmod +x "$STUB_BIN/copyq"

# 1. the list: [cancel] leads, one flattened line per entry, % preserved
stub_fzf_pick "$SANDBOX/fzf-dump" 2
"$REPO_ROOT/scripts/clipboard.sh" system >/dev/null 2>&1
STDIN=$(sed -n '/== STDIN/,$p' "$SANDBOX/fzf-dump" | sed 1d)
assert_eq "clipboard list is cancel + flattened entries" \
$'[cancel]\ncopy0: 100% done "q" line two more\ncopy1: plain text\ncopy2: tail' "$STDIN"

# 2. one pick: set-buffer -> paste-buffer -> delete-buffer, in order
: > "$STUB_TMUX_LOG"
export STUB_FZF_PICK_GREP='^copy1:'
"$REPO_ROOT/scripts/clipboard.sh" system >/dev/null 2>&1
assert_eq "paste sequence for one entry" \
$'set-buffer -b _temp_tmux_fzf plain text\npaste-buffer -b _temp_tmux_fzf\ndelete-buffer -b _temp_tmux_fzf' \
"$(cat "$STUB_TMUX_LOG")"

# 3. the % entry pastes with its text intact (real newlines and quotes)
: > "$STUB_TMUX_LOG"
export STUB_FZF_PICK_GREP='^copy0:'
"$REPO_ROOT/scripts/clipboard.sh" system >/dev/null 2>&1
# the literal \n inside the entry survives verbatim into the paste
assert_contains "percent entry pastes intact" $'100% done "q"\nline two\\nmore' \
"$(cat "$STUB_TMUX_LOG")"

# 4. [cancel] pastes nothing
: > "$STUB_TMUX_LOG"
export STUB_FZF_PICK_GREP='^\[cancel\]$'
"$REPO_ROOT/scripts/clipboard.sh" system >/dev/null 2>&1
assert_eq "cancel pastes nothing" "" "$(cat "$STUB_TMUX_LOG")"

# 5. buffer fallback: the list-buffers sed chain, then paste by buffer name
: > "$STUB_TMUX_LOG"
stub_fzf_pick "$SANDBOX/fzf-dump" 2
"$REPO_ROOT/scripts/clipboard.sh" buffer >/dev/null 2>&1
STDIN=$(sed -n '/== STDIN/,$p' "$SANDBOX/fzf-dump" | sed 1d)
assert_eq "buffer list is cancel + names" $'[cancel]\nb0: hello world\nb1: scratch' "$STDIN"
: > "$STUB_TMUX_LOG"
export STUB_FZF_PICK_GREP='^b0:'
"$REPO_ROOT/scripts/clipboard.sh" buffer >/dev/null 2>&1
assert_eq "buffer pick pastes by name" "paste-buffer -b b0" "$(grep 'paste-buffer' "$STUB_TMUX_LOG")"

# 6. buffer [cancel] pastes nothing (list-buffers itself is expected)
: > "$STUB_TMUX_LOG"
export STUB_FZF_PICK_GREP='^\[cancel\]$'
"$REPO_ROOT/scripts/clipboard.sh" buffer >/dev/null 2>&1
assert_eq "buffer cancel pastes nothing" "" "$(grep -v '^list-buffers$' "$STUB_TMUX_LOG")"

finish "clipboard.sh"