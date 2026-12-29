// X11 M1 backend using XRandR display enumeration, XInput2 raw capture,
// pointer/keyboard edge grab, XFixes cursor hiding, and XTest injection.

#ifndef DESKTOP_INPUT_SHARING_X11_INPUT_BACKEND_H_
#define DESKTOP_INPUT_SHARING_X11_INPUT_BACKEND_H_

#include <atomic>
#include <cstdint>
#include <mutex>
#include <set>
#include <string>
#include <thread>
#include <unordered_map>
#include <vector>

#include "linux_input_abi.h"
#include "linux_input_backend.h"

namespace desktop_input_sharing {

/// X11 implementation of [LinuxInputBackend] (M1).
///
/// Fails closed when running inside a pure Wayland session or without DISPLAY.
class X11InputBackend final : public LinuxInputBackend {
 public:
  /// Creates an X11 backend without acquiring any X11 display handle until used.
  X11InputBackend();

  /// Stops background threads, releases grabs/keys, and closes the slot.
  ~X11InputBackend() override;

  std::vector<LinuxDisplay> Displays() override;
  bool Permitted() override;
  std::vector<std::string> MissingPermissions() override;
  bool Attach(const LinuxAttachConfig& config) override;
  int32_t Status() override;
  bool Start() override;
  void End() override;
  void Close() override;
  std::vector<int64_t> TakeMotionStats() override;
  bool HasActiveSlot() const override { return owner_.load() != 0; }

 private:
  /// Runs the XInput2 event loop and Rust action pump until [stopping_] is set.
  void RunLoop(LinuxAttachConfig config, LinuxInputAbi abi,
               std::vector<LinuxDisplay> displays,
               std::vector<int32_t> networks, LinuxRect selected_rect);

  /// Enumerates local IPv4 interface/prefix words for `ssh_net_input_attach`.
  static std::vector<int32_t> LocalNetworks();

  /// Enumerates XRandR monitors using an already opened X11 display pointer.
  static std::vector<LinuxDisplay> QueryDisplays(void* display_ptr);

  /// Releases any grabbed pointer/keyboard, unhides cursor, and frees held keys.
  void ReleaseInputState(void* display_ptr, bool& grabbed, bool& cursor_hidden,
                         std::set<int32_t>& held_keys,
                         std::set<int32_t>& held_buttons,
                         const std::unordered_map<int32_t, int32_t>& usage_to_code);

  /// Executes one 5-word native injection action via XTest.
  bool ExecuteAction(void* display_ptr, const int32_t action[5],
                     const std::unordered_map<int32_t, int32_t>& usage_to_code,
                     std::set<int32_t>& held_keys,
                     std::set<int32_t>& held_buttons, int32_t& last_phase,
                     bool& grabbed, bool& cursor_hidden,
                     const LinuxRect& selected_rect, int32_t edge);

  std::mutex mutex_;
  std::atomic<uint64_t> owner_{0};
  std::atomic<bool> stopping_{false};
  std::atomic<int32_t> status_{-1};
  LinuxInputAbi abi_{};
  std::thread worker_;
  std::atomic<int64_t> moves_{0};
};

}  // namespace desktop_input_sharing

#endif  // DESKTOP_INPUT_SHARING_X11_INPUT_BACKEND_H_
