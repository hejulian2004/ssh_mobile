// Validates Windows local monitor target coordinates before invoking
// ChangeDisplaySettingsExW.
#include "input_sharing_display_arrange.h"

#include <queue>
#include <unordered_map>
#include <unordered_set>

namespace input_sharing {
namespace {

constexpr int32_t kMinCoord = -100000;
constexpr int32_t kMaxCoord = 100000;

/// Positioned rectangle derived from a target origin and current size.
struct TargetRect {
  int64_t x = 0;
  int64_t y = 0;
  int64_t width = 0;
  int64_t height = 0;
};

/// Returns `true` when two axis-aligned rectangles overlap strictly inside.
bool Overlaps(const TargetRect& a, const TargetRect& b) {
  return a.x < b.x + b.width && b.x < a.x + a.width && a.y < b.y + b.height &&
         b.y < a.y + a.height;
}

/// Returns `true` when two non-overlapping rectangles share a positive boundary.
bool SharesEdge(const TargetRect& a, const TargetRect& b) {
  const bool vertical_touch = (a.x + a.width == b.x || b.x + b.width == a.x) &&
                              a.y < b.y + b.height && b.y < a.y + a.height;
  const bool horizontal_touch =
      (a.y + a.height == b.y || b.y + b.height == a.y) && a.x < b.x + b.width &&
      b.x < a.x + a.width;
  return vertical_touch || horizontal_touch;
}

}  // namespace

/// Verifies ID parity, primary anchoring, bounds, non-overlap, and connectivity.
std::string ValidateDisplayOrigins(
    const std::vector<DisplayGeometry>& current,
    const std::vector<DisplayOriginTarget>& targets) {
  if (current.empty() || current.size() > 16 || current.size() != targets.size()) {
    return "stale";
  }
  std::unordered_map<std::string, const DisplayGeometry*> by_id;
  for (const auto& screen : current) {
    if (screen.id.empty() || screen.width <= 0 || screen.height <= 0) {
      return "stale";
    }
    by_id[screen.id] = &screen;
  }

  std::vector<TargetRect> rects;
  rects.reserve(targets.size());
  std::unordered_set<std::string> seen;
  int primary_index = -1;
  for (const auto& target : targets) {
    if (target.id.empty() || !seen.insert(target.id).second) return "invalid";
    auto found = by_id.find(target.id);
    if (found == by_id.end()) return "stale";
    if (target.x < kMinCoord || target.x > kMaxCoord || target.y < kMinCoord ||
        target.y > kMaxCoord) {
      return "invalid";
    }
    const auto* screen = found->second;
    if (screen->is_primary) {
      if (target.x != 0 || target.y != 0) return "invalid";
      primary_index = static_cast<int>(rects.size());
    }
    rects.push_back({target.x, target.y, screen->width, screen->height});
  }
  if (primary_index < 0) return "stale";

  for (size_t i = 0; i < rects.size(); ++i) {
    for (size_t j = i + 1; j < rects.size(); ++j) {
      if (Overlaps(rects[i], rects[j])) return "invalid";
    }
  }

  std::vector<bool> visited(rects.size(), false);
  std::queue<size_t> queue;
  visited[static_cast<size_t>(primary_index)] = true;
  queue.push(static_cast<size_t>(primary_index));
  size_t count = 1;
  while (!queue.empty()) {
    const size_t idx = queue.front();
    queue.pop();
    for (size_t next = 0; next < rects.size(); ++next) {
      if (visited[next]) continue;
      if (SharesEdge(rects[idx], rects[next])) {
        visited[next] = true;
        queue.push(next);
        ++count;
      }
    }
  }
  return count == rects.size() ? "ok" : "invalid";
}

}  // namespace input_sharing
