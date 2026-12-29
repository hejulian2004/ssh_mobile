cmake_minimum_required(VERSION 3.10)
set(PROJECT_NAME "desktop_input_sharing")
project(${PROJECT_NAME} LANGUAGES CXX)

set(PLUGIN_NAME "desktop_input_sharing_plugin")

find_package(PkgConfig REQUIRED)
pkg_check_modules(X11_DEPS REQUIRED IMPORTED_TARGET x11 xi xtst xfixes xrandr)
pkg_check_modules(APPINDICATOR QUIET IMPORTED_TARGET ayatana-appindicator3-0.1)

add_library(${PLUGIN_NAME} SHARED
  "desktop_input_sharing_plugin.cc"
  "linux_clipboard.cc"
  "linux_input_abi.cc"
  "linux_input_utils.cc"
  "linux_tray.cc"
  "x11_input_backend.cc"
)

apply_standard_settings(${PLUGIN_NAME})
target_compile_features(${PLUGIN_NAME} PUBLIC cxx_std_17)
set_target_properties(${PLUGIN_NAME} PROPERTIES
  CXX_VISIBILITY_PRESET hidden)
target_compile_definitions(${PLUGIN_NAME} PRIVATE FLUTTER_PLUGIN_IMPL)
target_include_directories(${PLUGIN_NAME} INTERFACE
  "${CMAKE_CURRENT_SOURCE_DIR}/include")
target_link_libraries(${PLUGIN_NAME} PRIVATE
  flutter
  PkgConfig::GTK
  PkgConfig::X11_DEPS
  dl
  pthread)

if(APPINDICATOR_FOUND)
  target_compile_definitions(${PLUGIN_NAME} PRIVATE HAVE_AYATANA_APPINDICATOR)
  target_link_libraries(${PLUGIN_NAME} PRIVATE PkgConfig::APPINDICATOR)
endif()

set(desktop_input_sharing_bundled_libraries
  ""
  PARENT_SCOPE
)

if(BUILD_TESTING)
  add_executable(linux_input_utils_test
    "linux_input_utils.cc"
    "test/linux_input_utils_test.cc"
  )
  target_compile_features(linux_input_utils_test PRIVATE cxx_std_17)
  target_include_directories(linux_input_utils_test PRIVATE "${CMAKE_CURRENT_SOURCE_DIR}")
  add_test(NAME linux_input_utils_test COMMAND linux_input_utils_test)
endif()
