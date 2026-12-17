#!/usr/bin/env bash
# Shared helpers for the tmux-fzf test suite. Source from a case file:
#   . "$(dirname "${BASH_SOURCE[0]}")/../lib.sh"
#
# Every case runs in its own temp sandbox: PATH starts with a stub bin dir,
# XDG_CACHE_HOME points at the sandbox, and the environment is scrubbed of
# both the plugin's and fzf's variables, so nothing leaks in from a live
# tmux server (the test shell itself may well run inside one).

TESTS_PASS=0
TESTS_FAIL=0
SANDBOX="$(mktemp -d "${TMPDIR:-/tmp}/tmux-fzf-test.XXXXXX")"
REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
STUB_BIN="$SANDBOX/bin"
export XDG_CACHE_HOME="$SANDBOX/cache"
mkdir -p "$STUB_BIN" "$XDG_CACHE_HOME"

# Scrub plugin, fzf and tmux-side variables the host shell may carry.
for _v in TMUX_FZF_OPTIONS TMUX_FZF_BIN TMUX_FZF_PANE_FORMAT TMUX_FZF_WINDOW_FORMAT \
          TMUX_FZF_SESSION_FORMAT TMUX_FZF_WINDOW_FILTER TMUX_FZF_PREVIEW \
          TMUX_FZF_PREVIEW_FOLLOW TMUX_FZF_CLIENT TMUX_FZF_CLIENT_WIDTH \
          TMUX_FZF_CLIENT_HEIGHT TMUX_FZF_MENU TMUX_FZF_SWITCH_CURRENT \
          TMUX_FZF_ORDER FZF_DEFAULT_OPTS; do
    unset "$_v"
done
unset _v
export PATH="$STUB_BIN:$PATH"

assert_eq() { # assert_eq <name> <expected> <actual>
    if [ "$2" == "$3" ]; then
        TESTS_PASS=$((TESTS_PASS + 1)); echo "  ok   $1"
    else
        TESTS_FAIL=$((TESTS_FAIL + 1))
        echo "  FAIL $1"; echo "    expected: $(printf '%q' "$2")"; echo "    actual:   $(printf '%q' "$3")"
    fi
}

assert_contains() { # assert_contains <name> <needle> <haystack>
    case "$3" in
        *"$2"*) TESTS_PASS=$((TESTS_PASS + 1)); echo "  ok   $1" ;;
        *) TESTS_FAIL=$((TESTS_FAIL + 1)); echo "  FAIL $1 (missing: $(printf '%q' "$2"))" ;;
    esac
}

stub_tmux() { # stub_tmux — panes for the pane picker (rich rows; ids %0-%5,
              # sessions dev:2.x and ops:0.x)
    cat > "$STUB_BIN/tmux" <<STUB
#!/usr/bin/env bash
sep=$'\x1f'
# Every call is logged so a case can assert what the picker actually ran.
printf '%s\n' "\$*" >> "\${STUB_TMUX_LOG:-/dev/null}"
case "\$1" in
  -V) echo "tmux 3.5a" ;;
  display-message)
      case "\$*" in
        *"{last}"*) echo "\${STUB_LAST:-%2}" ;;
        *)
          case "\$3" in
            *zoomed_flag*) echo 0 ;;
            '#S:#{window_index}.#{pane_index}') echo "\${STUB_CURRENT:-dev:2.1}" ;;
            *) echo "\${STUB_CURRENT:-dev:2.1}: vim" ;;
          esac ;;
      esac ;;
  list-panes)
      if [ "\$4" = '#{pane_id}' ]; then
          printf '%%0\n%%1\n%%2\n%%3\n%%5\n%%4\n'
      else
          printf '%%1%sdev:2.1%sdev%s1%sw1%svim%s0%svim · ~/w1 [80x24]%s~/w1%s5011\n' "\$sep" "\$sep" "\$sep" "\$sep" "\$sep" "\$sep" "\$sep" "\$sep" "\$sep"
          printf '%%0%sdev:2.0%sdev%s0%sw0%szsh%s0%szsh · ~/w0 [80x24]%s~/w0%s5012\n' "\$sep" "\$sep" "\$sep" "\$sep" "\$sep" "\$sep" "\$sep" "\$sep" "\$sep"
          printf '%%2%sdev:2.2%sdev%s2%sw2%shtop%s0%shtop · $HOME/dev/authservice [80x24]%s$HOME/dev/authservice%s5013\n' "\$sep" "\$sep" "\$sep" "\$sep" "\$sep" "\$sep" "\$sep" "\$sep" "\$sep"
          printf '%%3%sdev:2.3%sdev%s3%sw3%sclaude%s0%sclaude · ~/w3 [80x24] ●%s~/w3%s5014\n' "\$sep" "\$sep" "\$sep" "\$sep" "\$sep" "\$sep" "\$sep" "\$sep" "\$sep"
          printf '%%5%sops:0.1%sops%s0%sw0%snode%s0%sclaude · ~/ops-wt [80x24] 󰩨%s~/ops-wt%s5015\n' "\$sep" "\$sep" "\$sep" "\$sep" "\$sep" "\$sep" "\$sep" "\$sep" "\$sep"
          printf '%%4%sops:0.0%sops%s0%sw0%szsh%s0%szsh · ~/ops [80x24]%s~/ops%s5016\n' "\$sep" "\$sep" "\$sep" "\$sep" "\$sep" "\$sep" "\$sep" "\$sep" "\$sep"
      fi ;;
  capture-pane)
      case "\$*" in
        *%3*) printf '⣽ thinking\nesc to interrupt\n' ;;
        *-ep*) echo "CAPTURED:\$*" ;;
        *) : ;;
      esac ;;
