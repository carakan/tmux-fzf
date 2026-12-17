#!/usr/bin/env bash
# End-to-end test for scripts/pane.sh — stubbed tmux and fzf, no live server.
# Proves the session ▸ window › pane tree (hierarchical MRU ordering, agent
# status glyphs, ANSI styling), the recorded pick, and the fzf plumbing
# (geometry via FZF_DEFAULT_OPTS, tree display flags and preview via argv).
. "$(dirname "${BASH_SOURCE[0]}")/../lib.sh"

sep=$'\x1f'

stub_tmux
printf '%%1\n%%0\n%%2\n' > "$XDG_CACHE_HOME/tmux-fzf-pane-mru"   # %2 newest, %0 oldest, %3-%5 never used
stub_fzf_pick "$SANDBOX/fzf-dump" 5   # picks line 5: dev:2.3, pane %3

cd "$REPO_ROOT"
"$PWD/scripts/pane.sh" switch >/dev/null 2>&1

# fzf plumbing: tree display flags on argv, preview command as single argv
# elements; the preview WINDOW default rides the environment instead
assert_contains "ansi flag passed" "<--ansi>" "$(sed -n '/== ARGV/,/== ENV/p' "$SANDBOX/fzf-dump")"
assert_contains "unit-separator delimiter passed" "--delimiter=" "$(sed -n '/== ARGV/,/== ENV/p' "$SANDBOX/fzf-dump")"
assert_contains "display restricted to field 2" "<--with-nth=2>" "$(sed -n '/== ARGV/,/== ENV/p' "$SANDBOX/fzf-dump")"
assert_contains "header leads argv" "== ARGV
  <--header>
  <Select target pane." "$(sed -n '/== ARGV/,/== ENV/p' "$SANDBOX/fzf-dump" | sed '$d')"
assert_contains "preview command passed as argv" "
  <--preview>
  <$REPO_ROOT/scripts/.preview {}>" "$(sed -n '/== ARGV/,/== ENV/p' "$SANDBOX/fzf-dump" | sed '$d')"
grep -q '<--preview-window>' "$SANDBOX/fzf-dump" \
    && { TESTS_FAIL=$((TESTS_FAIL+1)); echo "  FAIL window flag must not be on argv"; } \
    || { TESTS_PASS=$((TESTS_PASS+1)); echo "  ok   no window flag on argv"; }

# fzf received the plugin geometry AND the follow default via the environment
assert_contains "geometry and follow via FZF_DEFAULT_OPTS" "ENV
  <--tmux center,62% -m --preview-window :follow" "$(sed -n '/== ENV/,/== STDIN/p' "$SANDBOX/fzf-dump" | sed '$d')"

STDIN=$(sed -n '/== STDIN/,$p' "$SANDBOX/fzf-dump" | sed 1d)

# Tree: targets of the displayed lines, in order. dev leads (its %2 is the
# most-recent pane); inside dev the windows follow pane recency (w2 %2, w0
# %0, w1 the current pane's window, w3 never-used); ops trails. Single-pane
# windows merge into one line, ops w0 splits. The current pane is never a
# pick target, but its window still lists it read-only — here w1 holds only
# that pane, so the window line carries it inline. The agent pane's
# subprocess lines sit under its merged window line, keeping the pane as
# their target.
assert_eq "hierarchical MRU target order" \
"dev:2.2
dev:2.2
dev:2.0
dev:2.1
dev:2.3
dev:2.3
dev:2.3
dev:2.3
dev:2.3
ops:0.1
ops:0.1
ops:0.1
ops:0.0
[cancel]" "$(printf '%s\n' "$STDIN" | cut -d"$sep" -f1)"

# Style: session lines bold with state counts, agent glyphs on agent panes,
# nothing on plain panes; merge marker on single-pane windows
assert_contains "session line bold with counts" "$(printf '\033[1m▸ dev\033[0m \033[1;33m⣽ 1\033[0m')" "$STDIN"
assert_contains "ops session shows its idle count" "$(printf '\033[1m▸ ops\033[0m \033[32m✓ 1\033[0m')" "$STDIN"
assert_contains "running agent pane carries spinner" "claude $(printf '\033[1;33m⣽\033[0m')" "$STDIN"
assert_contains "idle agent pane carries check" "claude $(printf '\033[32m✓\033[0m')" "$STDIN"
# the pane you came from (the most recently used pane that is not the current
# one) is marked, so the merge marker is followed by the marker, not the pane
assert_contains "single-pane window merged with its pane" "$(printf '\033[2m ─ \033[0m\033[1;33m\357\201\240\033[0m htop')" "$STDIN"
line=$(printf '%s\n' "$STDIN" | grep 'htop')
[[ "$line" != *"⣽"* && "$line" != *"✓"* ]] \
    && { TESTS_PASS=$((TESTS_PASS+1)); echo "  ok   non-agent pane has no state glyph"; } \
    || { TESTS_FAIL=$((TESTS_FAIL+1)); echo "  FAIL non-agent pane got a state glyph"; }

