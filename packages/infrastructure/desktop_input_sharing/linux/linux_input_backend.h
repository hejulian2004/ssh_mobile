// Abstract Linux desktop backend interface separating X11 M1 from a future
// Wayland (xdg-desktop-portal + libei) implementation.

#ifndef DESKTOP_INPUT_SHARING_LINUX_INPUT_BACKEND_H_
#define DESKTOP_INPUT_SHARING_LINUX_INPUT_BACKEND_H_

#include <cstdint>
#include <string>
#include <unordered_map>
#include <vector>

#include "linux_input_utils.h"

namespace desktop_input_sharing {

/// Attachment configuration validated from the MethodChannel `attach` call.
struct LinuxAttachConfig {
  uint64_t owner = 0;
  std::string display_id;
  int32_t edge = 0;
  int32_t low = 0;
  int32_t high = 65535;
  int32_t shortcuts = 0;
  int32_t polling_rate_hz = 1000;
  std::unordered_map<int32_t, int32_t> key_usages;
  std::vector<int32_t> allowed_network_words;
};

/// Backend interface owned by DesktopInputSharingPlugin on Linux.
class LinuxInputBackend {
 public:
  virtual ~LinuxInputBackend() = default;

  /// Enumerates connected monitors in virtual desktop coordinates.
  virtual std::vector<LinuxDisplay> Displays() = 0;

  /// Returns true when the desktop session supports capture and injection.
  virtual bool Permitted() = 0;

  /// Lists missing requirements or permissions (e.g., `x11_session`).
  virtual std::vector<std::string> MissingPermissions() = 0;

  /// Attaches an authorized session slot and starts input polling.
  virtual bool Attach(const LinuxAttachConfig& config) = 0;

  /// Returns the current Rust session status code (`-1` when detached).
  virtual int32_t Status() = 0;

  /// Starts a direct sharing session on the attached slot.
  virtual bool Start() = 0;

  /// Ends the active sharing session while keeping the slot attached.
  virtual void End() = 0;

  /// Releases the attached slot, grabs, held keys, and timers.
  virtual void Close() = 0;

  /// Returns bounded aggregate motion counters, or empty when unavailable.
  virtual std::vector<int64_t> TakeMotionStats() = 0;

  /// Returns true when a session or keep-alive warrants hiding on close.
  virtual bool HasActiveSlot() const = 0;
};

}  // namespace desktop_input_sharing

#endif  // DESKTOP_INPUT_SHARING_LINUX_INPUT_BACKEND_H_
