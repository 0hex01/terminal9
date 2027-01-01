# ============================================================================
# example.bash — Terminal9 pane loader (the ABI's "text command" reference)
#
# DORMANT BY DESIGN (peer-plugin convention): this file installs to
# /usr/share/terminal9/example/ — outside the scanned dirs below — so it
# is NOT auto-sourced into panes. Two sudo-gated commands activate it:
#   example    — sources this file into THIS pane (text commands only)
#   9pyfiglet  — spawns the GUI half: a takeover window on the dormant
#                native-example.so; that window's pane auto-sources this
#                file (EXAMPLE_SOCKET) so fig/9py drive the widget.
# Peer plugins that ship dormant should do the same: dormant path +
# named activator + sudo -v gate.
#
# WHAT A LOADER IS
#   A `.bash` file that terminal9's plugin framework SOURCES into every new
#   pane's interactive bash (see /usr/share/terminal9/terminal9-plugins.bash).
#   Anything it defines — functions, aliases, variables — becomes available
#   as commands inside the pane. Loaders are discovered in these directories,
#   in order (a later directory REPLACES an earlier file of the same name):
#
#       $TERMINAL9_RESOURCE_ROOT/plugins
#       $TERMINAL9_SOURCE_ROOT/plugins
#       $TERMINAL9_PLUGIN_DIR
#       ${XDG_CONFIG_HOME:-~/.config}/terminal9/plugins
#
#   Keep loaders POSIX-bash only, no network, no blocking work — they run
#   inside every pane startup, so a slow or crashing loader hurts every
#   terminal, not just your plugin's windows. Probe for external tools with
#   `command -v` and degrade gracefully (Kodachi rule).
#
# WHAT THIS FILE DEMONSTRATES
#   1. terminal9_hello  — the trivial "it loaded" sanity command.
#   2. fig/figfont/...  — importing an external tool (pyfiglet) as pane
#                         commands, and — inside an example window —
#                         mirroring them into the widget (the text to
#                         render lands in the widget's input field).
#   3. 9py              — widget commands: every widget action is also a
#                         pane command over the window's control socket.
#   4. _example_help_section + the 9help() wrapper — appending a section
#                         to the pane's built-in `9help`, only inside
#                         this plugin's own windows.
# ============================================================================


# ----------------------------------------------------------------------------
# 1. SANITY COMMAND
#
#   The smallest possible loader command. If `terminal9_hello` answers in a
#   pane, this loader was sourced. Naming convention: prefix private helpers
#   with `_`; public commands get a short memorable name.
# ----------------------------------------------------------------------------

terminal9_hello() {
    # usage: terminal9_hello [name]
    local name=${1:-world}
    command -v printf >/dev/null 2>&1 || return 1
    printf 'Hello from a Terminal9 plugin, %s.\n' "$name" || return 1
}


# ----------------------------------------------------------------------------
# 2. IMPORTED TOOL COMMANDS — pyfiglet as pane commands
#
#   A loader is just bash, so wrapping a CLI tool makes it a "Terminal9
#   command". Two rules this section demonstrates:
#
#   * Always probe for the tool (`command -v`) and degrade with a clear
#     message — a hardened system may not have it.
#   * Commands should INTERACT WITH THE WIDGET when the pane lives inside
#     one of this plugin's windows: the text being rendered belongs in the
#     widget's input field and the chosen font in the font field, so the
#     GUI and the shell stay two views of one state. That mirroring is
#     gated on $EXAMPLE_SOCKET — the env var the .so stamps into its own
#     windows' panes — so the same commands stay pure text commands in
#     ordinary panes.
# ----------------------------------------------------------------------------

# Which figlet binary to run: prefer pyfiglet, fall back to classic figlet.
# Every function below goes through this so the degrade path is one place.
_terminal9_figlet_bin() {
    command -v pyfiglet 2>/dev/null || command -v figlet 2>/dev/null
}

