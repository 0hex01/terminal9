// ---------------------------------------------------- preferences & shortcuts
// Appearance (colors, background picture) + rebindable key bindings live here;
// shared state and core helpers come through terminal9-settings.h.
#include "terminal9-settings.h"
#include <vte/vte.h>
#include <glib/gstdio.h>
#include <errno.h>
#include <string.h>

// ------------------------------------------------------ user shortcuts
// Every rebindable key binding lives in g_sc. Both key handlers dispatch
// through shortcut_for_event(), so a user override applies everywhere the
// binding is checked. Bindings persist in ~/.config/terminal9/shortcuts.conf.

struct ShortcutAction {
    const char *id;          // key used in shortcuts.conf
    const char *label;       // description shown in the dialog / 9help
    const char *def;         // default binding, gtk accelerator format
    bool arrow_group = false;        // bound mods apply to all four arrow keys
    bool def_any_mods = false;       // default fires regardless of modifiers (F11)
    guint key = 0, key2 = 0; // key2: second accepted keyval (zoom '=' / '+')
    GdkModifierType mods = (GdkModifierType)0;
    bool any_mods = false;
};

// order must match the ShortcutIdx enum
static ShortcutAction g_sc[SC_COUNT] = {
    {"new-tab",     "New tab",                                "<Control><Shift>t"},
    {"new-window",  "New window",                             "<Control><Alt>n"},
    {"close-pane",  "Close pane / tab",                       "<Control><Shift>w"},
    {"quit-window", "Quit window",                            "<Control><Shift>q"},
    {"split-h",     "Split horizontally (side by side)",      "<Control><Shift>o"},
    {"split-v",     "Split vertically (top / bottom)",        "<Control><Shift>e"},
    {"focus-panes", "Move focus between panes",               "<Alt>Right", true},
    {"copy",        "Copy selection",                         "<Control><Shift>c"},
    {"paste",       "Paste",                                  "<Control><Shift>v"},
    {"close-child", "Close windows spawned from this window", "<Control><Shift>b"},
    {"close-other", "Close all other windows",                "<Control><Shift>n"},
    {"select-text", "Select text (arrows wrap across lines)", "<Shift>Right", true},
    {"zoom-in",     "Zoom in",                                "<Control>equal"},
    {"zoom-out",    "Zoom out",                               "<Control>minus"},
    {"zoom-reset",  "Reset zoom",                             "<Control>0"},
    {"prefs",       "Preferences",                            "<Control><Shift>p"},
    {"fullscreen",  "Fullscreen",                             "F11", false, true},
    {"rollup",      "Roll up to titlebar / restore",          "F12"},
};

static const GdkModifierType SC_MOD_MASK = static_cast<GdkModifierType>(
    GDK_CONTROL_MASK | GDK_SHIFT_MASK | GDK_MOD1_MASK);

static void shortcuts_reset()
{
    for (int i = 0; i < SC_COUNT; i++) {
        ShortcutAction &a = g_sc[i];
        guint k = 0;
        GdkModifierType m = (GdkModifierType)0;
        gtk_accelerator_parse(a.def, &k, &m);
        a.key = k;
        a.key2 = i == SC_ZOOM_IN ? GDK_KEY_plus : 0;
        a.mods = m;
        a.any_mods = a.def_any_mods;
    }
}

static gchar *shortcuts_path()
{
    return g_build_filename(g_get_user_config_dir(), "terminal9",
                            "shortcuts.conf", nullptr);
}

void load_shortcuts()
{
    shortcuts_reset();
    g_autofree gchar *path = shortcuts_path();
    g_autofree gchar *text = nullptr;
    if (!g_file_get_contents(path, &text, nullptr, nullptr))
        return;
    g_auto(GStrv) lines = g_strsplit(text, "\n", -1);
    for (gchar **lp = lines; *lp; lp++) {
        gchar *eq = strchr(*lp, '=');
        if (!eq) continue;
        *eq = '\0';
        const gchar *id = g_strstrip(*lp), *accel = g_strstrip(eq + 1);
        for (int i = 0; i < SC_COUNT; i++) {
            ShortcutAction &a = g_sc[i];
            if (strcmp(a.id, id)) continue;
            guint k = 0;
            GdkModifierType m = (GdkModifierType)0;
            gtk_accelerator_parse(accel, &k, &m);
            if (!k) break;
            a.key = k;
            a.key2 = 0;
            a.mods = m;
            a.any_mods = a.def_any_mods && !strcmp(accel, a.def);
            break;
        }
    }
}

