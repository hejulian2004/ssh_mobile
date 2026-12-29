// Implementation of pure C++ helpers for Linux X11 input sharing.

#include "linux_input_utils.h"

#include <algorithm>
#include <array>
#include <cctype>
#include <sstream>

namespace desktop_input_sharing {
namespace {

/// Converts an ASCII hex digit to its 0..15 value, or -1 if invalid.
int HexValue(char c) {
  if (c >= '0' && c <= '9') return c - '0';
  if (c >= 'a' && c <= 'f') return 10 + (c - 'a');
  if (c >= 'A' && c <= 'F') return 10 + (c - 'A');
  return -1;
}

/// Percent-decodes a URI path segment, returning nullopt on malformed escapes.
std::optional<std::string> PercentDecode(const std::string& input) {
  std::string out;
  out.reserve(input.size());
  for (size_t i = 0; i < input.size(); ++i) {
    if (input[i] == '%') {
      if (i + 2 >= input.size()) return std::nullopt;
      const int hi = HexValue(input[i + 1]);
      const int lo = HexValue(input[i + 2]);
      if (hi < 0 || lo < 0) return std::nullopt;
      const char byte = static_cast<char>((hi << 4) | lo);
      if (byte == '\0') return std::nullopt;
      out.push_back(byte);
      i += 2;
    } else {
      out.push_back(input[i]);
    }
  }
  return out;
}

/// Percent-encodes path bytes outside RFC 3986 unreserved + `/` characters.
std::string PercentEncodePath(const std::string& path) {
  static constexpr char kHex[] = "0123456789ABCDEF";
  std::string out = "file://";
  for (unsigned char ch : path) {
    const bool safe =
        (ch >= 'A' && ch <= 'Z') || (ch >= 'a' && ch <= 'z') ||
        (ch >= '0' && ch <= '9') || ch == '-' || ch == '_' || ch == '.' ||
        ch == '~' || ch == '/';
    if (safe) {
      out.push_back(static_cast<char>(ch));
    } else {
      out.push_back('%');
      out.push_back(kHex[(ch >> 4) & 0x0f]);
      out.push_back(kHex[ch & 0x0f]);
    }
  }
  return out;
}

/// Lowercases an ASCII string for case-insensitive env comparisons.
std::string ToLowerAscii(const char* raw) {
  if (!raw) return {};
  std::string out(raw);
  std::transform(out.begin(), out.end(), out.begin(),
                 [](unsigned char c) { return static_cast<char>(std::tolower(c)); });
  return out;
}

}  // namespace

/// Rejects Wayland sessions explicitly until a WaylandBackend is implemented.
bool IsX11Session(const char* xdg_session_type, const char* display_env) {
  if (!display_env || display_env[0] == '\0') return false;
  const std::string session = ToLowerAscii(xdg_session_type);
  if (session == "wayland") return false;
  return true;
}

/// Parses an aligned IPv4 CIDR matching the Windows and macOS native ABI.
std::optional<std::pair<int32_t, int32_t>> ParseAllowedPrefix(
    const std::string& cidr) {
  const size_t slash = cidr.find('/');
  if (slash == std::string::npos || slash == 0 || slash + 1 >= cidr.size()) {
    return std::nullopt;
  }
  const std::string ip_part = cidr.substr(0, slash);
  const std::string prefix_part = cidr.substr(slash + 1);
  if (prefix_part.size() > 2) return std::nullopt;
  int prefix = 0;
  for (char c : prefix_part) {
    if (c < '0' || c > '9') return std::nullopt;
    prefix = prefix * 10 + (c - '0');
  }
  if (prefix < 8 || prefix > 32) return std::nullopt;

  std::array<uint32_t, 4> octets{};
  size_t pos = 0;
  for (int i = 0; i < 4; ++i) {
    const size_t dot = (i < 3) ? ip_part.find('.', pos) : ip_part.size();
    if (dot == std::string::npos || dot == pos || dot - pos > 3) {
      return std::nullopt;
    }
    uint32_t value = 0;
    for (size_t j = pos; j < dot; ++j) {
      const char c = ip_part[j];
      if (c < '0' || c > '9') return std::nullopt;
      value = value * 10 + static_cast<uint32_t>(c - '0');
    }
    if (value > 255) return std::nullopt;
    octets[static_cast<size_t>(i)] = value;
    pos = dot + 1;
  }
  const uint32_t addr =
      (octets[0] << 24) | (octets[1] << 16) | (octets[2] << 8) | octets[3];
  const uint32_t mask = prefix == 32 ? 0xffffffffu : (0xffffffffu << (32 - prefix));
  if ((addr & ~mask) != 0) return std::nullopt;
  return std::make_pair(static_cast<int32_t>(addr),
                        static_cast<int32_t>(prefix));
}

/// Decodes local `file://` URIs, skipping comments, blanks, and remote hosts.
std::vector<std::string> ParseFileUriList(const std::string& uri_list) {
  std::vector<std::string> paths;
  std::istringstream stream(uri_list);
  std::string line;
  while (std::getline(stream, line)) {
    if (!line.empty() && line.back() == '\r') line.pop_back();
    if (line.empty() || line.front() == '#') continue;
    static constexpr char kFilePrefix[] = "file://";
    static constexpr size_t kPrefixLen = sizeof(kFilePrefix) - 1;
    if (line.compare(0, kPrefixLen, kFilePrefix) != 0) continue;
    std::string rest = line.substr(kPrefixLen);
    // Accept only empty authority (`file:///...`) or `localhost`.
    if (rest.compare(0, 9, "localhost") == 0 && rest.size() > 9 &&
        rest[9] == '/') {
      rest.erase(0, 9);
    }
    if (rest.empty() || rest.front() != '/') continue;
    auto decoded = PercentDecode(rest);
    if (decoded && !decoded->empty()) paths.push_back(std::move(*decoded));
  }
  return paths;
}

/// Formats absolute local paths into standard `text/uri-list` lines.
std::string FormatFileUriList(const std::vector<std::string>& paths) {
  std::string out;
  for (const auto& path : paths) {
    if (path.empty() || path.front() != '/') continue;
    out += PercentEncodePath(path);
    out += "\r\n";
  }
  return out;
}

/// Places the parked local pointer near the center of [rect] to avoid re-triggering edges.
std::pair<int32_t, int32_t> ParkPoint(const LinuxRect& rect, int32_t edge) {
  const int32_t cx = rect.x + rect.width / 2;
  const int32_t cy = rect.y + rect.height / 2;
  switch (edge) {
    case 0:  // left
      return {rect.x + std::min(16, rect.width / 4), cy};
    case 1:  // right
      return {rect.x + rect.width - std::min(16, rect.width / 4) - 1, cy};
    case 2:  // top
      return {cx, rect.y + std::min(16, rect.height / 4)};
    case 3:  // bottom
      return {cx, rect.y + rect.height - std::min(16, rect.height / 4) - 1};
    default:
      return {cx, cy};
  }
}

/// Checks whether `(px, py)` lies within 1px of [edge] along [rect].
bool IsAtSelectedEdge(int32_t px, int32_t py, const LinuxRect& rect,
                      int32_t edge) {
  if (rect.width <= 0 || rect.height <= 0) return false;
  switch (edge) {
    case 0:  // left
      return px <= rect.x + 1 && py >= rect.y && py < rect.y + rect.height;
    case 1:  // right
      return px >= rect.x + rect.width - 2 && py >= rect.y &&
             py < rect.y + rect.height;
    case 2:  // top
      return py <= rect.y + 1 && px >= rect.x && px < rect.x + rect.width;
    case 3:  // bottom
      return py >= rect.y + rect.height - 2 && px >= rect.x &&
             px < rect.x + rect.width;
    default:
      return false;
  }
}

}  // namespace desktop_input_sharing
