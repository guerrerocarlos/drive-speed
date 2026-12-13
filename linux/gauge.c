#include "gauge.h"
#include <math.h>

typedef struct {
    gboolean writing;
    double speed;
    char value[32];
} Gauge;

static void text(cairo_t *cr, const char *label, double x, double y, int size, int width) {
    g_autoptr(PangoLayout) layout = pango_cairo_create_layout(cr);
    PangoFontDescription *font = pango_font_description_from_string("Sans");
    pango_font_description_set_absolute_size(font, size * PANGO_SCALE);
    pango_font_description_set_weight(font, PANGO_WEIGHT_MEDIUM);
    pango_layout_set_font_description(layout, font);
    pango_font_description_free(font);
    pango_layout_set_text(layout, label, -1);
    int w, h;
    pango_layout_get_pixel_size(layout, &w, &h);
    cairo_save(cr);
    cairo_translate(cr, x, y);
    if (w > width) cairo_scale(cr, (double)width / w, (double)width / w);
    cairo_move_to(cr, -w / 2., -h / 2.);
    pango_cairo_show_layout(cr, layout);
    cairo_restore(cr);
}

static gboolean draw(GtkWidget *widget, cairo_t *cr, gpointer data) {
    Gauge *g = data;
    double w = gtk_widget_get_allocated_width(widget);
    double h = gtk_widget_get_allocated_height(widget);
    double scale = MIN(w, h) / 256.;
    cairo_translate(cr, w / 2, h / 2);
    cairo_scale(cr, scale, scale);
    GdkRGBA tint;
    gdk_rgba_parse(&tint, g->writing ? "#ff9e45" : "#35e3c9");
    cairo_pattern_t *glow = cairo_pattern_create_radial(0, 0, 15, 0, 0, 128);
    cairo_pattern_add_color_stop_rgba(glow, 0, tint.red, tint.green, tint.blue, .08);
    cairo_pattern_add_color_stop_rgba(glow, 1, tint.red, tint.green, tint.blue, 0);
    cairo_set_source(cr, glow);
    cairo_paint(cr);
    cairo_pattern_destroy(glow);

    const double start = 140 * G_PI / 180, sweep = 260 * G_PI / 180;
    cairo_set_line_cap(cr, CAIRO_LINE_CAP_ROUND);
    cairo_set_line_width(cr, 11);
    cairo_set_source_rgba(cr, tint.red, tint.green, tint.blue, .18);
    cairo_arc(cr, 0, 0, 120, start, start + sweep);
    cairo_stroke(cr);
    if (g->speed > 0) {
        cairo_pattern_t *fill = cairo_pattern_create_linear(-110, 60, 30, -80);
        if (g->writing) cairo_pattern_add_color_stop_rgb(fill, 0, 1, .34, .27);
        else cairo_pattern_add_color_stop_rgb(fill, 0, .1, .56, 1);
        cairo_pattern_add_color_stop_rgb(fill, 1, tint.red, tint.green, tint.blue);
        cairo_set_source(cr, fill);
        cairo_arc(cr, 0, 0, 120, start, start + sweep * MIN(g->speed / 4000., 1.));
        cairo_stroke(cr);
        cairo_pattern_destroy(fill);
    }
    for (int i = 0; i <= 52; i++) {
        double a = start + i * sweep / 52;
        gboolean major = i % 4 == 0;
        double inner = major ? 97 : 102;
        cairo_set_line_width(cr, major ? 1.6 : 1);
        cairo_set_source_rgba(cr, 1, 1, 1, major ? .52 : .24);
        cairo_move_to(cr, inner * cos(a), inner * sin(a));
        cairo_line_to(cr, 106 * cos(a), 106 * sin(a));
        cairo_stroke(cr);
    }
    gdk_cairo_set_source_rgba(cr, &tint);
    text(cr, g->writing ? "↓ Write" : "↑ Read", 0, -43, 18, 140);
    cairo_set_source_rgb(cr, .98, .99, 1);
    text(cr, g->value, 0, 3, 51, 178);
    cairo_set_source_rgb(cr, .68, .72, .78);
    text(cr, "MB/s", 0, 49, 15, 120);
    text(cr, "0", -91, 97, 12, 40);
    text(cr, "4,000", 91, 97, 12, 46);
    return TRUE;
}

void gauge_set(GtkWidget *widget, double speed) {
    Gauge *g = g_object_get_data(G_OBJECT(widget), "gauge");
    g->speed = speed;
    g_snprintf(g->value, sizeof g->value, "%.*f", speed == 0 ? 0 : speed < 10 ? 2 : 1, speed);
    g_autofree char *name = g_strdup_printf("%s %s MB/s", g->writing ? "Write" : "Read", g->value);
    atk_object_set_name(gtk_widget_get_accessible(widget), name);
    gtk_widget_queue_draw(widget);
}

GtkWidget *gauge_new(gboolean writing) {
    GtkWidget *widget = gtk_drawing_area_new();
    gtk_widget_set_size_request(widget, 256, 256);
    Gauge *g = g_new0(Gauge, 1);
    g->writing = writing;
    g_object_set_data_full(G_OBJECT(widget), "gauge", g, g_free);
    g_signal_connect(widget, "draw", G_CALLBACK(draw), g);
    gauge_set(widget, 0);
    return widget;
}
