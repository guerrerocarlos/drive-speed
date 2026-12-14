#include "dashboard.h"
#include "gauge.h"

static const struct { const char *label; gint64 bytes; } sizes[] = {
    {"64 MB", 64000000}, {"256 MB", 256000000}, {"1 GB", 1000000000},
    {"4 GB", 4000000000LL}, {"8 GB", 8000000000LL}
};

typedef struct {
    Dashboard *app;
    char *folder;
    gint64 size;
    GMutex lock;
    Sample latest;
    double read, write;
    Result result;
    guint timer;
} Run;

static void progress(const Sample *sample, gpointer data) {
    Run *run = data;
    g_mutex_lock(&run->lock);
    run->latest = *sample;
    if (sample->phase == READ_TEST) run->read = sample->speed;
    if (sample->phase == WRITE_TEST) run->write = sample->speed;
    g_mutex_unlock(&run->lock);
}

static void worker(GTask *task, gpointer source, gpointer data, GCancellable *cancel) {
    (void)source;
    Run *run = data;
    GError *error = NULL;
    if (benchmark(run->folder, run->size, cancel, progress, run, &run->result, &error))
        g_task_return_boolean(task, TRUE);
    else
        g_task_return_error(task, error);
}

static void free_run(gpointer data) {
    Run *run = data;
    g_mutex_clear(&run->lock);
    g_free(run->folder);
    g_free(run);
}

static gboolean refresh(gpointer data) {
    GTask *task = data;
    Run *run = g_task_get_task_data(task);
    Dashboard *app = run->app;
    g_mutex_lock(&run->lock);
    Sample s = run->latest;
    double read = run->read, write = run->write;
    g_mutex_unlock(&run->lock);
    if (!s.total || g_cancellable_is_cancelled(app->cancel)) return G_SOURCE_CONTINUE;
    gauge_set(app->read, read);
    gauge_set(app->write, write);
    const char *phases[] = {"Preparing", "Reading", "Writing"};
    g_autofree char *status = g_strdup_printf("%s  ·  %.0f of %.0f MB",
        phases[s.phase], s.bytes / 1e6, s.total / 1e6);
    gtk_label_set_text(GTK_LABEL(app->status), status);
    return G_SOURCE_CONTINUE;
}

static void controls(Dashboard *app, gboolean running) {
    gtk_widget_set_sensitive(app->folder, !running);
    gtk_widget_set_sensitive(app->size, !running);
    gtk_widget_set_sensitive(app->run, TRUE);
    gtk_widget_set_name(app->run, running ? "stop" : "start");
    gtk_button_set_label(GTK_BUTTON(app->run), running ? "Stop Test" : "Start Test");
    gtk_image_set_from_icon_name(GTK_IMAGE(gtk_button_get_image(GTK_BUTTON(app->run))),
        running ? "media-playback-stop-symbolic" : "media-playback-start-symbolic", GTK_ICON_SIZE_BUTTON);
}

static void finished(GObject *source, GAsyncResult *res, gpointer data) {
    (void)source;
    Dashboard *app = data;
    GTask *task = G_TASK(res);
    Run *run = g_task_get_task_data(task);
    g_source_remove(run->timer);
    refresh(task);
    g_clear_object(&app->cancel);
    if (app->closing) {
        gtk_widget_destroy(app->window);
        return;
    }
    controls(app, FALSE);
    g_autoptr(GError) error = NULL;
    if (g_task_propagate_boolean(task, &error)) {
        g_autofree char *status = g_strdup_printf("Test complete in %.2f s%s", run->result.elapsed,
            run->result.buffered ? "  ·  Buffered I/O may inflate speeds" : "");
        gtk_label_set_text(GTK_LABEL(app->status), status);
    } else {
        gtk_label_set_text(GTK_LABEL(app->status),
            g_error_matches(error, G_IO_ERROR, G_IO_ERROR_CANCELLED) ? "Test stopped" : error->message);
    }
}

