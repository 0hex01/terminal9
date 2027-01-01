# Terminal9 loads this only for interactive Bash panes.
[[ $- == *i* ]] || return
_terminal9_credit() {
    printf '%s\n' 'Created by 0hex01 * https://terminal9.neocities.org * 0hex01@primarymail.org' >&2
}
_terminal9_credit
unset TERMINAL9_HISTORY_SESSION_ACTIVE TERMINAL9_LEGACY_HISTORY_FILE
_terminal9_legacy=${HISTFILE:-$HOME/.bash_history}
HISTFILE=
if [[ -r ~/.bashrc ]]; then
    source ~/.bashrc
fi
# The auth prompt and line-editor attach can redraw the pane; show the credit
# once more, just above the first prompt, then remove this hook.
_terminal9_credit_once() {
    PROMPT_COMMAND=("${PROMPT_COMMAND[@]/_terminal9_credit_once}")
    _terminal9_credit
    unset -f _terminal9_credit_once _terminal9_credit
}
PROMPT_COMMAND+=('_terminal9_credit_once')
unset TERMINAL9_HISTORY_SESSION_ACTIVE TERMINAL9_LEGACY_HISTORY_FILE
_terminal9_history_file=${HISTFILE-}
_terminal9_history_enabled=${HISTFILE+x}
HISTFILE=/dev/null
if [[ ${TERMINAL9_RAM_SESSION:-} == 1 ]]; then
    printf '%s\n' "Terminal9: RAM session; command history stays in this shell's memory and will not be saved." >&2
    if [[ ${TERMINAL9_RAM_ROOT:-} == 1 ]]; then
        printf '%s\n' "Terminal9: network is on; sudo/apt changes apply only to this RAM pane and are discarded on exit." >&2
    fi