esac
exit 0
STUB
    # ps fixture: claude pane %3 (pid 5014) runs five direct subprocesses plus
    # grandchildren (bash→rg, node→esbuild); pane %5's root is a node wrapper
    # running claude — the interpreter rule must still mark it agent and the
    # tree must show it under the claude name; the non-agent zsh pane (5012)
    # has a child that must NOT be listed
    cat > "$STUB_BIN/ps" <<'PSTUB'
#!/usr/bin/env bash
printf '  5015  4800 S node /usr/local/bin/claude --resume\n'
printf '  5014  4801 S claude --resume\n'
printf '  5021  5014 S bash -c rg -n pattern src\n'
printf '  5022  5014 R node server.js\n'
printf '  5023  5014 Z (gzip)\n'
printf '  5024  5014 S tail -f /var/log/system.log\n'
printf '  5025  5014 S sleep 30\n'
printf '  5031  5012 S vim -O notes.md\n'
printf '  5041  5021 S rg -n pattern src\n'
printf '  5042  5022 R esbuild --watch\n'
printf '    1     0 S /sbin/launchd\n'
PSTUB
    chmod +x "$STUB_BIN/tmux" "$STUB_BIN/ps"
}

# stub_fzf_pick <dumpfile> [pick-line] — fzf that logs argv, FZF_DEFAULT_OPTS
# and stdin, then returns the Nth line (default 1) like a real pick. The stdin
# copy is needed because a plain pipe cannot be read twice: cat draining the
# dump would leave head at EOF and the picker would never record a pick.
stub_fzf_pick() {
    cat > "$STUB_BIN/fzf" <<STUB
#!/usr/bin/env bash
# fzf --version asks for the version without reading a list; the stub
# reports one (STUB_FZF_VERSION) so the picker can gate its features.
case "\$1" in
  --version) echo "\${STUB_FZF_VERSION:-0.76.0} (stub)"; exit 0 ;;
esac
stdin_copy="\${TMPDIR:-/tmp}/fzf-stub-stdin.$$"
cat > "\$stdin_copy"
{
    echo "== ARGV"
    for a in "\$@"; do echo "  <\$a>"; done
    echo "== ENV"
    echo "  <\${FZF_DEFAULT_OPTS-UNSET}>"
    echo "== STDIN"
    cat "\$stdin_copy"
} > "$1"
if [ -n "\${STUB_FZF_PICK_GREP-}" ]; then
    grep -m1 "\$STUB_FZF_PICK_GREP" "\$stdin_copy"
else
    sed -n "${2:-1}p" "\$stdin_copy"
fi
rm -f "\$stdin_copy"
STUB
    chmod +x "$STUB_BIN/fzf"
}

finish() { # finish <case-name> — report and clean the sandbox
    local name="$1"
    if [ "$TESTS_FAIL" -eq 0 ]; then
        echo "ok   $name ($TESTS_PASS checks)"
        rm -rf "$SANDBOX"
        exit 0
    fi
    echo "FAIL $name ($TESTS_FAIL of $((TESTS_PASS + TESTS_FAIL)) checks failed)"
    echo "  sandbox kept: $SANDBOX"
    exit 1
}
