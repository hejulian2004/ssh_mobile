// Pure C++17 geometry and WM_CLOSE deduplication logic for the Windows
// standalone receive display window (cross-platform testable without Win32).
#ifndef REALTIME_MEDIA_WINDOWS_STANDALONE_WINDOW_LOGIC_H_
#define REALTIME_MEDIA_WINDOWS_STANDALONE_WINDOW_LOGIC_H_

#include <chrono>
#include <condition_variable>
#include <cstdint>
#include <mutex>
#include <string>

namespace realtime_media_windows {

/// Integer destination rectangle inside a client area preserving aspect ratio.
struct AspectFitRect {
  int x = 0;
  int y = 0;
  int width = 0;
  int height = 0;

  bool empty() const { return width <= 0 || height <= 0; }
};

/// Computes a centered, aspect-ratio-preserving destination rectangle inside
/// `(client_width, client_height)` for a frame of `(frame_width, frame_height)`.
///
/// Returns an empty rectangle when the window is minimized (`<= 0`) or frame
/// dimensions are invalid. Uses 64-bit arithmetic to avoid integer overflow.
inline AspectFitRect ComputeAspectFitRect(int client_width, int client_height,
                                          int frame_width, int frame_height) {
  if (client_width <= 0 || client_height <= 0 || frame_width <= 0 ||
      frame_height <= 0) {
    return {};
  }
  const int64_t cw = static_cast<int64_t>(client_width);
  const int64_t ch = static_cast<int64_t>(client_height);
  const int64_t fw = static_cast<int64_t>(frame_width);
  const int64_t fh = static_cast<int64_t>(frame_height);

  int64_t target_w = 0;
  int64_t target_h = 0;
  if (cw * fh <= ch * fw) {
    // Client is narrower than or equal to frame aspect: fit to client width.
    target_w = cw;
    target_h = (cw * fh) / fw;
  } else {
    // Client is wider than frame aspect: fit to client height.
    target_h = ch;
    target_w = (ch * fw) / fh;
  }
  if (target_w < 1) target_w = 1;
  if (target_h < 1) target_h = 1;
  if (target_w > cw) target_w = cw;
  if (target_h > ch) target_h = ch;

  AspectFitRect rect;
  rect.width = static_cast<int>(target_w);
  rect.height = static_cast<int>(target_h);
  rect.x = static_cast<int>((cw - target_w) / 2);
  rect.y = static_cast<int>((ch - target_h) / 2);
  return rect;
}

/// Session/operation identity bound to one native standalone display HWND.
struct StandaloneWindowIdentity {
  uint64_t owner_id = 0;
  std::string operation_id;
  std::string realtime_id;
  uint64_t generation = 0;

  bool valid() const {
    return owner_id != 0 && !operation_id.empty() && !realtime_id.empty() &&
           generation != 0;
  }
};

/// Thread-safe WM_CLOSE deduplication gate bound to one active receive session.
///
/// Guarantees that:
/// 1. User-initiated WM_CLOSE emits at most once per bound window identity.
/// 2. Programmatic teardown (Detach/Release/Close) clears the binding first so
///    window destruction never triggers a spurious stop callback to Dart.
class StandaloneWindowCloseGate final {
 public:
  void Bind(StandaloneWindowIdentity identity) {
    std::lock_guard<std::mutex> lock(mutex_);
    identity_ = std::move(identity);
    bound_ = identity_.valid();
    close_emitted_ = false;
  }

  /// Atomically records the first user-initiated WM_CLOSE for the bound session.
  /// Returns true only once; duplicate WM_CLOSE or unbound windows return false.
  bool TryEmitClose(StandaloneWindowIdentity* out_identity) {
    std::lock_guard<std::mutex> lock(mutex_);
    if (!bound_ || close_emitted_) return false;
    close_emitted_ = true;
    if (out_identity != nullptr) {
      *out_identity = identity_;
    }
    return true;
  }

  /// Clears the binding during programmatic close/detach/release so no late
  /// WM_CLOSE notification can fire after teardown starts.
  void Clear() {
    std::lock_guard<std::mutex> lock(mutex_);
    bound_ = false;
    close_emitted_ = true;
    identity_ = {};
  }

 private:
  std::mutex mutex_;
  StandaloneWindowIdentity identity_;
  bool bound_ = false;
  bool close_emitted_ = false;
};

/// Thread-safe startup/timeout coordinator shared between Open() and UI thread.
///
/// Eliminates raw Win32 event handle races on timeout and guarantees the UI
/// thread exits promptly without entering the message loop if Open() timed out
/// or Close() raced with window creation.
class StandaloneWindowStartupCoordinator final {
 public:
  /// Waits up to [timeout] for the UI thread to signal completion.
  /// Marks startup cancelled on timeout so a late UI thread destroys its HWND
  /// and exits without blocking the Flutter platform thread.
  bool WaitForReady(std::chrono::milliseconds timeout) {
    std::unique_lock<std::mutex> lock(mutex_);
    const bool finished = cv_.wait_for(
        lock, timeout, [this] { return completed_ || cancelled_; });
    if (!finished || cancelled_) {
      cancelled_ = true;
      return false;
    }
    return succeeded_;
  }

  /// Signals completion from the UI thread. Returns false if Open() already
  /// timed out or Close() cancelled startup, telling the UI thread to destroy
  /// the window and exit immediately.
  bool Complete(bool succeeded) {
    std::lock_guard<std::mutex> lock(mutex_);
    completed_ = true;
    succeeded_ = succeeded && !cancelled_;
    const bool accepted = !cancelled_ && succeeded;
    cv_.notify_all();
    return accepted;
  }

  /// Marks startup cancelled and wakes any waiter immediately.
  void Cancel() {
    std::lock_guard<std::mutex> lock(mutex_);
    cancelled_ = true;
    cv_.notify_all();
  }

  /// Returns whether startup has been cancelled by timeout or Close().
  bool IsCancelled() const {
    std::lock_guard<std::mutex> lock(mutex_);
    return cancelled_;
  }

 private:
  mutable std::mutex mutex_;
  std::condition_variable cv_;
  bool completed_ = false;
  bool succeeded_ = false;
  bool cancelled_ = false;
};

}  // namespace realtime_media_windows

#endif  // REALTIME_MEDIA_WINDOWS_STANDALONE_WINDOW_LOGIC_H_