static void save_shortcuts()
{
    GString *out = g_string_new(nullptr);
    for (int i = 0; i < SC_COUNT; i++) {
        const ShortcutAction &a = g_sc[i];
        g_autofree gchar *name = gtk_accelerator_name(a.key, a.mods);
        g_string_append_printf(out, "%s=%s\n", a.id, name);
    }
    g_autofree gchar *path = shortcuts_path();
    g_autofree gchar *dir = g_path_get_dirname(path);
    g_mkdir_with_parents(dir, 0700);
    g_file_set_contents(path, out->str, out->len, nullptr);
    g_string_free(out, TRUE);
}

// Returns the action index bound to this key event, or -1.
int shortcut_for_event(GdkEventKey *ev)
{
    GdkModifierType mask = static_cast<GdkModifierType>(ev->state & SC_MOD_MASK);
    for (int i = 0; i < SC_COUNT; i++) {
        const ShortcutAction &a = g_sc[i];
        if (a.arrow_group) {
            if (mask != a.mods) continue;
            switch (ev->keyval) {
            case GDK_KEY_Left: case GDK_KEY_Right:
            case GDK_KEY_Up:   case GDK_KEY_Down:
                return i;
            }
            continue;
        }
        if (!a.any_mods && mask != a.mods) continue;
        guint k = gdk_keyval_to_upper(ev->keyval);
        if (k == gdk_keyval_to_upper(a.key) ||
            (a.key2 && k == gdk_keyval_to_upper(a.key2)))
            return i;
    }
    return -1;
}

static gchar *appearance_path(const char *name)
{
    return g_build_filename(g_get_user_config_dir(), "terminal9", name, nullptr);
}

static gchar *read_appearance(const char *name)
{
    g_autofree gchar *path = appearance_path(name);
    gchar *value = nullptr;
    g_file_get_contents(path, &value, nullptr, nullptr);
    return value;
}

void load_appearance()
{
    auto load_color = [](const char *name, GdkRGBA &color) {
        g_autofree gchar *value = read_appearance(name);
        GdkRGBA parsed;
        if (value && gdk_rgba_parse(&parsed, value))
            color = parsed;
    };
    load_color("text-color", g_fg);
    load_color("background-color", g_bg);
    g_bgimg = read_appearance("background-picture");
    if (g_bgimg && !*g_bgimg)
        g_clear_pointer(&g_bgimg, g_free);
}

// Separate files let independent windows change different settings safely.
static void save_appearance(const char *name, const char *value)
{
    g_autofree gchar *path = appearance_path(name);
    g_autofree gchar *dir = g_path_get_dirname(path);
    if (g_mkdir_with_parents(dir, 0700) < 0) {
        g_warning("terminal9: cannot create %s: %s", dir, g_strerror(errno));
        return;
    }
    g_autoptr(GError) error = nullptr;
    if (!g_file_set_contents_full(path, value, -1, GFileSetContentsFlags(
            G_FILE_SET_CONTENTS_CONSISTENT | G_FILE_SET_CONTENTS_DURABLE), 0600, &error))
        g_warning("terminal9: cannot save %s: %s", name, error->message);
}

