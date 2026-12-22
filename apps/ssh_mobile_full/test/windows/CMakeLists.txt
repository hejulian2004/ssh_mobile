cmake_minimum_required(VERSION 3.14)
project(window_fullscreen_test LANGUAGES CXX)
add_executable(window_fullscreen_test
  window_fullscreen_test.cpp
  ../../windows/runner/window_fullscreen.cpp)
target_compile_features(window_fullscreen_test PRIVATE cxx_std_17)
target_compile_definitions(window_fullscreen_test PRIVATE UNICODE _UNICODE NOMINMAX)
target_compile_options(window_fullscreen_test PRIVATE /W4 /WX /EHsc)
target_link_libraries(window_fullscreen_test PRIVATE user32)

add_executable(input_sharing_drag_test
  input_sharing_drag_test.cpp
  ../../windows/runner/input_sharing_drag_data_object.cpp
  ../../windows/runner/input_sharing_drag_image.cpp)
target_compile_features(input_sharing_drag_test PRIVATE cxx_std_17)
target_compile_definitions(input_sharing_drag_test PRIVATE UNICODE _UNICODE NOMINMAX)
target_compile_options(input_sharing_drag_test PRIVATE /W4 /WX /EHsc /utf-8 /UNDEBUG)
target_link_libraries(input_sharing_drag_test PRIVATE ole32 shell32 shlwapi gdiplus uuid)
