#ifndef RUNNER_INPUT_SHARING_PUMP_H_
#define RUNNER_INPUT_SHARING_PUMP_H_

#include <array>
#include <atomic>
#include <cstdint>
#include <optional>

namespace input_sharing {

constexpr bool UsesRawMotion(int phase) { return phase == 4 || phase == 5; }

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
  void Hook(uint32_t stamp, uint32_t now) {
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
  std::atomic<int32_t> hooks_{0}, gap_{0}, raw_{0}, hook_{0}, capture_{0};
};

}  // namespace input_sharing

#endif
