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

## Fourth pass (spinner lag fix, 2026-12-16)

Reported: the pane switch picker's fzf loading indicator ("the spinner on the
input") showed with lag/judder while typing, while the tree's busy glyphs
(tick-driven, per pane) animated smoothly.

Root cause (verified against the live fzf 0.76.0):
- fzf's `--spinner` is a *streaming input indicator* (man page) — it animates
  only while a reload is in flight, at ~9 fps.
- The switcher's tick reload finished in ~20ms (cached-list read + one
  substitution). At 9fps a 20ms reload draws 0–1 frames, so the indicator
  appeared as isolated single-frame flashes instead of an animation — that
  reads as lag.
- The tree's busy glyphs are smooth because their frames are *content*: every
  tick re-emits the list with the next glyph, so the animation rides the real
  redraws, not fzf's animation timer.

Fix: keep a reload continuously in flight — the tick binding now sleeps 80% of
the spin interval before re-emitting the cached list, so fzf always has a
reload in flight and the indicator animates smoothly between board refreshes:
`every(0.1):reload(sleep 0.08; .pane-render tick {q})`. Verified live
(user-confirmed): the indicator animates continuously — 12/12 samples idle
and while typing — and list updates stay immediate.

The user's global fzf config themes the spinner (`spinner:#568ea3`), so the
goal was to make it animate, not hide it. The config's performance philosophy
(avoid synchronous per-keystroke stalls, prefer async/bg) is consistent with
this fix, which keeps the animation reload async.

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