static void space_ready(GObject *source, GAsyncResult *res, gpointer data) {
    g_autoptr(GtkLabel) label = data;
    g_autoptr(GFileInfo) info = g_file_query_filesystem_info_finish(G_FILE(source), res, NULL);
    // A slow network mount can reply after the user picks a different folder.
    if (source != g_object_get_data(G_OBJECT(label), "location") ||
        !info || !g_file_info_has_attribute(info, G_FILE_ATTRIBUTE_FILESYSTEM_FREE)) return;
    g_autofree char *space = g_format_size(g_file_info_get_attribute_uint64(info, G_FILE_ATTRIBUTE_FILESYSTEM_FREE));
    g_autofree char *caption = g_strdup_printf("Test folder  ·  %s available", space);
    gtk_label_set_text(label, caption);
}

static void reset(GtkWidget *widget, Dashboard *app) {
    int index = gtk_combo_box_get_active(GTK_COMBO_BOX(app->size));
    if (app->cancel || index < 0) return;
    gauge_set(app->read, 0);
    gauge_set(app->write, 0);
    g_autofree char *text = g_strdup_printf("Reads %s, then writes %s", sizes[index].label, sizes[index].label);
    gtk_label_set_text(GTK_LABEL(app->status), text);
    if (widget == app->folder || !widget) {
        g_autoptr(GFile) file = gtk_file_chooser_get_file(GTK_FILE_CHOOSER(app->folder));
        gtk_label_set_text(GTK_LABEL(app->location), "Test folder");
        g_object_set_data(G_OBJECT(app->location), "location", NULL);
        gtk_widget_set_tooltip_text(app->folder, NULL);
        if (!file) return;
        g_autofree char *path = g_file_get_parse_name(file);
        gtk_widget_set_tooltip_text(app->folder, path);
        g_object_set_data_full(G_OBJECT(app->location), "location", g_object_ref(file), g_object_unref);
        g_file_query_filesystem_info_async(file, G_FILE_ATTRIBUTE_FILESYSTEM_FREE, G_PRIORITY_DEFAULT,
            NULL, space_ready, g_object_ref(app->location));
    }
}

static void toggle(GtkWidget *widget, Dashboard *app) {
    if (app->cancel) {
        g_cancellable_cancel(app->cancel);
        gtk_widget_set_sensitive(app->run, FALSE);
        gtk_label_set_text(GTK_LABEL(app->status), "Stopping…");
        return;
    }
    char *path = gtk_file_chooser_get_filename(GTK_FILE_CHOOSER(app->folder));
    if (!path) {
        gtk_label_set_text(GTK_LABEL(app->status), "Choose a writable folder on a mounted drive.");
        return;
    }
    reset(widget, app);
    Run *run = g_new0(Run, 1);
    run->app = app;
    g_mutex_init(&run->lock);
    run->folder = path;
    run->size = sizes[gtk_combo_box_get_active(GTK_COMBO_BOX(app->size))].bytes;
    app->cancel = g_cancellable_new();
    gtk_widget_grab_focus(app->run);
    controls(app, TRUE);
    gtk_label_set_text(GTK_LABEL(app->status), "Preparing…");
    g_autoptr(GTask) task = g_task_new(NULL, app->cancel, finished, app);
    g_task_set_task_data(task, run, free_run);
    run->timer = g_timeout_add(60, refresh, task);
    g_task_run_in_thread(task, worker);
}

static gboolean shortcut(GtkWidget *widget, GdkEventKey *event, Dashboard *app) {
    if (app->cancel && event->keyval == GDK_KEY_Escape) {
        toggle(widget, app);
        return TRUE;
    }
    return FALSE;
}

static gboolean closing(GtkWidget *widget, GdkEvent *event, Dashboard *app) {
    (void)event;
    if (!app->cancel) return FALSE;
    app->closing = TRUE;
    toggle(widget, app);
    return TRUE;
}

