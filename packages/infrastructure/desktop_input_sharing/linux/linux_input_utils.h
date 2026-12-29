// Pure C++ helpers for Linux X11 input sharing (CIDR validation, URI-list
// parsing, monitor edge geometry, and X11 session detection).

#ifndef DESKTOP_INPUT_SHARING_LINUX_INPUT_UTILS_H_
#define DESKTOP_INPUT_SHARING_LINUX_INPUT_UTILS_H_

#include <cstdint>
#include <optional>
#include <string>
#include <utility>
#include <vector>

namespace desktop_input_sharing {

/// Axis-aligned monitor rectangle in X11 virtual desktop coordinates.
struct LinuxRect {
  int32_t x = 0;
  int32_t y = 0;
  int32_t width = 0;
  int32_t height = 0;

  /// Equality check used to detect XRandR topology changes.
  bool operator==(const LinuxRect& other) const {
    return x == other.x && y == other.y && width == other.width &&
           height == other.height;
  }
};

/// Monitor metadata returned over the MethodChannel to Dart.
struct LinuxDisplay {
  std::string id;
  std::string label;
  LinuxRect rect;
  int32_t width_mm = 0;
  int32_t height_mm = 0;

  /// Equality check covering identifier and physical/logical geometry.
  bool operator==(const LinuxDisplay& other) const {
    return id == other.id && rect == other.rect &&
           width_mm == other.width_mm && height_mm == other.height_mm;
  }
};

/// Returns true only when DISPLAY is set and the session is not pure Wayland.
bool IsX11Session(const char* xdg_session_type, const char* display_env);

/// Parses an aligned IPv4 CIDR string (`/8`..`/32`) into `(network, prefix)`.
std::optional<std::pair<int32_t, int32_t>> ParseAllowedPrefix(
    const std::string& cidr);

/// Decodes a `text/uri-list` payload into valid local file paths.
std::vector<std::string> ParseFileUriList(const std::string& uri_list);

/// Encodes local absolute file paths into a CRLF-delimited `text/uri-list`.
std::string FormatFileUriList(const std::vector<std::string>& paths);

/// Computes a safe interior parking point near [edge] on [rect].
std::pair<int32_t, int32_t> ParkPoint(const LinuxRect& rect, int32_t edge);

/// Returns true when cursor `(px, py)` touches the configured [edge] of [rect].
bool IsAtSelectedEdge(int32_t px, int32_t py, const LinuxRect& rect,
                      int32_t edge);

}  // namespace desktop_input_sharing

#endif  // DESKTOP_INPUT_SHARING_LINUX_INPUT_UTILS_H_
