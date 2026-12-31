#ifndef RUNNER_INPUT_SHARING_PUMP_H_
#define RUNNER_INPUT_SHARING_PUMP_H_

#include <algorithm>
#include <array>
#include <atomic>
#include <chrono>
#include <cstddef>
#include <cstdint>
#include <optional>

namespace input_sharing {

/// Share just the suppressed left button between the low-level hook and pump.
/// Never hold a lock across SendInput, which can call back into the hook.
class DragPress {
 public:
  /// Only a suppressed physical down can be handed back to the local desktop.
  void Suppress() { state_ = State::Held; }
  bool Held() const { return state_ == State::Held; }

  /// The hook consumes an up while the press is still suppressed or being posted.
  bool Release() { return state_.exchange(State::Idle) != State::Idle; }

  /// Reserve the press without letting a second offer reuse it.
  bool Claim() {
    auto expected = State::Held;
    return state_.compare_exchange_strong(expected, State::Posting);
  }

  /// False means the hook already consumed a racing up. Balance a posted down.
  bool Complete(bool posted) {
    auto expected = State::Posting;
    return state_.compare_exchange_strong(expected, posted ? State::Idle : State::Held);
  }

 private:
  enum class State { Idle, Held, Posting };
  std::atomic<State> state_{State::Idle};
};

constexpr bool UsesRawMotion(int phase) { return phase == 4 || phase == 5; }

/// Keep the popup away from the taskbar and screen border, including negative origins.
inline int ParkCoordinate(int position, int first, int end) {
  if (end - first <= 64) return first + (end - first) / 2;
  return std::clamp(position, first + 32, end - 33);
}

/// Returns a deterministic parking coordinate inside the work area for
/// [attempt]: 0 stays near the crossing edge, 1 moves to work-area center
/// (away from the taskbar), and 2/3 pick upper interior corners.
inline std::array<int, 2> ParkCandidatePoint(int anchor_x, int anchor_y,
                                             int left, int top,
                                             int right, int bottom,
                                             int attempt) {
  const int safe_x = ParkCoordinate(anchor_x, left, right);
  const int safe_y = ParkCoordinate(anchor_y, top, bottom);
  const int center_x = left + (right - left) / 2;
  const int center_y = top + (bottom - top) / 2;
  switch (attempt & 3) {
    case 0:
      return {safe_x, safe_y};
    case 1:
      return {center_x, center_y};
    case 2:
      return {ParkCoordinate(left, left, right), ParkCoordinate(top, top, bottom)};
    default:
      return {ParkCoordinate(right, left, right), ParkCoordinate(top, top, bottom)};
  }
}

enum class CursorAction { None, Park, Repair, Restore };

/// Only the pump owns the cursor. Repair never replaces the original return point.
class CursorParking {
 public:
  /// The popup handles WM_SETCURSOR only after the remote peer accepts focus.
  bool active() const { return active_; }

  /// Number of consecutive repair attempts since the latest Park transition.
  int repair_attempts() const { return repair_attempts_; }

  /// Check OS visibility at most ten times per second, only during remote control.
  template <typename IsHidden>
  CursorAction Update(int phase, uint64_t now, IsHidden hidden) {
    if (active_ != (phase == 5)) {
      active_ = phase == 5;
      repair_attempts_ = 0;
      next_check_ = now + 100;
      return active_ ? CursorAction::Park : CursorAction::Restore;
    }
    if (!active_ || now < next_check_) return CursorAction::None;
    next_check_ = now + 100;
    if (hidden()) return CursorAction::None;
    ++repair_attempts_;
    return CursorAction::Repair;
  }

 private:
  bool active_ = false;
  int repair_attempts_ = 0;
  uint64_t next_check_ = 0;
};

// The high-resolution timer normally wakes us first. Keep an independent
// deadline across message wakes so continuous traffic cannot postpone it.
class PumpDeadline {
  using Clock = std::chrono::steady_clock;

 public:
  explicit PumpDeadline(int hz) : interval_(1000 / hz) {}

  void Arm(Clock::time_point now, bool has_timer) {
    due_ = now + (has_timer ? std::chrono::milliseconds(8) : interval_);
  }

  uint32_t Remaining(Clock::time_point now) const {
    if (now >= due_) return 0;
    const auto ms = std::chrono::ceil<std::chrono::milliseconds>(due_ - now);
    return static_cast<uint32_t>(ms.count());
  }

