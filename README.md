![demo](https://gitlab.com/sainnhe/img/-/raw/master/tmux-fzf.gif)

# Features

- Manage sessions (switch, new, rename, detach, kill).
- Manage windows (switch, link, move, swap, rename, kill).
- Manage panes (switch, break, join, swap, layout, kill, resize). Switch/join show a session ▸ window › pane tree with per-pane agent status.
- Search commands and append to command prompt.
- Search key bindings and execute.
- Search clipboard history and paste to current window.
- Process management (top, pstree, terminate, kill, interrupt, continue, stop, quit, hangup).
- User menu (run custom commands).
- Preview sessions, windows and panes.
- Multiple selection.

# Installation

## Requirements

- [GNU bash](https://www.gnu.org/software/bash/)
- [sed](https://www.gnu.org/software/sed/)
- [junegunn/fzf](https://github.com/junegunn/fzf/) ≥ 0.53 (native `--tmux` popups) — the live pane board wants ≥ 0.73 (timer events) and ≥ 0.71 (item identity); older fzf still gets the static tree
- tmux ≥ 3.3 (popup requirement of current fzf; tmux < 3.2 has no popups at all)
- [CopyQ](https://github.com/hluk/CopyQ/) (optional): Access system clipboard, fallback to builtin tmux buffers if copyq is not executable.
- [pstree](https://gitlab.com/psmisc/psmisc/) (optional): Display process tree.

The pane picker uses more of fzf as it gets newer, and degrades instead of breaking: the **live board** and its animation need ≥ 0.73 (timer events), the marked rows of a multi-select survive a reload with ≥ 0.71 (item identity), and fzf's own animated loading indicator needs ≥ 0.76 (`--spinner`). On 0.76 the pickers also run in a **native floating pane** (fzf's `--tmux` is now an alias for `--popup`), which on tmux 3.7+ can be zoomed to the whole window with `alt-z` (`toggle-zoom`).

**Note:** Please use this command to check whether tmux is able to find fzf [#1](https://github.com/sainnhe/tmux-fzf/issues/1): `tmux run-shell -b 'command -v fzf'`

## Install via [TPM](https://github.com/tmux-plugins/tpm/)

Add this line to your `~/.tmux.conf`

```tmux
set -g @plugin 'sainnhe/tmux-fzf'
```

Reload configuration, then press `prefix` + `I` (Shift+I).

# Usage

To launch tmux-fzf, press `prefix` + `F` (Shift+F).

This plugin supports multiple selection for some actions, you can press `TAB` and `Shift-TAB` to mark multiple items.

Most of the features work out of the box, but there are some features that need to be explained here.

## Kill Window(s)

The `kill` action in tmux-fzf actually uses `tmux unlink-window -k` instead of `tmux kill-window`.

The main difference between `unlink-window -k` and `kill-window` is that `kill-window` will kill current window and all other windows linked to it, while `unlink-window -k` will only kill current window.

The logic of `unlink -k` is a bit like hard links. If the current window only exists in one session, then kill; if the current window exists in multiple sessions, then unlink.

Btw, if you want to bind a key to kill current window, I would recommend `unlink-window -k` instead of `kill`.

## User Menu

You can add a custom menu to quickly execute some commands.

This feature is not enabled by default. To enable it, add something like this to `~/.tmux.conf`

```tmux
TMUX_FZF_MENU=\
"foo\necho 'Hello!'\n"\
"bar\nls ~\n"\
"sh\nsh ~/test.sh\n"
```

When you launch tmux-fzf, an extra item named `menu` will appear. Selecting this item will produce [this](https://user-images.githubusercontent.com/37491630/66251156-71836000-e73c-11e9-809d-e865651f8d7d.png).

There will be 3 items to select from: `foo`, `bar` and `sh`.

When you select `foo`, tmux will execute `echo 'Hello!'`.

When you select `bar`, tmux will execute `ls ~`.

When you select `sh`, tmux will execute `sh ~/test.sh`.

**Note:**

- `foo` and `echo 'hello'` are separated by `\n` in `TMUX_FZF_MENU`, and you need to add another `\n` after `echo 'hello'`.
- **DO NOT** add additional white spaces/tabs at the beginning of each line.
- Commands are executed using `tmux -c`, so please make sure `tmux -c "your command"` does work.

### Alternative format for TMUX_FZF_MENU

Here each menu item (`name + command`) consist of 3 lines:

1. name: Name of the item on the menu selection.
2. command: what will be execute when you select that item on the menu.
3. end of line (menu item): required end of line per menu item.

```tmux
TMUX_FZF_MENU="\
foo\n\              <- name
echo 'Hello!'\      <- command
\n""\               <- end of line
bar\n\
ls ~\
\n""\
sh\n\
sh ~/test.sh\
\n""\
nil--\n\n"          <- this is required
```

### Menu Popup

You can configure the menu output to appear on a popup window instead of the current pane you're on.

To enable this set the `TMUX_FZF_MENU_POPUP=1` variable.

You can also set the width and height for the popup window.

Default values:

```
TMUX_FZF_MENU_POPUP_WIDTH=50%
TMUX_FZF_MENU_POPUP_HEIGHT=50%
```

## Popup Window

Every picker opens as a tmux popup (`fzf --tmux`), which requires tmux ≥ 3.2; current fzf raises that to tmux ≥ 3.3. fzf ignores the popup flag entirely outside tmux, so the scripts also work from a bare shell.

The default geometry is `center,62%` — width only; the height is fzf's own default, which fills the client — and `center,96%,88%` on compact clients, see [Mobile and narrow clients](#mobile-and-narrow-clients). To change it, add your own `--tmux` flag to `FZF_DEFAULT_OPTS`, see [Fzf Behavior](#fzf-behavior).

# Customization

## Key Binding

The plugin binds `prefix` + `F` when it loads. For another key, set the launch key **before** the plugin manager line in `~/.tmux.conf` — `main.tmux` reads it from the tmux global environment and binds it on every reload, so there is no ordering race:

```tmux
set-environment -g TMUX_FZF_LAUNCH_KEY "C-f"
run '~/.tmux/plugins/tpm/tpm'
```

To bind the key by hand instead, do it **after** the plugin manager line, and pass both variables along — the scripts run detached and would otherwise fall back to the most recently active client and lose the screen geometry (see below):

```tmux
run '~/.tmux/plugins/tpm/tpm'
bind-key C-f run-shell -b "TMUX_FZF_CLIENT='#{client_tty}' TMUX_FZF_CLIENT_WIDTH='#{client_width}' '#{TMUX_FZF_DIR}/main.sh'"
```

If you keep plugins outside `~/.tmux/plugins` (a custom `TPM_PLUGIN_DIR`), point the plugin at them — the launch key would otherwise target a directory without a `main.sh`:

```tmux
set-environment -g TMUX_FZF_DIR /opt/tpm/tmux-fzf
```

## Mobile and narrow clients

`main.tmux` hands the picker the geometry of the client that pressed the key — `TMUX_FZF_CLIENT_WIDTH` and `TMUX_FZF_CLIENT_HEIGHT`. The picker switches to a compact layout when **either** dimension is below a fixed threshold — 140 columns or 30 rows:

```
-m … --tmux center,96%,88% --style=minimal --info=hidden --padding=0 --footer= --no-footer-border
```

with the preview pane turned off. The geometry and the chrome-strip are **appended after** your `FZF_DEFAULT_OPTS` (fzf's last-occurrence-wins), so a `--tmux`/`--popup` pin sized for a desktop window cannot shrink the popup on an 82-column phone, padding plus the footer key-hint line are removed, the finder info line is hidden, and the layout falls back to the `minimal` preset — the `full` style's boxed sections and sync rendering render poorly on phone terminals. This is the one place the plugin overrides your options, because the compact layout is about usability, not preference; colors, binds and every other flag still come from you. Both dimensions matter: a phone in portrait is wide and short (Termius in portrait reports `82x42`), while a landscape phone or a short split terminal is *narrow in rows and wide in columns* — the 60 % popup then leaves a dozen usable lines. A width-only check never caught that case.

The geometry is a native fzf flag now: `--tmux center,96%,88%` asks fzf to open the popup 96 % wide and 88 % tall, and tmux resolves and clamps the percentages itself — the popup chrome, positioning and clamping are tmux's job.

On desktop clients your options keep winning: `fzf` applies `FZF_DEFAULT_OPTS` with last-occurrence-wins, so a `--tmux` flag you add there replaces the plugin's geometry. Only the compact layout overrides you — that is its job.

## Agent status pane tree

`prefix` + pane **switch** (and **join**) shows every pane as a tree — session ▸ window › pane — instead of a flat list. Each line carries its jump target hidden from display, so picking a session or window line jumps to its most recently used pane and the preview still shows live pane content.

The tree is a **live board**: while it is open it re-reads the panes every couple of seconds, so a spinner that turns into a check mark shows up without reopening the picker. The first keystroke turns the board into a plain list of **pickable targets** — one line per pane, most recently used first, with the session and window it lives in as context. The session and window headers and the subprocess lines are decoration; while searching they only get in the way, so they go away.

The board also marks **the pane you came from** — the most recently used pane that is not the current one — with a yellow ``, and opens with the cursor on it. Press Enter and you are back where you were, the way tmux's `prefix` + `;` (last-pane) takes you back; open it again and Enter cycles between the two panes. With `TMUX_FZF_MRU=0` there is no recency history, so the marker falls back to tmux's own previously-active pane (`{last}` — the same pane `last-pane` selects).

The busy glyph **spins**: the frames of the braille spinner (`⣽⣾⣻⣟⣏⣧⣦⣤`) turn in the tree while the board is open, so a running agent is visibly running. The frames are cheap — a frame re-reads the cached list and moves the spinner on, without asking tmux anything — and fzf's own loading indicator borrows the same glyphs (fzf ≥ 0.76), so the tree and the spinner speak one language.

States are inferred when the picker opens, from the pane itself — no daemon, no hooks. A pane counts as an agent pane when any process under it has an agent command (claude, codex, gemini, aider, copilot, cursor-agent, opencode, crush, amp, qwen, droid, omp, pi) as its executable basename — or as the first argument's basename under an interpreter (`node`, `nodejs`, `bun`, `deno`, `python*`), so a wrapper install like `node /path/to/bin/claude` is still named claude. Launcher prefixes are skipped first (`env NAME=value`, `command`, `exec`, `nohup`), so `env DEBUG=1 node /path/to/bin/claude` registers too (approach ported from [tmux-agent-status](https://github.com/samleeney/tmux-agent-status)'s agent-processes.sh). For every agent pane the tree also lists its live subprocesses — breadth-first from the **agent process** (not the pane's shell), so the agent is never repeated as its own first child, one two-space indent step per level below it, with a state mark each (`▸` on-cpu, `·` sleeping, `⏸` stopped, `✝` zombie), capped at three plus a count line; picking a subprocess line jumps to its pane. Only live processes exist here: a finished subprocess vanishes from `ps`, and no daemon remembers it. The same agent name and state glyph appear in the flat lists (`kill`, `swap`, `break`, `resize`), so a pane whose wrapper is `node` still reads `claude ⣽`. If the [tmux-agent-status](https://github.com/samleeney/tmux-agent-status) plugin is installed, its hook-written cache (`~/.cache/tmux-agent-status`) is read instead for the panes it tracks — exact lifecycle states (including `ask` and parked panes) replace the heuristic, with no configuration on either side:

| glyph | meaning |
| --- | --- |
| `⣽` yellow | coding agent running (claude, codex, gemini, aider, copilot, cursor-agent, opencode, crush, amp, qwen, droid, omp): a spinner or `esc to interrupt` in its last output lines — or an exact `working` state from tmux-agent-status |
| `✓` green | agent idle — turn done, waiting for you (or the plugin's exact `done`) |
| `❓` red | agent needs you — permission or question pending (exact `ask` from tmux-agent-status) |
| `⏳` cyan | agent on a timed wait that has not expired yet (exact `wait`) |
| `⏸` dim | agent parked by tmux-agent-status |
| `✝` red | dead pane (from tmux's `pane_dead`) |
| *(none)* | plain pane — no state is invented for it |
| `` yellow | the pane you came from — the most recently used pane that is not the current one, or tmux's `{last}` pane when the MRU log is off or empty |

Sessions show aggregate counts (`⣽ 1 ✓ 2 ❓ 1`, a space between each glyph and its count); single-pane windows collapse into one line; lines are styled with bold sessions and italic windows, searchable like any fzf list.

| variable | default | meaning |
| --- | --- | --- |
| `TMUX_FZF_PANE_REFRESH` | `2` | seconds between two live refreshes of the pane board; `0` freezes it |
| `TMUX_FZF_PANE_SPINNER` | `0.1` | the spinner's frame rate — seconds between two frames (fractional values allowed, `0.05` = 20 fps); `0` freezes the spinner |
| `TMUX_FZF_SPINNER_CHARS` | `⣽ ⣾ ⣻ ⣟ ⣏ ⣧ ⣦ ⣤` | the braille frames the spinner cycles through, space-separated; the same set feeds fzf's own loading indicator (fzf ≥ 0.76) |

The current pane is never a pick target — you cannot re-pick yourself — but its window still shows it **read-only** next to the window name: a green `●` with the pane's command and state (`2 dotfiles ● omp ⣽`), so you always see where you are and whether your agent is busy or done. When the current pane is the only pane in its window, the window line carries it inline instead (`1 SD-blog ─ claude ⣽ · ~/d/p/tmux-fzf`). With `TMUX_FZF_SWITCH_CURRENT=1` the pane becomes a normal row and the annotation disappears.

## MRU pane ordering

The tree is ordered by **hierarchical MRU**: the most recently used pane pulls its window to the top of its session and its session to the top of the list; inside a group, index order rules. The list reads like Alt-Tab at every level.

Recording happens in `after-select-pane` and `after-select-window` hooks installed by `main.tmux`, which means every switch counts — picker picks, vim keys, clicks, window jumps — not only picks made in the picker. A record is a single append to `${XDG_CACHE_HOME:-~/.cache}/tmux-fzf-pane-mru` (atomic, no locking), keyed by `pane_id` (`%N`): `session:window.pane` indices shift when windows close, so an index-keyed entry would eventually point at a different pane. Entries for dead panes are pruned when the picker opens.

| variable | default | meaning |
| --- | --- | --- |
| `TMUX_FZF_MRU` | `1` | `0` restores plain list order and stops recording |

Inspect or reset the order with the helper:

```sh
scripts/mru.sh list    # newest first
scripts/mru.sh prune   # drop entries for panes that no longer exist
scripts/mru.sh file    # print the log path
```

## Fzf Behavior

The plugin configures `fzf` through the very variable `fzf` already reads: every picker **prepends** its defaults to `FZF_DEFAULT_OPTS` —

```
--tmux center,62% -m --preview-window :follow
```

(`--tmux center,96%,88% -m --info=inline --padding 1,0,0,0` on compact clients) — and then your own `FZF_DEFAULT_OPTS` follows, where later occurrences win. To change the popup geometry or the preview window, add your own `--tmux` / `--preview-window` flag; to change anything else, add the flag. To list all available options, execute `fzf --help` in your shell.

The popup height is fzf's own: the plugin pins only the width (`62%`), so
the popup opens at fzf's default height and tmux clamps it to the client. A
`--tmux` or `--popup` flag of your own — or the compact (phone) layout —
owns the geometry either way. The tree header carries a key for only the
state glyphs actually on screen (plus `● current` and `󰩨 zoomed` when
relevant). The `[cancel]` row is dim italic, so it reads as an action
instead of a target.

### Sharing one set of options with your shell

The cleanest setup is to configure `fzf` once and let the pickers inherit it.
`FZF_DEFAULT_OPTS` is the only variable that matters: the palette rides inside
it, because `fzf` does **not** read `FZF_COLORS` (that name is a dotfiles
convention — the shell expands it into the options at `export` time; `fzf`
never expands `$` in `FZF_DEFAULT_OPTS` itself, and a literal `--color=$FZF_COLORS`
there makes `fzf` exit 2):

```sh
# ~/.zshrc (or wherever your fzf setup lives)
export FZF_COLORS='fg:#FEF9E1,bg:#282828,pointer:#d4be98'
export FZF_DEFAULT_OPTS="--tmux center,60%,60% -m --layout=reverse --color='$FZF_COLORS' --border=rounded ${FZF_DEFAULT_OPTS:-}"
```

The popup is created by the tmux **server**, so the pickers see the server's
environment, not your shell's. Push the variable there from the file that
defines it — to the global environment **and every session** (run-shell jobs
read the session environment, where an absent entry masks the global one):

```sh
# fzf.zsh (or wherever FZF_DEFAULT_OPTS is defined), after the export:
if [ -n "$TMUX" ]; then
  tmux set-environment -g FZF_DEFAULT_OPTS "$FZF_DEFAULT_OPTS"
  tmux list-sessions -F '#S' 2>/dev/null | while IFS= read -r s; do
    tmux set-environment -t "$s" FZF_DEFAULT_OPTS "$FZF_DEFAULT_OPTS"
  done
fi
```

Do **not** put `FZF_DEFAULT_OPTS` in `update-environment`: on attach, tmux
copies listed variables *from the client process* and **removes** them from the
session when the client lacks them — and clients routinely lack it (plugin
managers that auto-start tmux do so before the rc file exports it; so do
second devices like phones or other SSH hosts). The session-level removal then
shadows the global value for every run-shell job until a new shell pushes it
back.

Either way, verify with `tmux show-environment -g FZF_DEFAULT_OPTS` (global) and `tmux show-environment -t <session> FZF_DEFAULT_OPTS` (per session).

`FZF_DEFAULT_OPTS` is data to the pickers, not code: nothing is `eval`'d — `fzf` parses it with its own shell-word rules. Flags with spaces or `=`-forms are fine; `$(…)`, backticks and `;` are passed to `fzf` literally.

### Migrating from `TMUX_FZF_OPTIONS`

The old variable is gone. Move its flags into your `FZF_DEFAULT_OPTS` export, with two rewrites:

- popup flags: `-p -w 60% -h 60%` → `--tmux center,60%,60%` (`--tmux` is a real `fzf` flag now; `--popup` is its 0.74 alias);
- `--color=$FZF_COLORS` stays an expansion, but in the **shell**, not in tmux config — `tmux` does not expand `$` in `set-environment` values, and `fzf` does not expand it either; only your shell does:

```sh
# before (tmux.conf): set-environment -g TMUX_FZF_OPTIONS "-p -w 60% -h 60% -m --color=\$FZF_COLORS --border=rounded"
# after (~/.zshrc):
export FZF_DEFAULT_OPTS="--tmux center,60%,60% -m --color='$FZF_COLORS' --border=rounded ${FZF_DEFAULT_OPTS:-}"
```

Options the plugin puts on the command line win over the inherited ones, so the
popup keeps its `-p` positioning and geometry while still using your colors and
your key bindings. Two caveats come with sharing the variable: a `--preview` in
`FZF_DEFAULT_OPTS` reaches every picker that passes no preview options of its
own, and `--bind` entries *merge* with the plugin's rather than replacing them,
so the plugin cannot turn a binding off once it is inherited.

## Preview

The preview **content** is plugin functionality: `scripts/.preview` renders a pane, `scripts/.preview-session` renders a session. Preview is enabled by default; `TMUX_FZF_PREVIEW=0` removes the preview command from every picker.

The preview **window** is plain `fzf` styling and follows the same rule as everything fzf-native: the plugin only provides a default, prepended to `FZF_DEFAULT_OPTS` —

```
--preview-window :follow
```

("follow" the content as it changes, see [the fzf docs](https://github.com/junegunn/fzf/blob/master/ADVANCED.md#log-tailing)) — and your own `--preview-window` replaces it wholesale:

```tmux
set-environment -g FZF_DEFAULT_OPTS "--preview-window right:60%:wrap-word"
```

With `TMUX_FZF_PREVIEW=0` the preview command is gone too, so a `--preview` of your own in `FZF_DEFAULT_OPTS` (if you have one) applies untouched.

## Order

To customize the order of the actions, add something like this to your `~/.tmux.conf`:

```tmux
TMUX_FZF_ORDER="session|window|pane|command|keybinding|clipboard|process"
```

You can also use this variable to disable unwanted features. For example, to disable `clipboard` and `process`, simply delete them in `$TMUX_FZF_ORDER`:

```tmux
TMUX_FZF_ORDER="session|window|pane|command|keybinding"
```

## Format

For some reasons, you may want to customize format of panes, windows, sessions listed in fzf. There are three variables to complete this work:

`TMUX_FZF_PANE_FORMAT`   `TMUX_FZF_WINDOW_FORMAT`   `TMUX_FZF_SESSION_FORMAT`

For example, the pane tree's detail line comes from `TMUX_FZF_PANE_FORMAT`; the default shows command, the working directory shrunk fish-style, and the state flags (`claude · ~/d/p/authservice ●󰩨`) — the tree prepends the status glyph and uses the command as the pane's name. To customize it:

```tmux
TMUX_FZF_PANE_FORMAT="#{pane_current_command} · #{pane_current_path} [#{pane_width}x#{pane_height}] [history #{history_size}/#{history_limit}] #{?pane_active,●,}#{?window_zoomed_flag,󰩨,}"
```

The tree strips the leading `command · ` prefix for its name slot, so keep the command first if you want clean tree lines. Wherever the raw `#{pane_current_path}` appears in that detail, it is shrunk according to `TMUX_FZF_PANE_PATH_STYLE`:

| value | example for `~/dev/personal/tmux-fzf` |
| --- | --- |
| `fish` (default) | `~/d/p/tmux-fzf` — every directory but the last shortened to one character (`.` keeps its first letter: `.config` → `.c`); `$HOME` renders as `~` |
| `basename` | `tmux-fzf` — the last component only |
| `full` | `~/dev/personal/tmux-fzf` — verbatim, with `~` for `$HOME` |

The state flags render in their own colors inside the dim detail: `●` bold green when the pane is active, `󰩨` bold magenta when its window is zoomed.

Similarly, `TMUX_FZF_WINDOW_FORMAT` and `TMUX_FZF_SESSION_FORMAT` can also be handled in this way.

For more information, check "FORMATS" section in tmux manual.


## Filter

By default, the current session, window, and pane, are not listed among the switch possibilities (the current pane is still shown read-only on its window line). To include it, set:

```tmux
TMUX_FZF_SWITCH_CURRENT=1
```

That global switch applies to all three pickers. To control each one separately, set the per-entity variable instead — `1` includes that entity's current, `0` excludes it, and leaving it unset falls back to the global:

```tmux
TMUX_FZF_SWITCH_CURRENT_PANE=1     # re-include the current pane in the pane tree
TMUX_FZF_SWITCH_CURRENT_WINDOW=1   # re-include the current window in the window list
TMUX_FZF_SWITCH_CURRENT_SESSION=1  # re-include the current session in the session list
```

A per-entity `0` overrides the global even when `TMUX_FZF_SWITCH_CURRENT=1`, so you can include some and exclude others — e.g. `TMUX_FZF_SWITCH_CURRENT=1` with `TMUX_FZF_SWITCH_CURRENT_SESSION=0` re-includes the current pane and window while keeping the session list free of the current session.

When using the window listing script, it is possible to filter its output. This relies on the tmux filtering feature with a specific syntax for filters. For more information about this feature, check "FORMATS" section in the tmux manual.

To use this filtering feature, set the variable `TMUX_FZF_WINDOW_FILTER` to the filter you want to apply before calling the `window.sh` script. 

## Multiple Attached Clients

When several tmux clients are attached to the same server (e.g. two terminals), tmux commands that need a client context have to know *which* client opened the menu. Since the scripts are executed detached via `run-shell -b`, tmux would otherwise fall back to the most recently active client - which may be the other terminal. This can make `switch` act on the wrong screen and may cause intermittent `'... returned 1'` errors.

To pin all client-dependent commands to the client that opened the menu, the default launch key binding passes `#{client_tty}` via `$TMUX_FZF_CLIENT` automatically. If you call the scripts from your own key bindings, pass it yourself:

```tmux
bind-key a run-shell -b "TMUX_FZF_CLIENT='#{client_tty}' ~/.tmux/plugins/tmux-fzf/scripts/session.sh switch"
```

If `$TMUX_FZF_CLIENT` is unset, the behavior is unchanged (most recently active client).

# Environment variables

Every knob is a plain environment variable read when the picker runs. Set them
in tmux's **global** environment so the detached `run-shell` children inherit
them:

```tmux
set-environment -g TMUX_FZF_MRU 0
```

or `export` them in the shell before calling a script directly. tmux *options*
are deliberately not used — reading those is slow (see the [FAQ](#faq)).

## Variables you set

| variable | default | meaning |
| --- | --- | --- |
| `TMUX_FZF_DIR` | `~/.tmux/plugins/tmux-fzf` | Where the plugin lives. `main.tmux` re-exports it into the tmux global environment, so `#{TMUX_FZF_DIR}` also resolves inside your own `bind-key`/`run-shell` lines. Set it *before* the plugin is sourced if you keep it elsewhere. |
| `TMUX_FZF_LAUNCH_KEY` | `F` | The key that opens the picker. Read once when the plugin is sourced — set it **before** the line that loads tmux-fzf, not after. |
| `TMUX_FZF_ORDER` | `copy-mode\|session\|window\|pane\|command\|keybinding\|clipboard\|process` | Pipe-separated menu entries and their order. Delete an entry to disable that feature entirely (e.g. drop `clipboard` and `process`). `copy-mode` only appears while you are in copy mode. |
| `TMUX_FZF_MENU` | *(unset)* | Your own menu. When non-empty, a `menu` entry is added to the picker; its contents are a `label` / `command` list (see [User Menu](#user-menu) and [Alternative format](#alternative-format-for-tmux_fzf_menu)). |
| `TMUX_FZF_MENU_POPUP` | *(unset)* | `1` shows the custom menu in a centered popup instead of a picker list (see [Menu Popup](#menu-popup)). |
| `TMUX_FZF_MENU_POPUP_WIDTH` | `50%` | Popup width when `TMUX_FZF_MENU_POPUP=1`. |
| `TMUX_FZF_MENU_POPUP_HEIGHT` | `50%` | Popup height when `TMUX_FZF_MENU_POPUP=1`. |
| `TMUX_FZF_MRU` | `1` | Hierarchical most-recently-used ordering and recording. `0` restores plain list order, stops recording, and the previous-panel marker falls back to tmux's `{last}` pane (see [MRU pane ordering](#mru-pane-ordering)). |
| `TMUX_FZF_PREVIEW` | `1` | `1` adds the plugin's `--preview` command to every picker; `0` removes it so a `--preview` of your own in `FZF_DEFAULT_OPTS` applies untouched (see [Preview](#preview)). |
| `TMUX_FZF_PANE_FORMAT` | *(tmux native)* | tmux format string for each pane's detail line. Keep the command first — the tree strips a leading `command · ` prefix for the name slot (see [Format](#format)). |
| `TMUX_FZF_WINDOW_FORMAT` | *(tmux native)* | tmux format string for window lines (see [Format](#format)). |
| `TMUX_FZF_SESSION_FORMAT` | *(tmux native)* | tmux format string for session lines (see [Format](#format)). |
| `TMUX_FZF_PANE_PATH_STYLE` | `fish` | How `#{pane_current_path}` is rendered in pane lines: `fish` (middle-shrunk), `full` (whole path), or `basename` (last component only). Any other value falls back to `fish`. |
| `TMUX_FZF_PANE_REFRESH` | `2` | Seconds between live refreshes of the pane board; `0` freezes it. |
| `TMUX_FZF_PANE_SPINNER` | `0.1` | Seconds between spinner frames (fractional allowed, `0.05` = 20 fps); `0` freezes the spinner. |
| `TMUX_FZF_SPINNER_CHARS` | `⣽ ⣾ ⣻ ⣟ ⣏ ⣧ ⣦ ⣤` | The braille frames the spinner cycles through, space-separated. The same set feeds fzf's own loading indicator (fzf ≥ 0.76), so the tree and the spinner speak one language. |
| `TMUX_FZF_WINDOW_FILTER` | *(none)* | A tmux format filter applied to the window list before it is shown (see [Filter](#filter)). |
| `TMUX_FZF_SWITCH_CURRENT` | *(unset)* | Non-empty re-admits the current pane, window **and** session to their pickers (see [Filter](#filter)). |
| `TMUX_FZF_SWITCH_CURRENT_PANE` | *(→ global)* | Per-entity override: `1` re-includes the current pane, `0` excludes it, unset falls back to `TMUX_FZF_SWITCH_CURRENT`. A `0` here overrides a global `1`. |
| `TMUX_FZF_SWITCH_CURRENT_WINDOW` | *(→ global)* | Per-entity override for the window list. Same `1` / `0` / unset semantics. |
| `TMUX_FZF_SWITCH_CURRENT_SESSION` | *(→ global)* | Per-entity override for the session list. Same `1` / `0` / unset semantics. |

## Variables the plugin sets for you

`main.tmux` and `main.sh` hand client context to the pickers and `.envs`
derives the rest — you should not need to set these:

| variable | source | meaning |
| --- | --- | --- |
| `TMUX_FZF_CLIENT` | `#{client_tty}` | The client that pressed the key; pins client-dependent commands so `switch` acts on the right screen (see [Multiple Attached Clients](#multiple-attached-clients)). |
| `TMUX_FZF_CLIENT_WIDTH` / `TMUX_FZF_CLIENT_HEIGHT` | `#{client_width}` / `#{client_height}` | Client geometry. When **either** is below 140 columns or 30 rows the picker switches to the compact (phone) layout (see [Mobile and narrow clients](#mobile-and-narrow-clients)). |
| `TMUX_FZF_CLIENT_ARG` | derived | `-c $TMUX_FZF_CLIENT`, or empty when no client is pinned. |
| `TMUX_FZF_PREVIEW_OPTIONS` / `TMUX_FZF_PREVIEW_SESSION_OPTIONS` | derived | Arrays carrying the preview command; empty when `TMUX_FZF_PREVIEW=0`. |
| `TMUX_FZF_COMPACT` | derived | `1` when the compact layout is active. |
| `TMUX_FZF_POPUP_WIDTH` | fixed `62` | Desktop popup width in percent; the height is left to fzf. |
| `TMUX_FZF_PANE_CACHE` | `mktemp -d` | Per-invocation cache directory for the pane tree. |

## Deprecated and removed

No longer read by any script — listed so old configs don't confuse you:

| variable | status |
| --- | --- |
| `TMUX_FZF_OPTIONS` | The old fzf-options knob. Replaced by your own `FZF_DEFAULT_OPTS` — see [Migrating from `TMUX_FZF_OPTIONS`](#migrating-from-tmux_fzf_options). |
| `TMUX_FZF_BIN` | The old fzf-binary path. fzf is resolved from `PATH`; nothing reads this. |
| `TMUX_FZF_PREVIEW_FOLLOW` | Preview following is now hardcoded via `FZF_DEFAULT_OPTS --preview-window :follow`; nothing reads this. |
| `TMUX_FZF_POPUP_PINNED` | Removed — nothing ever read it. |

# FAQ

**Q: Why use environment variables instead of tmux options to customize this plugin?**

**A:** Because the performance of tmux options is very bad. I pushed a branch named `tmux-options` to demonstrate how bad the performance will be if we use tmux options to customize this plugin, you can checkout this branch and get it a try.

**Q: How to launch tmux-fzf with preselected action?**

**A:** See [#6](https://github.com/sainnhe/tmux-fzf/issues/6).

**Q: What's your status line configuration?**

**A:** See this [post](https://www.sainnhe.dev/post/status-line-config/).

**Q: What's the color scheme used in the screenshot?**

**A:** [Gruvbox Material](https://github.com/sainnhe/gruvbox-material)

# More plugins

- [sainnhe/tmux-translator](https://github.com/sainnhe/tmux-translator): A translation plugin powered by popup window.

# Tests

`test/run.sh` runs the suite — no live tmux server and no real `fzf` needed, both are stubbed (`test/lib.sh` builds the stubs, every case runs in its own sandbox with a scrubbed environment):

```sh
test/run.sh          # everything
test/run.sh mru      # cases matching a substring
```

Covered: `mru.sh` (append atomicity under concurrency, prune dedupe/dead/cap, ordering), `.envs` (geometry + `FZF_DEFAULT_OPTS` construction, compact detection, preview arrays), `pane.sh switch` end-to-end (picker order, recorded pick, exact argv/env shape, agent detection and subprocess rooting, flat-list state glyphs, tree
popup sizing, the last-pane marker and the cursor that opens on it, the
pickable-rows list a query asks for, and the old-fzf fallback), and the no-eval
invariant (user-facing options must stay data, never shell input).

# License

Other code is distributed under [MIT](./LICENSE) && [Anti-996](./Anti-996-LICENSE).
