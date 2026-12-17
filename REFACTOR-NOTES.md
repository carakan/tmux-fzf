# tmux-fzf refactor — completion record (2026-12-15)

The technical-debt cut is **done and committed**; the suite is at **91/91**.
This document is kept as a record of what changed, why, and the empirical
facts future edits should not re-derive.

## What was cut (all committed)

- **`.pane-render` batch 1 — shared `awk_prelude`.** One BEGIN block builds
  the agent-name (`aname`/`apid`), state (`stat`) and MRU rank (`rank`) maps;
  `render_flat`/`render_tree`/`render_picks` all reuse it instead of three
  copies of the parse.
  - **Gotcha:** prelude counters must NOT be bare `n`/`i`/`p` — `render_picks`
    keeps its row count in `n`. They are `na`/`ia`, `nst`/`is`, `ir`. The
    comment in the file says so; don't "simplify" the names back.
- **`.pane-render` batch 2 — field 3 = pane id, `ids` cache deleted.** Every
  emitted row carries the pane id (`%N`) in field 3 (via `id_of[tgt] = id`);
  `render_ids()` and the `ids` cache file are gone. Pane ids are stable
  across S:W.P index shifts, so `--id-nth=3` join tracking improved and one
  cache file + one awk lookup died.
- **`.pane-render` batch 3 — status-loop fork cuts.** `$(< file)` behind `-f`
  guards, one `busy_re` ERE for the capture-pane busy heuristic (phrases
  included), accumulation straight into `pane_statuses`, builtin legend loop.
  The 2-second refresh and every keystroke recompute no longer fork
  `cat`/`grep` 3–5× per pane.
- **`scripts/pane.sh` — MRU from the picked row.** The switch branch reads the
  pane id off field 3 of the picked row with a `^%[0-9]+$` guard, instead of
  the deleted `ids` cache. Version parse is now
  `read -r fzf_version _ < <(fzf --version 2>/dev/null)` (no `head`/`awk`
  forks); unset folds to 0 through the existing numeric guards.
- **`.envs` — dead `TMUX_FZF_POPUP_PINNED` removed** (nothing read it).
- **`scripts/window.sh` — link/move merged** into one branch running
  `tmux "$action"-window` (they differed only in the subcommand; both
  computed a dead `last_win_num`). **Rename via `tmux command-prompt -I`**
  with prefill, replacing the mkfifo+split-window apparatus whose fixed
  `/tmp` path collided across servers.
- **`scripts/session.sh` — detach list in one fork** (`list-sessions -F` +
  awk set filter; the old `grep "^$multi-line-list"` only ever matched one
  attached name). **New/rename via `command-prompt`**:
  `new-session -d -s '%%' ; switch-client -t '%%'` and
  `rename-session -t '$target' '%%'`.
- **`scripts/menu.sh` — single-pass parser.** The head/tail/wc fork-loop
  (4 forks per pair) is one `awk 'NR % 2 == 1'`; the lookup is an exact-match
  awk (`$0 == t { if ((getline) > 0) print; exit }`) instead of
  `sed -n "/$target/{n;p;}"`, which treated the item as a regex. Execution
  (`tmux -c {}` / `tmux popup … {}`) unchanged.
- **`scripts/process.sh` — signal map.** The 7-branch `_kill` elif chain is a
  nested case; pid+user come from one `read -r user pid _rest <<< …` instead
  of two awk forks.
- **`scripts/clipboard.sh` — printf format bug fixed.** `printf "$contents"`
  let a `%` in clipboard text act as a format spec; the `\n` literals now
  live in the string (`$'…'`) and the printf is `'%s'`.

## Tests

- **Fixtures fixed:** the tmux stub hardcoded macOS `$HOME`
  (`/Users/carakan/...`) while the restyle `~`-substitution uses the real
  `$HOME`. The stub heredoc is unquoted, so the path is now `$HOME/dev/…` —
  both machines agree. Baseline went 82/84 → 84/84 → **91/91**.
