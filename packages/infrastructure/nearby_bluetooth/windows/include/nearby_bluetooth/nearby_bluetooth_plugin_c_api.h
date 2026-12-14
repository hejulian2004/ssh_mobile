// C ABI for the generated Flutter plugin registrant.
#pragma once
#include <flutter_plugin_registrar.h>
#ifdef FLUTTER_PLUGIN_IMPL
#define NEARBY_API __declspec(dllexport)
#else
#define NEARBY_API __declspec(dllimport)
#endif
extern "C" NEARBY_API void NearbyBluetoothPluginCApiRegisterWithRegistrar(
    FlutterDesktopPluginRegistrarRef registrar);
