#include "dashboard.h"
#include <glib/gstdio.h>

static void snapshot(Dashboard *app, const char *name) {
    GtkWidget *w = app->window;
    g_autoptr(GdkPixbuf) image = gdk_pixbuf_get_from_window(gtk_widget_get_window(w),
        0, 0, gtk_widget_get_allocated_width(w), gtk_widget_get_allocated_height(w));
    g_assert_true(gdk_pixbuf_save(image, name, "png", NULL, NULL));
}

static gboolean exercise(gpointer data) {
    static int step;
    Dashboard *app = data;
    if (app->cancel) return G_SOURCE_CONTINUE;
    const char *status = gtk_label_get_text(GTK_LABEL(app->status));
    g_print("%s\n", status);
    switch (step++) {
        case 0:
            g_assert_cmpstr(status, ==, "Reads 1 GB, then writes 1 GB");
            snapshot(app, "ready.png");
            gtk_combo_box_set_active(GTK_COMBO_BOX(app->size), 0);
            g_assert_cmpstr(gtk_label_get_text(GTK_LABEL(app->status)), ==, "Reads 64 MB, then writes 64 MB");
            gtk_button_clicked(GTK_BUTTON(app->run));
            g_assert_nonnull(app->cancel);
            g_assert_false(gtk_widget_is_sensitive(app->size));
            break;
        case 1:
            g_assert_true(g_str_has_prefix(status, "Test complete"));
            g_assert_true(gtk_widget_is_sensitive(app->folder));
            g_assert_cmpstr(atk_object_get_name(gtk_widget_get_accessible(app->read)), !=, "Read 0 MB/s");
            g_assert_cmpstr(atk_object_get_name(gtk_widget_get_accessible(app->write)), !=, "Write 0 MB/s");
            break;
        case 2:
            snapshot(app, "complete.png");
            gtk_button_clicked(GTK_BUTTON(app->run));
            gtk_button_clicked(GTK_BUTTON(app->run));
            break;
        case 3:
            g_assert_cmpstr(status, ==, "Test stopped");
            gtk_button_clicked(GTK_BUTTON(app->run));
            gtk_window_close(GTK_WINDOW(app->window));
            return G_SOURCE_REMOVE;
    }
    return G_SOURCE_CONTINUE;
}

int main(int argc, char **argv) {
    gtk_init(&argc, &argv);
    g_autofree char *folder = g_dir_make_tmp("drive-speed-ui-XXXXXX", NULL);
    g_assert_nonnull(folder);
    Dashboard app = {0};
    dashboard_init(&app);
    g_assert_true(gtk_file_chooser_set_filename(GTK_FILE_CHOOSER(app.folder), folder));
    g_timeout_add(350, exercise, &app);
    gtk_main();
    g_assert_null(app.cancel);
    g_assert_cmpint(g_rmdir(folder), ==, 0);
}
