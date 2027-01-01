#ifndef TERMINAL9_NATIVE_PLUGIN_H
#define TERMINAL9_NATIVE_PLUGIN_H

#include <gtk/gtk.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

#define TERMINAL9_NATIVE_PLUGIN_ABI_VERSION 1u
#define TERMINAL9_NATIVE_PLUGIN_ENTRY "terminal9_native_plugin_init_v1"

/* ---- Pane security posture (declared via the window's exec environ) ----
 *
 * A plugin window holds the write end of its pane's network lease, and
 * Terminal9's broker reads that writer's exec environ when the pane
 * registers. A plugin therefore chooses its pane's network posture by
 * exporting markers before its window runs (launcher export or setenv):
 *
 *   TERMINAL9_PANE_GATE=on    open the pane with per-connection network
 *                             approval enabled
 *   TERMINAL9_PANE_GATE=off   open ungated (plugin panes are gated like
 *                             regular panes unless declared otherwise)
 *   TERMINAL9_PANE_PRIVATE=1  private pane: ungated, absent from the
 *                             broker log, `posture` reports "private"
 *
 * Inheritance: the marker flows window env -> pane env -> windows spawned
 * inside, so panes and windows opened in a private pane stay private.
 * Loaders may also propagate a host pane's `9private` state by exporting
 * TERMINAL9_PANE_PRIVATE=1 when `9private status` answers on.
 * `terminal9-networkctl posture` reports enabled|disabled|private.
 * The embedded pane should honor the flag app-side too (no scrollback,
 * private label) — putty-terminal9.c has a reference implementation.
 *
 * The embedded pane is a full terminal9 terminal: every 9* command must
 * work in it, so spawn it with the same env the host stamps on regular
 * panes — TERM9_OWNER, TERMINAL9_PANE_HANDOFF, TERMINAL9_BIN,
 * TERMINAL9_HISTORY_BIN, TERMINAL9_RESOURCE_ROOT (/usr/share/terminal9
 * when installed), TERMINAL9_SOURCE_ROOT (the host leaves this unset for
 * installed launches — export it anyway, even empty: set -u scripts like
 * 9help expand it unguarded and die on an unbound variable),
 * TERMINAL9_LAUNCHER / TERMINAL9_RAM_LAUNCHER (the resolved launcher
 * paths) and TERMINAL9_NATIVE_PLUGIN_SUPPORTED. TERMINAL9_PANE_SOCKET is
 * the exception: it belongs to the spawning pane and arrives through
 * environment inheritance — that is how 9private, 9save and friends
 * reach the host. plugins/native-example.cpp has the reference spawn.
 */

/* ---- Loader activation convention ----
 *
 * A plugin only ever arrives through the two gated install paths —
 * `apt install <plugin-package>` or `plugin <loader.bash>` (which runs
 * `sudo -v` first: installing pulls executable code into every pane's
 * shell, same class as 9sandbox/9vm). There is no third way: a bundled
 * payload that ships dormant stays inert until the user installs it
 * through `plugin`.
 *
 * Installed is not loaded: sourcing a loader only DEFINES commands.
 * The plugin's own name, typed bare in a pane, is the activator — it
 * registers the plugin's TERMINAL9_9HELP_SECTIONS entries (which is
 * what appends its commands to `9help`), ensures the shared 9help()
 * wrapper exists, and flips _<name>_loaded. Other commands refuse with
 * "Run <name> first to load the plugin in this pane." until then.
 * Plugins without a load command append their help section when the
 * plugin is run instead. A plugin window's own pane counts as loaded —
 * its socket marker being exported was the activation.
 *
 * /usr/share/terminal9/example/ is the reference dormant payload: the
 * terminal9 deb stages the loader, the .9help fragment AND the .so
 * there — outside every scanned dir — so a fresh install has no
 * example plugin at all. `plugin /usr/share/terminal9/example/
 * example.bash` turns it into a normal installed plugin (loader copied
 * to ~/.config/terminal9/plugins, sourced into every pane). Window
 * launch stays the loader's own command (9pyfiglet): it locates the
 * .so and spawns `terminal9` with TERMINAL9_WINDOW_PLUGIN=<id> plus
 * TERMINAL9_NATIVE_PLUGIN_DIR=<dir> pointing at wherever the .so
 * lives — no gate needed at that point, installation was the
 * privileged step.
 *
 * Wipe-before-install: `plugin` and the payload sync clear ALL of a
 * plugin's old files before the new copy lands — the previous manifest
 * runs at upgrade scope, then the source's sibling <loader>.manifest
 * (it declares every path the family uses, so it also sweeps strays no
 * manifest ever registered — a stale .so shadowing the new build is
 * the bug this prevents). Manifests should glob every filename the
 * plugin has ever dropped; user data (data/homefile entries) survives.
 *
 * Removal: `delete plugins` runs the same manifest at full scope —
 * file/dir/glob AND data/homefile — after the user confirms the
 * printed path list, then removes loader + manifest and offers to
 * purge the owning apt package. Install wipes at upgrade scope;
 * delete wipes at full scope. Same manifest, two scopes.
 *
 * Child-process hygiene: a module inherits the terminal9 process's
 * working directory — whatever directory the pane that launched the
 * window sat in. Helpers that resolve modules relative to cwd
 * (`python -m`, `node`, ...) break on stray files there (a user
 * ~/pkg_resources.py shadowed stdlib and killed every pyfiglet
 * render). Pass a controlled working_directory to
 * g_spawn_async_with_pipes — host->get_plugin_data_dir(id) is a clean
 * per-plugin choice — and capture stderr so helper failures surface
 * instead of silently blanking output.
 */

