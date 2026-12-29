// Pure geometry validator and origin snapshot types for Windows local display
// arrangement. Kept free of Win32 display-write calls for deterministic tests.
#ifndef RUNNER_INPUT_SHARING_DISPLAY_ARRANGE_H_
#define RUNNER_INPUT_SHARING_DISPLAY_ARRANGE_H_

#include <cstdint>
#include <string>
#include <vector>

namespace input_sharing {

/// Geometry snapshot of one connected display used for pure validation.
struct DisplayGeometry {
  std::string id;
  int32_t x = 0;
  int32_t y = 0;
  int32_t width = 0;
  int32_t height = 0;
  bool is_primary = false;
};

/// Requested target origin for one display identified by [id].
struct DisplayOriginTarget {
  std::string id;
  int32_t x = 0;
  int32_t y = 0;
};

/// Validates that [targets] match [current] exactly, keep the primary monitor
/// at `(0, 0)`, avoid overlaps, and form one edge-connected component.
///
/// Returns `"ok"` when valid, `"stale"` when monitor IDs no longer match, or
/// `"invalid"` on malformed bounds, overlap, moved primary, or detached layout.
std::string ValidateDisplayOrigins(
    const std::vector<DisplayGeometry>& current,
    const std::vector<DisplayOriginTarget>& targets);

}  // namespace input_sharing

#endif
