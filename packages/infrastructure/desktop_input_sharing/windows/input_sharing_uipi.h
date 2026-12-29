#ifndef RUNNER_INPUT_SHARING_UIPI_H_
#define RUNNER_INPUT_SHARING_UIPI_H_

#include <cstdint>

namespace input_sharing {

/// Rising-edge + cooldown gate for notifying the user when an elevated
/// (higher-integrity) Windows foreground window blocks UIPI input injection.
class ElevatedForegroundNotifier {
 public:
  static constexpr uint64_t kDefaultCooldownMs = 60000;

  explicit ElevatedForegroundNotifier(uint64_t cooldown_ms = kDefaultCooldownMs)
      : cooldown_ms_(cooldown_ms) {}

  /// Returns `true` when the UI should show a one-shot tray notification.
  bool Update(bool session_active, bool foreground_elevated, uint64_t now_ms) {
    if (!session_active) {
      elevated_ = false;
      return false;
    }
    if (!foreground_elevated) {
      elevated_ = false;
      return false;
    }
    if (elevated_) return false;
    elevated_ = true;
    if (has_notified_ && now_ms >= last_notified_ms_ &&
        now_ms - last_notified_ms_ < cooldown_ms_) {
      return false;
    }
    has_notified_ = true;
    last_notified_ms_ = now_ms;
    return true;
  }

  /// Clears state when the session closes.
  void Reset() {
    elevated_ = false;
    has_notified_ = false;
    last_notified_ms_ = 0;
  }

 private:
  const uint64_t cooldown_ms_;
  bool elevated_ = false;
  bool has_notified_ = false;
  uint64_t last_notified_ms_ = 0;
};

}  // namespace input_sharing

#endif
