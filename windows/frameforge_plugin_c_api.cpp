#include "include/frameforge/frameforge_plugin_c_api.h"

#include <flutter/plugin_registrar_windows.h>

#include "frameforge_plugin.h"

void FrameforgePluginCApiRegisterWithRegistrar(
    FlutterDesktopPluginRegistrarRef registrar) {
  frameforge::FrameforgePlugin::RegisterWithRegistrar(
      flutter::PluginRegistrarManager::GetInstance()
          ->GetRegistrar<flutter::PluginRegistrarWindows>(registrar));
}