elif [[ $_terminal9_history_enabled && $_terminal9_history_file != /dev/null && -o history ]]; then
    _terminal9_legacy_file=${_terminal9_history_file:-$_terminal9_legacy}
    if [[ $_terminal9_legacy_file != /dev/null ]]; then
        case $_terminal9_legacy_file in
            \~/*) _terminal9_legacy_file=$HOME/${_terminal9_legacy_file#\~/} ;;
            /*) ;;
            *) _terminal9_legacy_file=$PWD/$_terminal9_legacy_file ;;
        esac
        export TERMINAL9_LEGACY_HISTORY_FILE=$_terminal9_legacy_file
        if [[ -s $_terminal9_legacy_file ]]; then
            printf '%s\n' 'Terminal9: legacy plaintext history found; authenticate, then run 9history to review and encrypt it.' >&2
        fi
    fi
    source "${BASH_SOURCE[0]%/*}/history.bash"
    _terminal9_history_open "$_terminal9_legacy_file"
fi
unset _terminal9_legacy _terminal9_history_file _terminal9_history_enabled _terminal9_legacy_file
# 9* pane commands are no longer PATH executables — they are `terminal9`
# subcommands (the binary is the only thing on PATH). The functions below
# are what make the names typeable inside a pane. The two script-backed
# commands (9history's curses browser, the 9signed-* policy tools) live in
# libexec and are reached the same way.
_terminal9_libexec=${TERMINAL9_LIBEXEC:-/usr/libexec/terminal9}
if [[ ! -d $_terminal9_libexec && -n ${TERMINAL9_SOURCE_ROOT:-} ]]; then
    _terminal9_libexec=$TERMINAL9_SOURCE_ROOT/shell
fi

for _c in 9private 9clear 9sandbox 9vm 9vm-gui 9vmopen 9vmdelete 9vmpause \
          9pause vmpause 9vm-pause 9netns 9sandbox-net 9save 9open 9delete; do
    eval "$_c() { command terminal9 9cmd $_c \"\$@\"; }"
done
unset _c

9help()  { command terminal9 9help "$@"; }
9paste() { command terminal9 9paste "$@"; }
9ram()   { command terminal9 9ram "$@"; }
9gui()   { command terminal9 9gui "$@"; }

# example — sudo-gated activation of the bundled reference plugin, in
# THIS pane only. Convention for peer plugins that ship dormant loaders
# (outside the scanned plugin dirs): a named pane command sources the
# loader, and the gate runs sudo -v first — pulling executable code into
# the shell is privileged like 9sandbox/9vm, so it rides the shared
# sudo ticket (silent while 9passwordx or a recent sudo is live).
example() {
    local d=/usr/share/terminal9/example
    [[ -r $d/example.bash ]] || {
        printf 'example: reference plugin not installed (%s).\n' "$d" >&2; return 1; }
    /usr/bin/sudo -p 'Terminal9: activate the example plugin in this pane (sudo password): ' -v || return 1
    source "$d/example.bash" || return
    # Its fragment lives outside the scanned dirs too — surface it through
    # the section mechanism so 9help advertises what just loaded.
    if [[ -r $d/example.9help ]]; then
        _example_fragment() { cat "$d/example.9help"; }
        case " ${TERMINAL9_9HELP_SECTIONS[*]-} " in
            *" _example_fragment "*) ;;
            *) TERMINAL9_9HELP_SECTIONS+=(_example_fragment) ;;
        esac
    fi
    printf 'Terminal9: example plugin active in this pane (fig, figfont, figfonts, figinfo).\n'
}

# 9pyfiglet — run the example's GUI half: spawn a takeover window on
# native-example.so (dormant in example/, found via the spawn env). The
# window's pane auto-loads the dormant loader — see below — so opening
# the window is the same privileged activation and gets the same gate.
9pyfiglet() {
    local d=/usr/share/terminal9/example
    [[ -r $d/native-example.so ]] || {
        printf '9pyfiglet: reference plugin not installed (%s).\n' "$d" >&2; return 1; }
    /usr/bin/sudo -p 'Terminal9: open the example plugin window (sudo password): ' -v || return 1
    ( TERMINAL9_WINDOW_PLUGIN=example.native TERMINAL9_NATIVE_PLUGIN_DIR=$d \
        command terminal9 >/dev/null 2>&1 & )
}

9signed-on()     { command "$_terminal9_libexec/9signed-on" "$@"; }
9signed-off()    { command "$_terminal9_libexec/9signed-off" "$@"; }
9signed-status() { command "$_terminal9_libexec/9signed-status" "$@"; }

# `9history` in a memory-only pane re-runs the spawn unlock so history loads
# into THIS shell — a child process can't inject history into its parent.
# In an unlocked pane it falls through to the curses browser in libexec.
9history() {
    if [[ ${TERMINAL9_HISTORY_SESSION_ACTIVE-} != 1 ]] &&
       declare -F _terminal9_history_open >/dev/null; then
        _terminal9_history_open "${TERMINAL9_LEGACY_HISTORY_FILE:-${HISTFILE:-$HOME/.bash_history}}"
        [[ ${TERMINAL9_HISTORY_SESSION_ACTIVE-} == 1 ]] || return 0
    fi
    command "$_terminal9_libexec/9history" "$@"
}

# Format only interactive queries. Preserve raw output for pipes and scripts.
_terminal9_wrap() {
    local width=${COLUMNS:-80}
    [[ $width =~ ^[1-9][0-9]*$ ]] || width=80
    # Kodachi's fold counts bytes and can split a UTF-8 character.
    /usr/bin/python3 -I -c '
import signal, sys, textwrap
signal.signal(signal.SIGPIPE, signal.SIG_DFL)
wrapper = textwrap.TextWrapper(width=int(sys.argv[1]), replace_whitespace=False,
                               drop_whitespace=False, break_on_hyphens=False)
for line in sys.stdin:
    print(wrapper.fill(line.removesuffix("\n")))
' "$width"
}
if ! type -t wrap >/dev/null; then
    function wrap { _terminal9_wrap "$@"; }
fi
_terminal9_package_query() {
    if [[ -t 1 ]]; then
        case "$1:${2-}" in
            apt:search|apt:show|apt:list|apt:policy|apt-cache:search|apt-cache:show|apt-cache:showpkg|apt-cache:policy|dpkg:-l|dpkg:--list)
                ( set -o pipefail; command "$@" | _terminal9_wrap )
                return $?
                ;;
        esac
    fi
    command "$@"
}
if ! declare -F apt >/dev/null; then
    function apt { _terminal9_package_query apt "$@"; }
fi
if ! declare -F apt-cache >/dev/null; then
    function apt-cache { _terminal9_package_query apt-cache "$@"; }
fi
if ! declare -F dpkg >/dev/null; then
    function dpkg { _terminal9_package_query dpkg "$@"; }
fi

_terminal9_plugin_loader="${BASH_SOURCE[0]%/*}/terminal9-plugins.bash"
if [[ -r $_terminal9_plugin_loader ]]; then
    source "$_terminal9_plugin_loader"
fi
unset _terminal9_plugin_loader

# A native-example window's pane (EXAMPLE_SOCKET exported by the .so)
# gets the dormant loader automatically — the sudo-gated 9pyfiglet spawn
# was the activation, and fig/9py must exist here to drive the widget.
[[ -n ${EXAMPLE_SOCKET:-} && -r /usr/share/terminal9/example/example.bash ]] &&
    source /usr/share/terminal9/example/example.bash

# Respect a line editor already initialized by the user's Bash configuration.
declare -F ble-attach >/dev/null && return

# Bundled release: https://github.com/akinomyoga/ble.sh/releases/tag/v0.4.0-devel3
_terminal9_editor="${BASH_SOURCE[0]%/*}/blesh/ble.sh"
# ble.sh uses scratch files while editing history. Never fall back to a
# disk-backed /tmp. The override is scoped to editor setup, not child commands.
_terminal9_run=${XDG_RUNTIME_DIR:-/run/user/$UID}
_terminal9_safe_run() {
    [[ -d $1 && -O $1 && ! -L $1 && -x $1 && -w $1 &&
       $(/usr/bin/stat -c %a -- "$1") == 700 &&
       $(/usr/bin/stat -f -c %T -- "$1") == tmpfs ]]
}
if ! _terminal9_safe_run "$_terminal9_run"; then
    _terminal9_run=/dev/shm/terminal9-$UID
    [[ -d $_terminal9_run ]] || /usr/bin/mkdir -m 700 -- "$_terminal9_run" 2>/dev/null
fi
if [[ -r $_terminal9_editor ]]; then
    # Use VTE's narrow ambiguous characters and the bundled editor's Unicode table.
    if _terminal9_safe_run "$_terminal9_run"; then
        XDG_RUNTIME_DIR=$_terminal9_run source "$_terminal9_editor" --attach=none --norc \
            -o char_width_mode=west -o char_width_version=15.0
    else
        printf '%s\n' 'Terminal9: no private tmpfs for editor history; using Bash readline.' >&2
    fi
fi
unset _terminal9_editor _terminal9_run
unset -f _terminal9_safe_run
# Install after ble.sh defines its own exit function.
# Bash only provides logout in login shells. The VM supervisor watches this shell.
if [[ ${TERMINAL9_KODACHI_HOST:-} == 1 ]]; then
    unset TERMINAL9_KODACHI_HOST
    logout() { builtin exit "$@"; }
elif [[ -n ${TERMINAL9_PANE_SOCKET:-} ]]; then
    # Only the interactive host shell should request guest shutdown.
    _terminal9_host_pid=$BASHPID
    _terminal9_vm_exit() {
        [[ $BASHPID == "$_terminal9_host_pid" && -f $TERMINAL9_PANE_SOCKET.vm ]] || return 1
        command rm -f -- "$TERMINAL9_PANE_SOCKET.vm"
    }
    exit() {
        local status=$?
        _terminal9_vm_exit && return 0
        (( $# )) || set -- "$status"
        if declare -F ble/builtin/exit >/dev/null; then
            ble/builtin/exit "$@"
        else
            builtin exit "$@"
        fi
    }
    logout() { _terminal9_vm_exit || builtin logout "$@"; }
fi

declare -F ble-attach >/dev/null || return

bleopt complete_auto_complete=1 complete_auto_history=1 complete_auto_menu=0
bleopt highlight_syntax= highlight_filename= highlight_variable=
bleopt prompt_eol_mark= exec_errexit_mark= exec_elapsed_mark=
ble-face auto_complete='fg=240'

# Enter submits a complete buffer; unfinished Bash syntax gets another line.
for _terminal9_map in emacs vi_imap; do
    ble-bind -m "$_terminal9_map" -f C-m 'accept-line syntax'
    ble-bind -m "$_terminal9_map" -f RET 'accept-line syntax'
done
unset _terminal9_map
blehook/eval-after-load keymap_emacs 'bleopt keymap_emacs_mode_string_multiline='

# These completion hooks are from the bundled ble.sh release.
ble-import lib/core-complete
_ble_complete_auto_source=(history)

# ble.sh displays the suggestion as a region after the cursor. Moving the
# cursor one character narrows that region and commits the character before it.
function ble/widget/terminal9/accept-history-character {
    if [[ $_ble_complete_ac_type != h ]] || ((_ble_edit_mark != ${#_ble_edit_str})); then
        ble/widget/auto_complete/cancel-default
    elif ((_ble_edit_ind + 1 < _ble_edit_mark)); then
        ((_ble_edit_ind += 1))
    else
        ble/widget/auto_complete/insert
    fi
}

ble-bind -m auto_complete -f right terminal9/accept-history-character
for _terminal9_key in C-f C-e end M-f M-right S-RET S-C-m C-j C-RET; do
    ble-bind -m auto_complete -f "$_terminal9_key" auto_complete/cancel-default
done
unset _terminal9_key
# Only route selection keys to the PTY while ble.sh is editing a command.
blehook PRECMD+='builtin printf "\e]666;vte.ext.terminal9.editor=1\e\\\\" >&2'
blehook PREEXEC+='builtin printf "\e]666;vte.ext.terminal9.editor=0\e\\\\" >&2'
if [[ ${_terminal9_history_in-} ]]; then
    blehook PREEXEC+='_terminal9_history_sync'
fi

# Show the selected history index in ble.sh's right prompt, without appending
# annotation text to the command buffer that Bash will execute.
_terminal9_history_rps1=$bleopt_prompt_rps1
function _terminal9_history_position_prompt {
    local index count
    ble/history/get-index -v index
    ble/history/get-count -v count
    if ((index < count)); then
        bleopt prompt_rps1="$_terminal9_history_rps1 # history line $((index + 1))"
    else
        bleopt prompt_rps1="$_terminal9_history_rps1"
    fi
}
function ble/widget/terminal9/history-prev {
    local status
    ble/widget/backward-line history
    status=$?
    _terminal9_history_position_prompt
    return "$status"
}
function ble/widget/terminal9/history-next {
    local status
    ble/widget/forward-line history
    status=$?
    _terminal9_history_position_prompt
    return "$status"
}
for _terminal9_map in emacs vi_imap; do
    ble-bind -m "$_terminal9_map" -f up '@nomarked terminal9/history-prev'
    ble-bind -m "$_terminal9_map" -f down '@nomarked terminal9/history-next'
done
ble-bind -m emacs -f C-p '@nomarked terminal9/history-prev'
ble-bind -m emacs -f C-n '@nomarked terminal9/history-next'
function _terminal9_history_clear_position_prompt {
    bleopt prompt_rps1="$_terminal9_history_rps1"
}
blehook PRECMD+='_terminal9_history_clear_position_prompt'

# Ask before running a command line that looks like it contains a secret.
# Pressing Enter again on the unchanged buffer is the confirmation; the command
# still will not be saved to encrypted history. Disable with
# TERMINAL9_CONFIRM_SECRETS=0.
ble/function#advice around ble/widget/default/accept-line '
    if [[ ${TERMINAL9_CONFIRM_SECRETS:-1} != 0 ]] &&
       declare -F _terminal9_looks_secret >/dev/null &&
       _terminal9_looks_secret "$_ble_edit_str" &&
       [[ $_ble_edit_str != "${_terminal9_secret_ack-}" ]]; then
        _terminal9_secret_ack=$_ble_edit_str
        ble/widget/print "Terminal9: command looks like it may contain a secret; press Enter again to run it anyway. It still will not be saved to history."
        ble/widget/bell
        ADVICE_EXIT=0
        return 0
    fi
    _terminal9_secret_ack=
    ble/function#advice/do
'

# 9passwordx N — keep sudo credentials cached for N minutes on this machine.
# The package ships /etc/sudoers.d/terminal9-tickets (timestamp_type=global)
# so one timestamp record covers every pane, helper and plugin process.
# A prompt hook refreshes the record while this pane stays active — an idle
# pane stops refreshing and sudo's own timestamp_timeout lapses the record.
# terminal9-ticket-watch enforces the rest: the 9passwordx deadline, and
# killing the shared record whenever no terminal9 window exists at all —
# records minted by sudo in other terminals die the same way.
_9passwordx_watch() {
    # Singleton: the systemd --user service usually owns it; this covers
    # sessions where the user manager is absent or the service died.
    local p=/tmp/9passwordx-$EUID.watch.pid
    if [[ ! -f $p ]] || ! kill -0 "$(<"$p")" 2>/dev/null; then
        setsid /usr/libexec/terminal9-ticket-watch >/dev/null 2>&1 &
        disown
    fi
}
_9passwordx_watch
_9passwordx_deadline=
9passwordx() {
    case ${1-} in
        status|-status|--status)
            local f=/tmp/9passwordx-$EUID.deadline d now left
            now=$(date +%s)
            if [[ -f $f ]] && IFS= read -r d < "$f" && (( d > now )); then
                _9passwordx_deadline=$d
                left=$(( d - now ))
                if /usr/bin/sudo -nv 2>/dev/null; then
                    printf '9passwordx: armed — %dm %02ds left; sudo credentials cached.\n' \
                        $(( left / 60 )) $(( left % 60 ))
                else
                    printf '9passwordx: armed — %dm %02ds left; sudo ticket lapsed, next sudo will prompt.\n' \
                        $(( left / 60 )) $(( left % 60 ))
                fi
            else
                _9passwordx_deadline=
                printf '9passwordx: off.\n'
            fi
            return 0 ;;
        ''|*[!0-9]*)
            printf '%s\n' 'Usage: 9passwordx <minutes>' \
                'Asks for your sudo password once, then keeps it cached' \
                'for the next N minutes. 9passwordx status reports the' \
                'armed state and time left.' >&2
            return 2 ;;
    esac
    (( $1 >= 1 )) || {
        printf '9passwordx: minutes must be a positive integer.\n' >&2; return 2; }
    # `sudo -k -v` prompts but does NOT store a credential record — the -k
    # "ignore cached credentials" rule also suppresses the timestamp write.
    # Invalidate first with a bare -k (no password needed), then -v always
    # prompts and actually records the new timestamp.
    /usr/bin/sudo -k
    /usr/bin/sudo -p "Terminal9: cache sudo credentials for $1 minute(s) (sudo password): " -v || return 1
    _9passwordx_deadline=$(( $(date +%s) + $1 * 60 ))
    local f=/tmp/9passwordx-$EUID.deadline
    printf '%s\n' "$_9passwordx_deadline" > "$f"
    _9passwordx_watch
    printf '9passwordx: sudo password cached for %s minute(s).\n' "$1"
    printf '9passwordx: warning — sudo tickets are per-user, not per-app: ANY\n'
    printf 'process running as %s (other terminals, scripts, GUI apps) can sudo\n' "$USER"
    printf 'without a password until the deadline, idle lapse, or 9passwordo.\n'
    printf '9passwordx: the ticket watcher kills the shared record whenever NO\n'
    printf 'terminal9 window exists — including records sudo mints in other\n'
    printf 'terminals while terminal9 is closed.\n'
}
# 9passwordo — turn 9passwordx off: drop the deadline file and remove the
# shared sudo record immediately. The ticket watcher keeps running: it
# guards any sudo record for the rest of the session, not just 9passwordx.
9passwordo() {
    _9passwordx_deadline=
    rm -f /tmp/9passwordx-$EUID.deadline
    /usr/bin/sudo -K
    printf '9passwordx: sudo credential window closed.\n'
}
_9passwordx_tick() {
    [[ -n $_9passwordx_deadline ]] || return 0
    if (( $(date +%s) < _9passwordx_deadline )); then
        /usr/bin/sudo -n -v 2>/dev/null
    else
        /usr/bin/sudo -K 2>/dev/null
        _9passwordx_deadline=
        printf '9passwordx: sudo credential window expired.\n'
    fi
}
PROMPT_COMMAND+=('_9passwordx_tick')

# Run networkctl's privileged re-exec from the pane shell so the sudo call
# shares the pane's timestamp record — a subprocess-launched sudo would key
# to the helper's transient PID and always miss the 9passwordx ticket.
terminal9-networkctl() {
    case ${1-} in
        disable|enable)
            if (( EUID != 0 )) && [[ ${TERMINAL9_SANDBOX-} != 1 ]]; then
                /usr/bin/sudo -p "Terminal9: $1 network approval for this pane (sudo password): " -- \
                    env "TERMINAL9_MODE_SOCK=${TERMINAL9_MODE_SOCK-}" \
                    terminal9 networkctl "$@"
                return $?
            fi ;;
    esac
    command terminal9 networkctl "$@"
}

ble-attach
