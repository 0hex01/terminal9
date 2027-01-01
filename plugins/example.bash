terminal9_hello() {
    # usage: terminal9_hello [name]
    local name=${1:-world}
    command -v printf >/dev/null 2>&1 || return 1
    printf 'Hello from a Terminal9 plugin, %s.\n' "$name" || return 1
}

# ---------------------------------------------------------------------------
# Text commands — an external tool (pyfiglet here) imported as pane commands.
#
# A loader is just bash sourced by every pane, so any function it defines
# becomes a command. Wrap the tool thinly and always probe for it first —
# the pane should degrade, not fail, on a system without the tool.
# ---------------------------------------------------------------------------

_terminal9_figlet_bin() {
    command -v pyfiglet 2>/dev/null || command -v figlet 2>/dev/null
}

fig() {
    # usage: fig [-f FONT] [-w COLS] [-c COLOR] [pyfiglet options...] <text>
    # Thin pass-through: every pyfiglet flag works.
    local bin; bin=$(_terminal9_figlet_bin) || {
        echo "fig: pyfiglet (or figlet) is not installed" >&2; return 1; }
    "$bin" "$@"
}

figfont() {
    # usage: figfont <font> <text>   — render with a named font
    local font=${1-}
    [[ -n $font ]] || { echo "usage: figfont <font> <text>" >&2; return 2; }
    shift
    fig -f "$font" "$@"
}

figfonts() {
    # usage: figfonts   — list installed figlet fonts
    local bin; bin=$(_terminal9_figlet_bin) || {
        echo "figfonts: pyfiglet (or figlet) is not installed" >&2; return 1; }
    "$bin" -l
}

figinfo() {
    # usage: figinfo <font>   — show a font's metadata
    local font=${1-}
    [[ -n $font ]] || { echo "usage: figinfo <font>" >&2; return 2; }
    fig -f "$font" -i
}

# ---------------------------------------------------------------------------
# Widget commands — every action in the example window's widget is also a
# pane command. The window listens on a unix socket (path exported to the
# pane as EXAMPLE_SOCKET); `9ex` forwards one command per connection, so
# `9ex render hello`, `9ex close`, ... drive the widget from the shell.
# ---------------------------------------------------------------------------

_example_rpc() {
    [[ -n ${EXAMPLE_SOCKET:-} ]] || {
        printf '9ex: not inside an example window (EXAMPLE_SOCKET unset).\n' >&2
        return 1
    }
    python3 - "$EXAMPLE_SOCKET" "$*" <<'PYEOF'
import socket, sys
sock_path, cmd = sys.argv[1], sys.argv[2]
s = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
s.connect(sock_path)
s.sendall(cmd.encode() + b"\n")
reply = s.recv(8192).decode(errors="replace").rstrip("\n")
s.close()
print(reply)
PYEOF
}

9ex() {
    # usage: 9ex <action> [args] — drive the example window's widget
    if [[ $# -eq 0 || ${1-} == help || ${1-} == --help || ${1-} == -h ]]; then
        _example_rpc help 2>/dev/null || cat <<'HELP'
 9ex commands (mirror the example window's widget actions):
   message  render [text]  fonts  info [font]  mirror  flip
   copy     save [file]    close
HELP
        return
    fi
    _example_rpc "$*"
}

# ---------------------------------------------------------------------------
# 9help — two ways to append a section to the pane's built-in help.
#
# 1. FRAGMENT (unconditional): `9help` cats every `*.9help` file sitting
#    next to the loaders in any plugin directory, after the core list.
#    `example.9help` beside this loader documents `fig`/`figfont`/
#    `figfonts`/`figinfo` — pane commands that work in ANY pane, so they
#    belong there.
#
# 2. SECTION (window-only, shown below): the widget's `9ex` commands only
#    exist inside an example window, so they must NOT print in ordinary
#    panes. Gate a help-section function on an env marker your pane
#    exports (the .so stamps EXAMPLE_SOCKET into the pane env), register
#    it in TERMINAL9_9HELP_SECTIONS, and wrap `9help` so it runs every
#    registered function after the system help. This is the same pattern
#    9notepad uses for `9pad`.
# ---------------------------------------------------------------------------

_example_help_section() {
    cat <<'HELP'
 9EX — every widget action in this window is a 9ex command in this pane
   9ex render [text]                       set the entry text + render
   9ex fonts                               list installed figlet fonts
   9ex info [font]                         font metadata (uses font field)
   9ex mirror [on|off]   9ex flip [on|off] transform toggles
   9ex copy                                art -> clipboard
   9ex save [file]                         art -> .txt (chooser if no file)
   9ex message   9ex close                 host message / close window
HELP
}
if [[ -n ${EXAMPLE_SOCKET:-} ]]; then
    case " ${TERMINAL9_9HELP_SECTIONS[*]-} " in
        *" _example_help_section "*) ;;
        *) TERMINAL9_9HELP_SECTIONS+=(_example_help_section) ;;
    esac
fi
9help() {
    command 9help "$@"
    local fn
    for fn in ${TERMINAL9_9HELP_SECTIONS[@]-}; do
        declare -F "$fn" >/dev/null 2>&1 && "$fn"
    done
}
