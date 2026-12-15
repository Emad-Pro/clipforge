#include "include/clipforge/clipforge_plugin_c_api.h"

#include <flutter/plugin_registrar_windows.h>

#include "clipforge_plugin.h"

void ClipforgePluginCApiRegisterWithRegistrar(
    FlutterDesktopPluginRegistrarRef registrar) {
  clipforge::ClipforgePlugin::RegisterWithRegistrar(
      flutter::PluginRegistrarManager::GetInstance()
          ->GetRegistrar<flutter::PluginRegistrarWindows>(registrar));
}
