// Native Windows floating drag-promise card and lazy OLE DoDragDrop
// (CFSTR_FILEDESCRIPTORW + CFSTR_FILECONTENTS) for Mac-to-Windows file drops.

#ifndef RUNNER_INPUT_SHARING_DRAG_PROMISE_H_
#define RUNNER_INPUT_SHARING_DRAG_PROMISE_H_

#include <windows.h>

#include <cstdint>
#include <functional>
#include <string>
#include <vector>

namespace input_sharing_drag {

/// Metadata for one file promised by a paired peer.
struct DragPromiseFile {
  int index = 0;
  std::string name;
  int64_t size = 0;
};

/// Hosts a floating non-activating card near the shared screen edge on Windows
/// that starts a native OLE `DoDragDrop` file promise when dragged.
class WindowsDragPromiseHost {
 public:
  using DoneCallback = std::function<void(bool)>;
  using FulfillHandler = std::function<void(
      const std::string& offer_id, int file_index, const std::string& temp_path,
      DoneCallback done)>;

  WindowsDragPromiseHost(bool chinese, FulfillHandler on_fulfill);
  ~WindowsDragPromiseHost();

  /// Updates the configured display geometry for edge placement.
  void Configure(RECT display_rect, int edge);

  /// Shows the floating card for [offer_id] and [files].
  void Present(const std::string& offer_id, std::vector<DragPromiseFile> files);

  /// Hides the floating card and cancels auto-dismiss.
  void Dismiss();

 private:
  static LRESULT CALLBACK WndProc(HWND hwnd, UINT msg, WPARAM wp, LPARAM lp);
  void EnsureCreated();
  void Paint(HDC hdc);
  void BeginOleDrag();
  RECT ComputeCardRect() const;
  bool FetchPromisedFileSync(const std::string& offer_id, int file_index,
                             const std::string& temp_path);

  const bool chinese_;
  FulfillHandler on_fulfill_;
  HWND hwnd_ = nullptr;
  bool ole_initialized_ = false;
  RECT display_rect_{};
  int edge_ = -1;
  std::string offer_id_;
  std::vector<DragPromiseFile> files_;
  bool mouse_down_ = false;
  bool dragging_ = false;
  POINT down_pt_{};
};

}  // namespace input_sharing_drag

#endif
