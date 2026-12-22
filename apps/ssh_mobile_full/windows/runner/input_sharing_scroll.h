// Convert high-resolution scroll samples into one bounded two-finger pan.
#ifndef RUNNER_INPUT_SHARING_SCROLL_H_
#define RUNNER_INPUT_SHARING_SCROLL_H_

#include <algorithm>
#include <cstdint>

namespace input_sharing {

class ScrollGesture {
 public:
  // Coordinates are hundredths of a millimetre. The extra travel lets a
  // sustained swipe continue across multiple pages without lifting fingers.
  static constexpr int extent = 60000;

  /// A false result leaves this sample to the regular wheel handler.
  template <typename Device>
  bool Push(int dx, int dy, uint64_t now, Device& device) {
    if (dx < -4096 || dx > 4096 || dy < -4096 || dy > 4096) return false;
    Tick(now, device);
    // Individual wheel detents and horizontal-only gestures retain their
    // original behavior. A continuous pan can contain a full detent mid-swipe.
    if ((!active_ && dy % 120 == 0) || (!dx && !dy)) return false;
    const int x = -dx * scale;
    const int y = dy * scale;
    if (active_ && (x_ + x <= 2000 || x_ + x >= extent - 2000 ||
                    y_ + y <= 0 || y_ + y >= extent)) {
      Finish(device);
    }
    if (!active_) {
      x_ = y_ = extent / 2;
      time_ = 1;
      if (!device.Frame(x_, y_, time_, true)) return false;
      active_ = true;
      held_ = false;
      last_ = now;
      // Give the first observed displacement one nominal 8 ms sample interval.
      time_ += 7;
    }
    time_ += static_cast<uint32_t>(std::max<uint64_t>(held_ ? 33 : 1, now - last_));
    last_ = now;
    held_ = false;
    x_ += x;
    y_ += y;
    active_ = device.Frame(x_, y_, time_, true);
    return active_;
  }

  /// macOS already sends momentum. Hold the final position briefly so the
  /// receiving application does not fling a second time when fingers lift.
  template <typename Device>
  void Tick(uint64_t now, Device& device) {
    if (!active_) return;
    const auto idle = now - last_;
    if (idle >= 32 && !held_) {
      held_ = true;
      active_ = device.Frame(x_, y_, time_ + 32, true);
    }
    if (idle >= 64) Finish(device);
  }

  /// Release contacts before changing focus, pressing a button or sending a key.
  template <typename Device>
  void Finish(Device& device) {
    if (!active_) return;
    active_ = false;
    device.Frame(x_, y_, time_ + (held_ ? 64 : 1), false);
  }

 private:
  // Six hundredths of a millimetre per source point fits the largest wire delta.
  static constexpr int scale = 6;
  int x_ = 0, y_ = 0;
  uint64_t last_ = 0;
  uint32_t time_ = 0;
  bool active_ = false, held_ = false;
};
}  // namespace input_sharing
#endif