# Subprocesses of the agent pane, listed under it with status marks: sleeping
# (dim ·), running (▸), a zombie (✝); capped at three plus a count line. The
# non-agent zsh pane runs a child too — it must not be listed.
assert_contains "sleeping subprocess listed" "$(printf '\033[2m└\033[0m \033[2m·\033[0m \033[2mbash -c rg -n pattern src\033[0m')" "$STDIN"
assert_contains "running subprocess marked busy" "$(printf '\033[1;33m▸\033[0m \033[2mnode server.js\033[0m')" "$STDIN"
assert_contains "zombie subprocess marked dead" "$(printf '\033[2;31m✝\033[0m \033[2m(gzip)\033[0m')" "$STDIN"
assert_contains "subprocess list capped with count" "└ +4 subprocesses" "$STDIN"
child=$(printf '%s\n' "$STDIN" | grep 'node server.js' | head -1)
assert_eq "subprocess line targets its pane" "dev:2.3" "$(printf '%s' "$child" | cut -d"$sep" -f1)"
# %5's tmux command is node — the interpreter rule names the pane claude and
# still infers idle from its (empty-output) capture
line=$(printf '%s\n' "$STDIN" | grep 'ops-wt')
assert_contains "wrapper agent shown under its own name" "claude $(printf '\033[32m✓\033[0m')" "$line"
# state flags carry their own colors inside the dim detail: active ● bold
# green, zoomed 󰩨 bold magenta
line=$(printf '%s\n' "$STDIN" | grep 'w3')
assert_contains "active flag colored green" "$(printf '\033[1;32m●\033[0m')" "$line"
line=$(printf '%s\n' "$STDIN" | grep 'ops-wt')
assert_contains "zoomed flag colored magenta" "$(printf '\033[1;35m󰩨\033[0m')" "$line"

printf '%s\n' "$STDIN" | grep -q 'vim -O notes.md' \
    && { TESTS_FAIL=$((TESTS_FAIL+1)); echo "  FAIL non-agent pane subprocess leaked"; } \
    || { TESTS_PASS=$((TESTS_PASS+1)); echo "  ok   non-agent subprocess suppressed"; }
printf '%s\n' "$STDIN" | grep -q 'tail -f /var/log' \
    && { TESTS_FAIL=$((TESTS_FAIL+1)); echo "  FAIL subprocess cap not applied"; } \
    || { TESTS_PASS=$((TESTS_PASS+1)); echo "  ok   subprocesses beyond cap hidden"; }

# The pick (fzf returned line 4 = dev:2.3) was recorded as its pane_id
assert_eq "pick recorded" "%3" "$(tail -1 "$XDG_CACHE_HOME/tmux-fzf-pane-mru")"

# TMUX_FZF_MRU=0: plain list order (the list-panes row order), still a tree
stub_fzf_pick "$SANDBOX/fzf-dump-2"
rm -f "$XDG_CACHE_HOME/tmux-fzf-pane-mru"
TMUX_FZF_MRU=0 "$PWD/scripts/pane.sh" switch >/dev/null 2>&1
assert_eq "MRU=0 restores list order" \
"dev:2.1
dev:2.1
dev:2.0
dev:2.2
dev:2.3
dev:2.3
dev:2.3
dev:2.3
dev:2.3
ops:0.1
ops:0.1
ops:0.1
ops:0.0
[cancel]" "$(sed -n '/== STDIN/,$p' "$SANDBOX/fzf-dump-2" | sed 1d | cut -d"$sep" -f1)"

# MRU off: no recency history, but tmux's own {last} still names the
# previous pane — the marker falls back to it, so Enter still goes back.
assert_contains "MRU=0 marks tmux's last pane" "$(printf '\033[1;33m\357\201\240\033[0m htop')" "$(sed -n '/== STDIN/,$p' "$SANDBOX/fzf-dump-2" | sed 1d)"

# TMUX_FZF_SWITCH_CURRENT: the current pane re-enters by its own rank (w1 is
# the oldest ranked pane, so it lands after w0)
stub_fzf_pick "$SANDBOX/fzf-dump-3"
printf '%%1\n%%0\n%%2\n' > "$XDG_CACHE_HOME/tmux-fzf-pane-mru"
TMUX_FZF_SWITCH_CURRENT=1 "$PWD/scripts/pane.sh" switch >/dev/null 2>&1
assert_eq "SWITCH_CURRENT re-includes the current pane" \
"dev:2.2
dev:2.2
dev:2.0
dev:2.1
dev:2.3
dev:2.3
dev:2.3
dev:2.3
dev:2.3
ops:0.1
ops:0.1
ops:0.1
ops:0.0
[cancel]" "$(sed -n '/== STDIN/,$p' "$SANDBOX/fzf-dump-3" | sed 1d | cut -d"$sep" -f1)"