- **New checks (all green):**
  - Field-3 contract: every tree and picks row's field 3 matches `^%[0-9]+$`
    except `[cancel]` (field 3 `cancel`).
  - `[cancel]` records no MRU entry (the id must be one the stub lists —
    `pane.sh` prunes dead panes on every open).
  - `tick` re-renders from the cache alone: zero tmux calls.
  - Cache staleness: fresh stamp → no tmux calls; stale stamp → recompute.
  - Legend shows only states on screen (negative assertion for ⏳❓⏸).
  - Already covered, verified present: MRU record happy path (`pick
    recorded`), `TMUX_FZF_SWITCH_CURRENT=1`, parked state, path styles
    (basename/full; fish is the default in the flat-list test).

## Second pass (post-completion audit, 2026-12-15)

A fresh audit of the hot paths found and cut the forks the first pass
missed; suite stayed 91/91, and the awk/bracket-strip changes were smoke
tested against real tmux:

- **`.pane-render` `render_cached`** forked `cat` on *every keystroke*
  (change:reload → auto → cached). Now a builtin `read -r -d ''` +
  `printf '%s'` — the pattern `render_tick` already used.
- **`pane.sh`**: legend/index `cat` → `$(< file)` (both already `-f`
  guarded); the switch chain's three `sed | xargs` forks → parameter
  expansion (`"${target%%:*}"`, `"${target%%.*}"`) + direct tmux calls;
  `target_win`/`target_swap` seds → expansion; the break branch's
  `display-message | sed` pair and `list-windows | sort | head | sed` →
  bash strip + a max-index loop.
- **`window.sh`**: the `[session]` strip sed pair → bash; `src_win` and
  `target_swap` seds → `"${…%%: *}"`. (The multi-line `target=` sed in the
  kill path stays: per-line semantics need it.)
- **`session.sh`**: `[session]` strip → bash; both `[current]` seds →
  `${target_origin/\[current\]/$current_session:}` — also fixes a latent
  bug: a session name containing `/` or `&` broke the sed delimiter /
  replacement. (The multi-line `target=` sed stays, same reason.)
- **`.preview`** (runs on every cursor move): the flat-line `sed 's/: .*$//'`
  → `"${1%%: *}"`; `xargs -I{} tmux capture-pane` → direct call.
- **`keybinding.sh`**: `sed '1s/^/[cancel]\n/'` prepend → printf through a
  variable; the two `grep -o` probes → `[[ == *… ]]`; `awk | sed | xargs`
  → one awk (`sub(/^ +/, "")` folded in) + xargs.

Deliberately kept: `session.sh:60` and `window.sh:54` multi-line `target=`
seds (per-line cut semantics), the join `grep | sort | xargs` (multi-select),
the window-kill `sort -r | while` (multi-select), `main.sh:11`'s sed (one
fork, one launch).

## Third pass (coverage + two real bugs, 2026-12-15)

Six rewritten scripts had no tests at all (menu, process, clipboard,
session, window, keybinding). Each got a case file; the suite went from
91 to 188 checks over 10 cases. Two tests immediately caught real bugs
the first two passes had shipped:

- **session.sh detach listed nothing**: the attached-set awk keyed
  `k[name ":"]` but compared against names with the colon already
  stripped — the intersection was always empty. Fixed to `k[name]`.
- **`&` in the `[current]` replacement**: bash's `${var/pat/repl}`
  treats `&` in the replacement as the matched text — the same trap as
  sed, so the first-pass "fix" for names with `/` or `&` still broke on
  `&` (session `a&b` resolved to `a[current]b`). Both scripts now splice
  the prefix literally: `[[ "$t" == "[current]"* ]] && t="$cur:${t#…}"`
  (session.sh ×2, window.sh ×1).

Fork cuts that came with the pass: process.sh's per-open head+sed →
parameter expansion; menu.sh's `xargs -I{}` → direct tmux call (the
command is one line by construction); clipboard.sh's two-per-entry tr
forks → bash substitution, pick seds → per-line bash, and the
xargs-into-`sh -c` paste pipes → read loops (which also removed a
quoting hazard: an index with a quote would have been re-parsed).

Test-harness facts learned the hard way:
- A stub generated by `{ echo …; } > file` has no shebang and its lines
  execute as commands; generate stubs with a heredoc containing printf.
- The tool shell's `$$` (~2³⁰+n) is NOT killable from a child process
  here ("No such process") — pid-namespace artifact. The process
  fixture uses a live `sleep 30 &` child pid instead.
- `head -1` on the tmux log grabs the setup calls (list-windows,
  display-message); assert the action with `tail -1` or `grep <subcmd>`.