static void help(GtkButton *button, Dashboard *app) {
    (void)button;
    GtkWidget *dialog = gtk_message_dialog_new(GTK_WINDOW(app->window),
        GTK_DIALOG_MODAL | GTK_DIALOG_DESTROY_WITH_PARENT, GTK_MESSAGE_INFO,
        GTK_BUTTONS_CLOSE, "Drive Speed   v" VERSION);
    gtk_message_dialog_format_secondary_text(GTK_MESSAGE_DIALOG(dialog), "%s",
        "Choose a writable folder on a mounted drive. Press Space or Start Test. "
        "Allow 32 MB of extra free space.\n\n"
        "Drive Speed prepares a temporary file at the selected size, then measures "
        "a full read and a full write including the final flush. Preparation is excluded "
        "from both speeds. The file is removed automatically.\n\n"
        "The gauges stop at 4,000 MB/s. The numbers show the full averages. "
        "Drive and system caches can affect results.");
    GtkWidget *link = gtk_link_button_new_with_label(
        "https://github.com/guerrerocarlos/drive-speed/releases/latest", "Get the latest version");
    gtk_container_add(GTK_CONTAINER(gtk_message_dialog_get_message_area(GTK_MESSAGE_DIALOG(dialog))), link);
    gtk_widget_show(link);
    g_signal_connect_swapped(dialog, "response", G_CALLBACK(gtk_widget_destroy), dialog);
    gtk_widget_show(dialog);
}

static void add(GtkWidget *box, GtkWidget *child, gboolean expand) {
    gtk_box_pack_start(GTK_BOX(box), child, expand, TRUE, 0);
}

static GtkWidget *field(GtkWidget *label, GtkWidget *control) {
    GtkWidget *box = gtk_box_new(GTK_ORIENTATION_VERTICAL, 5);
    gtk_label_set_xalign(GTK_LABEL(label), 0);
    gtk_label_set_mnemonic_widget(GTK_LABEL(label), control);
    add(box, label, FALSE);
    add(box, control, FALSE);
    return box;
}

