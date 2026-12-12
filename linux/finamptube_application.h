#pragma once

#include <gtk/gtk.h>

G_DECLARE_FINAL_TYPE(FinampTubeApplication, finamptube_application, FINAMPTUBE,
                     APPLICATION, GtkApplication)

/**
 * finamptube_application_new:
 *
 * Creates a new Flutter-based application for FinampTube.
 *
 * Returns: a new #FinampTubeApplication.
 */
FinampTubeApplication* finamptube_application_new();
