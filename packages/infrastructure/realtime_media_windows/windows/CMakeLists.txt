cmake_minimum_required(VERSION 3.15)
set(PROJECT_NAME "realtime_media_windows")
project(${PROJECT_NAME} LANGUAGES CXX)

set(PLUGIN_NAME "realtime_media_windows_plugin")

add_library(${PLUGIN_NAME} SHARED
  "realtime_media_windows_plugin.cpp"
  "windows_capture.cpp"
  "windows_capture_state.cpp"
  "windows_h264_encoder.cpp"
  "windows_h264_decoder.cpp"
  "windows_standalone_window.cpp"
  "windows_video_processor.cpp"
  "windows_media_channel.cpp"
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
  d3d11.lib
  dxguid.lib
  dxgi.lib
  gdi32.lib
  mfplat.lib
  mfreadwrite.lib
  mfuuid.lib
  user32.lib
  windowsapp.lib)

set(realtime_media_windows_bundled_libraries
  ""
  PARENT_SCOPE
)
