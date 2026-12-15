#!/usr/bin/env bash
# Tests for scripts/process.sh — ps header stripping, action dispatch, the
# signal map, and the same-user (kill) vs other-user (sudo split-window)
# branches. The tmux/htop/pstree/sudo stubs log and never execute.
. "$(dirname "${BASH_SOURCE[0]}")/../lib.sh"

cat > "$STUB_BIN/tmux" <<'STUB'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "${STUB_TMUX_LOG:-/dev/null}"
exit 0
STUB
# determinism: command -v must find these regardless of the host
printf '#!/usr/bin/env bash\nexit 0\n' > "$STUB_BIN/sudo"
printf '#!/usr/bin/env bash\nexit 0\n' > "$STUB_BIN/htop"
cat > "$STUB_BIN/pstree" <<'STUB'
#!/usr/bin/env bash
printf 'pstree %s\n' "$*" >> "${STUB_TMUX_LOG:-/dev/null}"
STUB
chmod +x "$STUB_BIN/tmux" "$STUB_BIN/sudo" "$STUB_BIN/htop" "$STUB_BIN/pstree"
export STUB_TMUX_LOG="$SANDBOX/tmux.log"

# ps fixture: a live child's pid (a real `kill -s CONT` must succeed on it
# — the test shell's own $$ is not reliably killable from a subprocess), a
# root process (the sudo branch), and the header line that must never reach
# the picker.
sleep 30 & SLEEP_PID=$!
cat > "$STUB_BIN/ps" <<PSTUB
#!/usr/bin/env bash
printf '%s\n' 'USER             PID  %CPU %MEM    VSZ    RSS TTY      STAT START   TIME COMMAND'
printf '%s\n' "carakan          $SLEEP_PID   0.0  0.1  12345  6789 pts/0    S    Dec01   0:00 vim notes.md"
printf '%s\n' 'root             4321  0.0  0.1  12345  6789 ?        S    Dec01   0:00 [kthreadd]'
PSTUB
chmod +x "$STUB_BIN/ps"
: > "$STUB_TMUX_LOG"

# 1. the ps header never reaches fzf; [cancel] leads; rows keep user+pid
stub_fzf_pick "$SANDBOX/fzf-dump" 1
"$REPO_ROOT/scripts/process.sh" continue >/dev/null 2>&1
STDIN=$(sed -n '/== STDIN/,$p' "$SANDBOX/fzf-dump" | sed 1d)
FIRST=$(printf '%s\n' "$STDIN" | sed -n 1p)
SECOND=$(printf '%s\n' "$STDIN" | sed -n 2p)
assert_eq "cancel leads the process list" "[cancel]" "$FIRST"
assert_contains "header stripped, row starts with user" "carakan" "$SECOND"
if printf '%s\n' "$STDIN" | grep -q 'COMMAND'; then
    TESTS_FAIL=$((TESTS_FAIL+1)); echo "  FAIL ps header leaked into the list"
else
    TESTS_PASS=$((TESTS_PASS+1)); echo "  ok   no ps header in the list"
fi

# 2. same-user signal: kill -s CONT on a live pid succeeds, no tmux call
export STUB_FZF_PICK_GREP='vim notes'
"$REPO_ROOT/scripts/process.sh" continue >/dev/null 2>&1
assert_eq "same-user signal exits clean" "0" "$?"
assert_eq "same-user signal needs no tmux" "" "$(cat "$STUB_TMUX_LOG")"

# 3. other-user kill: sudo branch through a background split-window
: > "$STUB_TMUX_LOG"
export STUB_FZF_PICK_GREP='kthreadd'
"$REPO_ROOT/scripts/process.sh" kill >/dev/null 2>&1
assert_contains "root process kills via sudo split" "split-window -v -l 30% -b" "$(cat "$STUB_TMUX_LOG")"
assert_contains "sudo carries the signal and pid" "sudo kill -s KILL 4321" "$(cat "$STUB_TMUX_LOG")"

# 4. the signal map: terminate is TERM, not KILL
: > "$STUB_TMUX_LOG"
"$REPO_ROOT/scripts/process.sh" terminate >/dev/null 2>&1
assert_contains "terminate maps to TERM" "sudo kill -s TERM 4321" "$(cat "$STUB_TMUX_LOG")"

# 5. display: htop branch with the pid
: > "$STUB_TMUX_LOG"
export STUB_FZF_PICK_GREP='vim notes'
"$REPO_ROOT/scripts/process.sh" display >/dev/null 2>&1
assert_contains "display opens htop on the pid" "htop -p" "$(cat "$STUB_TMUX_LOG")"

# 6. tree: pstree -p on the pid
: > "$STUB_TMUX_LOG"
"$REPO_ROOT/scripts/process.sh" tree >/dev/null 2>&1
assert_contains "tree runs pstree on the pid" "pstree -p" "$(cat "$STUB_TMUX_LOG")"

# 7. unknown action exits clean without any tmux call
: > "$STUB_TMUX_LOG"
"$REPO_ROOT/scripts/process.sh" bogus >/dev/null 2>&1
rc=$?
assert_eq "unknown action exits 0" "0" "$rc"
assert_eq "unknown action calls no tmux" "" "$(cat "$STUB_TMUX_LOG")"

# 8. [cancel] at the action prompt: nothing else runs
: > "$STUB_TMUX_LOG"
export STUB_FZF_PICK_GREP='^\[cancel\]$'
"$REPO_ROOT/scripts/process.sh" >/dev/null 2>&1
assert_eq "action cancel exits clean" "0" "$?"
assert_eq "action cancel calls no tmux" "" "$(cat "$STUB_TMUX_LOG")"

# 9. [cancel] at the process prompt: no signal, no tmux
: > "$STUB_TMUX_LOG"
"$REPO_ROOT/scripts/process.sh" kill >/dev/null 2>&1
assert_eq "process cancel exits clean" "0" "$?"
assert_eq "process cancel calls no tmux" "" "$(cat "$STUB_TMUX_LOG")"

kill "$SLEEP_PID" 2>/dev/null
finish "process.sh"