## Fourth pass (spinner lag, 2026-12-17)

Reported: the switch picker's fzf loading indicator ("spinner on the input")
flashed/lagged while typing, while the tree's per-pane busy glyphs animated
smoothly.

Root cause (live fzf 0.76.0): `--spinner` is a *streaming input indicator* —
it animates only while a reload is in flight, at ~9fps. The tick reload
finishes in ~20ms, so it draws 0–1 frames: isolated flashes, read as lag. The
tree glyphs are smooth because their frames are *content* — every tick
re-emits the list with the next glyph, riding the real redraws.

First attempt: sleep-fill the tick (`sleep 0.08; … tick`) to keep a reload in
flight. It smoothed the indicator but froze the tree in `--tmux` popup mode —
the sleep-filled reload spans the whole 0.1s interval, so fzf supersedes it
with the next tick before it completes, and the tick that re-emits the tree
barely runs (spin counter stuck at 1). Inline fzf did not show this; only the
popup/proxy path does.

Final fix: hide the indicator, keep the tick fast. The picker passes
`--no-spinner` (fzf >= 0.76) and the tick is a bare
`every(0.1):reload(.pane-render tick {q})` again. The tree's busy glyphs are
the spinner; they advance every tick with no in-flight reload needed. Verified
live (spin counter cycles each tick in the popup picker) and the suite is
green. The user's global config themes their own pickers' spinner
(`spinner:#568ea3`) — untouched; only this picker hides its indicator, because
fzf's in-flight indicator and the tree glyph compete for one reload slot.

## Fifth pass (previous panel marker, 2026-12-17)

The switch picker marks "the pane you came from" — the pane Enter returns
to — and opens the cursor on it. The marker used to be a bold-blue return
arrow (U+21A9) derived only from the MRU log, so `TMUX_FZF_MRU=0` (recording
becomes a no-op, rank stays empty) lost the marker entirely.

Two changes:

1. **Restyle**: bold-blue U+21A9 → bold-yellow left arrow (U+F060,
   `nf-fa-arrow_left`). In awk it is written as UTF-8 octal escapes
   (`mark_g = "\357\201\240"`): a literal PUA character does not survive some
   edit paths, and the awk program is a single-quoted bash string that cannot
   contain `'`.

2. **MRU-independent fallback**: `compute_snapshot` now also queries tmux's
   own previously-active pane — `tmux display-message -p -t '{last}'
   '#{pane_id}'` (what `last-pane` selects) — and passes it to awk as
   `lastpane`. When MRU recency yields no `lastid` (log off or empty) the
   `END` block falls back to it, guarded to a real pickable row
   (`lastpane in b`) that is not the current pane (`lastpane != id_of[cur]`).
   MRU still wins when recency exists.

The marker is baked into the cached tree at render time, so it persists
across ticks for free (`render_tick` only substitutes spin frames). Verified
live: with MRU off the marker sits on tmux's `{last}` pane and the cursor
opens there; the suite adds `MRU=0 marks tmux's last pane` (the stub answers
`STUB_LAST`). 10 cases / 190 checks green.

## Sixth pass (per-entity SWITCH_CURRENT, 2026-12-17)

`TMUX_FZF_SWITCH_CURRENT` was one global boolean: non-empty re-admitted the
current pane, window and session to all three pickers; unset excluded all
three. No way to include the current pane but not the current session.

Added per-entity overrides `TMUX_FZF_SWITCH_CURRENT_PANE` / `_WINDOW` /
`_SESSION`, resolved by one helper in `.envs` (`tmux_fzf_include_current`)
that every picker shares: per-entity `1` includes that entity's current, `0`
excludes it, unset/empty falls back to the global (non-empty includes —
legacy, even `"0"`); nothing set excludes. A per-entity `0` overrides a
global `1` — that is the point: mix include/exclude per picker.

Wiring: `session.sh` and `window.sh` gate their current-item strip on the
helper. `.pane-render` computes `excl_current` once in `compute_snapshot`
via the helper; both awk sites (`render_tree`, `render_picks`) read it, so
the pane path shares the same resolution. `session.sh` now computes
`current_session` unconditionally — the `[current]` row splice needs it even
when the current session stays listed. `render_flat` (kill/swap/break/resize)
is untouched by design: it splices a `[current]` row, not `excl_current`, so
the switch never applied there.

