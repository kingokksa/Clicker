#include <stdint.h>

#define PLUGIN_EXPORT __declspec(dllexport)
#define PLUGIN_CALL __cdecl

PLUGIN_EXPORT int32_t PLUGIN_CALL plugin_initialize_v2(const void* host, const char* plugin_dir) {
    (void)host;
    (void)plugin_dir;
    return 0;
}

PLUGIN_EXPORT int32_t PLUGIN_CALL plugin_activate_v2(const char* event) {
    (void)event;
    return 0;
}

PLUGIN_EXPORT void PLUGIN_CALL plugin_deactivate_v2(void) {
}

PLUGIN_EXPORT void PLUGIN_CALL plugin_dispose_v2(void) {
}
