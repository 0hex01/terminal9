# Terminal9 Bash plugin loader, API version 1.
[[ ${BASH_VERSION-} ]] || return 0

TERMINAL9_PLUGIN_API_VERSION=1
_t9_sudo() {
    command sudo "$@"  # nosec: all privileged calls route through this helper
}
# Re-sourcing this file (framework update via the refresh watcher or
# `reload plugins`) redefines functions but must not re-run the loader
# scan — loaders carry side effects like sudo auth gates.
declare -p TERMINAL9_LOADED_PLUGINS 2>/dev/null | grep -q '^declare \-a' ||
    TERMINAL9_LOADED_PLUGINS=()
if [[ -z ${_terminal9_plugin_framework_loaded-} ]]; then
_terminal9_plugin_framework_loaded=1
_terminal9_plugin_dirs=()
_terminal9_plugin_files=()
[[ -n ${TERMINAL9_RESOURCE_ROOT-} ]] &&
    _terminal9_plugin_dirs+=("$TERMINAL9_RESOURCE_ROOT/plugins")
[[ -n ${TERMINAL9_SOURCE_ROOT-} ]] &&
    _terminal9_plugin_dirs+=("$TERMINAL9_SOURCE_ROOT/plugins")
[[ -n ${TERMINAL9_PLUGIN_DIR-} ]] &&
    _terminal9_plugin_dirs+=("$TERMINAL9_PLUGIN_DIR")
_terminal9_plugin_config=${XDG_CONFIG_HOME:-$HOME/.config}/terminal9/plugins
_terminal9_plugin_dirs+=("$_terminal9_plugin_config")
_terminal9_plugin_seen_dirs=()

