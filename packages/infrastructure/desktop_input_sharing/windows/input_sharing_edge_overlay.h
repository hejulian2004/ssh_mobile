// Displays a click-through blue edge highlight bar on a target Windows monitor
// while aligning cross-screen display positions.
#ifndef RUNNER_INPUT_SHARING_EDGE_OVERLAY_H_
#define RUNNER_INPUT_SHARING_EDGE_OVERLAY_H_

#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#include <windows.h>

#include <string>

/// Owns a non-activating, click-through topmost overlay bar along one monitor edge.
class InputSharingEdgeOverlay {
 public:
  InputSharingEdgeOverlay() = default;
  ~InputSharingEdgeOverlay();

  /// Shows or moves the blue highlight bar on [display_id] along [edge]
  /// (`0=left`, `1=right`, `2=top`, `3=bottom`) covering `[low, high]` in
  /// `[0, 65535]`, and auto-hides after [duration_ms].
  void Show(const std::string& display_id,
            int edge,
            int low,
            int high,
            int duration_ms);

  /// Immediately hides any visible highlight bar and cancels its auto-hide timer.
  void Hide();

 private:
  static LRESULT CALLBACK WndProc(HWND hwnd, UINT msg, WPARAM wp, LPARAM lp);
  bool EnsureWindow();

  HWND hwnd_ = nullptr;
  static constexpr UINT_PTR kHideTimerId = 0x534d45;
};

#endif  // RUNNER_INPUT_SHARING_EDGE_OVERLAY_H_
