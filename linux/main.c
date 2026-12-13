#include "dashboard.h"

int main(int argc, char **argv) {
    g_set_application_name("Drive Speed");
    gtk_init(&argc, &argv);
    Dashboard app = {0};
    dashboard_init(&app);
    gtk_main();
    return 0;
}
