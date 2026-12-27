terminal9_hello() {
    # usage: terminal9_hello [name]
    local name=${1:-world}
    command -v printf >/dev/null 2>&1 || return 1
    printf 'Hello from a Terminal9 plugin, %s.\n' "$name" || return 1
}