 private:
  const std::chrono::milliseconds interval_;
  Clock::time_point due_{};
};

// A full batch must check the timer, then resume without waiting for a
// *new* message. The queue may already contain more input.
template <typename DispatchOne>
bool DispatchBatch(DispatchOne next) {
  for (int i = 0; i < 16; ++i) {
    if (!next()) return false;
  }
  return true;
}

// Only the input thread writes timestamps. The UI drains aggregate values.
// Use unsigned subtraction to handle the 32-bit Windows message clock wrap.
class DispatchTiming {
 public:
  void Hook(uint32_t stamp, uint32_t now, uint32_t epoch = 0) {
    if (epoch != epoch_) last_.reset();
    epoch_ = epoch;
    hooks_.fetch_add(1, std::memory_order_relaxed);
    if (last_ && stamp - *last_ < 150) Peak(gap_, stamp - *last_);
    last_ = stamp;
    Peak(hook_, now - stamp);
  }

  void Raw(uint32_t stamp, uint32_t now) { Peak(raw_, now - stamp); }
  void Capture(uint32_t elapsed) { Peak(capture_, elapsed); }

  std::array<int32_t, 5> Take() {
    return {hooks_.exchange(0), gap_.exchange(0), raw_.exchange(0),
            hook_.exchange(0), capture_.exchange(0)};
  }

  void Reset() {
    last_.reset();
    Take();
  }

 private:
  static void Peak(std::atomic<int32_t>& peak, uint32_t value) {
    // A timestamp slightly ahead of the sampled clock is not a delay.
    if (value <= INT32_MAX && static_cast<int32_t>(value) > peak.load(std::memory_order_relaxed)) {
      peak.store(static_cast<int32_t>(value), std::memory_order_relaxed);
    }
  }

  std::optional<uint32_t> last_;
  uint32_t epoch_ = 0;
  std::atomic<int32_t> hooks_{0}, gap_{0}, raw_{0}, hook_{0}, capture_{0};
};

enum class Stage { Status, Report, Desktop, Dispatch, Action };

// One direction, one motion writer. The pump owns its own clock. A change
// in focus starts a fresh time baseline without losing undrained totals.
class MotionBucket {
  using Time = std::chrono::steady_clock::time_point;

 public:
  DispatchTiming timing;

  void Move(Time now, uint32_t epoch) {
    ++moves_;
    if (move_epoch_ == epoch) {
      const auto gap = Millis(now - last_move_);
      if (gap < 150) {
        Peak(longest_, gap);
        if (gap >= 20) ++pauses_;
      }
    }
    last_move_ = now;
    move_epoch_ = epoch;
  }

  void Pump(Time now, uint32_t epoch) {
    if (pump_epoch_ == epoch) {
      const auto gap = now - last_pump_;
      micros_.fetch_add(std::chrono::duration_cast<std::chrono::microseconds>(gap).count(),
                        std::memory_order_relaxed);
      Peak(delay_, Millis(gap));
    }
    last_pump_ = now;
    pump_epoch_ = epoch;
  }

  void Measure(Stage stage, Time start, Time end) {
    Peak(stages_[static_cast<std::size_t>(stage)], Millis(end - start));
  }

  std::array<int32_t, 15> Take() {
    const auto t = timing.Take();
    return {moves_.exchange(0), longest_.exchange(0), pauses_.exchange(0), delay_.exchange(0),
            static_cast<int32_t>(micros_.exchange(0) / 1000), t[0], t[1], t[2], t[3], t[4],
            stages_[0].exchange(0), stages_[1].exchange(0), stages_[2].exchange(0),
            stages_[3].exchange(0), stages_[4].exchange(0)};
  }

 private:
  static int32_t Millis(Time::duration elapsed) {
    return static_cast<int32_t>(std::chrono::duration_cast<std::chrono::milliseconds>(elapsed).count());
  }

  static void Peak(std::atomic<int32_t>& peak, int32_t value) {
    auto old = peak.load(std::memory_order_relaxed);
    while (value > old && !peak.compare_exchange_weak(old, value, std::memory_order_relaxed)) {}
  }

  std::optional<uint32_t> move_epoch_, pump_epoch_;
  Time last_move_{}, last_pump_{};
  std::atomic<int32_t> moves_{0}, longest_{0}, pauses_{0}, delay_{0};
  std::atomic<int64_t> micros_{0};
  std::array<std::atomic<int32_t>, 5> stages_{};
};

}  // namespace input_sharing

#endif