fig() {
    # usage: fig [-f FONT] [-w COLS] [-c COLOR] [pyfiglet options...] <text>
    #
    # Thin pass-through: every pyfiglet flag works unchanged, output goes to
    # the pane. Inside an example window it ALSO drives the widget:
    #   * the non-flag arguments (the text to render) are sent as
    #     `9py render <text>` — they appear in the entry field, and
    #   * `-f <font>` is sent as `9py font <font>` — it lands in the font
    #     combo exactly as if picked from the dropdown.
    # Flags the widget can't express (-w, -c, -j ...) only affect the pane
    # output; the widget keeps its own width/mirror state.
    local bin; bin=$(_terminal9_figlet_bin) || {
        echo "fig: pyfiglet (or figlet) is not installed" >&2; return 1; }

    if [[ -n ${EXAMPLE_SOCKET:-} ]]; then
        local -a words=()
        local skip_next= prev=
        for prev in "$@"; do
            if [[ -n $skip_next ]]; then
                # Value of a flag that takes one — but -f's value is the
                # font, so mirror that one into the font field.
                if [[ $skip_next == "-f" ]]; then
                    _example_rpc "font $prev" >/dev/null 2>&1
                fi
                skip_next=
                continue
            fi
            case $prev in
                -f|-w|-c|-D|-j|-L|-i) skip_next=$prev ;;  # flag + value
                -*) ;;                                      # boolean flag
                *)  words+=("$prev") ;;                     # render text
            esac
        done
        ((${#words[@]})) && _example_rpc "render ${words[*]}" >/dev/null 2>&1
    fi

    "$bin" "$@"
}

figfont() {
    # usage: figfont <font> <text>   — render with a named font
    #
    # The friendlier spelling of `fig -f <font>`. Inside an example window
    # the font lands in the widget's font field and the text in its entry.
    local font=${1-}
    [[ -n $font ]] || { echo "usage: figfont <font> <text>" >&2; return 2; }
    shift
    if [[ -n ${EXAMPLE_SOCKET:-} ]]; then
        _example_rpc "font $font" >/dev/null 2>&1
        (($#)) && _example_rpc "render $*" >/dev/null 2>&1
    fi
    fig -f "$font" "$@"
}

figfonts() {
    # usage: figfonts   — list installed figlet fonts
    #
    # Prints the list to the pane; inside an example window it also fills
    # the widget's view via `9py fonts` (the same thing the removed Fonts
    # button used to do).
    local bin; bin=$(_terminal9_figlet_bin) || {
        echo "figfonts: pyfiglet (or figlet) is not installed" >&2; return 1; }
    [[ -n ${EXAMPLE_SOCKET:-} ]] && _example_rpc fonts >/dev/null 2>&1
    "$bin" -l
}

figinfo() {
    # usage: figinfo <font>   — show a font's metadata
    #
    # Prints metadata to the pane AND puts it in the widget view via
    # `9py info <font>` — that action also drops the name into the font
    # field, so a follow-up Render uses it.
    local font=${1-}
    [[ -n $font ]] || { echo "usage: figinfo <font>" >&2; return 2; }
    [[ -n ${EXAMPLE_SOCKET:-} ]] && _example_rpc "info $font" >/dev/null 2>&1
    fig -f "$font" -i
}


# ----------------------------------------------------------------------------
# 3. WIDGET COMMANDS — the control socket
#
#   ABI contract: EVERY widget action must be reachable as a pane command.
#   The native side (native-example.cpp, section 6.5) listens on a
#   per-window unix socket and stamps its path into the pane environment as
#   EXAMPLE_SOCKET. `9py` forwards one command per connection into the same
#   dispatch() the buttons and menus call, so `9py render hello`,
#   `9py save out.txt`, `9py close`, ... are first-class triggers of widget
#   behaviour — not a separate implementation.
#
#   One command per connection keeps the socket protocol trivially simple;
#   callers get a single-line reply. Anything that needs a richer channel
#   should move to its own protocol, not complicate this one.
# ----------------------------------------------------------------------------

# Shared transport: connect, send "$*" as one line, print the reply.
# Returns 1 outside an example window so callers can fall back quietly
# (fig & friends rely on that: they send the mirror command but keep their
# own pane output either way).
_example_rpc() {
    [[ -n ${EXAMPLE_SOCKET:-} ]] || {
        printf '9py: not inside an example window (EXAMPLE_SOCKET unset).\n' >&2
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

9py() {
    # usage: 9py <action> [args] — drive the example window's widget
    #
    # `9py`/`9py help`/`9py -h` asks the widget for its own action list
    # (single source of truth in dispatch()); only if the socket is
    # unreachable do we print a static copy.
    if [[ $# -eq 0 || ${1-} == help || ${1-} == --help || ${1-} == -h ]]; then
        _example_rpc help 2>/dev/null || cat <<'HELP'
 9py commands (mirror the example window's widget actions):
   message  render [text]  font <name>  fonts  info [font]  mirror  flip
   copy     save [file]    close
HELP
        return
    fi
    _example_rpc "$*"
}


# ----------------------------------------------------------------------------
# 4. 9help — TWO ways to add a section to the pane's built-in help
#
#   A) FRAGMENT (unconditional): `terminal9 9help` cats every `*.9help` file
#      sitting next to the loaders in any plugin directory, after the core
#      command list. `example.9help` beside this loader documents
#      fig/figfont/figfonts/figinfo — commands valid in ANY pane, so they
#      belong in the always-on fragment.
#
#   B) SECTION (window-only, this file): `9py` only exists inside an
#      example window, so advertising it in ordinary panes would be a lie.
#      Pattern (same one 9notepad uses for `9pad`):
#
#        1. define a function that cats the section text,
#        2. if our window marker (EXAMPLE_SOCKET, exported by the .so) is
#           set, append the function name to TERMINAL9_9HELP_SECTIONS,
#        3. wrap `9help` so it runs the system help, then every function
#           registered in that array. Any plugin's sections compose this
#           way — each loader appends its own and the one wrapper runs all.
# ----------------------------------------------------------------------------

_example_help_section() {
    cat <<'HELP'
 9PY — every widget action in this window is a 9py command in this pane
   9py render [text]                       set the entry text + render
   9py font <name>                         put a font in the font field
   9py fonts                               list installed figlet fonts
   9py info [font]                         font metadata (uses font field)
   9py mirror [on|off]   9py flip [on|off] transform toggles
   9py copy                                art -> clipboard
   9py save [file]                         art -> .txt (chooser if no file)
   9py message   9py close                 host message / close window
   (fig/figfont/figfonts/figinfo also drive the widget in this pane)
HELP
}

# Window-only registration: the .so exports EXAMPLE_SOCKET to its own
# panes, so a set marker means "this pane lives in an example window".
if [[ -n ${EXAMPLE_SOCKET:-} ]]; then
    case " ${TERMINAL9_9HELP_SECTIONS[*]-} " in
        *" _example_help_section "*) ;;   # already registered (re-source)
        *) TERMINAL9_9HELP_SECTIONS+=(_example_help_section) ;;
    esac
fi

# The wrapper. Defined unconditionally: harmless in ordinary panes (the
# array is empty there), and it must exist BEFORE the marker check above
# runs in case another loader registered a section earlier in the scan.
9help() {
    command terminal9 9help "$@"                        # system help + *.9help fragments
    local fn
    for fn in ${TERMINAL9_9HELP_SECTIONS[@]-}; do
        declare -F "$fn" >/dev/null 2>&1 && "$fn"
    done
}
