# ============================================================================
# example.bash — Terminal9 pane loader (the ABI's "text command" reference)
#
# NOT INSTALLED BY DEFAULT (peer-plugin convention): the terminal9 deb
# ships this payload dormant at /usr/share/terminal9/example/ — outside
# the scanned dirs below — so a fresh install carries no example plugin.
# Plugins only ever arrive through the two gated install paths, and the
# reference is no exception:
#   apt install <plugin-package>                          (packaged plugins)
#   plugin /usr/share/terminal9/example/example.bash      (this one)
# `plugin` sudo-gates, clears this plugin's old files (the sibling
# example.bash.manifest declares them — that is also what sweeps stray
# native-example*.so builds), copies this file + manifest into
# ~/.config/terminal9/plugins/ and sources it — from then on it's a
# normal installed plugin: every pane gets fig/9pyfiglet, and example
# windows get 9py too.
#
# LOADED, NOT JUST SOURCED (the other half of the convention): being
# sourced only defines the commands — the plugin stays dormant until the
# user types its NAME in a pane: bare `example` registers the 9help
# section(s) (that is what appends them to `9help` output) and flips
# _example_loaded; every other command refuses with "Run example first"
# until then. 9eval.bash and 9lab.bash are the same pattern. A window's
# own pane (EXAMPLE_SOCKET set) counts as loaded — spawning the window
# WAS the activation.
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
#   0. example          — name-typed activation: sourcing only defines
#                         commands; typing the plugin's name registers
#                         its 9help section and loads it in this pane.
#   1. terminal9_hello  — the trivial "it loaded" sanity command.
#   2. fig/figfont/...  — importing an external tool (pyfiglet) as pane
#                         commands, and — inside an example window —
#                         mirroring them into the widget (the text to
#                         render lands in the widget's input field).
#   3. 9pyfiglet        — window launch: the loader owns starting its
#                         windows (TERMINAL9_WINDOW_PLUGIN takeover).
#   4. 9py              — widget commands: every widget action is also a
#                         pane command over the window's control socket.
#   5. _example_help_section + the 9help() wrapper — appending a section
#                         to the pane's built-in `9help`, only inside
#                         this plugin's own windows.
# ============================================================================


# ----------------------------------------------------------------------------
# 0. NAME-TYPED ACTIVATION — `example` loads the plugin in this pane
#
#   Convention (9eval.bash, 9lab.bash): sourcing a loader only DEFINES
#   commands. The plugin's own name, typed bare, is the activator — it
#   registers the plugin's section into TERMINAL9_9HELP_SECTIONS (so the
#   commands appear in `9help` output — "that's what loads the appended
#   commands to 9help"), makes sure the shared 9help() wrapper exists,
#   and flips _<name>_loaded. Every other command calls _example_require
#   first and refuses with the hint until activated. An example window's
#   own pane counts as loaded: EXAMPLE_SOCKET is set, the window spawn
#   was the activation.
# ----------------------------------------------------------------------------

# Loaded once `example` ran, or inherently in an example window's pane.
[[ -n ${EXAMPLE_SOCKET:-} ]] && _example_loaded=1 || _example_loaded=0

_example_require() {
    (( _example_loaded )) && return 0
    printf 'Run example first to load the plugin in this pane.\n' >&2
    return 1
}

