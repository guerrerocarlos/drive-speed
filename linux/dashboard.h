#pragma once
#include "benchmark.h"
#include <gtk/gtk.h>

typedef struct {
    GtkWidget *window, *folder, *location, *size, *run, *status, *read, *write;
    GCancellable *cancel;
    gboolean closing;
} Dashboard;

void dashboard_init(Dashboard *app);