# TMUX_FZF_SWITCH_CURRENT_PANE=1 (global unset): the per-entity override
# re-includes the current pane exactly like the global does (same tree).
stub_fzf_pick "$SANDBOX/fzf-dump-3b"
printf '%%1\n%%0\n%%2\n' > "$XDG_CACHE_HOME/tmux-fzf-pane-mru"
TMUX_FZF_SWITCH_CURRENT_PANE=1 "$PWD/scripts/pane.sh" switch >/dev/null 2>&1
assert_eq "SWITCH_CURRENT_PANE=1 re-includes the current pane" \
"dev:2.2
dev:2.2
dev:2.0
dev:2.1
dev:2.3
dev:2.3
dev:2.3
dev:2.3
dev:2.3
ops:0.1
ops:0.1
ops:0.1
ops:0.0
[cancel]" "$(sed -n '/== STDIN/,$p' "$SANDBOX/fzf-dump-3b" | sed 1d | cut -d"$sep" -f1)"

# tmux-agent-status sidecar: when its hook-written cache tracks a pane, the
# exact state replaces our capture inference. ask and parked never come from
# inference, so their glyphs prove the sidecar path; "done" on a pane whose
# captured output shows a spinner proves exactness beats heuristics.
# pane.sh reads $HOME/.cache/tmux-agent-status — point HOME at the sandbox and
# build the fixture at the path that resolution hits
TAS="$SANDBOX/.cache/tmux-agent-status"
mkdir -p "$TAS/panes" "$TAS/parked" "$TAS/wait"
stub_fzf_pick "$SANDBOX/fzf-dump-5"
printf 'ask\n' > "$TAS/panes/ops_%5.status"    # %5's capture has no spinner, but ask is exact
printf 'done\n' > "$TAS/panes/dev_%3.status"   # %3's capture shows a spinner - exact state wins
HOME="$SANDBOX" TMUX_FZF_MRU=0 "$PWD/scripts/pane.sh" switch >/dev/null 2>&1
STDIN5=$(sed -n '/== STDIN/,$p' "$SANDBOX/fzf-dump-5" | sed 1d)
assert_contains "sidecar ask state rendered" "claude $(printf '\033[1;31m❓\033[0m')" "$STDIN5"
assert_contains "ops session counts the ask" "$(printf '\033[1m▸ ops\033[0m \033[1;31m❓ 1\033[0m')" "$STDIN5"
line=$(printf '%s\n' "$STDIN5" | grep 'w3')
assert_contains "exact done beats spinner inference" "claude $(printf '\033[32m✓\033[0m')" "$line"
[[ "$line" != *"⣽"* ]] \
    && { TESTS_PASS=$((TESTS_PASS+1)); echo "  ok   spinner inference suppressed by exact state"; } \
    || { TESTS_FAIL=$((TESTS_FAIL+1)); echo "  FAIL inference spinner leaked past sidecar"; }

# parked overrides everything, including a working status content
stub_fzf_pick "$SANDBOX/fzf-dump-6"
printf 'working\n' > "$TAS/panes/dev_%3.status"
: > "$TAS/parked/dev_%3.parked"
HOME="$SANDBOX" TMUX_FZF_MRU=0 "$PWD/scripts/pane.sh" switch >/dev/null 2>&1
line=$(printf '%s\n' "$(sed -n '/== STDIN/,$p' "$SANDBOX/fzf-dump-6" | sed 1d)" | grep 'w3')
assert_contains "parked file parks the pane" "claude $(printf '\033[2m⏸\033[0m')" "$line"

# timed wait: future expiry renders ⏳; expired wait is cleaned up like their
# reader does (file removed, wait content rewritten to done) and the pane
# falls back to the now-done status
stub_fzf_pick "$SANDBOX/fzf-dump-7"
rm -f "$TAS/parked/dev_%3.parked"
printf 'wait\n' > "$TAS/panes/dev_%3.status"
echo "$(( $(date +%s) + 600 ))" > "$TAS/wait/dev_%3.wait"
HOME="$SANDBOX" TMUX_FZF_MRU=0 "$PWD/scripts/pane.sh" switch >/dev/null 2>&1
line=$(printf '%s\n' "$(sed -n '/== STDIN/,$p' "$SANDBOX/fzf-dump-7" | sed 1d)" | grep 'w3')
assert_contains "future wait expiry renders hourglass" "claude $(printf '\033[36m⏳\033[0m')" "$line"
stub_fzf_pick "$SANDBOX/fzf-dump-8"
echo "$(( $(date +%s) - 10 ))" > "$TAS/wait/dev_%3.wait"
HOME="$SANDBOX" TMUX_FZF_MRU=0 "$PWD/scripts/pane.sh" switch >/dev/null 2>&1
[[ -f "$TAS/wait/dev_%3.wait" ]] \
    && { TESTS_FAIL=$((TESTS_FAIL+1)); echo "  FAIL expired wait file not removed"; } \
    || { TESTS_PASS=$((TESTS_PASS+1)); echo "  ok   expired wait file removed"; }