void apply_appearance_to(GtkWidget *leaf)
{
    GtkWidget *term = leaf_term(leaf);
    if (!term)
        return;
    VteTerminal *vte = VTE_TERMINAL(term);
    GtkWidget *da = GTK_WIDGET(g_object_get_data(G_OBJECT(leaf), "bgda"));

    if (g_bgimg && *g_bgimg && da) {
        GError *err = nullptr;
        GdkPixbuf *pb = gdk_pixbuf_new_from_file(g_bgimg, &err);
        if (pb) {
            cairo_surface_t *s = gdk_cairo_surface_create_from_pixbuf(pb, 1, nullptr);
            g_object_unref(pb);
            g_object_set_data_full(G_OBJECT(da), "img", s,
                                   (GDestroyNotify)cairo_surface_destroy);
            GdkRGBA tbg = g_bg;
            tbg.alpha = 0.0;                       // let the picture show through
            vte_terminal_set_colors(vte, &g_fg, &tbg, nullptr, 0);
            vte_terminal_set_clear_background(vte, FALSE);
            gtk_widget_queue_draw(da);
            return;
        }
        g_warning("terminal9: cannot load background image '%s': %s",
                  g_bgimg, err ? err->message : "unknown error");
        if (err)
            g_error_free(err);
    }
    if (da) {
        g_object_set_data(G_OBJECT(da), "img", nullptr);
        gtk_widget_queue_draw(da);
    }
    vte_terminal_set_clear_background(vte, TRUE);
    vte_terminal_set_colors(vte, &g_fg, &g_bg, nullptr, 0);
}

static void apply_appearance_all()
{
    if (!app.notebook)
        return;
    GtkNotebook *nb = GTK_NOTEBOOK(app.notebook);
    gint n = gtk_notebook_get_n_pages(nb);
    for (gint i = 0; i < n; i++) {
        GList *l = page_leaves(gtk_notebook_get_nth_page(nb, i));
        for (GList *p = l; p; p = p->next)
            apply_appearance_to(GTK_WIDGET(p->data));
        g_list_free(l);
    }
}

// ------------------------------------------------------------ prefs win

static GtkWidget *prefs_win = nullptr;

static void set_background_picture(GtkWidget *clear, gchar *path)
{
    g_free(g_bgimg);
    g_bgimg = path;
    auto *name = GTK_LABEL(g_object_get_data(G_OBJECT(clear), "picture-name"));
    g_autofree gchar *base = path ? g_path_get_basename(path) : nullptr;
    gtk_label_set_text(name, base ? base : "None");
    gtk_widget_set_visible(clear, path != nullptr);
    save_appearance("background-picture", path ? path : "");
    apply_appearance_all();
}

