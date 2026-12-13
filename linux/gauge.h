#pragma once
#include <gtk/gtk.h>

GtkWidget *gauge_new(gboolean writing);
void gauge_set(GtkWidget *gauge, double speed);
