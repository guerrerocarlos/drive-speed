#pragma once

#include <gio/gio.h>

#define READ_BYTES 64000000LL

typedef enum { PREPARE, READ_TEST, WRITE_TEST } Phase;
typedef struct {
    Phase phase;
    gint64 bytes, total;
    double speed;
} Sample;

typedef struct {
    double elapsed;
    gboolean buffered;
} Result;

typedef void (*Report)(const Sample *, gpointer);

// Synchronous. Call from the worker, including the progress callback.
gboolean benchmark(const char *folder, gint64 size, GCancellable *cancel,
                   Report report, gpointer data, Result *result, GError **error);