example() {
    # usage: example         — load the plugin in this pane
    #        example help    — print just the plugin's 9help section
    if (( $# == 1 )) && [[ $1 == help || $1 == --help || $1 == -h ]]; then
        _example_help_section; return
    fi
    (( $# )) && { printf 'usage: example [help]\n' >&2; return 2; }
    # This is what "loads" the plugin's commands into `9help`: register
    # the fig/9pyfiglet section. `plugin` installs only this .bash, so
    # when no example.9help sidecar sits beside us we cat the dormant
    # copy — a packaged sidecar is globbed by `terminal9 9help` already
    # and must not print twice. The 9PY section stays marker-gated: it
    # registers at source time only inside an example window's pane.
    local loader_dir=${BASH_SOURCE[0]%/*}
    if [[ -r $loader_dir/example.9help ]]; then
        : # binary glob already appends it — nothing to register
    elif [[ -r /usr/share/terminal9/example/example.9help ]]; then
        _example_fragment() { cat /usr/share/terminal9/example/example.9help; }
        case " ${TERMINAL9_9HELP_SECTIONS[*]-} " in
            *" _example_fragment "*) ;;
            *) TERMINAL9_9HELP_SECTIONS+=(_example_fragment) ;;
        esac
    fi
    if ! declare -F 9help >/dev/null 2>&1; then
        9help() {
            command terminal9 9help "$@" || return
            local fn
            for fn in "${TERMINAL9_9HELP_SECTIONS[@]}"; do
                declare -F "$fn" >/dev/null 2>&1 && "$fn"
            done
        }
    fi
    _example_loaded=1
    printf 'example loaded — fig/9pyfiglet ready; see 9help.\n'
}


# ----------------------------------------------------------------------------
# 1. SANITY COMMAND
#
#   The smallest possible loader command. If `terminal9_hello` answers in a
#   pane, this loader was sourced. Naming convention: prefix private helpers
#   with `_`; public commands get a short memorable name.
# ----------------------------------------------------------------------------

terminal9_hello() {
    # usage: terminal9_hello [name]
    _example_require || return 1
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
    _example_require || return 1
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
    _example_require || return 1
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
    _example_require || return 1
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
    _example_require || return 1
    local font=${1-}
    [[ -n $font ]] || { echo "usage: figinfo <font>" >&2; return 2; }
    [[ -n ${EXAMPLE_SOCKET:-} ]] && _example_rpc "info $font" >/dev/null 2>&1
    fig -f "$font" -i
}


# ----------------------------------------------------------------------------
# 3. WINDOW LAUNCH — the loader owns starting its windows
#
#   A plugin window is just a new terminal9 process told which plugin to
#   hand its window to: TERMINAL9_WINDOW_PLUGIN=<id> triggers the takeover
#   and TERMINAL9_NATIVE_PLUGIN_DIR=<dir> adds a scan root so the .so is
#   found wherever it actually lives — next to this loader (packaged
#   installs) or in the dormant payload dir (plugin-installed example).
#   Launching needs no gate: the privileged step already happened when
#   `plugin`/apt installed this loader.
# ----------------------------------------------------------------------------

9pyfiglet() {
    # usage: 9pyfiglet — open an example window (figlet widget + pane)
    _example_require || return 1
    local dir
    for dir in "${BASH_SOURCE[0]%/*}" \
               "${XDG_CONFIG_HOME:-$HOME/.config}/terminal9/plugins" \
               /usr/share/terminal9/example; do
        [[ -r $dir/native-example.so ]] || continue
        ( TERMINAL9_WINDOW_PLUGIN=example.native \
          TERMINAL9_NATIVE_PLUGIN_DIR=$dir \
          command terminal9 >/dev/null 2>&1 & )
        return
    done
    printf '9pyfiglet: native-example.so not found — install the plugin package.\n' >&2
    return 1
}


# ----------------------------------------------------------------------------
# 4. WIDGET COMMANDS — the control socket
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
    _example_require || return 1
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
# 5. 9help — appending to the pane's built-in help
#
#   Convention: a plugin's commands may appear in `9help` only once the
#   plugin is loaded (its name typed) or — for plugins with no load
#   command — once the plugin is run. Two append mechanisms:
#
#   A) FRAGMENT: `terminal9 9help` cats every `*.9help` file sitting
#      next to a loader in any plugin directory, after the core list —
#      unconditional, so only for commands valid in every pane. When
#      `plugin` installs just the .bash and no sidecar exists, the
#      activator in section 0 surfaces the dormant fragment through
#      TERMINAL9_9HELP_SECTIONS instead — same text, but gated on the
#      plugin's name being typed.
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

# The fragment's fallback route lives in `example` (section 0): it is
# registered only when the plugin's name is typed — activation is what
# appends commands to 9help, per the convention.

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