assert_eq "expired wait content rewritten to done" "done" "$(cat "$TAS/panes/dev_%3.status")"
line=$(printf '%s\n' "$(sed -n '/== STDIN/,$p' "$SANDBOX/fzf-dump-8" | sed 1d)" | grep 'w3')
assert_contains "expired wait falls back to done" "claude $(printf '\033[32m✓\033[0m')" "$line"
rm -rf "$TAS"

# kill keeps the flat "S:W.P: detail" list (with [current] shortcut); the
# detail is styled like the tree — dim separator, agent name and state glyph
stub_fzf_pick "$SANDBOX/fzf-dump-4"
"$PWD/scripts/pane.sh" kill >/dev/null 2>&1
FLAT4=$(sed -n '/== STDIN/,$p' "$SANDBOX/fzf-dump-4")
assert_contains "kill uses the flat list" "dev:2.2: htop $(printf '\033[2m· ~/d/authservice [80x24]\033[0m')" "$FLAT4"
assert_contains "flat list names the wrapped agent" "dev:2.3: claude $(printf '\033[1;33m⣽\033[0m')" "$FLAT4"
assert_contains "flat list carries the idle state" "ops:0.1: claude $(printf '\033[32m✓\033[0m')" "$FLAT4"

# path styles: fish (default) shortens every directory but the last to one
# character; full keeps the path verbatim; basename keeps only the project dir
stub_fzf_pick "$SANDBOX/fzf-dump-9"
TMUX_FZF_PANE_PATH_STYLE=basename "$PWD/scripts/pane.sh" switch >/dev/null 2>&1
line=$(sed -n '/== STDIN/,$p' "$SANDBOX/fzf-dump-9" | sed 1d | grep 'htop')
assert_contains "basename style keeps project dir" "htop $(printf '\033[2m· authservice [80x24]\033[0m')" "$line"
stub_fzf_pick "$SANDBOX/fzf-dump-10"
TMUX_FZF_PANE_PATH_STYLE=full "$PWD/scripts/pane.sh" switch >/dev/null 2>&1
line=$(sed -n '/== STDIN/,$p' "$SANDBOX/fzf-dump-10" | sed 1d | grep 'htop')
assert_contains "full style keeps the verbatim path" "htop $(printf '\033[2m· ~/dev/authservice [80x24]\033[0m')" "$line"

# The current pane never becomes a pick row, but its window shows it
# read-only. When the current pane shares a window with other panes, the
# window line carries it (green ● + command + state) next to the window name.
stub_tmux
export STUB_CURRENT="ops:0.0"
stub_fzf_pick "$SANDBOX/fzf-dump-11"
TMUX_FZF_MRU=0 "$PWD/scripts/pane.sh" switch >/dev/null 2>&1
STDIN11=$(sed -n '/== STDIN/,$p' "$SANDBOX/fzf-dump-11" | sed 1d)
line=$(printf '%s\n' "$STDIN11" | grep 'zsh' | grep '●' | head -1)
assert_contains "current pane annotated on its window line" "$(printf '\033[1;32m●\033[0m \033[2mzsh\033[0m')" "$line"
printf '%s\n' "$STDIN11" | cut -d"$sep" -f1 | grep -qx "ops:0.0" \
    && { TESTS_FAIL=$((TESTS_FAIL+1)); echo "  FAIL current pane became a pick target"; } \
    || { TESTS_PASS=$((TESTS_PASS+1)); echo "  ok   current pane stays out of the pick list"; }
unset STUB_CURRENT
stub_tmux

# Glyph legend: the tree header explains only the states on screen, and the
# cancel row reads as an action (styled field 2, clean target field 1)
stub_fzf_pick "$SANDBOX/fzf-dump-12"
"$PWD/scripts/pane.sh" switch >/dev/null 2>&1
ARGV12=$(sed -n '/== ARGV/,/== ENV/p' "$SANDBOX/fzf-dump-12" | sed '$d')
assert_contains "legend explains the running glyph" "$(printf '\033[1;33m⣽\033[0m busy')" "$ARGV12"
assert_contains "legend explains the idle glyph" "$(printf '\033[32m✓\033[0m done')" "$ARGV12"
assert_contains "legend marks the current pane" "$(printf '\033[1;32m●\033[0m current')" "$ARGV12"
assert_contains "legend marks zoomed windows" "$(printf '\033[1;35m󰩨\033[0m zoomed')" "$ARGV12"
STDIN12=$(sed -n '/== STDIN/,$p' "$SANDBOX/fzf-dump-12" | sed 1d)
assert_contains "cancel row renders as an action" "$sep$(printf '\033[2;3m[cancel]\033[0m')" "$STDIN12"
printf '%s\n' "$STDIN12" | cut -d"$sep" -f1 | grep -qx "\[cancel\]" \
    && { TESTS_PASS=$((TESTS_PASS+1)); echo "  ok   cancel target stays clean"; } \
    || { TESTS_FAIL=$((TESTS_FAIL+1)); echo "  FAIL cancel target carries styling"; }