for _terminal9_plugin_dir in "${_terminal9_plugin_dirs[@]}"; do
    [[ -d $_terminal9_plugin_dir ]] || continue
    _terminal9_plugin_duplicate=0
    for _terminal9_plugin_seen_dir in "${_terminal9_plugin_seen_dirs[@]}"; do
        if [[ $_terminal9_plugin_seen_dir == "$_terminal9_plugin_dir" ]]; then
            _terminal9_plugin_duplicate=1
            break
        fi
    done
    (( _terminal9_plugin_duplicate )) && continue
    _terminal9_plugin_seen_dirs+=("$_terminal9_plugin_dir")
    for _terminal9_plugin_file in "$_terminal9_plugin_dir"/*.bash; do
        [[ -f $_terminal9_plugin_file && -r $_terminal9_plugin_file &&
           ! -L $_terminal9_plugin_file ]] || continue
        _terminal9_plugin_files+=("$_terminal9_plugin_file")
    done
done

# A later directory replaces an earlier plugin with the same filename.
for ((_terminal9_plugin_i = 0;
      _terminal9_plugin_i < ${#_terminal9_plugin_files[@]};
      _terminal9_plugin_i++)); do
    _terminal9_plugin_file=${_terminal9_plugin_files[_terminal9_plugin_i]}
    _terminal9_plugin_name=${_terminal9_plugin_file##*/}
    _terminal9_plugin_overridden=0
    for ((_terminal9_plugin_j = _terminal9_plugin_i + 1;
          _terminal9_plugin_j < ${#_terminal9_plugin_files[@]};
          _terminal9_plugin_j++)); do
        if [[ ${_terminal9_plugin_files[_terminal9_plugin_j]##*/} == "$_terminal9_plugin_name" ]]; then
            _terminal9_plugin_overridden=1
            break
        fi
    done
    (( _terminal9_plugin_overridden )) && continue
    if source "$_terminal9_plugin_file"; then
        TERMINAL9_LOADED_PLUGINS+=("$_terminal9_plugin_file")
    else
        printf 'Terminal9: plugin failed to load: %s\n' \
            "$_terminal9_plugin_file" >&2
    fi
done

unset _terminal9_plugin_dirs _terminal9_plugin_config
fi
unset _terminal9_plugin_seen_dirs _terminal9_plugin_seen_dir
unset _terminal9_plugin_duplicate _terminal9_plugin_dir _terminal9_plugin_file
unset _terminal9_plugin_files _terminal9_plugin_i _terminal9_plugin_j
unset _terminal9_plugin_name _terminal9_plugin_overridden

plugin() {
    local source_file destination_dir destination temporary answer loaded_file loaded loaded_index changed=0
    if [[ $# == 2 && $1 == install ]]; then
        source_file=$2
    elif [[ $# == 1 ]]; then
        source_file=$1
    else
        printf 'Usage: plugin <file.bash>\n  e.g. plugin ~/Downloads/my-plugin/my-plugin.bash\n' >&2
        return 2
    fi
    if [[ $source_file != *.bash || ! -f $source_file ||
          ! -r $source_file || -L $source_file ]]; then
        printf 'Terminal9: expected a readable regular .bash plugin file\n' >&2
        return 2
    fi
    if ! bash -n -- "$source_file"; then
        printf 'Terminal9: plugin has invalid Bash syntax: %s\n' "$source_file" >&2
        return 2
    fi

    # A loader provided by a packaged plugin also installs the package, so
    # `apt upgrade` keeps it current regardless of the install method used.
    local registry=${TERMINAL9_RESOURCE_ROOT:-/usr/share/terminal9}/plugin-packages
    local pkg_entry pattern pkg_name=
    if [[ -r $registry && ! -L $registry ]]; then
        while IFS=$' \t' read -r pattern pkg_name _; do
            [[ -n $pattern && $pattern != \#* && -n $pkg_name ]] || continue
            [[ ${source_file##*/} == $pattern ]] && break
            pkg_name=
        done < "$registry"
    fi
    if [[ -n $pkg_name ]]; then
        printf 'Terminal9: %s is provided by the package %s; installing it via apt for managed upgrades.\n' \
            "${source_file##*/}" "$pkg_name"
        _t9_sudo apt-get install -y "$pkg_name" ||
            printf 'Terminal9: apt install failed; installing the file only.\n' >&2
    fi

    destination_dir=${XDG_CONFIG_HOME:-$HOME/.config}/terminal9/plugins
    if [[ -e $destination_dir && ( ! -d $destination_dir || -L $destination_dir ) ]]; then
        printf 'Terminal9: plugin directory is not a regular directory: %s\n' \
            "$destination_dir" >&2
        return 1
    fi
    if [[ ! -d $destination_dir ]]; then
        (umask 077; mkdir -p -- "$destination_dir") || return 1
    fi
    destination=$destination_dir/${source_file##*/}
    if [[ -L $destination || -d $destination ]]; then
        printf 'Terminal9: refusing to replace a symlink or directory: %s\n' \
            "$destination" >&2
        return 1
    fi
    # Deleting a plugin leaves its functions loaded in the current shell.
    # Reinstalling must run the installer even when that path is still active.
    if [[ ! -e $destination ]]; then
        changed=1
    elif ! cmp -s -- "$source_file" "$destination"; then
        changed=1
        read -r -p "Replace persistent plugin ${destination##*/}? [y/N] " answer
        case $answer in
            [yY]|[yY][eE][sS]) ;;
            *) printf 'Plugin installation cancelled.\n'; return 1 ;;
        esac
    fi

    printf 'Terminal9: installing a plugin requires authentication.\n'
    if ! _t9_sudo -v; then
        printf 'Terminal9: plugin installation cancelled.\n' >&2
        return 1
    fi

    # Install/upgrade convention: clear ALL old files of this plugin,
    # then install fresh — a stray .so or sidecar left behind can shadow
    # the new build (see native-example-test.so). Run the previously
    # installed manifest first (upgrade scope keeps user data), then the
    # source's manifest — it declares every path this plugin family uses,
    # so it also sweeps files no manifest ever registered.
    local source_manifest=$source_file.manifest
    [[ -f $destination.manifest && ! -L $destination.manifest ]] &&
        _terminal9_run_cleanup_manifest "$destination.manifest" upgrade
    [[ -f $source_manifest && ! -L $source_manifest ]] &&
        _terminal9_run_cleanup_manifest "$source_manifest" upgrade

    temporary=$(mktemp "$destination_dir/.terminal9-plugin.XXXXXX") || return 1
    if ! cp -- "$source_file" "$temporary" || ! chmod 600 -- "$temporary" ||
       ! mv -f -- "$temporary" "$destination"; then
        rm -f -- "$temporary"
        printf 'Terminal9: could not install plugin: %s\n' "$destination" >&2
        return 1
    fi
    # Ship the cleanup manifest beside the loader so delete/upgrade know
    # this plugin's file set (packaged installs get it via files.list).
    if [[ -f $source_manifest && ! -L $source_manifest ]]; then
        cp -- "$source_manifest" "$destination.manifest" &&
            chmod 600 -- "$destination.manifest" ||
            printf 'Terminal9: could not install plugin manifest: %s\n' \
                "$destination.manifest" >&2
    fi
    loaded=0
    for ((loaded_index = 0;
          loaded_index < ${#TERMINAL9_LOADED_PLUGINS[@]};
          loaded_index++)); do
        loaded_file=${TERMINAL9_LOADED_PLUGINS[loaded_index]}
        if [[ $loaded_file == "$destination" ]]; then
            loaded=1
            break
        fi
        if [[ -f $loaded_file && $loaded_file -ef $source_file ]]; then
            TERMINAL9_LOADED_PLUGINS[loaded_index]=$destination
            loaded=1
            break
        fi
    done
    if (( loaded )); then
        # Bundles can have new or missing sidecars with an identical launcher.
        local install_header
        IFS= read -r install_header < "$destination" || :
        if (( changed )) || [[ $install_header == '# terminal9-reload-on-install' ]]; then
            if source "$destination"; then
                printf 'Updated and reloaded plugin: %s\n' "$destination"
            else
                printf 'Plugin was updated but failed to reload: %s\n' \
                    "$destination" >&2
                return 1
            fi
        else
            printf 'Installed persistent copy; plugin was already active in this pane: %s\n' \
                "$destination"
        fi
        return 0
    fi
    if source "$destination"; then
        loaded=0
        for loaded_file in "${TERMINAL9_LOADED_PLUGINS[@]}"; do
            [[ $loaded_file == "$destination" ]] && loaded=1
        done
        (( loaded )) || TERMINAL9_LOADED_PLUGINS+=("$destination")
        printf 'Installed and loaded plugin: %s\n' "$destination"
    else
        printf 'Plugin was installed but returned an error while loading: %s\n' \
            "$destination" >&2
        return 1
    fi
}

list() {
    local persistent_dir=${XDG_CONFIG_HOME:-$HOME/.config}/terminal9/plugins
    local index=0 file status
    if [[ $# != 1 || $1 != plugins ]]; then
        printf 'Usage: list plugins\n' >&2
        return 2
    fi
    if (( ${#TERMINAL9_LOADED_PLUGINS[@]} == 0 )); then
        printf 'No plugins loaded in this pane.\n'
        return 0
    fi
    printf 'Loaded plugins:\n'
    for file in "${TERMINAL9_LOADED_PLUGINS[@]}"; do
        ((index += 1))
        status='loaded'
        case $file in
            "$persistent_dir/"*)
                if [[ -f $file ]]; then status='persistent'; else status='removed'; fi
                ;;
        esac
        printf '%d. %s [%s]\n' "$index" "$file" "$status"
    done
}

adopt() {
    local plugins_dir=${XDG_CONFIG_HOME:-$HOME/.config}/terminal9/plugins
    local registry=${TERMINAL9_RESOURCE_ROOT:-/usr/share/terminal9}/plugin-packages
    local pattern pkg_name loader base
    local -a to_install=()
    if [[ $# != 1 || $1 != plugins ]]; then
        printf 'Usage: adopt plugins\n' >&2
        return 2
    fi
    if [[ ! -d $plugins_dir || ! -r $registry || -L $registry ]]; then
        printf 'No unpackaged plugins found.\n'
        return 0
    fi
    for loader in "$plugins_dir"/*.bash; do
        [[ -f $loader && ! -L $loader ]] || continue
        base=${loader##*/}
        pkg_name=
        while IFS=$' \t' read -r pattern pkg_name _; do
            [[ -n $pattern && $pattern != \#* && -n $pkg_name ]] || continue
            [[ $base == $pattern ]] && break
            pkg_name=
        done < "$registry"
        [[ -n $pkg_name ]] || continue
        if [[ $(dpkg-query -W -f='${Status}' "$pkg_name" 2>/dev/null) == 'install ok installed' ]]; then
            printf '%s: already managed by %s\n' "$base" "$pkg_name"
            continue
        fi
        [[ " ${to_install[*]} " == *" $pkg_name "* ]] || to_install+=("$pkg_name")
        printf '%s: managed by %s after install\n' "$base" "$pkg_name"
    done
    if (( ${#to_install[@]} == 0 )); then
        printf 'No unpackaged plugins found.\n'
        return 0
    fi
    _t9_sudo apt-get install -y "${to_install[@]}"
}

_terminal9_plugin_safe_leaf() {
    [[ $1 =~ ^[A-Za-z0-9._-]+$ && $1 != . && $1 != .. ]]
}

_terminal9_plugin_safe_glob() {
    [[ $1 =~ ^[A-Za-z0-9._?*+-]+$ && $1 != . && $1 != .. ]]
}

# A HOME-relative path made of safe-leaf components — for plugin seeds that
# live outside the plugins/data roots (e.g. PuTTY's own sessions directory).
_terminal9_plugin_safe_homepath() {
    [[ $1 =~ ^[A-Za-z0-9._+-]+(/[A-Za-z0-9._+-]+)*$ ]] || return 1
    local comp
    local IFS=/
    for comp in $1; do
        [[ $comp == . || $comp == .. ]] && return 1
    done
    return 0
}

# delete plugins — removal half of the manifest convention (ABI.md,
# "Removal convention"): same <loader>.manifest as install/upgrade, run
# at FULL scope — file/dir/glob plus the data/homefile entries upgrade
# scope preserves — after the user confirms the printed path list.
# Loader + manifest go last, the pane registries are pruned, and the
# owning apt package is offered for purge. Install wipes at upgrade
# scope; delete wipes at full scope — same manifest, two scopes.
delete() {
    local persistent_dir=${XDG_CONFIG_HOME:-$HOME/.config}/terminal9/plugins
    local data_root=${XDG_CONFIG_HOME:-$HOME/.config}/terminal9/plugin-data
    local xdg_data_root=${XDG_DATA_HOME:-$HOME/.local/share}/terminal9
    local -a removable=() bundle_files=() bundle_dirs=() bundle_globs=() data_ids=()
    local -a orphan_pkgs=() bundle_home=()
    local file manifest candidate loaded_file is_loaded index=0 selection answer target
    local owner_pkg= payload pkg loader_name pattern dirpath comp
    local line header_seen=0 kind value extra path
    if [[ $# != 1 || $1 != plugins ]]; then
        printf 'Usage: delete plugins\n' >&2
        return 2
    fi
    if [[ -L ${persistent_dir%/*} || -L $persistent_dir ||
          ( -e $persistent_dir && ! -d $persistent_dir ) ]]; then
        printf 'Terminal9: refusing an unsafe user plugin directory.\n' >&2
        return 1
    fi
    for file in "$persistent_dir"/*.bash; do
        [[ -f $file && -r $file && ! -L $file ]] || continue
        removable+=("$file")
    done
    for manifest in "$persistent_dir"/*.bash.manifest; do
        [[ -f $manifest && -r $manifest && ! -L $manifest ]] || continue
        candidate=${manifest%.manifest}
        [[ -f $candidate && ! -L $candidate ]] && continue
        removable+=("$candidate")
    done
    # Orphaned packages: the plugin payload is still installed as a deb but
    # its loader is missing from the user directory — purgeable rows.
    for payload in /usr/lib/terminal9-plugins/*/; do
        [[ -d $payload ]] || continue
        pkg=${payload%/}; pkg=${pkg##*/}
        _terminal9_plugin_safe_leaf "$pkg" || continue
        loader_name=
        for candidate in "$payload"*.bash; do
            [[ -f $candidate ]] || continue
            loader_name=${candidate##*/}
            break
        done
        [[ -n $loader_name && ! -e $persistent_dir/$loader_name ]] || continue
        dpkg-query -W "$pkg" >/dev/null 2>&1 && orphan_pkgs+=("$pkg")
    done
    if (( ${#removable[@]} == 0 && ${#orphan_pkgs[@]} == 0 )); then
        printf 'No persistent user plugins found.\n'
        return 0
    fi
    printf 'Persistent plugins:\n'
    for file in "${removable[@]}"; do
        ((index += 1))
        is_loaded=0
        for loaded_file in "${TERMINAL9_LOADED_PLUGINS[@]}"; do
            [[ $loaded_file == "$file" ]] && is_loaded=1
        done
        if (( is_loaded )); then
            printf '%d. %s [loaded]\n' "$index" "${file##*/}"
        else
            printf '%d. %s [not loaded in this pane]\n' "$index" "${file##*/}"
        fi
        [[ -f $file.manifest ]] &&
            printf '   Registered bundle files/data will also be deleted.\n'
    done
    for pkg in "${orphan_pkgs[@]}"; do
        ((index += 1))
        printf '%d. %s [apt package — plugin files already removed]\n' "$index" "$pkg"
    done
    read -r -p 'Plugin number to delete (Enter to cancel): ' selection
    [[ -n $selection ]] || return 0
    if [[ ! $selection =~ ^[0-9]+$ ]]; then
        printf 'Invalid plugin number.\n' >&2
        return 2
    fi
    selection=$((10#$selection))
    if (( selection < 1 || selection > ${#removable[@]} + ${#orphan_pkgs[@]} )); then
        printf 'Plugin number out of range.\n' >&2
        return 2
    fi
    if (( selection > ${#removable[@]} )); then
        pkg=${orphan_pkgs[selection - ${#removable[@]} - 1]}
        printf 'Files to remove (if present):\n'
        printf '  apt package: %s (purged for all users)\n' "$pkg"
        read -r -p "Purge package $pkg? [y/N] " answer
        case $answer in
            [yY]|[yY][eE][sS]) ;;
            *) printf 'Plugin deletion cancelled.\n'; return 1 ;;
        esac
        if _t9_sudo apt-get purge -y "$pkg"; then
            printf 'Purged %s.\n' "$pkg"
            return 0
        fi
        printf 'Terminal9: apt purge of %s failed; run: sudo apt purge %s\n' \
            "$pkg" "$pkg" >&2
        return 1
    fi
    target=${removable[selection - 1]}
    if [[ -L $target || ( -e $target && ! -f $target ) ]]; then
        printf 'Terminal9: refusing an unsafe plugin launcher: %s\n' "$target" >&2
        return 1
    fi
    manifest=$target.manifest
    bundle_files=()
    bundle_dirs=()
    data_ids=()

    if [[ -L $manifest ]]; then
        printf 'Terminal9: refusing a symlink cleanup manifest: %s\n' \
            "$manifest" >&2
        return 1
    fi
    if [[ -e $manifest ]]; then
        if [[ ! -f $manifest || ! -r $manifest ]]; then
            printf 'Terminal9: invalid cleanup manifest: %s\n' "$manifest" >&2
            return 1
        fi
        while IFS= read -r line || [[ -n $line ]]; do
            if (( ! header_seen )); then
                [[ $line == terminal9-plugin-cleanup-v1 ]] || {
                    printf 'Terminal9: unsupported cleanup manifest: %s\n' \
                        "$manifest" >&2
                    return 1
                }
                header_seen=1
                continue
            fi
            [[ -z $line || $line == \#* ]] && continue
            kind=
            value=
            extra=
            read -r kind value extra <<< "$line"
            if [[ -z $value || -n $extra ]]; then
                printf 'Terminal9: unsafe cleanup entry in %s\n' "$manifest" >&2
                return 1
            fi
            case $kind in
                glob)     _terminal9_plugin_safe_glob "$value" ;;
                homefile) _terminal9_plugin_safe_homepath "$value" ;;
                *)        _terminal9_plugin_safe_leaf "$value" ;;
            esac || {
                printf 'Terminal9: unsafe cleanup entry in %s\n' "$manifest" >&2
                return 1
            }
            case $kind in
                file) bundle_files+=("$value") ;;
                dir) bundle_dirs+=("$value") ;;
                glob) bundle_globs+=("$value") ;;
                homefile) bundle_home+=("$value") ;;
                data) data_ids+=("$value") ;;
                *)
                    printf 'Terminal9: unknown cleanup entry in %s\n' \
                        "$manifest" >&2
                    return 1
                    ;;
            esac
        done < "$manifest"
        if (( ! header_seen )); then
            printf 'Terminal9: empty cleanup manifest: %s\n' "$manifest" >&2
            return 1
        fi
    elif [[ ${target##*/} == clientweb-terminal9.bash ]]; then
        # Clean the known legacy ClientWeb native sidecar when upgrading old installs.
        bundle_files+=(clientweb-native.so)
        data_ids+=(clientweb)
    fi

    for file in "${bundle_files[@]}"; do
        path=$persistent_dir/$file
        if [[ -d $path && ! -L $path ]]; then
            printf 'Terminal9: refusing to delete a directory listed as a file: %s\n' \
                "$path" >&2
            return 1
        fi
    done
    for file in "${bundle_dirs[@]}"; do
        path=$persistent_dir/$file
        if [[ -e $path || -L $path ]] &&
           [[ ! -d $path && ! -L $path ]]; then
            printf 'Terminal9: refusing to delete a non-directory bundle path: %s\n' \
                "$path" >&2
            return 1
        fi
    done
    if (( ${#data_ids[@]} > 0 )) && [[ -L $data_root || -L $xdg_data_root ]]; then
        printf 'Terminal9: refusing to follow a symlinked plugin-data directory.\n' >&2
        return 1
    fi
    for pattern in "${bundle_globs[@]}"; do
        for path in "$persistent_dir"/$pattern; do  # nosec: intentional glob expansion
            [[ -e $path || -L $path ]] || continue
            if [[ ! -f $path && ! -L $path ]]; then
                printf 'Terminal9: refusing to delete a directory via glob: %s\n' \
                    "$path" >&2
                return 1
            fi
        done
    done
    for file in "${bundle_home[@]}"; do
        dirpath=$HOME
        local -a comps
        IFS=/ read -ra comps <<< "$file"
        for (( ci = 0; ci < ${#comps[@]} - 1; ci++ )); do
            dirpath+=/${comps[ci]}
            if [[ -L $dirpath ]]; then
                printf 'Terminal9: refusing to follow a symlinked home path: %s\n' \
                    "$dirpath" >&2
                return 1
            fi
        done
        if [[ -d $dirpath/${comps[-1]} && ! -L $dirpath/${comps[-1]} ]]; then
            printf 'Terminal9: refusing to delete a directory listed as a homefile: %s\n' \
                "$dirpath/${comps[-1]}" >&2
            return 1
        fi
    done
    for file in "${data_ids[@]}"; do
        for path in "$data_root/$file" "$xdg_data_root/$file"; do
            if [[ -e $path && ! -d $path && ! -L $path ]]; then
                printf 'Terminal9: refusing a non-directory plugin data path: %s\n' \
                    "$path" >&2
                return 1
            fi
        done
    done

    # The deb payload for this loader lives in /usr/lib/terminal9-plugins/;
    # deleting only the user copy leaves the owning package installed, so
    # offer to purge it too.
    if command -v dpkg-query >/dev/null 2>&1; then
        owner_pkg=$(dpkg-query -S -- "${target##*/}" 2>/dev/null \
            | awk -F': ' '$2 ~ "^/usr/lib/terminal9-plugins/" {
                split($1, owners, ","); print owners[1]; exit }')
    fi

    printf 'Files to remove (if present):\n'
    printf '  %s\n' "$target" "$manifest"
    for file in "${bundle_files[@]}" "${bundle_dirs[@]}"; do
        printf '  %s/%s\n' "$persistent_dir" "$file"
    done
    for pattern in "${bundle_globs[@]}"; do
        for path in "$persistent_dir"/$pattern; do  # nosec: intentional glob expansion
            [[ -e $path || -L $path ]] && printf '  %s\n' "$path"
        done
    done
    for file in "${bundle_home[@]}"; do
        [[ -e $HOME/$file || -L $HOME/$file ]] && printf '  %s\n' "$HOME/$file"
    done
    for file in "${data_ids[@]}"; do
        for path in "$data_root/$file" "$xdg_data_root/$file"; do
            [[ -e $path ]] && printf '  %s (including saved data)\n' "$path"
        done
    done
    if [[ -n $owner_pkg ]]; then
        printf '  apt package: %s (purged for all users)\n' "$owner_pkg"
        read -r -p "Permanently delete ${target##*/}, its registered files/data, and purge $owner_pkg? [y/N] " answer
    else
        read -r -p "Permanently delete ${target##*/} and its registered files/data? [y/N] " answer
    fi
    case $answer in
        [yY]|[yY][eE][sS]) ;;
        *) printf 'Plugin deletion cancelled.\n'; return 1 ;;
    esac
    # Full-scope wipe: file/dir/glob/homefile/data all go — including the
    # user state install/upgrade deliberately preserves. Package postinsts
    # can leave root-owned artifacts inside the plugin dir (e.g. fetched
    # runtimes); collect failures and retry with sudo.
    local -a failed_paths=()
    for file in "${bundle_files[@]}"; do
        path=$persistent_dir/$file
        if [[ -e $path || -L $path ]] && ! rm -f -- "$path"; then
            failed_paths+=("$path")
        fi
    done
    for file in "${bundle_dirs[@]}"; do
        path=$persistent_dir/$file
        if [[ -n $path && $path != / && ( -e $path || -L $path ) ]] &&
            ! rm -rf -- "$path"; then  # nosec: path is guarded above
            failed_paths+=("$path")
        fi
    done
    for pattern in "${bundle_globs[@]}"; do
        for path in "$persistent_dir"/$pattern; do  # nosec: intentional glob expansion
            if [[ -e $path || -L $path ]] && ! rm -f -- "$path"; then
                failed_paths+=("$path")
            fi
        done
    done
    for file in "${bundle_home[@]}"; do
        if [[ -e $HOME/$file || -L $HOME/$file ]] && ! rm -f -- "$HOME/$file"; then
            failed_paths+=("$HOME/$file")
        fi
    done
    for file in "${data_ids[@]}"; do
        for path in "$data_root/$file" "$xdg_data_root/$file"; do
            if [[ -n $path && $path != / && ( -e $path || -L $path ) ]] &&
            ! rm -rf -- "$path"; then  # nosec: path is guarded above
                failed_paths+=("$path")
            fi
        done
    done
    if (( ${#failed_paths[@]} )); then
        printf 'Terminal9: %d registered path(s) need elevated removal (root-owned):\n' \
            "${#failed_paths[@]}"
        printf '  %s\n' "${failed_paths[@]}"
        if ! _t9_sudo rm -rf -- "${failed_paths[@]}"; then  # nosec: registered paths only, listed to the user above
            printf 'Terminal9: could not remove the listed paths; run:\n  sudo rm -rf %s\n' \
                "${failed_paths[*]}" >&2
            return 1
        fi
    fi
    [[ ! -e $target && ! -L $target ]] || rm -f -- "$target" || return 1
    [[ ! -e $manifest && ! -L $manifest ]] || rm -f -- "$manifest" || return 1
    if [[ -n $owner_pkg ]] && dpkg-query -W "$owner_pkg" >/dev/null 2>&1; then
        printf 'Terminal9: purging owning package %s...\n' "$owner_pkg"
        if ! _t9_sudo apt-get purge -y "$owner_pkg"; then
            printf 'Terminal9: apt purge of %s failed; run: sudo apt purge %s\n' \
                "$owner_pkg" "$owner_pkg" >&2
        fi
    fi
    # Drop the pane's loaded/seen registry entries: `list plugins` should not
    # keep showing a deleted plugin, and a later reinstall must auto-load
    # again instead of being skipped by the directory watcher's seen-set.
    local -a keep=()
    for loaded_file in "${TERMINAL9_LOADED_PLUGINS[@]}"; do
        [[ $loaded_file == "$target" ]] || keep+=("$loaded_file")
    done
    TERMINAL9_LOADED_PLUGINS=("${keep[@]}")
    keep=()
    for loaded_file in "${_terminal9_plugin_seen_extra[@]-}"; do
        [[ $loaded_file == "$target" ]] || keep+=("$loaded_file")
    done
    _terminal9_plugin_seen_extra=("${keep[@]}")
    printf 'Deleted %s and its registered files/data. Current-shell definitions remain until this pane closes.\n' \
        "${target##*/}"
}

# Bash-side cleanup-manifest runner — same semantics as
# terminal9-plugin-maint's run_cleanup_manifest, run as the pane user on
# user-owned files. scope=upgrade keeps data/homefile (user state);
# scope=full removes everything registered (plugin is gone entirely).
_terminal9_run_cleanup_manifest() { # $1=manifest $2=scope
    local mfile=$1 mscope=$2
    [[ -f $mfile && ! -L $mfile ]] || return 0
    local pdir=${XDG_CONFIG_HOME:-$HOME/.config}/terminal9/plugins
    local data_root=${XDG_CONFIG_HOME:-$HOME/.config}/terminal9/plugin-data
    local xdg_data_root=${XDG_DATA_HOME:-$HOME/.local/share}/terminal9
    local header=0 line kind value extra f path
    while IFS= read -r line || [[ -n $line ]]; do
        if (( ! header )); then
            [[ $line == terminal9-plugin-cleanup-v1 ]] || return 0
            header=1; continue
        fi
        [[ -n $line && $line != \#* ]] || continue
        read -r kind value extra <<< "$line"
        [[ -n $value && -z $extra ]] || return 0
        case $kind in
            glob)
                [[ $value == *..* || $value == */* ]] && continue
                for f in "$pdir"/$value; do
                    [[ -e $f || -L $f ]] || continue
                    [[ -d $f && ! -L $f ]] || rm -f -- "$f"
                done ;;
            dir)
                [[ $value == *..* || $value == */* || $value == .* ]] && continue
                [[ -d $pdir/$value ]] && rm -rf -- "$pdir/$value" ;;
            data)
                [[ $mscope == full ]] || continue
                [[ $value == *..* || $value == */* || $value == .* ||
                   $value == *[!A-Za-z0-9._-]* ]] && continue
                rm -rf -- "$data_root/$value" "$xdg_data_root/$value" 2>/dev/null ;;
            homefile)
                [[ $mscope == full ]] || continue
                [[ $value == /* || $value == *..* || $value == .* ||
                   $value == *[!A-Za-z0-9._/-]* ]] && continue
                [[ -f $HOME/$value ]] && rm -f -- "$HOME/$value" ;;
            file)
                [[ $value == *..* || $value == */* || $value == .* ]] && continue
                [[ -f $pdir/$value ]] && rm -f -- "$pdir/$value" ;;
        esac
    done < "$mfile"
}

# Reconcile /usr/lib/terminal9-plugins payloads with the user plugin dir.
# Deb maintainer scripts handle install/remove at apt time; this pass makes
# the pane converge regardless — missing or changed payload files are
# installed, loaders renamed by a new package version (payload stale-loaders
# list) are cleaned via their manifest, and loaders+manifests whose owning
# payload is gone (deb removed) are wiped at full scope so `list plugins`
# and `delete plugins` stop showing the plugin. Manifests are only written
# by packaged installs, so manifest-less manual installs are never touched.
_terminal9_plugin_payload_stamp=
_terminal9_plugin_sync() {
    local payload_root=/usr/lib/terminal9-plugins
    local dir=${XDG_CONFIG_HOME:-$HOME/.config}/terminal9/plugins
    local stamp pkgdir line src dest mode lf pat base provided
    stamp=$(stat -c '%Y %n' "$payload_root" "$payload_root"/*/ \
            "$payload_root"/*/files.list "$payload_root"/*/stale-loaders 2>/dev/null)
    [[ $stamp == "${_terminal9_plugin_payload_stamp:-init}" ]] && return 0
    _terminal9_plugin_payload_stamp=$stamp
    [[ -d $payload_root ]] || return 0

    # Basenames every installed payload provides (loader or not).
    # Payloads installed by pre-metadata debs have no files.list — their
    # *.bash loaders still prove ownership, so count them too.
    local -A provided=()
    local pf
    for pkgdir in "$payload_root"/*/; do
        if [[ -f $pkgdir/files.list ]]; then
            while IFS='|' read -r src dest mode; do
                [[ -n $dest ]] && provided[${dest%/}]=1
            done < "$pkgdir/files.list"
        fi
        for pf in "$pkgdir"*.bash; do
            [[ -f $pf ]] && provided[${pf##*/}]=1
        done
    done

    [[ -d $dir ]] || mkdir -p -- "$dir" 2>/dev/null || return 0

    # Stale loaders named by any payload (old versioned names like
    # clientweb-2.15-terminal9.bash) — full cleanup, plugin superseded.
    for pkgdir in "$payload_root"/*/; do
        [[ -f $pkgdir/stale-loaders ]] || continue
        while IFS= read -r pat; do
            [[ -n $pat ]] || continue
            for lf in "$dir"/$pat "$dir"/$pat.manifest; do
                [[ -e $lf || -L $lf ]] || continue
                base=${lf%.manifest}; base=${base##*/}
                [[ -n ${provided[$base]-} ]] && continue
                if [[ $lf == *.manifest ]]; then
                    _terminal9_run_cleanup_manifest "$lf" full
                    rm -f -- "$lf"
                else
                    [[ -f $lf && ! -L $lf ]] || continue
                    _terminal9_run_cleanup_manifest "$lf.manifest" full
                    rm -f -- "$lf" "$lf.manifest"
                    printf 'Terminal9: removed superseded plugin loader: %s\n' "$base"
                fi
            done
        done < "$pkgdir/stale-loaders"
    done

    # Install/upgrade convention: clear all old plugin files before
    # laying down new ones. For each payload, run its manifests at
    # upgrade scope (file/dir/glob only — data/homefile entries are user
    # state and survive), so files the new version dropped or renamed
    # can't linger and shadow the new payload. Then install the
    # missing/differing entries.
    for pkgdir in "$payload_root"/*/; do
        for lf in "$pkgdir"*.manifest; do
            [[ -f $lf && ! -L $lf ]] || continue
            _terminal9_run_cleanup_manifest "$lf" upgrade
        done
    done
    for pkgdir in "$payload_root"/*/; do
        [[ -f $pkgdir/files.list ]] || continue
        while IFS='|' read -r src dest mode; do
            [[ -n $src ]] || continue
            if [[ $src == */ ]]; then
                [[ -d $pkgdir/${src%/} && ! -d $dir/${dest%/} ]] || continue
                local s=${src%/} leaf parent
                leaf=${s##*/}
                [[ $s == */* ]] && parent=${s%/*} || parent=.
                (cd "$pkgdir/$parent" && tar -cf - "$leaf") \
                    | (cd "$dir" && tar -xf - --no-same-owner) 2>/dev/null
            elif [[ -f $pkgdir/$src && -r $pkgdir/$src ]]; then
                # NB: install(1) unlinks the dest before opening the src —
                # the -r guard above keeps an unreadable payload file from
                # deleting the user's existing copy.
                if [[ ! -f $dir/$dest ]] || ! cmp -s -- "$pkgdir/$src" "$dir/$dest"; then
                    install -m "${mode:-600}" -- "$pkgdir/$src" "$dir/$dest" 2>/dev/null
                fi
            fi
        done < "$pkgdir/files.list"
        # Seeds: install only when absent.
        [[ -f $pkgdir/seeds.list ]] || continue
        while IFS='|' read -r src dest mode; do
            [[ -n $src && -f $pkgdir/$src && -r $pkgdir/$src ]] || continue
            [[ -e $HOME/$dest ]] && continue
            install -D -m "${mode:-600}" -- "$pkgdir/$src" "$HOME/$dest" 2>/dev/null
        done < "$pkgdir/seeds.list"
    done

    # Loaders/manifests no payload provides → owning deb is gone.
    for lf in "$dir"/*.bash; do
        [[ -f $lf && ! -L $lf ]] || continue
        base=${lf##*/}
        [[ -n ${provided[$base]-} ]] && continue
        [[ -f $lf.manifest ]] || continue   # manual installs have no manifest
        _terminal9_run_cleanup_manifest "$lf.manifest" full
        rm -f -- "$lf" "$lf.manifest"
        printf 'Terminal9: removed plugin files for uninstalled package: %s\n' "$base"
    done
    for lf in "$dir"/*.bash.manifest; do
        [[ -f $lf && ! -L $lf ]] || continue
        base=${lf%.manifest}; base=${base##*/}
        [[ -e $dir/$base || -n ${provided[$base]-} ]] && continue
        _terminal9_run_cleanup_manifest "$lf" full
        rm -f -- "$lf"
    done
}

# Plugins installed after this pane started (apt packages, or `plugin` run
# in another pane) do not appear until the plugins directory is rescanned.
# The loader only runs at pane start, so watch the directory's mtime from
# PROMPT_COMMAND and source newly appeared loaders automatically. The
# framework file itself is watched the same way, so upgrades to plugin,
# delete, reload, and this watcher reach open panes too.
_terminal9_plugin_seen_extra=()
_terminal9_plugin_dir_stamp=
_terminal9_plugin_self_stamp=$(stat -c %Y "${BASH_SOURCE[0]}" 2>/dev/null || echo missing)
_terminal9_plugin_refresh() {
    local dir=${XDG_CONFIG_HOME:-$HOME/.config}/terminal9/plugins
    local stamp file loaded_file seen self self_stamp
    _terminal9_plugin_sync
    self=${BASH_SOURCE[0]}
    self_stamp=$(stat -c %Y "$self" 2>/dev/null || echo missing)
    if [[ $self_stamp != "${_terminal9_plugin_self_stamp:-init}" ]]; then
        _terminal9_plugin_self_stamp=$self_stamp
        if [[ -r $self ]]; then
            source "$self"
            printf 'Terminal9: plugin framework updated: %s\n' "${self##*/}"
            return 0
        fi
    fi
    [[ -d $dir && ! -L $dir ]] || return 0
    stamp=$(stat -c %Y "$dir" 2>/dev/null) || return 0
    [[ $stamp == "$_terminal9_plugin_dir_stamp" ]] && return 0
    _terminal9_plugin_dir_stamp=$stamp
    for file in "$dir"/*.bash; do
        [[ -f $file && -r $file && ! -L $file ]] || continue
        seen=0
        for loaded_file in "${TERMINAL9_LOADED_PLUGINS[@]}" \
                           "${_terminal9_plugin_seen_extra[@]}"; do
            [[ $loaded_file == "$file" ]] && { seen=1; break; }
        done
        (( seen )) && continue
        _terminal9_plugin_seen_extra+=("$file")
        if source "$file"; then
            TERMINAL9_LOADED_PLUGINS+=("$file")
            printf 'Terminal9: loaded plugin: %s\n' "${file##*/}"
        else
            printf 'Terminal9: plugin failed to load: %s\n' "$file" >&2
        fi
    done
}
_terminal9_plugin_refresh

# Re-sourcing this file (framework self-update) must not stack duplicate
# PROMPT_COMMAND hooks.
_terminal9_plugin_hook_present() {
    local cmd
    if declare -p PROMPT_COMMAND 2>/dev/null | grep -q '^declare \-a'; then
        for cmd in "${PROMPT_COMMAND[@]}"; do
            [[ $cmd == _terminal9_plugin_refresh ]] && return 0
        done
        return 1
    fi
    [[ $PROMPT_COMMAND == *_terminal9_plugin_refresh* ]]
}
if ! _terminal9_plugin_hook_present; then
    if declare -p PROMPT_COMMAND 2>/dev/null | grep -q '^declare \-a'; then
        PROMPT_COMMAND+=(_terminal9_plugin_refresh)
    else
        PROMPT_COMMAND="_terminal9_plugin_refresh${PROMPT_COMMAND:+;$PROMPT_COMMAND}"
    fi
fi

reload() {
    if [[ $# != 1 || $1 != plugins ]]; then
        printf 'Usage: reload plugins\n' >&2
        return 2
    fi
    # Re-source the framework first so upgraded plugin/delete/reload
    # definitions reach this pane without opening a new one.
    source "${BASH_SOURCE[0]}" 2>/dev/null
    _terminal9_plugin_dir_stamp=
    _terminal9_plugin_refresh
}