void dashboard_init(Dashboard *app) {
    GtkWidget *window = app->window = gtk_window_new(GTK_WINDOW_TOPLEVEL);
    gtk_window_set_title(GTK_WINDOW(window), "Drive Speed");
    gtk_window_set_icon_name(GTK_WINDOW(window), "drive-speed");
    gtk_window_set_default_size(GTK_WINDOW(window), 640, 490);
    gtk_widget_set_name(window, "dashboard");
    g_signal_connect(window, "delete-event", G_CALLBACK(closing), app);
    g_signal_connect(window, "key-press-event", G_CALLBACK(shortcut), app);
    g_signal_connect(window, "destroy", G_CALLBACK(gtk_main_quit), NULL);

    GtkWidget *box = gtk_box_new(GTK_ORIENTATION_VERTICAL, 14);
    gtk_container_set_border_width(GTK_CONTAINER(box), 22);
    gtk_container_add(GTK_CONTAINER(window), box);
    GtkWidget *header = gtk_box_new(GTK_ORIENTATION_HORIZONTAL, 10);
    GtkWidget *title = gtk_label_new("Drive Speed");
    gtk_widget_set_name(title, "title");
    gtk_label_set_xalign(GTK_LABEL(title), 0);
    add(header, title, TRUE);
    add(header, gtk_label_new("v" VERSION), FALSE);
    GtkWidget *info = gtk_button_new_from_icon_name("dialog-information-symbolic", GTK_ICON_SIZE_BUTTON);
    gtk_button_set_relief(GTK_BUTTON(info), GTK_RELIEF_NONE);
    gtk_widget_set_tooltip_text(info, "How it works and updates");
    g_signal_connect(info, "clicked", G_CALLBACK(help), app);
    add(header, info, FALSE);
    add(box, header, FALSE);

    GtkWidget *fields = gtk_box_new(GTK_ORIENTATION_HORIZONTAL, 16);
    app->folder = gtk_file_chooser_button_new("Choose a folder on the drive", GTK_FILE_CHOOSER_ACTION_SELECT_FOLDER);
    gtk_file_chooser_set_filename(GTK_FILE_CHOOSER(app->folder), g_get_home_dir());
    gtk_file_chooser_button_set_width_chars(GTK_FILE_CHOOSER_BUTTON(app->folder), 24);
    app->location = gtk_label_new("Test folder");
    add(fields, field(app->location, app->folder), TRUE);
    app->size = gtk_combo_box_text_new();
    for (size_t i = 0; i < G_N_ELEMENTS(sizes); i++)
        gtk_combo_box_text_append_text(GTK_COMBO_BOX_TEXT(app->size), sizes[i].label);
    gtk_combo_box_set_active(GTK_COMBO_BOX(app->size), 2);
    gtk_widget_set_size_request(app->size, 152, -1);
    add(fields, field(gtk_label_new("Test size"), app->size), FALSE);
    add(box, fields, FALSE);

    GtkWidget *gauges = gtk_box_new(GTK_ORIENTATION_HORIZONTAL, 12);
    gtk_box_set_homogeneous(GTK_BOX(gauges), TRUE);
    add(gauges, app->read = gauge_new(FALSE), TRUE);
    add(gauges, app->write = gauge_new(TRUE), TRUE);
    add(box, gauges, TRUE);

    app->run = gtk_button_new();
    gtk_button_set_image(GTK_BUTTON(app->run), gtk_image_new());
    gtk_button_set_always_show_image(GTK_BUTTON(app->run), TRUE);
    gtk_widget_set_size_request(app->run, 184, 44);
    gtk_widget_set_halign(app->run, GTK_ALIGN_CENTER);
    add(box, app->run, FALSE);
    controls(app, FALSE);
    app->status = gtk_label_new(NULL);
    gtk_label_set_line_wrap(GTK_LABEL(app->status), TRUE);
    gtk_label_set_max_width_chars(GTK_LABEL(app->status), 68);
    gtk_label_set_justify(GTK_LABEL(app->status), GTK_JUSTIFY_CENTER);
    add(box, app->status, FALSE);
    reset(NULL, app);
    g_signal_connect(app->folder, "file-set", G_CALLBACK(reset), app);
    g_signal_connect(app->size, "changed", G_CALLBACK(reset), app);
    g_signal_connect(app->run, "clicked", G_CALLBACK(toggle), app);

    g_object_set(gtk_settings_get_default(), "gtk-application-prefer-dark-theme", TRUE, NULL);
    g_autoptr(GtkCssProvider) css = gtk_css_provider_new();
    gtk_css_provider_load_from_data(css,
        "#dashboard {background:linear-gradient(150deg,#20242e,#11141a);color:#b4bfce;font-size:14px;}"
        "#title {color:#f6f8ff;font-size:23px;font-weight:bold;}"
        "#dashboard button {color:#eff3fc;box-shadow:none;text-shadow:none;}"
        "#dashboard combobox button {background:#2b313e;border:1px solid #424959;"
        "border-radius:10px;padding:6px 12px;font-size:16px;}"
        "#dashboard combobox button:hover {background:#363e50;}"
        "#start,#stop {background:#176cd6;border:none;border-radius:24px;font-size:17px;font-weight:bold;}"
        "#start:hover {background:#287fee;}"
        "#stop {background:#c53c39;} #stop:hover {background:#de4946;}"
        "#dashboard button:disabled {opacity:.65;}", -1, NULL);
    gtk_style_context_add_provider_for_screen(gtk_widget_get_screen(window),
        GTK_STYLE_PROVIDER(css), GTK_STYLE_PROVIDER_PRIORITY_APPLICATION);
    gtk_widget_show_all(window);
    gtk_widget_grab_focus(app->run);
}