# …and only the states on screen: nothing waits, asks or is parked here, so
# those glyphs must not appear in the header either
grep -q '⏳\|❓\|⏸' <<< "$ARGV12" \
    && { TESTS_FAIL=$((TESTS_FAIL+1)); echo "  FAIL legend shows a state that is not on screen"; } \
    || { TESTS_PASS=$((TESTS_PASS+1)); echo "  ok   legend shows only states on screen"; }

# Agent behind a shell: the pane root is the shell, claude is its child. The
# pane still reads "claude", and the subprocess list starts at the agent —
# claude itself is not repeated — with one indent step per level.
cat > "$STUB_BIN/ps" <<'PSTUB'
#!/usr/bin/env bash
printf '  5014  4801 S zsh\n'
printf '  5015  5014 S env DEBUG=1 node /usr/local/bin/claude --resume\n'
printf '  5021  5015 S bash -c rg -n pattern src\n'
printf '  5022  5021 S rg -n pattern src\n'
printf '    1     0 S /sbin/launchd\n'
PSTUB
chmod +x "$STUB_BIN/ps"
stub_fzf_pick "$SANDBOX/fzf-dump-13"
"$PWD/scripts/pane.sh" switch >/dev/null 2>&1
STDIN13=$(sed -n '/== STDIN/,$p' "$SANDBOX/fzf-dump-13" | sed 1d | sed 's/\x1b\[[0-9;]*m//g')
printf '%s\n' "$STDIN13" | grep -q 'omp --continue\|claude --resume' \
    && { TESTS_FAIL=$((TESTS_FAIL+1)); echo "  FAIL agent repeated as its own subprocess"; } \
    || { TESTS_PASS=$((TESTS_PASS+1)); echo "  ok   agent not repeated as its own subprocess"; }
assert_contains "subtree rooted at the agent" "└ · bash -c rg -n pattern src" "$STDIN13"
assert_contains "grandchild indented one step deeper" "├" "$STDIN13"
printf '%s\n' "$STDIN13" | grep -q '^dev:2.3.*      └ · bash' && printf '%s\n' "$STDIN13" | grep -q '        └ · rg -n pattern' \
    && { TESTS_PASS=$((TESTS_PASS+1)); echo "  ok   subprocess indent steps by depth"; } \
    || { TESTS_FAIL=$((TESTS_FAIL+1)); echo "  FAIL subprocess depth indent"; }
stub_tmux

# Popup geometry: the tree no longer resizes the popup to its content — the
# plugin default (width 62%, fzf's default height) applies, a pinned
# --tmux/--popup still wins by fzf's precedence, and the compact layout owns
# the geometry outright.
stub_fzf_pick "$SANDBOX/fzf-dump-14"
TMUX_FZF_CLIENT_HEIGHT=40 TMUX_FZF_CLIENT_WIDTH=200 "$PWD/scripts/pane.sh" switch >/dev/null 2>&1
ARGV14=$(sed -n '/== ARGV/,/== ENV/p' "$SANDBOX/fzf-dump-14")
ENV14=$(sed -n '/== ENV/,/== STDIN/p' "$SANDBOX/fzf-dump-14")
grep -q -- '<--tmux' <<< "$ARGV14" \
    && { TESTS_FAIL=$((TESTS_FAIL+1)); echo "  FAIL tree popup resized by the picker"; } \
    || { TESTS_PASS=$((TESTS_PASS+1)); echo "  ok   tree popup geometry left to the defaults"; }
assert_contains "tree popup keeps the desktop width" "center,62%" "$ENV14"
stub_fzf_pick "$SANDBOX/fzf-dump-15"
FZF_DEFAULT_OPTS="--tmux center,80%,50%" TMUX_FZF_CLIENT_HEIGHT=40 TMUX_FZF_CLIENT_WIDTH=200 \
    "$PWD/scripts/pane.sh" switch >/dev/null 2>&1
ENV15=$(sed -n '/== ENV/,/== STDIN/p' "$SANDBOX/fzf-dump-15")
assert_contains "a pinned geometry still reaches fzf" "center,80%,50%" "$ENV15"
stub_fzf_pick "$SANDBOX/fzf-dump-16"
TMUX_FZF_CLIENT_HEIGHT=20 TMUX_FZF_CLIENT_WIDTH=80 "$PWD/scripts/pane.sh" switch >/dev/null 2>&1
ENV16=$(sed -n '/== ENV/,/== STDIN/p' "$SANDBOX/fzf-dump-16")
assert_contains "compact layout owns the geometry" "center,96%,88%" "$ENV16"