Tests: window and session each get an include (`=1`, global unset) and an
override (`=0` with global `1`) case. The pane tree renders byte-identically
for included vs excluded in the fixture (the current pane's row is the same
either way; only pickability differs), so the pane case is a parity smoke
test (`_PANE=1` reproduces the global `=1` tree); the helper is verified
directly and by the window/session cases. 10 cases / 195 checks.

## Documentation (env var reference, 2026-12-17)

README gained a consolidated **Environment variables** section: a detailed
table of every user-configurable knob — including `TMUX_FZF_SPINNER_CHARS`,
previously undocumented — plus the plugin-set internals and the deprecated
ones (`OPTIONS`, `BIN`, `PREVIEW_FOLLOW`, `POPUP_PINNED`). `SPINNER_CHARS`
was also added to the in-context pane-tree table. Docs only; the suite is
unaffected (10 cases / 195 checks). The GFM tables were render-verified with
marked: an escaped `\|` inside a code span is the literal pipe, an unescaped
`|` splits the cell — so the ORDER default uses `\|` and its meaning spells
"Pipe-separated" instead.

## Empirical facts (verified, do not re-derive)

- **`command-prompt` takes `-t target-client`, NOT `-c`** (`-c` → "unknown
  flag"). `TMUX_FZF_CLIENT_ARG` carries `-c`, so pin the client with a
  separate `cp_client="-t $TMUX_FZF_CLIENT"`.
- **Bare `;` is the command separator in tmux-parsed command strings**
  (command-prompt templates, source-file lines). `\;` is NOT — it becomes a
  literal token and the rest of the sequence dies.
- **`tmux -c <string>` runs the string through the user's login shell** (not
  as tmux commands) — that is what menu.sh's `tmux -c {}` relies on.
- **`$(< file 2>/dev/null)` returns EMPTY even when the file exists** (bash
  5.3): the optimization applies only when the stdin redirection is the sole
  redirection. Use `-f` guards + bare `$(< file)`.
- `command-prompt` with no attached client → "no current client"; via
  `run-shell -b` it falls back to the most recently active client, which is
  why `cp_client` pinning matters with multiple clients.
- fzf: `--with-nth` transforms before `--nth`; `--id-nth` indexes original
  fields; `reload` drops multi-select marks, `reload-sync` preserves them;
  `{}` in preview = the original line.
- **tmux `{last}` is a valid target specifier** — `display-message -p -t
  '{last}' '#{pane_id}'` returns the previously-active pane's id, with or
  without `-c <client>`. `#{pane_last_id}` / `#{window_last_id}` are NOT
  format vars (empty).
- **The `.pane-render` awk program is a single-quoted bash string** — any
  `'` inside it (even in a comment) ends the string early and bash then
  parses awk source. Write glyphs as octal escapes (`\357\201\240`), never
  literal apostrophes.

## Deliberately NOT changing (decided, don't re-litigate)

- Version gates (`have_timer` ≥0.73, `have_identity` ≥0.71,
  `have_spinner` ≥0.76): ~12 documented lines, cheap, keep.
- `mru.sh`, `main.tmux`, `main.sh`, `copy-mode.sh`, `keybinding.sh`,
  `command.sh`: audited, fine as-is.
- Picks mode stays (it's the query-filtered list; not debt).
- Menu commands remain shell commands (`tmux -c {}`), not tmux commands.

## UX change to flag (revertable)

Window/session naming now opens a tmux `command-prompt` line instead of a
30% split-window with a fifo. If the user dislikes it, the old apparatus is
recoverable from git history (one block per script).

## Workflow reminders

- Commit: `git -c commit.gpgsign=false commit …` (no gpg key on this box;
  the eval `commit` namespace fails with "gpg failed to sign the data").
- Push: `git -c credential.helper='!gh auth git-credential' push
  https://github.com/carakan/tmux-fzf master`, then `git fetch -q origin`
  here, then `git pull --ff-only -q origin master` in
  `~/.tmux/plugins/tmux-fzf`.
- Portable to macOS: no GNU-only flags, no `flock`, no `tac`; ONE-TRUE-TO-RULE
  awk (no command getline); bash 3.2 compatible (no associative arrays).
- fzf ≥ 0.53 baseline; user runs 0.75. Keep README tiers in sync with code.
- Reviewer subagent is broken here (429) — audits are personal.