void show_prefs()
{
    if (prefs_win) {
        gtk_window_present(GTK_WINDOW(prefs_win));
        return;
    }

    prefs_win = gtk_window_new(GTK_WINDOW_TOPLEVEL);
    gtk_window_set_title(GTK_WINDOW(prefs_win), "terminal9 Preferences");
    gtk_window_set_transient_for(GTK_WINDOW(prefs_win), GTK_WINDOW(app.window));
    gtk_window_set_default_size(GTK_WINDOW(prefs_win), 420, -1);
    gtk_container_set_border_width(GTK_CONTAINER(prefs_win), 12);
    g_signal_connect(prefs_win, "delete-event",
                     G_CALLBACK(+[](GtkWidget *w, GdkEvent *, gpointer) -> gboolean {
                         gtk_widget_hide(w);
                         return TRUE;
                     }), nullptr);
    g_signal_connect(prefs_win, "destroy",
                     G_CALLBACK(+[](GtkWidget *, gpointer) {
                         prefs_win = nullptr;
                     }), nullptr);

    GtkWidget *grid = gtk_grid_new();
    gtk_grid_set_row_spacing(GTK_GRID(grid), 10);
    gtk_grid_set_column_spacing(GTK_GRID(grid), 12);
    gtk_container_add(GTK_CONTAINER(prefs_win), grid);

    // text color
    GtkWidget *l1 = gtk_label_new("Text color");
    gtk_widget_set_halign(l1, GTK_ALIGN_START);
    GtkWidget *fgb = gtk_color_button_new_with_rgba(&g_fg);
    gtk_widget_set_hexpand(fgb, TRUE);
    gtk_grid_attach(GTK_GRID(grid), l1,  0, 0, 1, 1);
    gtk_grid_attach(GTK_GRID(grid), fgb, 1, 0, 2, 1);
    g_signal_connect(fgb, "color-set",
                     G_CALLBACK(+[](GtkColorButton *b, gpointer) {
                         gtk_color_chooser_get_rgba(GTK_COLOR_CHOOSER(b), &g_fg);
                         g_autofree gchar *value = gdk_rgba_to_string(&g_fg);
                         save_appearance("text-color", value);
                         apply_appearance_all();
                     }), nullptr);

    // background color (alpha allowed for translucency)
    GtkWidget *l2 = gtk_label_new("Background color");
    gtk_widget_set_halign(l2, GTK_ALIGN_START);
    GtkWidget *bgb = gtk_color_button_new_with_rgba(&g_bg);
    gtk_color_chooser_set_use_alpha(GTK_COLOR_CHOOSER(bgb), TRUE);
    gtk_grid_attach(GTK_GRID(grid), l2,  0, 1, 1, 1);
    gtk_grid_attach(GTK_GRID(grid), bgb, 1, 1, 2, 1);
    g_signal_connect(bgb, "color-set",
                     G_CALLBACK(+[](GtkColorButton *b, gpointer) {
                         gtk_color_chooser_get_rgba(GTK_COLOR_CHOOSER(b), &g_bg);
                         g_autofree gchar *value = gdk_rgba_to_string(&g_bg);
                         save_appearance("background-color", value);
                         apply_appearance_all();
                     }), nullptr);

    // background picture: "Choose picture..." opens a dialog with a
    // dedicated "No picture" button; current filename shown beside it
    GtkWidget *l3 = gtk_label_new("Background picture");
    gtk_widget_set_halign(l3, GTK_ALIGN_START);
    GtkWidget *picbtn = gtk_button_new_with_label("Choose picture…");
    GtkWidget *pname = gtk_label_new("None");
    gtk_label_set_ellipsize(GTK_LABEL(pname), PANGO_ELLIPSIZE_START);
    gtk_widget_set_halign(pname, GTK_ALIGN_START);
    gtk_widget_set_hexpand(pname, TRUE);
    if (g_bgimg) {
        g_autofree gchar *base = g_path_get_basename(g_bgimg);
        gtk_label_set_text(GTK_LABEL(pname), base);
    }
    gtk_grid_attach(GTK_GRID(grid), l3,     0, 2, 1, 1);
    gtk_grid_attach(GTK_GRID(grid), picbtn, 1, 2, 1, 1);
    gtk_grid_attach(GTK_GRID(grid), pname,  2, 2, 1, 1);
    GtkWidget *clear = gtk_button_new_with_label("No picture");
    gtk_grid_attach(GTK_GRID(grid), clear, 1, 3, 1, 1);
    gtk_widget_set_no_show_all(clear, TRUE);
    gtk_widget_set_visible(clear, g_bgimg != nullptr);
    g_object_set_data(G_OBJECT(clear), "picture-name", pname);
    g_signal_connect(clear, "clicked", G_CALLBACK(+[](GtkWidget *btn, gpointer) {
        set_background_picture(btn, nullptr);
    }), nullptr);

    enum { RESP_NO_PIC = 1 };
    g_signal_connect(picbtn, "clicked",
                     G_CALLBACK(+[](GtkButton *, gpointer clear_button) {
                         GtkWidget *d = gtk_file_chooser_dialog_new(
                             "Background picture",
                             prefs_win ? GTK_WINDOW(prefs_win) : nullptr,
                             GTK_FILE_CHOOSER_ACTION_OPEN,
                             "_No picture", RESP_NO_PIC,
                             "_Cancel",     GTK_RESPONSE_CANCEL,
                             "_Open",       GTK_RESPONSE_ACCEPT,
                             nullptr);
                         GtkFileFilter *flt = gtk_file_filter_new();
                         gtk_file_filter_add_mime_type(flt, "image/*");
                         gtk_file_filter_set_name(flt, "Images");
                         gtk_file_chooser_add_filter(GTK_FILE_CHOOSER(d), flt);
                         if (g_bgimg)
                             gtk_file_chooser_set_filename(GTK_FILE_CHOOSER(d), g_bgimg);
                         g_signal_connect(d, "response",
                             G_CALLBACK(+[](GtkDialog *dlg, gint resp, gpointer clear) {
                                 if (resp == GTK_RESPONSE_ACCEPT)
                                     set_background_picture(GTK_WIDGET(clear),
                                         gtk_file_chooser_get_filename(GTK_FILE_CHOOSER(dlg)));
                                 else if (resp == RESP_NO_PIC)
                                     set_background_picture(GTK_WIDGET(clear), nullptr);
                                 gtk_widget_destroy(GTK_WIDGET(dlg));
                             }), clear_button);
                         gtk_widget_show_all(d);
                     }), clear);

    gtk_widget_show_all(prefs_win);
}