# .preview understands both line shapes: tree field 1 and flat "S:W.P: ..."
out=$("$PWD/scripts/.preview" "$(printf 'dev:2.2\037▸ dev')" 2>&1)
assert_eq "preview parses tree line" "CAPTURED:capture-pane -ep -t dev:2.2" "$out"
out=$("$PWD/scripts/.preview" "dev:2.2: htop · ~/w2" 2>&1)
assert_eq "preview parses flat line" "CAPTURED:capture-pane -ep -t dev:2.2" "$out"
out=$("$PWD/scripts/.preview" "$(printf '[cancel]\037[cancel]')" 2>&1)
assert_eq "preview skips cancel" "" "$out"

# The pane you came from: the most recently used pane that is not the current
# one. With %2 as the newest entry that is dev:2.2 — the tree marks it with
# ↩ and the picker opens with the cursor on its row, so Enter goes back
# where the user was.
printf '%%1\n%%0\n%%2\n' > "$XDG_CACHE_HOME/tmux-fzf-pane-mru"
stub_fzf_pick "$SANDBOX/fzf-dump-17"
"$PWD/scripts/pane.sh" switch >/dev/null 2>&1
ARGV17=$(sed -n '/== ARGV/,/== ENV/p' "$SANDBOX/fzf-dump-17")
STDIN17=$(sed -n '/== STDIN/,$p' "$SANDBOX/fzf-dump-17" | sed 1d)
assert_contains "last pane marked in the tree" "$(printf '\033[1;33m\357\201\240\033[0m htop')" "$STDIN17"
assert_contains "cursor opens on the marked row" "<start:pos(2)>" "$ARGV17"
assert_contains "typing swaps in the pickable rows" "change:reload(" "$ARGV17"
assert_contains "the board refreshes on its own" "every(2):reload(" "$ARGV17"

# A query turns the tree into the pickable rows: one line per pane, MRU
# ordered, without the session and window headers and without the subprocess
# lines — only rows that jump somewhere.
printf '%%1\n%%0\n%%2\n' > "$XDG_CACHE_HOME/tmux-fzf-pane-mru"
PICKS=$("$PWD/scripts/.pane-render" auto "claude" 2>/dev/null)
assert_eq "picks list holds only pickable panes" \
"dev:2.2
dev:2.0
dev:2.3
ops:0.1
ops:0.0
[cancel]" "$(printf '%s\n' "$PICKS" | cut -d"$sep" -f1)"
printf '%s\n' "$PICKS" | grep -q "$(printf '\033[1m▸')" \
    && { TESTS_FAIL=$((TESTS_FAIL+1)); echo "  FAIL session header leaked into the picks list"; } \
    || { TESTS_PASS=$((TESTS_PASS+1)); echo "  ok   no session header in the picks list"; }
printf '%s\n' "$PICKS" | grep -q "$(printf '\033[2m└\033[0m')" \
    && { TESTS_FAIL=$((TESTS_FAIL+1)); echo "  FAIL subprocess row leaked into the picks list"; } \
    || { TESTS_PASS=$((TESTS_PASS+1)); echo "  ok   no subprocess row in the picks list"; }
assert_contains "picks rows name their session and window" "$(printf '\033[2mdev ▸ \033[3m2 w2\033[0m')" "$PICKS"

# An fzf too old for the timer event keeps the static tree: the picker still
# works, it just does not refresh on its own.
stub_fzf_pick "$SANDBOX/fzf-dump-18"
STUB_FZF_VERSION=0.60.0 "$PWD/scripts/pane.sh" switch >/dev/null 2>&1
ARGV18=$(sed -n '/== ARGV/,/== ENV/p' "$SANDBOX/fzf-dump-18")
grep -q 'every(' <<< "$ARGV18" \
    && { TESTS_FAIL=$((TESTS_FAIL+1)); echo "  FAIL timer bound on an fzf without it"; } \
    || { TESTS_PASS=$((TESTS_PASS+1)); echo "  ok   no timer bind on an old fzf"; }
grep -q 'id-nth' <<< "$ARGV18" \
    && { TESTS_FAIL=$((TESTS_FAIL+1)); echo "  FAIL id-nth bound on an fzf without it"; } \
    || { TESTS_PASS=$((TESTS_PASS+1)); echo "  ok   no id-nth bind on an old fzf"; }
assert_contains "old fzf still opens on the marked row" "<start:pos(2)>" "$ARGV18"

# join keeps its tree static while you type — a reload would drop the rows
# you marked — but the board still refreshes, and the refresh matches the
# marked rows by their row id, so they survive it.
stub_fzf_pick "$SANDBOX/fzf-dump-19"
"$PWD/scripts/pane.sh" join >/dev/null 2>&1
ARGV19=$(sed -n '/== ARGV/,/== ENV/p' "$SANDBOX/fzf-dump-19")
grep -q 'change:' <<< "$ARGV19" \
    && { TESTS_FAIL=$((TESTS_FAIL+1)); echo "  FAIL join tree reloaded while typing"; } \
    || { TESTS_PASS=$((TESTS_PASS+1)); echo "  ok   join tree stays static while typing"; }
