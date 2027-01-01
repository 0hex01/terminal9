![Guvf vf n cebqhpgvba ol 5urk56 jvgu pbcljevgr orybatvat gb Zvpunry ZpPyher. Vg snyyf haqre gur ZVG Yvprafr. Hfr bs guvf cebwrpg be nal cneg gurer-va fubhyq or perqvgrq gb Zvpunry ZpPyher be fvzcyl 5urk56.](https://img.shields.io/badge/-Guvf_vf_n_cebqhpgvba_ol_5urk56_jvgu_pbcljevgr_orybatvat_gb_Zvpunry_ZpPyher%2E_Vg_snyyf_haqre_gur_ZVG_Yvprafr%2E_Hfr_bs_guvf_cebwrpg_be_nal_cneg_gurer--va_fubhyq_or_perqvgrq_gb_Zvpunry_ZpPyher_be_fvzcyl_5urk56%2E-red?style=for-the-badge)

# Terminal9 Bash Plugins

Step-by-step authoring guide for both plugin types:
https://terminal9.neocities.org/abi.html

Terminal9 sources regular `*.bash` files in these locations for interactive
Bash panes, in this order:

1. `$TERMINAL9_RESOURCE_ROOT/plugins` (bundled/system plugins)
2. `$TERMINAL9_SOURCE_ROOT/plugins` (build-tree plugins)
3. `$TERMINAL9_PLUGIN_DIR` (an optional extra plugin directory)
4. `${XDG_CONFIG_HOME:-$HOME/.config}/terminal9/plugins` (user plugins)

Files load alphabetically within each directory. If two directories contain
the same filename, the later directory's copy replaces the earlier one;
different filenames all load. A plugin is a Bash script; for example:

```bash
terminal9_hello() {
    printf 'Hello from a Terminal9 plugin.\n'
}
```

The bundled `example.bash` ships dormant — it is staged at
`/usr/share/terminal9/example/`, not installed. To try it:
`plugin /usr/share/terminal9/example/example.bash`, then type `example`
in the pane to load it (see "loaded vs sourced" below), then
`terminal9_hello` or `fig`.

From a Terminal9 Bash pane, install a plugin in one command:

```sh
plugin /path/to/my-plugin.bash
```

This copies the file into the user plugin directory and sources it in the
current pane; the copy is sourced automatically in later panes. Sourcing
only *defines* a plugin's commands — by convention (see `ABI.md`) the
plugin loads when its own name is typed bare in the pane (`example`,
`9eval`, `9lab`): that registers its `9help` sections and flips its
loaded flag, and other commands refuse with "Run `<name>` first" until
then. When the file
matches a loader shipped by a plugin package (registered in
`/usr/share/terminal9/plugin-packages`), `plugin` also installs that apt
package automatically so `apt upgrade` keeps the plugin current — a failed
apt install still falls back to the plain file copy. `list plugins`
shows plugins loaded in the current pane. `adopt plugins` converts plugins
installed by file on older releases into apt-managed packages.
`delete plugins` presents
persistent user plugins for selection and confirmation, printing the exact
paths first. It runs the selected launcher's `<launcher>.manifest` at full
scope — `file`/`dir`/`glob`/`homefile`/`data` entries all go, including the
user state that install/upgrade scope preserves — then removes the launcher
and manifest themselves. A launcher without a manifest removes only itself.
When the launcher came from a deb, the owning apt package is offered for
purge as well. Manifests use the `terminal9-plugin-cleanup-v1` format with
safe, relative `file`/`dir` entries and plugin IDs for `data` entries —
the same manifest install/upgrade uses, just at the wider scope (see
`ABI.md`, "Wipe-before-install convention" / "Removal convention").
Project or system copies are not removed. Definitions already loaded in the
current pane remain until that pane closes; native modules unload when
Terminal9 restarts.

The plugin's installer must write its cleanup manifest next to the installed
launcher. `plugin` copies the `.bash` and, when the source ships a sibling
`<loader>.manifest`, that manifest too — and before installing it runs both
the previously installed manifest and the new one at upgrade scope, so every
file the plugin ever dropped is cleared before the new copy lands (user
`data`/`homefile` entries survive). A manifest should name every file the
plugin uses, including renamed historical names via `glob` — that is what
sweeps strays like `native-example-test.so` that no manifest registered.
For example, `my-plugin.bash.manifest`:

```text
terminal9-plugin-cleanup-v1
file my-plugin.so
dir my-plugin-resources
data org.example.myplugin
```

`file` and `dir` name direct children of the user plugin directory; `glob`
matches names inside it (files only); `data` names a direct child of
`terminal9/plugin-data` (and the same ID under `~/.local/share/terminal9`);
`homefile` names a file relative to `$HOME` for out-of-root seeds (files
only, never dirs). Paths, `.` and `..` are rejected. Declare only resources
exclusively owned by this plugin.
Deletion shows the registered paths before confirmation, including saved
data. Symlinks inside a registered bundle are unlinked without following their
targets. Source checkouts, external caches, and downloads are outside this
manifest format and are retained.

Plugins are trusted shell code and run with the same permissions and isolation
as the pane. Do not install plugins you do not trust. Plugins are not loaded
inside the separate `9vm` guest.

## Native GTK Plugins

Terminal9 supports a second plugin type: an in-process GTK shared module
(`*.so`) implementing the ABI in `terminal9-native-plugin.h`. Modules are
loaded at startup from the same system, build-tree, optional, and user plugin
directories as Bash plugins. Set `TERMINAL9_WINDOW_PLUGIN=<id>` to let that
module take over the entire Terminal9 window. The ordinary terminal UI is not
created in takeover mode.

The host API provides window title/close helpers, integrated top-level menus
and menu accelerators, a safe per-plugin configuration directory, and an
information dialog. Native modules can use their own widget tree as the
window's complete application area while Terminal9 retains the native
titlebar, window controls, and host menus. The example module demonstrates
full-window takeover. Build it with
`make native-example-plugin`, then launch with
`TERMINAL9_NATIVE_PLUGIN_DIR` pointing at the directory containing the `.so`
and `TERMINAL9_WINDOW_PLUGIN=example.native` — or, installed, run the
loader's own `9pyfiglet` after loading the plugin with `example`.

Terminal9 skips all of its own shortcuts on takeover windows: the window's
environment carries `TERMINAL9_WINDOW_PLUGIN`, and the host key handler
returns early for it. A module that wants the familiar bindings connects
`key-press-event` on the widget it returns from `create_window_widget`, and
also on any embedded `VteTerminal` — GDK propagates keys from the focused
child up toward the toplevel, and VTE's class handler consumes
accelerator-looking keys before they bubble, so a handler connected on the
VTE itself must intercept them first (`key-press-event` is `RUN_LAST`:
instance handlers run before the class default). Dispatch through
`t9_shortcut_for_event()` from `terminal9-window-controls.h`, which mirrors
the host action table and reads `~/.config/terminal9/shortcuts.conf`, so
rebinds made in Preferences → Shortcuts apply to plugin windows too. Route
the returned action inside the module — `host->close_window()` for
quit/close, clipboard and zoom calls on the focused child, GTK window-state
calls for fullscreen/rollup — and return `TRUE` for handled keys.
Menu accelerators registered via `add_accelerator` keep working
independently of these widget-level keys.

Native modules execute inside the Terminal9 process, with its full permissions.
They can access process memory and can crash the host. Install only code you
trust. The ABI version and descriptor size are checked before a module is used;
incompatible modules are skipped. Restart Terminal9 after adding, replacing, or
removing a native module.

## Kodachi VM

The separate `9vm-kodachi` 1.3 bundle targets Terminal9 `3.1` and later.
Install `9vm-kodachi.bash` with `plugin` from the complete built bundle.
Its ABI v1 module displays the agreement. The runner requests the serial
console with `9vm-kodachi` or the XFCE desktop with `9vm-kodachi gui`.
Keep the installed runner and original ISO available for `9vmopen`.

## ClientWeb

ClientWeb 2.11 is maintained in its own repository:
https://github.com/0hex01/clientweb_terminal9_plugin-2.11

Install its versioned Bash launcher from a Terminal9 pane:

```sh
plugin "/path/to/clientweb-2.11-terminal9.bash"
```

The 2.11 launcher uses the CEF native plugin ID `clientweb-2.11` and removes the
obsolete user-installed ClientWeb launcher and module as part of installation.
Terminal9 no longer bundles the old WebKit ClientWeb launcher.

<div align="center">
<pre>
  +-+-+-+-+-+-+-+-+ +-+-+-+-+-+-+
© |M|I|C|H|A|E|L| |M|c|C|L|U|R|E|
  +-+-+-+-+-+-+-+-+ +-+-+-+-+-+-+
</pre>
</div>

![Guvf vf n cebqhpgvba ol 5urk56 jvgu pbcljevgr orybatvat gb Zvpunry ZpPyher. Vg snyyf haqre gur ZVG Yvprafr. Hfr bs guvf cebwrpg be nal cneg gurer-va fubhyq or perqvgrq gb Zvpunry ZpPyher be fvzcyl 5urk56.](https://img.shields.io/badge/-Guvf_vf_n_cebqhpgvba_ol_5urk56_jvgu_pbcljevgr_orybatvat_gb_Zvpunry_ZpPyher%2E_Vg_snyyf_haqre_gur_ZVG_Yvprafr%2E_Hfr_bs_guvf_cebwrpg_be_nal_cneg_gurer--va_fubhyq_or_perqvgrq_gb_Zvpunry_ZpPyher_be_fvzcyl_5urk56%2E-red?style=for-the-badge)