// Help -> Shortcuts: list the effective bindings; click a binding to rebind
// it. Save writes ~/.config/terminal9/shortcuts.conf; Delete removes the file
// and restores the defaults. 9help reads the same file.
static GtkWidget *g_sc_buttons[SC_COUNT];
static int g_sc_capturing = -1;

// "Ctrl+Shift+T" style text for the current binding; arrow groups end in "Arrow"
static gchar *sc_display_label(const ShortcutAction &a)
{
    g_autofree gchar *l = gtk_accelerator_get_label(a.key, a.mods);
    if (!a.arrow_group) return g_steal_pointer(&l);
    gchar *p = strrchr(l, '+');
    if (p) return g_strdup_printf("%.*s+Arrow", (int)(p - l), l);
    return g_strdup("Arrow"); // bare arrow key, no modifiers
}

static void sc_row_refresh(int i)
{
    if (!g_sc_buttons[i]) return;
    g_autofree gchar *l = sc_display_label(g_sc[i]);
    gtk_button_set_label(GTK_BUTTON(g_sc_buttons[i]), l);
}

static gboolean sc_capture_key(GtkWidget *btn, GdkEventKey *ev, gpointer idx_p)
{
    int i = GPOINTER_TO_INT(idx_p);
    if (g_sc_capturing != i) return FALSE;
    if (ev->keyval == GDK_KEY_Escape) {              // cancel the capture
        g_sc_capturing = -1;
        sc_row_refresh(i);
        return TRUE;
    }
    if (is_modifier_key(ev->keyval)) return TRUE;    // keep waiting
    if (g_sc[i].arrow_group &&
        ev->keyval != GDK_KEY_Left && ev->keyval != GDK_KEY_Right &&
        ev->keyval != GDK_KEY_Up   && ev->keyval != GDK_KEY_Down) {
        gtk_button_set_label(GTK_BUTTON(btn), "Press an arrow key combo");
        return TRUE;
    }
    g_sc[i].mods = static_cast<GdkModifierType>(ev->state & SC_MOD_MASK);
    if (!g_sc[i].arrow_group) {
        g_sc[i].key = ev->keyval;
        g_sc[i].key2 = 0;
    }
    g_sc[i].any_mods = false;
    g_sc_capturing = -1;
    sc_row_refresh(i);
    return TRUE;
}

static void sc_capture_start(GtkWidget *btn, gpointer idx_p)
{
    int i = GPOINTER_TO_INT(idx_p);
    if (g_sc_capturing >= 0 && g_sc_capturing != i)
        sc_row_refresh(g_sc_capturing);              // abandon the previous row
    g_sc_capturing = i;
    gtk_button_set_label(GTK_BUTTON(btn), "Press keys… (Esc cancels)");
    gtk_widget_grab_focus(btn);
}

static void sc_dialog_response(GtkWidget *dlg, gint rid, gpointer)
{
    if (rid == GTK_RESPONSE_ACCEPT) {                // Save
        save_shortcuts();
        return;
    }
    if (rid == GTK_RESPONSE_REJECT) {                // Delete: drop all overrides
        g_sc_capturing = -1;
        g_autofree gchar *path = shortcuts_path();
        g_unlink(path);
        shortcuts_reset();
        for (int i = 0; i < SC_COUNT; i++) sc_row_refresh(i);
        return;
    }
    memset(g_sc_buttons, 0, sizeof g_sc_buttons);
    gtk_widget_destroy(dlg);
}