assert_contains "join board refreshes synchronously" "every(2):reload-sync(" "$ARGV19"
assert_contains "join rows carry a stable id for the reload" "<--id-nth=3>" "$ARGV19"

# The animation: the busy glyph is a spinner frame, and the picker advances
# it between two board refreshes (fzf >= 0.73 for the timer event). The tick
# must stay fast — a lingering reload is superseded and the board freezes —
# and fzf's own loading indicator is hidden so it cannot compete for reloads.
assert_contains "the board animates between refreshes" "every(0.1):reload(" "$ARGV17"
grep -q 'reload(sleep' <<< "$ARGV17" \
    && { TESTS_FAIL=$((TESTS_FAIL+1)); echo "  FAIL the tick sleeps, starving the tree's spin"; } \
    || { TESTS_PASS=$((TESTS_PASS+1)); echo "  ok   the tick reloads immediately so the tree animates"; }
assert_contains "the textarea loading indicator is hidden" "<--no-spinner>" "$ARGV17"

# A tick moves the spinner on: two ticks in a row show two different frames,
# and the frame is always one of the eight.
TICKDIR="$SANDBOX/tick"
mkdir -p "$TICKDIR"
export TMUX_FZF_PANE_CACHE="$TICKDIR"
"$PWD/scripts/.pane-render" refresh >/dev/null 2>&1
f1=$("$PWD/scripts/.pane-render" tick "" | grep -o '⣽\|⣾\|⣻\|⣟\|⣏\|⣧\|⣦\|⣤' | head -1)
f2=$("$PWD/scripts/.pane-render" tick "" | grep -o '⣽\|⣾\|⣻\|⣟\|⣏\|⣧\|⣦\|⣤' | head -1)
[[ -n "$f1" && -n "$f2" && "$f1" != "$f2" ]] \
    && { TESTS_PASS=$((TESTS_PASS+1)); echo "  ok   a tick moves the spinner on"; } \
    || { TESTS_FAIL=$((TESTS_FAIL+1)); echo "  FAIL the spinner did not move ($f1 -> $f2)"; }
unset TMUX_FZF_PANE_CACHE

# The frame rate is a knob: a custom interval shows up in the timer bind,
# and 0 freezes the spinner while the board keeps refreshing.
stub_fzf_pick "$SANDBOX/fzf-dump-20"
TMUX_FZF_PANE_SPINNER=0.5 "$PWD/scripts/pane.sh" switch >/dev/null 2>&1
ARGV20=$(sed -n '/== ARGV/,/== ENV/p' "$SANDBOX/fzf-dump-20")
assert_contains "the frame rate is configurable" "every(0.5):reload(" "$ARGV20"
stub_fzf_pick "$SANDBOX/fzf-dump-21"
TMUX_FZF_PANE_SPINNER=0 "$PWD/scripts/pane.sh" switch >/dev/null 2>&1
ARGV21=$(sed -n '/== ARGV/,/== ENV/p' "$SANDBOX/fzf-dump-21")
grep -q 'every(0)' <<< "$ARGV21" \
    && { TESTS_FAIL=$((TESTS_FAIL+1)); echo "  FAIL the spinner froze but its tick still runs"; } \
    || { TESTS_PASS=$((TESTS_PASS+1)); echo "  ok   a zero interval freezes the spinner"; }
assert_contains "the board still refreshes while frozen" "every(2):reload(" "$ARGV21"

# [cancel] is a row like any other in the tree, but it is not a pane: enter
# on it must not reach tmux as a target — no switch-client, no move-pane.
export STUB_TMUX_LOG="$SANDBOX/tmux.log"
: > "$STUB_TMUX_LOG"
stub_fzf_pick "$SANDBOX/fzf-dump-22"
STUB_FZF_PICK_GREP='^\[cancel\]' "$PWD/scripts/pane.sh" switch >/dev/null 2>&1
grep -q 'switch-client' "$STUB_TMUX_LOG" \
    && { TESTS_FAIL=$((TESTS_FAIL+1)); echo "  FAIL enter on [cancel] called switch-client"; } \
    || { TESTS_PASS=$((TESTS_PASS+1)); echo "  ok   enter on [cancel] leaves switch alone"; }
: > "$STUB_TMUX_LOG"
stub_fzf_pick "$SANDBOX/fzf-dump-23"
STUB_FZF_PICK_GREP='^\[cancel\]' "$PWD/scripts/pane.sh" join >/dev/null 2>&1
grep -q 'move-pane' "$STUB_TMUX_LOG" \
    && { TESTS_FAIL=$((TESTS_FAIL+1)); echo "  FAIL join on [cancel] called move-pane"; } \
    || { TESTS_PASS=$((TESTS_PASS+1)); echo "  ok   join on [cancel] leaves move-pane alone"; }
