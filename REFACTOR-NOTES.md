# tmux-fzf refactor — continuation notes (2026-12-15)

Working doc for finishing the technical-debt cut. Committed state of this
document = the exact state to resume from.

## Resume checklist

1. `git log --oneline -3` — HEAD should be the "pane board refactor" commit
   described below; tree clean.
2. `bash test/run.sh` — expect **82/84**, failing exactly:
   - `kill uses the flat list`
   - `full style keeps the verbatim path`
   Both are the pre-existing macOS `$HOME` fixture mismatch (see *Tests* §1).
3. Work the *Pending* items in order; each ends with the suite back to the
   same 82/84 baseline (fewer, once the fixtures are fixed).

## Done (committed)

- **`.pane-render` batch 1 — shared `awk_prelude`.** One BEGIN block builds
  the agent-name map (`aname`/`apid`), state map (`stat`) and MRU rank map
  (`rank`) from the environment; `render_flat`, `render_tree`, `render_picks`
  all use `"$awk_prelude$dir_shrink"'…'` instead of three copies of the parse.
  Renderers that don't need a map ignore it.
  - **Gotcha that cost an hour:** the prelude's loop counters must NOT be
    named `n`/`i`/`p` bare. `render_picks` keeps its row count in `n` and
    reuses `i`/`p` as scratch; a prelude counter called `n` left the first
    rows of the picks list empty (END printed the uninitialized `prow[1..n]`).
    They are now `na`/`ia`, `nst`/`is`, `ir`. `render_tree` is safe because
    its `n` (in `print_kids`) is a local awk function parameter. Comment in
    the file says this — don't "simplify" the names back.
- **`.pane-render` batch 2 — field 3 = pane id, `ids` cache deleted.** Every
  emitted row (session/window/pane/subprocess/pick) now carries the pane id
  (`%N`) in field 3 instead of `s:`/`w:`/`p:`/`x:`/`p:<tgt>` tags. Built via
  `id_of[tgt] = id` in the tree's pane loop. `render_ids()` and
  `cache_write ids` are gone; the `ids` cache file is no longer written.
  - Why: pane id is stable across S:W.P index shifts, so fzf `--id-nth=3`
    join tracking gets better, and one cache file + one awk lookup die.
- **`.pane-render` header** documents the `tick` mode.
- **`scripts/pane.sh` — MRU from the picked row.** The switch branch reads
  the pane id off field 3 of the picked row (`rest=${target_origin#*"$sep"}`
  …) with a `^%[0-9]+$` guard, instead of the deleted `ids` cache. This is
  what restores `pick recorded` to green.

## Pending (in order)

### 1. `.pane-render` batch 3 — status-loop fork cuts — DONE

Applied: `$(< file)` with `-f` guards (see the `$(< file 2>/dev/null)`
finding below — inner redirects silently break it), one `busy_re` ERE used
unquoted in `[[ =~ ]]` for the capture-pane busy check (phrases included;
no more grep fork), accumulation straight into `pane_statuses` (the
`statuses` variable and duplicate export are gone), `render_legend` reads
`pane_statuses` with a builtin loop, and the `render_cached` stamp read is
`$(< file)`. Suite green (82/84). The original plan, kept for reference:

In `compute_snapshot`'s per-pane loop:

- `expiry=$(cat "$tas_dir/wait/…")` and `case "$(cat "$tas_dir/panes/….status")"`
  → `$(< file)` (bash builtin, no fork). Guard with `2>/dev/null`; the
  `-f` tests above already prove existence for the wait file.
- `tmux capture-pane -p -t "$pid" -S -5 | grep -qE '…'` →
  `captured=$(tmux capture-pane -p -t "$pid" -S -5 2>/dev/null)` then
  `[[ "$captured" == *"esc to interrupt"* || "$captured" == *Thinking* ||
  "$captured" =~ ⠋|⠙|⠹|⠸|⠼|⠴|⠦|⠧|⠇|⠏|⣾|⣽|⣻|⣿|⣯|⣷|⣟|✢|✳|✶|✻|✽|✦ ]]`
  (globs for the phrases, regex for the single glyphs — no spaces in the
  regex side). `tmux capture-pane` stays a fork: it's a tmux call, and
  macOS awk has no command getline.
- Accumulate straight into `pane_statuses`; drop the `statuses` variable and
  the later `pane_statuses="$statuses"`.
- `render_legend` currently reads `$statuses` → read `$pane_statuses`.
- Remove the duplicate mid-function `export agent_names pane_statuses`;
  keep one export of each after the loop.

Net effect: the 2-second refresh and every keystroke recompute stop forking
`cat`/`grep` 3–5× per pane.

### 2. `.envs` + `test/cases/envs.t.sh` — drop `TMUX_FZF_POPUP_PINNED` — DONE