void shortcuts_dialog()
{
    memset(g_sc_buttons, 0, sizeof g_sc_buttons);
    g_sc_capturing = -1;
    GtkWidget *dlg = gtk_dialog_new_with_buttons(
        "Keyboard Shortcuts", GTK_WINDOW(app.window),
        static_cast<GtkDialogFlags>(GTK_DIALOG_MODAL | GTK_DIALOG_DESTROY_WITH_PARENT),
        "_Save",    GTK_RESPONSE_ACCEPT,
        "_Delete",  GTK_RESPONSE_REJECT,
        "_Close",   GTK_RESPONSE_CLOSE, nullptr);

    static const char *fixed[][2] = {
        {"Esc",          "Clear selection or cancel a Terminal9 password prompt"},
        {"Middle-click", "Paste the primary selection"},
        {"Shift+Insert", "Paste the clipboard"},
        {"Up / Down Arrow", "Browse command history"},
        {"Right Arrow",  "Accept one suggested history character in Bash"},
        {"exit",         "Close pane / tab / window"},
    };

    GtkWidget *grid = gtk_grid_new();
    gtk_grid_set_row_spacing(GTK_GRID(grid), 6);
    gtk_grid_set_column_spacing(GTK_GRID(grid), 24);
    gtk_container_set_border_width(GTK_CONTAINER(grid), 16);
    int row = 0;
    for (int i = 0; i < SC_COUNT; i++, row++) {
        GtkWidget *b = gtk_button_new();
        gtk_widget_set_halign(b, GTK_ALIGN_START);
        gtk_widget_set_can_focus(b, TRUE);
        g_sc_buttons[i] = b;
        sc_row_refresh(i);
        g_signal_connect(b, "clicked", G_CALLBACK(sc_capture_start),
                         GINT_TO_POINTER(i));
        g_signal_connect(b, "key-press-event", G_CALLBACK(sc_capture_key),
                         GINT_TO_POINTER(i));
        gtk_grid_attach(GTK_GRID(grid), b, 0, row, 1, 1);

        GtkWidget *d = gtk_label_new(g_sc[i].label);
        gtk_widget_set_halign(d, GTK_ALIGN_START);
        gtk_grid_attach(GTK_GRID(grid), d, 1, row, 1, 1);
    }
    for (int i = 0; i < (int)G_N_ELEMENTS(fixed); i++, row++) {
        GtkWidget *k = gtk_label_new(nullptr);
        gchar *mk = g_markup_printf_escaped("<b><tt>%s</tt></b>", fixed[i][0]);
        gtk_label_set_markup(GTK_LABEL(k), mk);
        g_free(mk);
        gtk_widget_set_halign(k, GTK_ALIGN_START);
        gtk_grid_attach(GTK_GRID(grid), k, 0, row, 1, 1);

        GtkWidget *d = gtk_label_new(fixed[i][1]);
        gtk_widget_set_halign(d, GTK_ALIGN_START);
        gtk_grid_attach(GTK_GRID(grid), d, 1, row, 1, 1);
    }

    g_autofree gchar *conf = shortcuts_path();
    g_autofree gchar *hint = g_markup_printf_escaped(
        "<small>Click a shortcut to rebind it. Save stores your keys in\n"
        "<tt>%s</tt>; Delete removes them and restores the defaults.</small>",
        conf);
    GtkWidget *hl = gtk_label_new(nullptr);
    gtk_label_set_markup(GTK_LABEL(hl), hint);
    gtk_label_set_xalign(GTK_LABEL(hl), 0);
    gtk_widget_set_margin_start(hl, 16);
    gtk_widget_set_margin_end(hl, 16);
    gtk_widget_set_margin_bottom(hl, 8);

    GtkWidget *area = gtk_dialog_get_content_area(GTK_DIALOG(dlg));
    gtk_box_pack_start(GTK_BOX(area), grid, TRUE, TRUE, 0);
    gtk_box_pack_start(GTK_BOX(area), hl, FALSE, FALSE, 0);
    gtk_widget_show_all(dlg);
    g_signal_connect(dlg, "response", G_CALLBACK(sc_dialog_response), nullptr);
}
