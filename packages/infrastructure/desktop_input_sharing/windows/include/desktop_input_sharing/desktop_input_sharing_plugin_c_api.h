// C API export header for registering the Windows desktop input sharing plugin.

#ifndef FLUTTER_PLUGIN_DESKTOP_INPUT_SHARING_PLUGIN_C_API_H_
#define FLUTTER_PLUGIN_DESKTOP_INPUT_SHARING_PLUGIN_C_API_H_

#include <flutter_plugin_registrar.h>

#ifdef FLUTTER_PLUGIN_IMPL
#define FLUTTER_PLUGIN_EXPORT __declspec(dllexport)
#else
#define FLUTTER_PLUGIN_EXPORT __declspec(dllimport)
#endif

#if defined(__cplusplus)
extern "C" {
#endif

// Registers the desktop input sharing plugin with the host Flutter registrar.
FLUTTER_PLUGIN_EXPORT void DesktopInputSharingPluginRegisterWithRegistrar(
    FlutterDesktopPluginRegistrarRef registrar);

#if defined(__cplusplus)
}  // extern "C"
#endif

#endif  // FLUTTER_PLUGIN_DESKTOP_INPUT_SHARING_PLUGIN_C_API_H_
