cmake_minimum_required(VERSION 3.15)
set(PROJECT_NAME "desktop_input_sharing")
project(${PROJECT_NAME} LANGUAGES CXX)

set(PLUGIN_NAME "desktop_input_sharing_plugin")

add_library(${PLUGIN_NAME} SHARED
  "desktop_input_sharing_plugin.cpp"
  "input_sharing_bluetooth.cpp"
  "input_sharing_channel.cpp"
  "input_sharing_clipboard.cpp"
  "input_sharing_display_arrange.cpp"
  "input_sharing_drag_data_object.cpp"
  "input_sharing_drag_image.cpp"
  "input_sharing_drag_promise.cpp"
  "input_sharing_edge_overlay.cpp"
  "input_sharing_environment.cpp"
  "input_sharing_session.cpp"
  "input_sharing_wallpaper.cpp"
)

apply_standard_settings(${PLUGIN_NAME})
set_target_properties(${PLUGIN_NAME} PROPERTIES
  CXX_VISIBILITY_PRESET hidden)
target_compile_definitions(${PLUGIN_NAME} PRIVATE FLUTTER_PLUGIN_IMPL NOMINMAX)
target_compile_options(${PLUGIN_NAME} PRIVATE "/utf-8")
target_include_directories(${PLUGIN_NAME} INTERFACE
  "${CMAKE_CURRENT_SOURCE_DIR}/include")
target_link_libraries(${PLUGIN_NAME} PRIVATE
  flutter
  flutter_wrapper_plugin
  dwmapi.lib
  gdiplus.lib
  iphlpapi.lib
  ole32.lib
  shlwapi.lib
  ws2_32.lib
  Bthprops.lib
  wtsapi32.lib
  shell32.lib)

set(desktop_input_sharing_bundled_libraries
  ""
  PARENT_SCOPE
)
