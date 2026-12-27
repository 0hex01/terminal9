// Shared between terminal9.cpp and terminal9-prefs.cpp.
#pragma once

#include <gtk/gtk.h>

struct App {
    GtkWidget *window;
    GtkWidget *notebook;
};

extern App app;
extern GdkRGBA g_fg, g_bg;
extern char *g_bgimg;

enum ShortcutIdx {
    SC_NEW_TAB, SC_NEW_WINDOW, SC_CLOSE_PANE, SC_QUIT_WINDOW,
    SC_SPLIT_H, SC_SPLIT_V, SC_FOCUS_PANES,
    SC_COPY, SC_PASTE, SC_CLOSE_CHILD, SC_CLOSE_OTHER,
    SC_SELECT_TEXT,
    SC_ZOOM_IN, SC_ZOOM_OUT, SC_ZOOM_RESET,
    SC_PREFS, SC_FULLSCREEN, SC_ROLLUP,
    SC_COUNT
};

// settings (terminal9-prefs.cpp)
void load_appearance();
void apply_appearance_to(GtkWidget *leaf);
void load_shortcuts();
int  shortcut_for_event(GdkEventKey *ev);
void show_prefs();
void shortcuts_dialog();

// core (terminal9.cpp)
gboolean is_modifier_key(guint kv);
GList *page_leaves(GtkWidget *page);
GtkWidget *leaf_term(GtkWidget *leaf);
