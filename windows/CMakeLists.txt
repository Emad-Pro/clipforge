# The Flutter tooling requires that developers have CMake 3.10 or later
# installed. You should not increase this version, as doing so will cause
# the plugin to fail to compile for some customers of the plugin.
cmake_minimum_required(VERSION 3.14)

set(PROJECT_NAME "frameforge")
project(${PROJECT_NAME} LANGUAGES CXX)

cmake_policy(VERSION 3.14...3.25)

set(PLUGIN_NAME "frameforge_plugin")

list(APPEND PLUGIN_SOURCES
  "frameforge_plugin.cpp"
  "frameforge_plugin.h"
  "mf_encoder.cpp"
  "mf_encoder.h"
  "mf_audio_decoder.cpp"
  "mf_audio_decoder.h"
  "color_convert.cpp"
  "color_convert.h"
)

add_library(${PLUGIN_NAME} SHARED
  "include/frameforge/frameforge_plugin_c_api.h"
  "frameforge_plugin_c_api.cpp"
  ${PLUGIN_SOURCES}
)

apply_standard_settings(${PLUGIN_NAME})

set_target_properties(${PLUGIN_NAME} PROPERTIES
  CXX_VISIBILITY_PRESET hidden)
target_compile_definitions(${PLUGIN_NAME} PRIVATE FLUTTER_PLUGIN_IMPL)

target_include_directories(${PLUGIN_NAME} INTERFACE
  "${CMAKE_CURRENT_SOURCE_DIR}/include")
target_link_libraries(${PLUGIN_NAME} PRIVATE
  flutter
  flutter_wrapper_plugin
  mfplat
  mfreadwrite
  mfuuid
)

set(frameforge_bundled_libraries
  ""
  PARENT_SCOPE
)