/* ---- Keyboard shortcuts in plugin windows — REQUIRED ----
 *
 * Terminal9 deliberately skips ALL of its own shortcuts on takeover
 * windows (the window's exec environ carries TERMINAL9_WINDOW_PLUGIN, and
 * the host's on_key_press returns FALSE early for it). Nothing works —
 * not even quit — until the module wires the bindings itself.
 *
 * Where the machinery lives: ship terminal9-window-controls.h next to the
 * module (plugins/ carries a copy). Its t9_shortcut_for_event() maps an
 * event to the host's rebindable action table (T9_SC_*) and reads
 * ~/.config/terminal9/shortcuts.conf, so rebinds made in Preferences ->
 * Shortcuts apply to plugin windows too. plugins/native-example.cpp
 * section 5 is the reference implementation.
 *
 * How it is done:
 *   1. Connect "key-press-event" on the plugin's own ROOT widget — the
 *      widget returned by create_window_widget — not on `window`. GDK
 *      propagates key events focus -> ancestors -> toplevel, so a handler
 *      on the root widget sees every key after focused children decline
 *      it and before the host window does. (Clientweb connects on
 *      `owner->root` for embedded takeovers for the same reason.)
 *   2. Also connect on every embedded VteTerminal: VTE's class handler
 *      consumes accelerator-looking keys (Ctrl+Shift+Q/W/C/V, F11) and
 *      returns TRUE before they can bubble up. key-press-event is
 *      G_SIGNAL_RUN_LAST, so a handler connected on the VTE runs before
 *      its class default and can claim the key first.
 *   3. Route the returned action inside the plugin: quit-window /
 *      close-pane -> host->close_window(window); copy/paste/zoom -> the
 *      focused child (a VTE accepts the same calls the pane would);
 *      fullscreen/rollup -> gtk_window state; new-window/new-tab -> spawn
 *      another `terminal9` (or emit to the plugin's own tab container).
 *      Return TRUE for handled keys so they never reach the host chrome.
 *
 * Because the host chrome keeps its menus, menu accelerators registered
 * via add_accelerator() still work alongside these widget-level keys.
 */

/* Populate a context menu on secondary click in a takeover window. The
 * host passes a fresh empty GtkMenu and the pointer position in window
 * coordinates; append GtkMenuItems and return TRUE for the host to pop the
 * menu up at the pointer. Return FALSE to decline (the event then
 * propagates to the module's own handlers). */
typedef gboolean (*Terminal9NativeContextMenuPopulateV1)(
    GtkWidget *window, GtkWidget *menu, gdouble x, gdouble y,
    gpointer user_data);

/* The selected module owns the application area; Terminal9 retains its chrome.
 * struct_size allows append-only extension: fields below the original
 * layout are present only when struct_size covers them. */
typedef struct Terminal9NativeHostV1 {
    uint32_t abi_version;
    uint32_t struct_size;
    void (*set_window_title)(GtkWidget *window, const gchar *title);
    void (*close_window)(GtkWidget *window);
    /* Reuses a host menu with the same id, or adds a plugin menu if absent. */
    GtkWidget *(*add_menu)(GtkWidget *window, const gchar *id,
                           const gchar *label);
    void (*add_accelerator)(GtkWidget *window, GtkWidget *menu_item,
                            const gchar *accelerator);
    gchar *(*get_plugin_data_dir)(const gchar *plugin_id);
    void (*show_message)(GtkWidget *parent, const gchar *title,
                         const gchar *message);
    /* Since 2.8.15: register the takeover window's context-menu populator.
     * NULL clears it. Older hosts leave this field absent (struct_size
     * smaller than the full struct) — check before calling. */
    void (*set_context_menu_populator)(
        GtkWidget *window, Terminal9NativeContextMenuPopulateV1 populate,
        gpointer user_data);
    /* Since 3.9.25: the GDK backend the window is running on — "x11",
     * "wayland", "broadway", "quartz", "win32" or "other"/"none". Plugins
     * that need display-specific facilities (XEmbed requires "x11") must
     * check this — or the equivalent GDK_IS_*_DISPLAY test — before use;
     * every backend supports ordinary widget takeover windows. */
    const gchar *(*display_backend)(void);
} Terminal9NativeHostV1;

typedef struct Terminal9NativePluginV1 {
    uint32_t abi_version;
    uint32_t struct_size;
    const gchar *id;
    const gchar *name;
    /* Returned widget fills the window's content area until destroyed. */
    GtkWidget *(*create_window_widget)(const Terminal9NativeHostV1 *host,
                                       GtkWidget *window,
                                       const gchar *initial_target,
                                       gboolean private_mode,
                                       gpointer *instance_data,
                                       GError **error);
    void (*destroy_window_widget)(GtkWidget *widget, gpointer instance_data);
} Terminal9NativePluginV1;

typedef const Terminal9NativePluginV1 *(*Terminal9NativePluginInitV1)(
    const Terminal9NativeHostV1 *host);

#ifdef __cplusplus
}
#endif

#endif
