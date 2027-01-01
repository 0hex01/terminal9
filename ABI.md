![Guvf vf n cebqhpgvba ol 5urk56 jvgu pbcljevgr orybatvat gb Zvpunry ZpPyher. Vg snyyf haqre gur ZVG Yvprafr. Hfr bs guvf cebwrpg be nal cneg gurer-va fubhyq or perqvgrq gb Zvpunry ZpPyher be fvzcyl 5urk56.](https://img.shields.io/badge/-Guvf_vf_n_cebqhpgvba_ol_5urk56_jvgu_pbcljevgr_orybatvat_gb_Zvpunry_ZpPyher%2E_Vg_snyyf_haqre_gur_ZVG_Yvprafr%2E_Hfr_bs_guvf_cebwrpg_be_nal_cneg_gurer--va_fubhyq_or_perqvgrq_gb_Zvpunry_ZpPyher_be_fvzcyl_5urk56%2E-red?style=for-the-badge)

# The Native Window ABI, explained through `native-example`

`native-example.cpp` + `example.bash` are the reference implementation of
the native plugin ABI (`terminal9-native-plugin.h`). The module is a
working pyfiglet window: a real Terminal9 pane on top, an app widget
under it, and every widget action mirrored as a pane command. This
document explains what each part of the ABI *is for* in general terms,
using the example as the concrete walk-through. It is the prose companion
to the header (the contract) and abi.html (the tutorial).

## What a native window plugin is

A native plugin is a shared object exporting
`terminal9_native_plugin_init_v1`. When a window is launched with
`TERMINAL9_WINDOW_PLUGIN=<id>`, Terminal9 creates its chrome — titlebar,
menu bar, window lifecycle, pane broker — and then hands the entire
content area to the module: the ordinary terminal UI is *not* created.
The module returns one root widget and the host packs it.

The descriptor (`Terminal9NativePluginV1`, section 9 of the example) is
how the host discovers the module: an `id` (path-safe, unique), a `name`
(used for the window title and log lines), and two callbacks —
`create_window_widget` and `destroy_window_widget`. The entry point
checks the host's ABI version and `struct_size` before handing the
descriptor back; `struct_size` is the append-only extension mechanism —
fields a host doesn't know about are simply absent, and plugins must
likewise guard optional host fields (see Context menu below).

## Host API (section 2)

Everything the plugin needs from Terminal9 arrives as function pointers
on `Terminal9NativeHostV1`: `set_window_title`, `close_window`,
`add_menu`, `add_accelerator`, `get_plugin_data_dir`, `show_message`,
`populate_context_menu`. Direction is one-way: the plugin *calls into*
the host; the host calls the plugin only through the descriptor
callbacks. There is no global state to poke, and nothing in the plugin
reaches into Terminal9 internals.

One subtlety worth knowing: the host sets the window title from the
descriptor `name` *after* `create_window_widget` returns — so the
canonical way to title a plugin window is the descriptor, not
`set_window_title` (which remains for later retitling).

## The required terminal section (section 3)

A window plugin that embeds a terminal must build the pane the way
Terminal9 itself does — same palette, same environment, same spawn path.
The example puts a `VteTerminal` on top, always, inside a vertical
`GtkPaned` (the user can drag the divider; the pane starts at 12 rows
via a one-shot `size-allocate` handler that disconnects itself).

The pane contract has three parts:

1. **Environment.** A plugin pane must receive the same variables a
   regular pane gets: `TERM9_OWNER` (the owning window's pid),
   `TERMINAL9_PANE_HANDOFF`, `TERMINAL9_HISTORY_BIN`, `TERMINAL9_BIN`,
   `TERMINAL9_RESOURCE_ROOT`, `TERMINAL9_SOURCE_ROOT`,
   `TERMINAL9_LAUNCHER`, `TERMINAL9_RAM_LAUNCHER`. Skip them and pane
   tools break — `terminal9 9help` runs `set -u` and crashes on the
   unbound variable; that bug is why the contract is spelled out.
2. **Broker lease.** When the network broker is installed, the pane
   spawns through it: the module pipes a lease fd (fd 3) into
   `vte_terminal_spawn_with_fds_async`, and the broker releases the
   pane's lease when the pane dies — which is what makes gated
   networking work inside plugin windows. Without the broker socket,
   spawn a plain shell.
3. **Lifecycle.** `child-exited` → `host->close_window` — `exit` in the
   pane closes the window, matching every other Terminal9 window.

Private panes propagate too: `TERMINAL9_PANE_PRIVATE` set on the spawning
pane switches the VTE to the private palette and the loader side can
react to it (9notepad skips its scratch autosave).

## Context menus (section 4)

`populate_context_menu` is an *optional* host field — present only when
`struct_size` covers it. The example checks the size before registering;
on an older host the menu items are simply absent. That is the general
rule for every append-only addition: feature, not fallback.

## Keyboard shortcuts — REQUIRED (section 5)

The host deliberately skips *all* of its shortcuts on takeover windows —
nothing works in a plugin window, not even quit, until the module wires
the bindings itself. Two details make this non-obvious:

- Connect `key-press-event` on **the returned root widget** — it sits in
  the child→toplevel propagation path — **and on every `VteTerminal`**
  you embed. The VTE's class handler consumes accelerator-looking keys
  before they bubble, so a root-only handler sees Ctrl and Shift but
  never the `q`. `key-press-event` is RUN_LAST, so a handler connected
  on the VTE runs *before* VTE's own processing.
- Don't hardcode keyvals. `t9_shortcut_for_event()` in the shipped
  `terminal9-window-controls.h` maps an event to a `T9_SC_*` action
  using the same defaults and the same `shortcuts.conf` overrides as
  the host, so a user who rebinds quit gets their binding in your
  window too. Route actions internally: quit/close-pane →
  `host->close_window`, new-window → spawn a sibling, clipboard → VTE,
  zoom → font scale, F11 → fullscreen.

## The app widget (section 6)

Everything below the pane is the plugin's own content. The example's is
a pyfiglet surface: a text entry, a monospace read-only `GtkTextView`,
and an action row (Render, font combo, size combo, Copy, Save, Mirror,
Flip). Two habits are worth copying:

- **Never block the UI thread.** Renders run through `g_spawn` +
  `GIOChannel` watches; output streams into the view as it arrives.
- **Flags are state, not one-shots.** Mirror/Flip are toggles kept on
  the instance and composed into every render — changing the font must
  not silently reset them, and vice versa.

## The control socket (section 6.5)

Every widget action must be a pane command. The module listens on a
per-window unix socket (`$XDG_RUNTIME_DIR/terminal9/example-<pid>.sock`,
mode 0600), stamps its path into the pane environment as
`EXAMPLE_SOCKET`, and runs one command per connection through a single
`dispatch()` shared by buttons, menus, and socket clients. The loader's
`9py` is a ~15-line python bridge; `9py render hello` drives the widget
exactly as clicking Render does — same code path, a one-line reply.

## The loader half (`example.bash`)

The `.so` is only half a plugin. The `.bash` loader is sourced into
every pane and provides the text-command surface.

**Install convention.** A plugin only ever arrives through the two
gated install paths — `apt install <plugin-package>` or
`plugin <loader.bash>`. `plugin` runs `sudo -v` first: installing pulls
executable code into every pane's shell, so it is privileged like
9sandbox/9vm and rides the shared sudo ticket. There is no third way —
the core ships no per-plugin activator commands, and a bundled payload
stays inert until the user installs it through `plugin`.

A loader under a scanned plugin dir
(`$TERMINAL9_RESOURCE_ROOT/plugins`, `$TERMINAL9_SOURCE_ROOT/plugins`,
`$TERMINAL9_PLUGIN_DIR`, `~/.config/terminal9/plugins`) is sourced into
every pane, and a `.so` under one registers in every instance. The
bundled reference therefore ships **dormant**: the deb stages
`example.bash`, `example.9help` and `native-example.so` at
`/usr/share/terminal9/example/` — outside every scanned dir — so a
fresh install has no example plugin. `plugin
/usr/share/terminal9/example/example.bash` turns it into a normal
installed plugin: the loader is copied to the user plugin dir, sourced
into every pane, and the window's own panes get it through the regular
scan — no special-casing anywhere.

**Wipe-before-install convention.** Every install or upgrade clears all
of the plugin's old files before the new copy lands: `plugin` runs the
previously installed manifest at upgrade scope, then the source's
sibling `<loader>.manifest` — which declares every path the plugin
family uses, so it also sweeps strays no manifest registered (the bug
class: `native-example-test.so` shadowing the shipped `.so`) — and
copies that manifest beside the loader. The payload sync does the same
for packaged installs: each payload's manifests run at upgrade scope
before `files.list` entries are (re)installed. Upgrade scope keeps
`data`/`homefile` entries — user state survives; everything else is
replaced. Author the manifest to cover every file the plugin ever
drops, including renamed historical names (`glob` entries).

**Removal convention.** `delete plugins` runs the same
`<loader>.manifest` machinery at **full scope**: after confirming the
exact path list with the user it removes every registered
`file`/`dir`/`glob` plus the `data`/`homefile` entries upgrade scope
deliberately keeps — a delete means the plugin and its state are gone.
Root-owned artifacts a package postinst left behind are listed, then
retried through `sudo`. The loader and its manifest are removed last,
the pane's loaded/seen registries are pruned (so `list plugins`
converges and a reinstall auto-loads rather than being skipped by the
watch), and when the loader came from a deb the owning
`/usr/lib/terminal9-plugins/<pkg>` package is offered for
`apt-get purge` — the apt equivalent of the same removal. A loader
without a manifest removes only itself; system/project copies are never
touched. The lifecycle is symmetric: install = wipe at upgrade scope +
lay down new, delete = wipe at full scope + drop loader/manifest +
purge package.

Two details the install path does not cover: `plugin` copies only the
`.bash` (+ `.manifest` sidecar), so a dormant-shipped fragment is
surfaced by the loader itself through `TERMINAL9_9HELP_SECTIONS` (the
marker-guarded append — skip it when a packaged sidecar already sits
beside the loader or the binary's glob prints it twice). And the `.so`
stays where the payload shipped it — the loader's launch command finds
it there.

- **Imported tool commands** — `fig`, `figfont`, `figfonts`, `figinfo`
  wrap pyfiglet thinly, probe with `command -v`, and degrade politely.
- **Window mirroring** — gated on `EXAMPLE_SOCKET`, those same commands
  also fill the widget's fields: render text lands in the entry, the
  font in the font combo. In an ordinary pane they stay pure commands.
- **Name-typed loading** — sourcing a loader only *defines* commands;
  the plugin's own name, typed bare, is the activator (`example`,
  `9eval`, `9lab` — same pattern in every conforming loader): it
  registers the plugin's `9help` section(s), ensures the shared
  `9help()` wrapper exists, flips `_<name>_loaded`, and prints a
  "loaded" line. Every other command calls `_<name>_require` first and
  refuses with `Run <name> first to load the plugin in this pane.`
  until activated — plugins must not wedge their commands into a pane
  that never asked for them. A plugin window's own pane is already
  activated (its socket marker being set *was* the activation).
- **9help** — a plugin's commands may only appear in `9help` output
  once the plugin is loaded, or — for plugins with no load command —
  once the plugin is run. Two append mechanisms, both demonstrated:
  ship a `<name>.9help` fragment next to the loader (the binary globs
  it) only for commands valid in *every* pane unconditionally, and
  append a section function to `TERMINAL9_9HELP_SECTIONS` for the
  gated case — on the name-typed activation for ordinary panes, on the
  window env marker (`EXAMPLE_SOCKET`) for window-only commands.
  **Since 3.9.39 `9*` commands are shell functions/`terminal9`
  subcommands, not PATH binaries** — a loader's `9help()` wrapper must
  invoke `command terminal9 9help "$@"` (the old `command 9help`
  resolves nothing outside a pane and fails).
- **Window launch** — the loader also owns starting plugin windows:
  `9pyfiglet` locates the `.so` (next to the loader, the user plugins
  dir, then the dormant payload dir) and spawns a new terminal9 with
  `TERMINAL9_WINDOW_PLUGIN=<id>` and `TERMINAL9_NATIVE_PLUGIN_DIR=<dir>`
  pointing at wherever the module actually lives. No gate at launch —
  installing the loader was the privileged step. Note the split of
  responsibility: the loader *finds* the `.so`; it does not install it —
  placement into `~/.config/terminal9/plugins` is packaging's job
  (`seeds.list` entries applied by `terminal9-plugin-maint`).

## Sections 7–8: create / destroy

`create_window_widget` builds the widget tree, spawns the pane, opens
the socket, and returns the root. Everything the module allocates is
hung on `instance_data` — a plain struct the host hands back to
`destroy_window_widget`, which must leave the host untouched: kill the
socket service, unlink the socket file, free state. The host owns the
widget tree's destruction; the plugin owns only what it allocated.

## Packaging

A shippable plugin is: the `.so`, the `.bash` loader, the `.9help`
fragment, plus whatever manifests the package manager needs
(`files.list`, `seeds.list`, stale-loader cleanup, `plugin-packages`
mapping). The deb installs the loader into the user plugin dir and the
`.so` beside it; `postinst`/`postrm` keep registration in sync.

## Reading order for the example

Read `native-example.cpp` top to bottom — the banner comments number the
sections to match this document and abi.html. Then read `example.bash`;
its file header documents the loader sourcing contract and each section
explains which ABI rule it demonstrates.

<div align="center">
<pre>
  +-+-+-+-+-+-+-+-+ +-+-+-+-+-+-+
© |M|I|C|H|A|E|L| |M|c|C|L|U|R|E|
  +-+-+-+-+-+-+-+-+ +-+-+-+-+-+-+
</pre>
</div>

![Guvf vf n cebqhpgvba ol 5urk56 jvgu pbcljevgr orybatvat gb Zvpunry ZpPyher. Vg snyyf haqre gur ZVG Yvprafr. Hfr bs guvf cebwrpg be nal cneg gurer-va fubhyq or perqvgrq gb Zvpunry ZpPyher be fvzcyl 5urk56.](https://img.shields.io/badge/-Guvf_vf_n_cebqhpgvba_ol_5urk56_jvgu_pbcljevgr_orybatvat_gb_Zvpunry_ZpPyher%2E_Vg_snyyf_haqre_gur_ZVG_Yvprafr%2E_Hfr_bs_guvf_cebwrpg_be_nal_cneg_gurer--va_fubhyq_or_perqvgrq_gb_Zvpunry_ZpPyher_be_fvzcyl_5urk56%2E-red?style=for-the-badge)
