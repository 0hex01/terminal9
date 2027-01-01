// native-example — reference module for the Terminal9 native plugin ABI v1
// (terminal9-native-plugin.h). The file is sectioned after the ABI doc
// (abi.html): each banner names the ABI contract that part implements.
//
//   1  STATE          instance_data — survives until teardown
//   2  HOST API       host-> callbacks: message, close, menus, accel,
//                     context-menu populator
//   3  TERMINAL       the required embedded pane: palette, env contract,
//                     broker lease on fd 3, child-exited
//   4  CONTEXT MENU   populate_context_menu (host field since 2.8.15)
//   5  KEYBOARD       host skips shortcuts on takeover windows — the
//                     plugin implements its own (root + VTE handlers)
//   6  APP WIDGET     your content: pyfiglet output streamed into a view
//   7  CREATE         create_window_widget — build and return the widget
//   8  DESTROY        destroy_window_widget — free plugin state
//   9  DESCRIPTOR     Terminal9NativePluginV1 + the exported entry point
//
// The matching loader side (pane commands + the .9help fragment that
// appends a 9help section) lives in example.bash / example.9help.
//
// Build: make native-example-plugin
// Run:   plugin /usr/share/terminal9/example/example.bash, then
//        `example` to load it in the pane, then `9pyfiglet`
//        (or bare: TERMINAL9_WINDOW_PLUGIN=example.native
//         TERMINAL9_NATIVE_PLUGIN_DIR=plugins terminal9)
//
#include "terminal9-native-plugin.h"
#include "terminal9-window-controls.h"
#include <vte/vte.h>
#include <gio/gunixsocketaddress.h>
#include <glib/gstdio.h>
#include <string>
#include <fcntl.h>
#include <unistd.h>
#include <initializer_list>

