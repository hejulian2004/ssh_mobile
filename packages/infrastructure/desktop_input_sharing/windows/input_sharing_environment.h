#ifndef RUNNER_INPUT_SHARING_ENVIRONMENT_H_
#define RUNNER_INPUT_SHARING_ENVIRONMENT_H_

// Flutter headers include windows.h before this header. winsock2.h belongs
// in the .cpp files that need it, and only before that first windows.h.
#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#include <windows.h>

#include <cstdint>
#include <optional>
#include <string>
#include <utility>
#include <vector>

#include "input_sharing_display_arrange.h"
#include "input_sharing_scroll.h"

/// Pump-owned, gesture-only device. No contacts or device survive a handoff.
class WindowsInputScroll {
 public:
  /// Consume a high-resolution pan or leave the sample for legacy wheel injection.
  bool Pan(int dx, int dy);
  /// End idle gestures without sleeping or scheduling another timer.
  void Tick();
  /// Finish a pan before another input changes its target or meaning.
  void Finish();
  /// Drop the device on focus loss, disconnect or desktop shutdown.
  void Reset();

 private:
  friend class input_sharing::ScrollGesture;
  bool Open();
  bool Frame(int x, int y, uint32_t time, bool contact);
  input_sharing::ScrollGesture gesture_;
  HSYNTHETICPOINTERDEVICE device_ = nullptr;
  decltype(&InjectSyntheticPointerInput) inject_ = nullptr;
  decltype(&DestroySyntheticPointerDevice) destroy_ = nullptr;
  bool attempted_ = false;
  bool reversed_ = false;
};

struct InputSharingDisplay {
  std::string id;
  std::string label;
  std::wstring device_name;
  RECT rect;
  int32_t width_mm = 0;
  int32_t height_mm = 0;
  bool is_primary = false;
  bool operator==(const InputSharingDisplay& other) const;
};

/// Rollback entry binding a native Win32 display device name to its origin.
struct InputSharingDisplayOrigin {
  std::wstring device_name;
  int32_t x = 0;
  int32_t y = 0;
  bool is_primary = false;
};

std::vector<InputSharingDisplay> InputSharingDisplays();
/// Validates and commits new monitor origins atomically, storing the previous
/// snapshot in [previous] when returning `"ok"`.
std::string ApplyInputSharingDisplayOrigins(
    const std::vector<input_sharing::DisplayOriginTarget>& targets,
    std::vector<InputSharingDisplayOrigin>* previous);
/// Restores a previously saved Win32 display-origin snapshot atomically.
bool RestoreInputSharingDisplayOrigins(
    const std::vector<InputSharingDisplayOrigin>& snapshot);
std::vector<int32_t> InputSharingNetworks();
std::optional<std::pair<int32_t, int32_t>> ParseInputSharingAllowedPrefix(
    const std::string& raw);
bool IsInputSharingDesktop();

/// Returns `true` when this process already runs at High integrity or above.
bool IsCurrentProcessElevated();

/// Returns `true` when the active foreground window belongs to a process with
/// higher integrity level than this app (Windows UIPI blocks input injection).
bool IsForegroundWindowElevated();

/// Triggers a UAC-elevated relaunch of the current executable via `runas`.
/// Returns `true` only when the elevated child was launched (caller may exit).
bool RelaunchCurrentProcessElevated();

/// Reassert the session's non-activating popup inside the original monitor's work area.
void ParkInputSharingCursor(HWND window, POINT anchor, int attempt = 0);

/// Check the system cursor, not just whether our popup is visible.
bool InputSharingCursorHidden();

struct InputSharingApi {
  using Attach = bool (*)(uint64_t, const int32_t*, size_t);
  using Report = bool (*)(uint64_t, int32_t, int32_t, int32_t, int32_t, int32_t);
  using Next = bool (*)(uint64_t, int32_t*);
  using Status = int32_t (*)(uint64_t);
  using Start = bool (*)(uint64_t);
  using End = void (*)(uint64_t);

  Attach attach = nullptr;
  Report report = nullptr;
  Next next = nullptr;
  Status status = nullptr;
  Start start = nullptr;
  End end = nullptr;
  End close = nullptr;

  using OpenRadio = uint64_t (*)(uint64_t, bool);
  using ReadRadio = int32_t (*)(uint64_t, uint64_t, uint8_t*, size_t);
  using WriteRadio = bool (*)(uint64_t, uint64_t, const uint8_t*, size_t);
  using CloseRadio = void (*)(uint64_t, uint64_t);
  OpenRadio open_radio = nullptr;
  ReadRadio read_radio = nullptr;
  WriteRadio write_radio = nullptr;
  CloseRadio close_radio = nullptr;

  static InputSharingApi Resolve();
  explicit operator bool() const;
};

#endif