# A real row still acts: the default pick (line 1, a session row) carries a
# pane target, so the switch chain must run.
: > "$STUB_TMUX_LOG"
stub_fzf_pick "$SANDBOX/fzf-dump-24"
"$PWD/scripts/pane.sh" switch >/dev/null 2>&1
TMUX_LOG_CONTENT=$(cat "$STUB_TMUX_LOG")
assert_contains "a real row still switches" "switch-client" "$TMUX_LOG_CONTENT"
assert_contains "a real row still selects the pane" "select-pane" "$TMUX_LOG_CONTENT"
unset STUB_TMUX_LOG

# Field 3 contract: every row carries its pane's id (%N) as field 3 — that
# is what --id-nth=3 tracks across a reload and what the MRU record reads
# back off the picked row. The cancel row carries the literal "cancel".
# Tree and picks list must both hold the contract, or the joins break.
stub_fzf_pick "$SANDBOX/fzf-dump-25"
"$PWD/scripts/pane.sh" switch >/dev/null 2>&1
STDIN25=$(sed -n '/== STDIN/,$p' "$SANDBOX/fzf-dump-25" | sed 1d)
field3_ok() { # field3_ok <rendered-list> — every row's field 3 is %N or cancel
    printf '%s\n' "$1" | awk -F"$sep" '
        $3 == "cancel" { next }
        $3 !~ /^%[0-9]+$/ { bad++ }
        END { exit bad ? 1 : 0 }'
}
field3_ok "$STDIN25" \
    && { TESTS_PASS=$((TESTS_PASS+1)); echo "  ok   tree rows carry pane ids in field 3"; } \
    || { TESTS_FAIL=$((TESTS_FAIL+1)); echo "  FAIL tree row field 3 is not a pane id"; }
PICKS25=$("$PWD/scripts/.pane-render" auto "claude" 2>/dev/null)
field3_ok "$PICKS25" \
    && { TESTS_PASS=$((TESTS_PASS+1)); echo "  ok   picks rows carry pane ids in field 3"; } \
    || { TESTS_FAIL=$((TESTS_FAIL+1)); echo "  FAIL picks row field 3 is not a pane id"; }

# The MRU records pane ids only: enter on [cancel] exits before the record,
# so the file keeps its previous content. The id must be one the stub tmux
# lists — pane.sh prunes dead panes from the log on every open.
printf '%%4\n' > "$XDG_CACHE_HOME/tmux-fzf-pane-mru"
stub_fzf_pick "$SANDBOX/fzf-dump-26"
STUB_FZF_PICK_GREP='^\[cancel\]' "$PWD/scripts/pane.sh" switch >/dev/null 2>&1
assert_eq "cancel records no MRU entry" "%4" "$(tail -1 "$XDG_CACHE_HOME/tmux-fzf-pane-mru")"

# The tick and the cache: a tick re-renders the cached list with the spinner
# moved on and never touches tmux; an auto render serves the cache while it
# is fresh and recomputes once the stamp goes stale.
export TMUX_FZF_PANE_CACHE="$SANDBOX/cache-tick"
mkdir -p "$TMUX_FZF_PANE_CACHE"
export STUB_TMUX_LOG="$SANDBOX/tick.log"
"$PWD/scripts/.pane-render" refresh >/dev/null 2>&1
: > "$STUB_TMUX_LOG"
"$PWD/scripts/.pane-render" tick "" >/dev/null 2>&1
[[ -s "$STUB_TMUX_LOG" ]] \
    && { TESTS_FAIL=$((TESTS_FAIL+1)); echo "  FAIL a tick called tmux"; } \
    || { TESTS_PASS=$((TESTS_PASS+1)); echo "  ok   a tick re-renders from the cache alone"; }
: > "$STUB_TMUX_LOG"
"$PWD/scripts/.pane-render" auto >/dev/null 2>&1
[[ -s "$STUB_TMUX_LOG" ]] \
    && { TESTS_FAIL=$((TESTS_FAIL+1)); echo "  FAIL a fresh cache still called tmux"; } \
    || { TESTS_PASS=$((TESTS_PASS+1)); echo "  ok   a fresh cache is served without tmux"; }
echo 0 > "$TMUX_FZF_PANE_CACHE/stamp"
: > "$STUB_TMUX_LOG"
"$PWD/scripts/.pane-render" auto >/dev/null 2>&1
[[ -s "$STUB_TMUX_LOG" ]] \
    && { TESTS_PASS=$((TESTS_PASS+1)); echo "  ok   a stale cache recomputes"; } \
    || { TESTS_FAIL=$((TESTS_FAIL+1)); echo "  FAIL a stale cache was served from cache"; }
unset STUB_TMUX_LOG TMUX_FZF_PANE_CACHE

finish "pane.t.sh"