namespace {

// ------------------------------------------------------------------ 1 ---
// STATE — the struct returned through *instance_data; Terminal9 passes it
// back to destroy_window_widget. Keep everything the widget needs here.
// ------------------------------------------------------------------------
struct ExampleInstance {
    const Terminal9NativeHostV1 *host;
    GtkWidget *window;
    GtkWidget *entry;
    GtkWidget *figlet_view;
    GtkWidget *vte;
    GtkWidget *font_entry;
    GtkWidget *size_entry;
    gboolean private_mode;
    gchar *socket_path;
    GSocketService *service;
    GCancellable *cancellable;
    gboolean mirror_mode;
    gboolean flip_mode;
    guint render_timer;
};

// Accumulates one pyfiglet render's stdout until the child closes the
// pipe; stderr is collected alongside so a helper that exits non-zero
// leaves a readable traceback in the view instead of a silent blank.
// finish() overrides what happens to the collected output (default:
// show it in the text view). open_streams counts down the two watches.
struct FigletRender {
    ExampleInstance *instance;
    GString *out;
    GString *err;
    GIOChannel *err_channel;
    gint open_streams;
    void (*finish)(struct FigletRender *);
};

// ------------------------------------------------------------------ 2 ---
// HOST API — every service Terminal9 offers a module (see
// Terminal9NativeHostV1): show_message, close_window, add_menu,
// add_accelerator, get_plugin_data_dir, set_context_menu_populator,
// display_backend. These callbacks wrap the ones this module uses.
// ------------------------------------------------------------------------
void show_message(GtkWidget *, gpointer data)
{
    auto *instance = static_cast<ExampleInstance *>(data);
    const gchar *text = gtk_entry_get_text(GTK_ENTRY(instance->entry));
    instance->host->show_message(instance->window, "Example Plugin",
                                 text && *text ? text : "Native window plugin loaded.");
}

void close_window(GtkButton *, gpointer data)
{
    auto *instance = static_cast<ExampleInstance *>(data);
    instance->host->close_window(instance->window);
}

// ------------------------------------------------------------------ 3 ---
// TERMINAL SECTION (required) — every takeover window embeds a real
// terminal9 pane on top: it registers with the network broker, hosts
// approvals, and gives the pane the env contract host panes get so all
// 9* commands work (see the PANE ENV article in abi.html).
// ------------------------------------------------------------------------

// Terminal9's stock pane palette — the private palette is used when the
// window was spawned from a `9private on` pane.
void set_vte_palette(ExampleInstance *instance)
{
    GdkRGBA fg, bg;
    gdk_rgba_parse(&fg, "#f8e45c");
    gdk_rgba_parse(&bg, "#15811c");
    if (instance->private_mode) {
        static const char *colors[] = {
            "#000000", "#cc0000", "#ff69b4", "#c4a000",
            "#3465a4", "#75507b", "#06989a", "#d3d7cf",
            "#555753", "#ef2929", "#ff69b4", "#fce94f",
            "#729fcf", "#ad7fa8", "#34e2e2", "#eeeeec"};
        GdkRGBA palette[G_N_ELEMENTS(colors)];
        for (gsize i = 0; i < G_N_ELEMENTS(colors); ++i)
            gdk_rgba_parse(&palette[i], colors[i]);
        vte_terminal_set_colors(VTE_TERMINAL(instance->vte), &fg, &bg,
                                palette, G_N_ELEMENTS(palette));
    } else {
        vte_terminal_set_colors(VTE_TERMINAL(instance->vte), &fg, &bg,
                                nullptr, 0);
    }
}

// Same contract a regular pane gets: when the broker is installed we run
// the network launcher and hand it a lease pipe on fd 3 — the broker
// releases the pane's lease when it dies. Falls back to a direct shell
// when the broker socket is absent.
void spawn_pane(ExampleInstance *instance)
{
    gchar **envv = g_get_environ();
    if (instance->socket_path)
        envv = g_environ_setenv(envv, "EXAMPLE_SOCKET",
                                instance->socket_path, TRUE);
    {
        char self_id[32];
        g_snprintf(self_id, sizeof self_id, "%ld", (long)getpid());
        envv = g_environ_setenv(envv, "TERM9_OWNER", self_id, TRUE);
    }
    // Same defaults a regular pane carries: the handoff cgroup leaf so the
    // gate join knows where we started, the history binary that drives the
    // encrypted-history unlock prompt, and the resource root the bashrc
    // probes.
    {
        gchar *cg = nullptr;
        if (g_file_get_contents("/proc/self/cgroup", &cg, nullptr, nullptr)
                && cg) {
            const gchar *leaf = strrchr(cg, '/');
            leaf = leaf ? leaf + 1 : cg;
            g_autofree gchar *clean = g_strchomp(g_strdup(leaf));
            if (*clean)
                envv = g_environ_setenv(envv, "TERMINAL9_PANE_HANDOFF",
                                        clean, TRUE);
            g_free(cg);
        }
    }
    {
        const gchar *hist_bin = g_environ_getenv(envv, "TERMINAL9_BIN");
        g_autofree gchar *self = g_file_read_link("/proc/self/exe", nullptr);
        g_autofree gchar *base =
            self ? g_path_get_basename(self) : nullptr;
        g_autofree gchar *local =
            g_build_filename(g_get_home_dir(), ".local/bin/terminal9",
                             nullptr);
        if (!hist_bin || !*hist_bin) {
            if (base && g_str_has_prefix(base, "terminal9"))
                hist_bin = self;
            else if (g_file_test("/usr/bin/terminal9",
                                 G_FILE_TEST_IS_EXECUTABLE))
                hist_bin = "/usr/bin/terminal9";
            else if (g_file_test(local, G_FILE_TEST_IS_EXECUTABLE))
                hist_bin = local;
        }
        if (hist_bin && *hist_bin) {
            envv = g_environ_setenv(envv, "TERMINAL9_HISTORY_BIN",
                                    hist_bin, TRUE);
            envv = g_environ_setenv(envv, "TERMINAL9_BIN",
                                    hist_bin, TRUE);
        }
    }
    envv = g_environ_setenv(envv, "TERMINAL9_NATIVE_PLUGIN_SUPPORTED",
                            "1", TRUE);
    const gchar *resource_root =
        g_environ_getenv(envv, "TERMINAL9_RESOURCE_ROOT");
    if (!resource_root &&
        g_file_test("/usr/share/terminal9/terminal9.bashrc",
                    G_FILE_TEST_EXISTS)) {
        resource_root = "/usr/share/terminal9";
        envv = g_environ_setenv(envv, "TERMINAL9_RESOURCE_ROOT",
                                resource_root, TRUE);
    }
    // set -u scripts like 9help expand $TERMINAL9_SOURCE_ROOT unguarded —
    // the host only sets it for build-tree launches, so give installed
    // panes a harmless value (the resource root dir also carries plugins).
    if (!g_environ_getenv(envv, "TERMINAL9_SOURCE_ROOT"))
        envv = g_environ_setenv(envv, "TERMINAL9_SOURCE_ROOT",
                                resource_root ? resource_root : "", TRUE);
    if (instance->private_mode)
        envv = g_environ_setenv(envv, "TERMINAL9_PANE_PRIVATE", "1", TRUE);

    const gchar *rc = "/usr/share/terminal9/terminal9.bashrc";
    gboolean have_rc = g_file_test(rc, G_FILE_TEST_EXISTS);
    const gchar *shell = g_getenv("SHELL") ? g_getenv("SHELL") : "/bin/bash";
    const gchar *launcher = g_getenv("TERMINAL9_LAUNCHER");
    if (!launcher || !*launcher) {
        if (g_file_test("/usr/libexec/terminal9-network/launch",
                        G_FILE_TEST_IS_EXECUTABLE))
            launcher = "/usr/libexec/terminal9-network/launch";
        else if (g_file_test("/usr/lib/terminal9/launch",
                             G_FILE_TEST_IS_EXECUTABLE))
            launcher = "/usr/lib/terminal9/launch";
    }
    gboolean wrapped =
        launcher &&
        g_file_test(launcher, G_FILE_TEST_IS_REGULAR) &&
        g_file_test("/run/terminal9-network/control", G_FILE_TEST_EXISTS);

    // A real pane also carries the resolved launchers so `terminal9 pane`
    // and ram-session commands work.
    if (launcher)
        envv = g_environ_setenv(envv, "TERMINAL9_LAUNCHER", launcher, TRUE);
    if (!g_environ_getenv(envv, "TERMINAL9_RAM_LAUNCHER") &&
        g_file_test("/usr/libexec/terminal9-network/ram-session",
                    G_FILE_TEST_EXISTS))
        envv = g_environ_setenv(envv, "TERMINAL9_RAM_LAUNCHER",
                                "/usr/libexec/terminal9-network/ram-session",
                                TRUE);

    gchar *argv_net[8];
    gint ni = 0;
    argv_net[ni++] = const_cast<gchar *>("/usr/bin/python3");
    argv_net[ni++] = const_cast<gchar *>("-I");
    argv_net[ni++] = const_cast<gchar *>(launcher);
    argv_net[ni++] = const_cast<gchar *>(shell);
    if (have_rc) {
        argv_net[ni++] = const_cast<gchar *>("--rcfile");
        argv_net[ni++] = const_cast<gchar *>(rc);
    }
    argv_net[ni++] = const_cast<gchar *>("-i");
    argv_net[ni] = nullptr;

    gchar *argv_sh[5];
    gint si = 0;
    argv_sh[si++] = const_cast<gchar *>(shell);
    if (have_rc) {
        argv_sh[si++] = const_cast<gchar *>("--rcfile");
        argv_sh[si++] = const_cast<gchar *>(rc);
    }
    argv_sh[si++] = const_cast<gchar *>("-i");
    argv_sh[si] = nullptr;

    gchar **use_argv = argv_sh;
    int fd3_src = -1;
    int lease[2];
    if (wrapped && pipe2(lease, O_CLOEXEC) == 0) {
        int lease_child = fcntl(lease[0], F_DUPFD_CLOEXEC, 0);
        if (lease_child >= 0) {
            use_argv = argv_net;
            fd3_src = lease_child;
            int *keep = g_new(int, 2);
            keep[0] = lease[0];
            keep[1] = lease[1];
            g_signal_connect(instance->vte, "destroy",
                G_CALLBACK(+[](GtkWidget *, gpointer data) {
                    int *lf = static_cast<int *>(data);
                    close(lf[0]);
                    close(lf[1]);
                    g_free(lf);
                }), keep);
        } else {
            close(lease[0]);
            close(lease[1]);
        }
    }

    if (fd3_src >= 0) {
        int fds[1] = {fd3_src};
        int map_fds[1] = {3};
        vte_terminal_spawn_with_fds_async(
            VTE_TERMINAL(instance->vte), VTE_PTY_DEFAULT, g_get_home_dir(),
            use_argv, envv, fds, 1, map_fds, 1,
            G_SPAWN_DEFAULT, nullptr, nullptr, nullptr, -1,
            nullptr, nullptr, nullptr);
    } else {
        vte_terminal_spawn_async(
            VTE_TERMINAL(instance->vte), VTE_PTY_DEFAULT, g_get_home_dir(),
            use_argv, envv, G_SPAWN_DEFAULT, nullptr, nullptr, nullptr, -1,
            nullptr, nullptr, nullptr);
    }
    g_strfreev(envv);
}

// Typing `exit` in the pane closes the window — same contract as a
// regular pane.
void on_pane_child_exited(VteTerminal *, gint, gpointer data)
{
    auto *instance = static_cast<ExampleInstance *>(data);
    instance->host->close_window(instance->window);
}

// ------------------------------------------------------------------ 4 ---
// CONTEXT MENU — set_context_menu_populator (host field since 2.8.15):
// fill the right-click menu on the takeover window. Always check
// struct_size before registering — older hosts lack the field.
// ------------------------------------------------------------------------
gboolean populate_context_menu(GtkWidget *, GtkWidget *menu, gdouble,
                               gdouble, gpointer data)
{
    auto *instance = static_cast<ExampleInstance *>(data);
    GtkWidget *show = gtk_menu_item_new_with_label("Show message");
    GtkWidget *close = gtk_menu_item_new_with_label("Close Terminal9");
    gtk_menu_shell_append(GTK_MENU_SHELL(menu), show);
    gtk_menu_shell_append(GTK_MENU_SHELL(menu), close);
    g_signal_connect(show, "activate", G_CALLBACK(show_message),
                     instance);
    g_signal_connect(close, "activate", G_CALLBACK(close_window),
                     instance);
    gtk_widget_show_all(menu);
    return TRUE;
}

// ------------------------------------------------------------------ 5 ---
// KEYBOARD — required. The host skips ALL of its shortcuts on takeover
// windows (its on_key_press returns early for TERMINAL9_WINDOW_PLUGIN),
// so nothing works — not even quit — until the module wires them itself.
//
// Where the machinery lives: terminal9-window-controls.h ships
// t9_shortcut_for_event(), which maps an event to the host's rebindable
// action table (T9_SC_*) and reads ~/.config/terminal9/shortcuts.conf so
// Preferences -> Shortcuts rebinds apply here too.
//
// How it is done: connect "key-press-event" on the returned root widget
// AND on every embedded VteTerminal — VTE's class handler consumes
// accelerator-looking keys before they can bubble (the signal is
// RUN_LAST: a handler connected on the VTE runs before its class
// default). Then dispatch the action inside the module — see below.
// ------------------------------------------------------------------------
gboolean on_root_key(GtkWidget *, GdkEventKey *event, gpointer data)
{
    auto *instance = static_cast<ExampleInstance *>(data);
    switch (t9_shortcut_for_event(event)) {
    case T9_SC_QUIT_WINDOW:              // Ctrl+Shift+Q
    case T9_SC_CLOSE_PANE:               // Ctrl+Shift-W: one pane = window
        instance->host->close_window(instance->window);
        return TRUE;
    case T9_SC_NEW_WINDOW: {             // Ctrl+Alt+N: another plugin window
        const gchar *bin = g_getenv("TERMINAL9_BIN");
        if (!bin || !*bin || !g_file_test(bin, G_FILE_TEST_IS_EXECUTABLE))
            bin = "/usr/bin/terminal9";
        gchar *argv[] = {const_cast<gchar *>(bin), nullptr};
        g_spawn_async(nullptr, argv, nullptr, G_SPAWN_DEFAULT,
                      nullptr, nullptr, nullptr, nullptr);
        return TRUE;
    }
    case T9_SC_COPY:                     // Ctrl+Shift+C
        if (gtk_widget_has_focus(instance->vte))
            vte_terminal_copy_clipboard_format(VTE_TERMINAL(instance->vte),
                                               VTE_FORMAT_TEXT);
        return TRUE;
    case T9_SC_PASTE:                    // Ctrl+Shift+V
        if (gtk_widget_has_focus(instance->vte))
            vte_terminal_paste_clipboard(VTE_TERMINAL(instance->vte));
        return TRUE;
    case T9_SC_ZOOM_IN:                  // Ctrl+= / Ctrl++
        vte_terminal_set_font_scale(VTE_TERMINAL(instance->vte),
            vte_terminal_get_font_scale(VTE_TERMINAL(instance->vte)) * 1.1);
        return TRUE;
    case T9_SC_ZOOM_OUT:                 // Ctrl+-
        vte_terminal_set_font_scale(VTE_TERMINAL(instance->vte),
            vte_terminal_get_font_scale(VTE_TERMINAL(instance->vte)) / 1.1);
        return TRUE;
    case T9_SC_ZOOM_RESET:               // Ctrl+0
        vte_terminal_set_font_scale(VTE_TERMINAL(instance->vte), 1.0);
        return TRUE;
    case T9_SC_FULLSCREEN:               // F11
        gtk_window_fullscreen(GTK_WINDOW(instance->window));
        return TRUE;
    default:
        return FALSE;   // unhandled keys keep propagating
    }
}

// ------------------------------------------------------------------ 6 ---
// APP WIDGET — the module's own content: pyfiglet renders entry text into
// a read-only monospace view. The five buttons are the same operations
// the loader exports as pane commands (`fig`, `figfont`, `figfonts`,
// `figinfo`) — widget and command are two front-ends for one action.
// ------------------------------------------------------------------------
gboolean on_figlet_output(GIOChannel *channel, GIOCondition cond,
                          gpointer data)
{
    auto *render = static_cast<FigletRender *>(data);
    GString *sink = channel == render->err_channel ? render->err
                                                   : render->out;
    if (cond & G_IO_IN) {
        gchar buf[4096];
        gsize n = 0;
        g_io_channel_read_chars(channel, buf, sizeof buf, &n, nullptr);
        if (n)
            g_string_append_len(sink, buf, n);
    }
    if (cond & (G_IO_HUP | G_IO_ERR)) {
        // Drain whatever is still buffered past the last IN dispatch —
        // HUP can arrive with unread data, and dropping it truncates
        // long renders (the 400+ font list exceeds one 4k read).
        for (;;) {
            gchar buf[4096];
            gsize n = 0;
            if (g_io_channel_read_chars(channel, buf, sizeof buf, &n,
                                        nullptr) != G_IO_STATUS_NORMAL ||
                n == 0)
                break;
            g_string_append_len(sink, buf, n);
        }
        g_io_channel_shutdown(channel, FALSE, nullptr);
        g_io_channel_unref(channel);
        if (--render->open_streams == 0) {
            if (render->finish) {
                render->finish(render);
            } else {
                GtkTextBuffer *buffer = gtk_text_view_get_buffer(
                    GTK_TEXT_VIEW(render->instance->figlet_view));
                // stdout empty + stderr non-empty = the helper died;
                // show the traceback rather than blanking the view.
                const gchar *text = render->out->len ? render->out->str
                                                     : render->err->str;
                gtk_text_buffer_set_text(buffer, text, -1);
            }
            g_string_free(render->out, TRUE);
            g_string_free(render->err, TRUE);
            delete render;
        }
        return G_SOURCE_REMOVE;
    }
    return G_SOURCE_CONTINUE;
}

const gchar *figlet_binary(void)
{
    const gchar *bin = nullptr;
    for (const gchar *name : {"pyfiglet", "figlet"})
        if ((bin = g_find_program_in_path(name)))
            break;
    return bin;
}

// Run `pyfiglet <args>` async and stream its stdout into the text view —
// this is the same path the pane commands (`fig`, `figfonts`, ...) use.
void run_figlet(ExampleInstance *instance, const gchar **args,
                const gchar *fallback_text,
                void (*finish)(FigletRender *) = nullptr)
{
    GtkTextBuffer *buffer =
        gtk_text_view_get_buffer(GTK_TEXT_VIEW(instance->figlet_view));
    const gchar *bin = figlet_binary();
    if (!bin) {
        gtk_text_buffer_set_text(buffer, fallback_text, -1);
        return;
    }

    g_autofree gchar **argv =
        g_new0(gchar *, g_strv_length(const_cast<gchar **>(args)) + 2);
    gint i = 0;
    argv[i++] = const_cast<gchar *>(bin);
    for (const gchar **a = args; *a; ++a)
        argv[i++] = const_cast<gchar *>(*a);

    gint out_fd = -1, err_fd = -1;
    GError *error = nullptr;
    auto *render = new FigletRender {instance, g_string_new(nullptr),
                                     g_string_new(nullptr), nullptr, 2,
                                     finish};
    // Spawn helpers from the plugin data dir, never the inherited pane
    // cwd: `python -m` puts the working directory at the front of
    // sys.path, so a stray pkg_resources.py / logging.py under wherever
    // the pane sat imports instead of stdlib and the render dies empty.
    g_autofree gchar *child_dir =
        instance->host->get_plugin_data_dir
            ? instance->host->get_plugin_data_dir("example.native")
            : nullptr;
    if (!g_spawn_async_with_pipes(
            child_dir ? child_dir : g_get_tmp_dir(), argv, nullptr,
            GSpawnFlags(0), nullptr, nullptr, nullptr, nullptr, &out_fd,
            &err_fd, &error)) {
        gtk_text_buffer_set_text(buffer, fallback_text, -1);
        g_string_free(render->out, TRUE);
        g_string_free(render->err, TRUE);
        delete render;
        g_clear_error(&error);
        return;
    }
    GIOChannel *channel = g_io_channel_unix_new(out_fd);
    g_io_channel_set_encoding(channel, nullptr, nullptr);
    g_io_channel_set_flags(channel, G_IO_FLAG_NONBLOCK, nullptr);
    g_io_add_watch(channel, GIOCondition(G_IO_IN | G_IO_HUP | G_IO_ERR),
                   on_figlet_output, render);
    render->err_channel = g_io_channel_unix_new(err_fd);
    g_io_channel_set_encoding(render->err_channel, nullptr, nullptr);
    g_io_channel_set_flags(render->err_channel, G_IO_FLAG_NONBLOCK,
                           nullptr);
    g_io_add_watch(render->err_channel,
                   GIOCondition(G_IO_IN | G_IO_HUP | G_IO_ERR),
                   on_figlet_output, render);
}

// The font field is a combo fed by `pyfiglet -l` — pick from the list or
// type a name; the entry child yields either.
const gchar *font_name(ExampleInstance *instance)
{
    return gtk_entry_get_text(GTK_ENTRY(
        gtk_bin_get_child(GTK_BIN(instance->font_entry))));
}

void on_entry_changed(GtkEditable *, gpointer);

void finish_font_list(FigletRender *render)
{
    auto *instance = render->instance;
    // Populating fires "changed" per row — block it so the bulk append
    // doesn't queue a render per font.
    g_signal_handlers_block_by_func(instance->font_entry,
        reinterpret_cast<gpointer>(on_entry_changed), instance);
    gchar **lines = g_strsplit(render->out->str, "\n", -1);
    for (gchar **lp = lines; *lp; ++lp) {
        const gchar *name = g_strstrip(*lp);
        if (*name)
            gtk_combo_box_text_append_text(
                GTK_COMBO_BOX_TEXT(instance->font_entry), name);
    }
    g_strfreev(lines);
    g_signal_handlers_unblock_by_func(instance->font_entry,
        reinterpret_cast<gpointer>(on_entry_changed), instance);
}

void load_fonts(ExampleInstance *instance)
{
    const gchar *args[] = {"-l", nullptr};
    run_figlet(instance, args, "", finish_font_list);
}

// The view's real width in monospace columns — pyfiglet defaults to 80
// and wraps far too early for the widget.
gint figlet_cols(ExampleInstance *instance)
{
    PangoLayout *layout =
        gtk_widget_create_pango_layout(instance->figlet_view, "0");
    gint cw = 0, ch = 0;
    pango_layout_get_pixel_size(layout, &cw, &ch);
    g_object_unref(layout);
    GtkAllocation alloc;
    gtk_widget_get_allocation(instance->figlet_view, &alloc);
    if (cw <= 0)
        return 200;
    gint cols = (alloc.width - 24) / cw;   // scrollbar + margin slack
    return cols > 20 ? cols : 80;
}

void render_figlet(ExampleInstance *instance);

// Wrap width tracks the window: re-render on resize, debounced so a
// drag resizes the widget once, not per pixel.
gboolean on_render_timer(gpointer data)
{
    auto *instance = static_cast<ExampleInstance *>(data);
    instance->render_timer = 0;
    render_figlet(instance);
    return G_SOURCE_REMOVE;
}

void on_figlet_size_allocate(GtkWidget *, GdkRectangle *, gpointer data)
{
    auto *instance = static_cast<ExampleInstance *>(data);
    if (instance->render_timer)
        g_source_remove(instance->render_timer);
    instance->render_timer =
        g_timeout_add(150, on_render_timer, instance);
}

// Figlet fonts are fixed-size bitmaps, so "font size" is the view's
// font size — a small CSS provider on the text view sets it.
void set_view_font_size(ExampleInstance *instance)
{
    const gchar *text = gtk_entry_get_text(GTK_ENTRY(
        gtk_bin_get_child(GTK_BIN(instance->size_entry))));
    int pt = atoi(text);
    if (pt < 6 || pt > 72)
        return;
    g_autofree gchar *css =
        g_strdup_printf("textview, textview text { font-size: %dpt; }",
                        pt);
    GtkCssProvider *provider = gtk_css_provider_new();
    gtk_css_provider_load_from_data(provider, css, -1, nullptr);
    gtk_style_context_add_provider(
        gtk_widget_get_style_context(instance->figlet_view),
            GTK_STYLE_PROVIDER(provider),
        GTK_STYLE_PROVIDER_PRIORITY_APPLICATION);
    g_object_unref(provider);
}

void on_size_changed(GtkComboBox *, gpointer data)
{
    set_view_font_size(static_cast<ExampleInstance *>(data));
}

const gchar *entry_text_or_default(ExampleInstance *instance)
{
    const gchar *text = gtk_entry_get_text(GTK_ENTRY(instance->entry));
    return text && *text ? text : "Terminal9";
}

// fig <text> — honors the font field; the pane command accepts the same
// pyfiglet flags these buttons pass.
void render_figlet(ExampleInstance *instance)
{
    const gchar *font = font_name(instance);
    gchar cols_buf[12];
    g_snprintf(cols_buf, sizeof cols_buf, "%d", figlet_cols(instance));
    const gchar *args[9];
    gint n = 0;
    args[n++] = "-w";
    args[n++] = cols_buf;
    if (font && *font) {
        args[n++] = "-f";
        args[n++] = font;
    }
    if (instance->mirror_mode)
        args[n++] = "-r";
    if (instance->flip_mode)
        args[n++] = "-F";
    args[n++] = entry_text_or_default(instance);
    args[n] = nullptr;
    run_figlet(instance, args, entry_text_or_default(instance));
}

void on_fig_fonts(GtkButton *, gpointer data)            // figfonts
{
    const gchar *args[] = {"-l", nullptr};
    run_figlet(static_cast<ExampleInstance *>(data), args, "");
}

void on_fig_info(GtkButton *, gpointer data)             // figinfo <font>
{
    auto *instance = static_cast<ExampleInstance *>(data);
    const gchar *font = font_name(instance);
    if (!font || !*font) {
        gtk_text_buffer_set_text(
            gtk_text_view_get_buffer(GTK_TEXT_VIEW(instance->figlet_view)),
            "type a font name in the font field first", -1);
        return;
    }
    const gchar *args[] = {"-f", font, "-i", nullptr};
    run_figlet(instance, args, "");
}

// Mirror and Flip are toggles — they compose with the chosen font rather
// than resetting it (and vice versa).
void on_fig_mirror(GtkToggleButton *b, gpointer data)    // fig -r toggle
{
    auto *instance = static_cast<ExampleInstance *>(data);
    instance->mirror_mode = gtk_toggle_button_get_active(b);
    render_figlet(instance);
}

void on_fig_flip(GtkToggleButton *b, gpointer data)      // fig -F toggle
{
    auto *instance = static_cast<ExampleInstance *>(data);
    instance->flip_mode = gtk_toggle_button_get_active(b);
    render_figlet(instance);
}

// The view's current text — shared by Copy and Save.
gchar *figlet_text(ExampleInstance *instance)
{
    GtkTextBuffer *buf =
        gtk_text_view_get_buffer(GTK_TEXT_VIEW(instance->figlet_view));
    GtkTextIter a, b;
    gtk_text_buffer_get_bounds(buf, &a, &b);
    return gtk_text_buffer_get_text(buf, &a, &b, FALSE);
}

void on_fig_copy(GtkButton *, gpointer data)             // copy art
{
    auto *instance = static_cast<ExampleInstance *>(data);
    g_autofree gchar *text = figlet_text(instance);
    GtkClipboard *cb = gtk_clipboard_get(GDK_SELECTION_CLIPBOARD);
    gtk_clipboard_set_text(cb, text, -1);
    gtk_clipboard_store(cb);
}

gboolean save_to_file(ExampleInstance *instance, const gchar *path)
{
    g_autofree gchar *text = figlet_text(instance);
    return g_file_set_contents(path, text, -1, nullptr);
}

void on_fig_save(GtkButton *, gpointer data)             // save art -> .txt
{
    auto *instance = static_cast<ExampleInstance *>(data);
    GtkWidget *dlg = gtk_file_chooser_dialog_new(
        "Save figlet text", GTK_WINDOW(instance->window),
        GTK_FILE_CHOOSER_ACTION_SAVE,
        "_Cancel", GTK_RESPONSE_CANCEL,
        "_Save", GTK_RESPONSE_ACCEPT, nullptr);
    gtk_file_chooser_set_do_overwrite_confirmation(
        GTK_FILE_CHOOSER(dlg), TRUE);
    gtk_file_chooser_set_current_name(GTK_FILE_CHOOSER(dlg), "figlet.txt");
    if (gtk_dialog_run(GTK_DIALOG(dlg)) == GTK_RESPONSE_ACCEPT) {
        g_autofree gchar *path =
            gtk_file_chooser_get_filename(GTK_FILE_CHOOSER(dlg));
        save_to_file(instance, path);
    }
    gtk_widget_destroy(dlg);
}

void on_fig_render(GtkButton *, gpointer data)           // fig [font] <text>
{
    render_figlet(static_cast<ExampleInstance *>(data));
}

void on_entry_changed(GtkEditable *, gpointer data)
{
    render_figlet(static_cast<ExampleInstance *>(data));
}

// ---------------------------------------------------------------- 6.5 ---
// CONTROL SOCKET — every widget action is also a pane command. The
// widget listens on a per-window unix socket ($EXAMPLE_SOCKET is stamped
// into the pane env by spawn_pane) and runs the same dispatch the
// buttons and menu items use. One command per connection; the loader's
// `9py` sends them.
// ------------------------------------------------------------------------

// Set the initial split at 12 terminal rows, once. Runs on the paned's
// first allocation (the VTE has font metrics by then) and disconnects
// itself so the divider stays draggable afterward.
void on_paned_first_alloc(GtkWidget *paned, GtkAllocation *, gpointer data)
{
    auto *instance = static_cast<ExampleInstance *>(data);
    int h = 12 * vte_terminal_get_char_height(
        VTE_TERMINAL(instance->vte));
    if (h > 0)
        gtk_paned_set_position(GTK_PANED(paned), h);
    g_signal_handlers_disconnect_by_func(
        paned, reinterpret_cast<gpointer>(on_paned_first_alloc), data);
}

// The single command surface — buttons, menus and `9py` all land here.
// Returns a reply string for socket callers; UI callers ignore it.
std::string dispatch(ExampleInstance *instance, const std::string &cmd)
{
    const std::string word = cmd.substr(0, cmd.find(' '));
    const std::string rest =
        cmd.size() > word.size() ? cmd.substr(word.size() + 1) : "";
    if (word == "help")
        return "9py commands: message|render [text]|font <name>|fonts|"
               "info [font]|mirror|flip|copy|save [file]|close";
    if (word == "message") {
        show_message(nullptr, instance);
        return "shown";
    }
    if (word == "close") {
// Reply must reach the pane before teardown — close on idle.
        g_idle_add(+[](gpointer d) -> gboolean {
            auto *i = static_cast<ExampleInstance *>(d);
            i->host->close_window(i->window);
            return G_SOURCE_REMOVE;
        }, instance);
        return "closing";
    }
    if (word == "render") {
        if (!rest.empty())
            gtk_entry_set_text(GTK_ENTRY(instance->entry), rest.c_str());
        render_figlet(instance);
        return "rendered";
    }
    if (word == "fonts") { on_fig_fonts(nullptr, instance); return "listed"; }
    if (word == "font") {
        // Setting the entry fires "changed" -> renders the current text
        // in the new font, exactly like picking it in the combo.
        if (!rest.empty())
            gtk_entry_set_text(GTK_ENTRY(gtk_bin_get_child(
                    GTK_BIN(instance->font_entry))), rest.c_str());
        return "font " + (rest.empty() ? "unset" : rest);
    }
    if (word == "info") {
        if (!rest.empty())
            gtk_entry_set_text(GTK_ENTRY(gtk_bin_get_child(
                    GTK_BIN(instance->font_entry))), rest.c_str());
        on_fig_info(nullptr, instance);
        return "info requested";
    }
    if (word == "mirror") {
        instance->mirror_mode = rest != "off";
        render_figlet(instance);
        return instance->mirror_mode ? "mirror on" : "mirror off";
    }
    if (word == "copy") { on_fig_copy(nullptr, instance); return "copied"; }
    if (word == "save") {
        if (rest.empty()) {                 // no path -> GUI chooser
            on_fig_save(nullptr, instance);
            return "chooser opened";
        }
        return save_to_file(instance, rest.c_str())
                   ? "saved to " + rest
                   : "save failed: " + rest;
    }
    if (word == "flip") {
        instance->flip_mode = rest != "off";
        render_figlet(instance);
        return instance->flip_mode ? "flip on" : "flip off";
    }
    return "unknown command: " + cmd;
}

gboolean on_socket_incoming(GSocketService *, GSocketConnection *conn,
                            GObject *, gpointer data)
{
    auto *instance = static_cast<ExampleInstance *>(data);
    GInputStream *in = g_io_stream_get_input_stream(G_IO_STREAM(conn));
    GOutputStream *out = g_io_stream_get_output_stream(G_IO_STREAM(conn));
    char buf[4096];
    gssize n = g_input_stream_read(in, buf, sizeof buf - 1,
                                   instance->cancellable, nullptr);
    if (n > 0) {
        buf[n] = 0;
        std::string reply = dispatch(instance, g_strchomp(buf)) + "\n";
        g_output_stream_write(out, reply.data(), reply.size(),
                              instance->cancellable, nullptr);
    }
    return FALSE;   // one command per connection
}

void start_socket(ExampleInstance *instance)
{
    const gchar *run = g_get_user_runtime_dir();
    g_autofree gchar *dir = g_build_filename(
        run && *run ? run : "/tmp", "terminal9", nullptr);
    g_mkdir_with_parents(dir, 0700);
    instance->socket_path = g_strdup_printf("%s/example-%ld.sock", dir,
                                            (long)getpid());
    instance->cancellable = g_cancellable_new();
    instance->service = g_socket_service_new();
    g_autoptr(GSocketAddress) addr = G_SOCKET_ADDRESS(
        g_unix_socket_address_new(instance->socket_path));
    GError *error = nullptr;
    g_socket_listener_add_address(G_SOCKET_LISTENER(instance->service),
        addr, G_SOCKET_TYPE_STREAM, G_SOCKET_PROTOCOL_DEFAULT,
        nullptr, nullptr, &error);
    if (error) { g_clear_error(&error); return; }
    g_signal_connect(instance->service, "incoming",
                     G_CALLBACK(on_socket_incoming), instance);
    g_chmod(instance->socket_path, 0600);
}

// ------------------------------------------------------------------ 7 ---
// CREATE — create_window_widget: build the content widget for the host
// window. Return it and stash state in *instance_data; NULL + GError
// declines the takeover.
// ------------------------------------------------------------------------
GtkWidget *create_window(const Terminal9NativeHostV1 *host, GtkWidget *window,
                         const gchar *, gboolean private_mode,
                         gpointer *instance_data, GError **)
{
    auto *instance = new ExampleInstance {host, window, nullptr, nullptr,
                                          nullptr, nullptr, nullptr,
                                          private_mode, nullptr, nullptr,
                                          nullptr, FALSE, FALSE, 0};

    // The pane sits on top, always: a vertical paned owns the split so the
    // divider can be dragged but never removed.
    GtkWidget *root = gtk_paned_new(GTK_ORIENTATION_VERTICAL);

    instance->vte = vte_terminal_new();
    set_vte_palette(instance);
    gtk_paned_pack1(GTK_PANED(root), instance->vte, TRUE, FALSE);
    g_signal_connect(root, "size-allocate",
                     G_CALLBACK(on_paned_first_alloc), instance);
    g_signal_connect(instance->vte, "child-exited",
                     G_CALLBACK(on_pane_child_exited), instance);

    GtkWidget *body = gtk_box_new(GTK_ORIENTATION_VERTICAL, 12);
    gtk_widget_set_margin_start(body, 24);
    gtk_widget_set_margin_end(body, 24);
    gtk_widget_set_margin_top(body, 24);
    gtk_widget_set_margin_bottom(body, 24);
    gtk_paned_pack2(GTK_PANED(root), body, TRUE, TRUE);
    gtk_widget_set_margin_start(root, 24);
    gtk_widget_set_margin_end(root, 24);
    gtk_widget_set_margin_top(root, 24);
    gtk_widget_set_margin_bottom(root, 24);

    GtkWidget *title = gtk_label_new("Terminal9 native window plugin");
    gtk_widget_set_halign(title, GTK_ALIGN_START);
    gtk_box_pack_start(GTK_BOX(body), title, FALSE, FALSE, 0);

    instance->entry = gtk_entry_new();
    gtk_entry_set_placeholder_text(GTK_ENTRY(instance->entry),
                                   "This module owns the entire Terminal9 window");
    gtk_box_pack_start(GTK_BOX(body), instance->entry, FALSE, FALSE, 0);

    GtkWidget *scroll = gtk_scrolled_window_new(nullptr, nullptr);
    gtk_widget_set_vexpand(scroll, TRUE);
    instance->figlet_view = gtk_text_view_new();
    gtk_text_view_set_editable(GTK_TEXT_VIEW(instance->figlet_view), FALSE);
    gtk_text_view_set_monospace(GTK_TEXT_VIEW(instance->figlet_view), TRUE);
    gtk_container_add(GTK_CONTAINER(scroll), instance->figlet_view);
    g_signal_connect(instance->figlet_view, "size-allocate",
                     G_CALLBACK(on_figlet_size_allocate), instance);
    gtk_box_pack_start(GTK_BOX(body), scroll, TRUE, TRUE, 0);
    g_signal_connect(instance->entry, "changed",
                     G_CALLBACK(on_entry_changed), instance);

    // The pane commands as buttons — the same pyfiglet calls the loader
    // exports as `fig`, `figfont` and `figfonts`; `figinfo`/`9py info`,
    // `9py message` and `9py close` stay reachable through the socket
    // and the _Example menu even without a button. The size combo sets
    // the view font size (figlet fonts themselves are fixed-size).
    GtkWidget *figactions = gtk_box_new(GTK_ORIENTATION_HORIZONTAL, 8);
    GtkWidget *render = gtk_button_new_with_label("Render");
    GtkWidget *copyb  = gtk_button_new_with_label("Copy");
    GtkWidget *saveb  = gtk_button_new_with_label("Save");
    GtkWidget *mirror = gtk_toggle_button_new_with_label("Mirror");
    GtkWidget *flip   = gtk_toggle_button_new_with_label("Flip");
    instance->font_entry = gtk_combo_box_text_new_with_entry();
    gtk_entry_set_placeholder_text(GTK_ENTRY(gtk_bin_get_child(
        GTK_BIN(instance->font_entry))), "font");
    gtk_widget_set_size_request(instance->font_entry, 150, -1);
    g_signal_connect(instance->font_entry, "changed",
                     G_CALLBACK(on_entry_changed), instance);
    gtk_box_pack_start(GTK_BOX(figactions), render, FALSE, FALSE, 0);
    gtk_box_pack_start(GTK_BOX(figactions), instance->font_entry,
                       FALSE, FALSE, 0);

    instance->size_entry = gtk_combo_box_text_new_with_entry();
    gtk_entry_set_text(GTK_ENTRY(gtk_bin_get_child(
        GTK_BIN(instance->size_entry))), "11");
    gtk_widget_set_size_request(instance->size_entry, 70, -1);
    for (const gchar *pt : {"8", "10", "11", "12", "14", "18", "24"})
        gtk_combo_box_text_append_text(
            GTK_COMBO_BOX_TEXT(instance->size_entry), pt);
    gtk_box_pack_start(GTK_BOX(figactions), instance->size_entry,
                       FALSE, FALSE, 0);
    gtk_box_pack_start(GTK_BOX(figactions), copyb, FALSE, FALSE, 0);
    gtk_box_pack_start(GTK_BOX(figactions), saveb, FALSE, FALSE, 0);
    gtk_box_pack_start(GTK_BOX(figactions), mirror, FALSE, FALSE, 0);
    gtk_box_pack_start(GTK_BOX(figactions), flip, FALSE, FALSE, 0);
    gtk_box_pack_start(GTK_BOX(body), figactions, FALSE, FALSE, 0);
    g_signal_connect(render, "clicked", G_CALLBACK(on_fig_render), instance);
    g_signal_connect(instance->size_entry, "changed",
                     G_CALLBACK(on_size_changed), instance);
    g_signal_connect(copyb, "clicked", G_CALLBACK(on_fig_copy), instance);
    g_signal_connect(saveb, "clicked", G_CALLBACK(on_fig_save), instance);
    g_signal_connect(mirror, "toggled", G_CALLBACK(on_fig_mirror), instance);
    g_signal_connect(flip, "toggled", G_CALLBACK(on_fig_flip), instance);
    render_figlet(instance);
    load_fonts(instance);

    GtkWidget *menu = host->add_menu(window, "example", "_Example");
    if (menu) {
        GtkWidget *item = gtk_menu_item_new_with_label("Show message");
        gtk_menu_shell_append(GTK_MENU_SHELL(menu), item);
        g_signal_connect(item, "activate", G_CALLBACK(show_message), instance);
        host->add_accelerator(window, item, "<Control><Shift>e");
        gtk_widget_show(item);
    }
    if (host->struct_size >=
            offsetof(Terminal9NativeHostV1, set_context_menu_populator) +
                sizeof host->set_context_menu_populator &&
        host->set_context_menu_populator)
        host->set_context_menu_populator(window, populate_context_menu,
                                         instance);
    g_signal_connect(root, "key-press-event", G_CALLBACK(on_root_key),
                     instance);
    // Also connect on the VTE: its class handler consumes
    // accelerator-looking keys before they can bubble to the root.
    g_signal_connect(instance->vte, "key-press-event",
                     G_CALLBACK(on_root_key), instance);
    start_socket(instance);
    spawn_pane(instance);
    *instance_data = instance;
    return root;
}

// ------------------------------------------------------------------ 8 ---
// DESTROY — destroy_window_widget: the host tore down the widget; free
// everything stashed in *instance_data.
// ------------------------------------------------------------------------
void destroy_window(GtkWidget *, gpointer data)
{
    auto *instance = static_cast<ExampleInstance *>(data);
    if (instance->cancellable) {
        g_cancellable_cancel(instance->cancellable);
        g_object_unref(instance->cancellable);
    }
    if (instance->service)
        g_socket_service_stop(instance->service),
        g_object_unref(instance->service);
    if (instance->socket_path) {
        g_unlink(instance->socket_path);
        g_free(instance->socket_path);
    }
    if (instance->render_timer)
        g_source_remove(instance->render_timer);
    delete instance;
}

// ------------------------------------------------------------------ 9 ---
// DESCRIPTOR + ENTRY — the static plugin descriptor the host reads, and
// the exported C entry point that hands it back after ABI checks. Keep
// the id unique and path-safe ([A-Za-z0-9._-]).
// ------------------------------------------------------------------------
const Terminal9NativePluginV1 plugin {
    TERMINAL9_NATIVE_PLUGIN_ABI_VERSION,
    sizeof(Terminal9NativePluginV1),
    "example.native",
    // Display name — the host uses it for the window title
    // (gtk_window_set_title runs after create returns, so this string,
    // not a host->set_window_title call, wins) and for log lines.
    "example - pyfiglet",
    create_window,
    destroy_window
};

} // namespace

extern "C" G_MODULE_EXPORT const Terminal9NativePluginV1 *
terminal9_native_plugin_init_v1(const Terminal9NativeHostV1 *host)
{
    if (!host || host->abi_version != TERMINAL9_NATIVE_PLUGIN_ABI_VERSION ||
        host->struct_size < sizeof(Terminal9NativeHostV1) ||
        !host->close_window || !host->show_message || !host->add_menu ||
        !host->add_accelerator)
        return nullptr;
    return &plugin;
}