Dead variable removed (case block + comment); the envs test now asserts
`TMUX_FZF_COMPACT`/`TMUX_FZF_POPUP_WIDTH` only ("compact marker and width
knob" → "0 62"). Suite green.

### 3. `scripts/window.sh` — merge link/move, native rename — DONE

`link`/`move` merged into one branch running `tmux "$action"-window`; dead
`last_win_num` deleted; rename now uses `tmux command-prompt -I "$cur_name"
-p "Window name: " "rename-window -t '$target' '%%'"`.

### 4. `scripts/session.sh` — one fork for the list, native prompts — DONE

Detach branch: one `tmux list-sessions -F '#{session_name} #{session_attached}'`
+ awk set filter (the old `grep "^$multi-line-list"` only ever matched one
attached name). New: `command-prompt -p "Session name: " "new-session -d -s
'%%' ; switch-client -t '%%'"`. Rename: `command-prompt -I "$target" -p "New
name: " "rename-session -t '$target' '%%'"`.

### Empirical tmux facts (verified on tmux 3.8a this machine, 2026-12-15)

- **`command-prompt` takes `-t target-client`, NOT `-c`** (`-c` → "unknown
  flag"). `TMUX_FZF_CLIENT_ARG` carries `-c`, so build `cp_client="-t
  $TMUX_FZF_CLIENT"` separately when pinning the client.
- **Bare `;` is the command separator in tmux-parsed command strings**
  (command-prompt templates, source-file lines). `\;` is NOT — it becomes a
  literal token and the rest of the sequence dies (verified via source-file:
  `run-shell A \; run-shell B` produced only A's output). The old handoff
  sketch's `\;` was wrong; the committed code uses bare `;`.
- **`tmux -c <string>` runs the string through the user's login shell** (not
  as tmux commands) — that is what menu.sh's `tmux -c {}` relies on; keep it.
- **`$(< file 2>/dev/null)` returns EMPTY even when the file exists** (bash
  5.3): `$(< file)` is an optimization that only applies when the stdin
  redirection is the sole redirection; adding `2>/dev/null` degrades it to a
  null command. Use `-f` guards + bare `$(< file)` (already applied in
  `.pane-render` batch 3).
- `command-prompt` with no attached client → "no current client"; via
  `run-shell -b` it falls back to the most recently active client, which is
  why `cp_client` pinning matters with multiple clients.

### 5. `scripts/menu.sh` — single-pass parser

Replace the `while [ $(echo -ne … | wc -l) -ge 2 ]` fork-loop menu parser
with one awk pass. Make the `sed -n "/$target/{n;p;}"` lookup regex-safe
(target may contain `/` or `.`).

### 6. `scripts/process.sh` — signal map

Collapse the 7-branch `_kill` if/elif chain into a case/signal map; get
pid+user with one awk/read instead of two.

### 7. `scripts/clipboard.sh` — printf format bug

`printf "$contents"` breaks on `%` in clipboard content →
`printf '%s\n' "$contents"`.

### 8. `scripts/pane.sh` — version parse without a fork pair

`read -r fzf_version _ < <(fzf --version 2>/dev/null)` instead of the
current pipeline.

### Deliberately NOT changing (decided, don't re-litigate)

- Version gates (`have_timer` ≥0.73, `have_identity` ≥0.71,
  `have_spinner` ≥0.76): ~12 documented lines, cheap, keep.
- `mru.sh`, `main.tmux`, `main.sh`, `copy-mode.sh`, `keybinding.sh`,
  `command.sh`: audited, fine as-is.
- Picks mode stays (it's the query-filtered list; not debt).

## Tests — add/enhance (user asked for this)

### 1. Fix the two standing failures first

`kill uses the flat list` and `full style keeps the verbatim path` fail on
this Linux box because the tmux stub hardcodes macOS `$HOME`
(`/Users/carakan/...`) while the restyle `~`-substitution uses the real
`$HOME` (`/home/carakan`). Make the stub's pane paths `$HOME`-relative so
both machines agree; then the baseline is 84/84 and regressions are visible.

### 2. New checks (each pins something this refactor touched)

- **MRU record from the pick** — `stub_fzf_pick` a row, run `pane.sh switch`,
  assert `$XDG_CACHE_HOME/tmux-fzf-pane-mru` gained that row's field-3 pane
  id. *Nothing covered this; the ids-cache deletion was silent.* Also assert
  a `[cancel]`/decoration row records nothing (the `^%[0-9]+$` guard).
- **Field-3 contract** — for tree and picks output, every row's field 3
  matches `^%[0-9]+$` except `[cancel]` (field 3 `cancel`). Pins the new
  row format; would have caught the empty-`prow` bug immediately.
- **Picks ordering with MRU** — exists for ordering; extend to assert the
  recorded id equals the id of the row picked (ties field 3 to mru.sh).
- **`tick` mode** — after a `refresh`, run `tick`: output equals the cached
  list with the spinner glyph advanced one frame, and the stub tmux log
  shows **zero** tmux calls (the whole point of tick).
- **Cache staleness** — write an old `stamp`, run `auto`: tmux calls happen
  and the list is recomputed; write a fresh `stamp`: no tmux calls.
- **`TMUX_FZF_SWITCH_CURRENT=1`** — the current pane becomes a normal pickable
  row (excl_current=0 path).
- **Parked state** — a `parked/` sidecar file renders the parked glyph/color
  and outranks running/idle ordering.
- **Legend** — header shows only the states actually on screen.
- **Path styles** — `TMUX_FZF_PANE_PATH_STYLE=basename` and `fish` assertions
  (`full` partially exists already).

### 3. Conventions

- Tests live in `test/cases/*.t.sh`, sourced via `test/lib.sh`
  (`stub_tmux`, `stub_fzf_pick <dump> [pick-line]`, `STUB_FZF_PICK_GREP`,
  `STUB_TMUX_LOG`). Dumps have `== ARGV` / `== ENV` / `== STDIN` sections.
- Keep new tests deterministic and full-suite-safe (no timing races; the
  spinner assertions compare against the cached `spin` counter, not wall
  clock).

## Workflow reminders

- Commit: `git -c commit.gpgsign=false commit …` (no gpg key on this box).
- Push: `git -c credential.helper='!gh auth git-credential' push
  https://github.com/carakan/tmux-fzf master`, then `git fetch -q origin`
  here, then `git pull --ff-only -q origin master` in
  `~/.tmux/plugins/tmux-fzf`.
- Portable to macOS: no GNU-only flags, no `flock`, no `tac`; ONE-TRUE-TO-RULE
  awk (no command getline).
- fzf ≥ 0.53 baseline; user runs 0.75. Keep README tiers in sync with code.
- Reviewer subagent is broken here (429) — audits are personal.