#include "benchmark.h"
#include <glib/gstdio.h>

typedef struct {
    GCancellable *cancel;
    gboolean stop;
    gint64 size, bytes[2];
    double rates[2];
    Phase phase;
} Capture;

static void capture(const Sample *s, gpointer data) {
    Capture *c = data;
    g_assert_cmpint(s->total, ==, c->size);
    if (s->phase != c->phase) {
        g_assert_cmpint(s->phase, ==, c->phase + 1);
        g_assert_cmpint(c->bytes[c->phase], ==, c->size);
        c->phase = s->phase;
    }
    g_assert_cmpint(s->bytes, >=, c->bytes[s->phase]);
    g_assert_cmpint(s->bytes, <=, s->total);
    c->bytes[s->phase] = s->bytes;
    c->rates[s->phase] = s->speed;
    if (c->stop && s->phase == WRITE_TEST && s->bytes == s->total) g_cancellable_cancel(c->cancel);
}

int main(void) {
    g_autofree char *folder = g_dir_make_tmp("drive-speed-test-XXXXXX", NULL);
    g_assert_nonnull(folder);
    g_autofree char *existing = g_build_filename(folder, "keep", NULL);
    g_assert_true(g_file_set_contents(existing, "unchanged", -1, NULL));
    g_autoptr(GCancellable) cancel = g_cancellable_new();
    Result r;
    GError *error = NULL;
    const gint64 size = 65000123; // force the direct I/O tail fallback on Linux
    Capture c = {.cancel = cancel, .size = size};
    g_assert_true(benchmark(folder, size, cancel, capture, &c, &r, &error));
    g_assert_no_error(error);
    g_assert_cmpint(c.bytes[WRITE_TEST], ==, size);
    g_assert_cmpint(c.bytes[READ_TEST], ==, size);
    g_assert_cmpfloat(c.rates[READ_TEST], >, 0);
    g_assert_cmpfloat(c.rates[WRITE_TEST], >, 0);
    g_assert_cmpfloat(r.elapsed, >, 0);
    g_print("Write %.1f MB/s, read %.1f MB/s, %.2f seconds, buffered=%d\n",
            c.rates[WRITE_TEST], c.rates[READ_TEST], r.elapsed, r.buffered);

    g_assert_false(benchmark(existing, size, cancel, capture, &c, &r, &error));
    g_assert_error(error, G_IO_ERROR, G_IO_ERROR_NOT_DIRECTORY);
    g_clear_error(&error);
    g_assert_false(benchmark(folder, G_MAXINT64, cancel, capture, &c, &r, &error));
    g_assert_error(error, G_IO_ERROR, G_IO_ERROR_NO_SPACE);
    g_clear_error(&error);
    c = (Capture){.cancel = cancel, .size = size, .stop = TRUE};
    g_assert_false(benchmark(folder, size, cancel, capture, &c, &r, &error));
    g_assert_error(error, G_IO_ERROR, G_IO_ERROR_CANCELLED);
    g_assert_cmpint(c.bytes[WRITE_TEST], ==, size);
    g_assert_cmpint(c.phase, ==, WRITE_TEST);
    g_clear_error(&error);

    g_autofree char *contents = NULL;
    g_assert_true(g_file_get_contents(existing, &contents, NULL, NULL));
    g_assert_cmpstr(contents, ==, "unchanged");
    g_assert_cmpint(g_remove(existing), ==, 0);
    g_assert_cmpint(g_rmdir(folder), ==, 0);
    g_print("Passed phase order, byte counts, errors, cancellation and cleanup\n");
}
