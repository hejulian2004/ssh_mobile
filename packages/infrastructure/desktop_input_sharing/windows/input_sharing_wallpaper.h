// Reads per-monitor Windows desktop wallpapers and encodes bounded JPEG
// thumbnails for the display arrangement canvas.
#ifndef RUNNER_INPUT_SHARING_WALLPAPER_H_
#define RUNNER_INPUT_SHARING_WALLPAPER_H_

#include <cstdint>
#include <string>
#include <unordered_map>
#include <vector>

#include "input_sharing_environment.h"

/// Returns bounded (`<= 64 KB`) JPEG wallpaper thumbnails keyed by display ID.
std::unordered_map<std::string, std::vector<uint8_t>>
InputSharingDisplayWallpapers(const std::vector<InputSharingDisplay>& displays);

#endif
