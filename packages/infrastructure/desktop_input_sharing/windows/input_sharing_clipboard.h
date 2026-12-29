// Native Windows clipboard (text, PNG/DIB image, CF_HDROP files) and edge
// drag-and-drop capture for desktop collaboration.

#ifndef RUNNER_INPUT_SHARING_CLIPBOARD_H_
#define RUNNER_INPUT_SHARING_CLIPBOARD_H_

#include <windows.h>

#include <flutter/encodable_value.h>

#include <cstdint>
#include <functional>
#include <optional>
#include <string>
#include <vector>

namespace input_sharing_clipboard {

/// Reads the current Windows clipboard snapshot, skipping payload reads when
/// [last_seq] matches `GetClipboardSequenceNumber()`.
flutter::EncodableMap ReadClipboardSnapshot(std::optional<int64_t> last_seq);

/// Writes UTF-8 [text] to the Windows clipboard and returns the new sequence.
int64_t WriteClipboardText(const std::string& text);

/// Writes PNG bytes to the Windows clipboard as both `PNG` and `CF_DIB`,
/// returning the new clipboard sequence number.
int64_t WriteClipboardImage(const std::vector<uint8_t>& png_bytes);

/// Writes UTF-8 local file [paths] to the Windows clipboard as `CF_HDROP`,
/// returning the new clipboard sequence number.
int64_t WriteClipboardFiles(const std::vector<std::string>& paths);

/// Opens [path] in Windows File Explorer.
void OpenLocalFolder(const std::string& path);

/// Thin invisible edge window that activates only while dragging with the left
/// mouse button near the configured crossing edge to capture dropped files.
class EdgeDropWindow {
 public:
  using DropCallback = std::function<void(std::vector<std::string>)>;

  explicit EdgeDropWindow(DropCallback on_drop);
  ~EdgeDropWindow();

  /// Updates the configured monitor rectangle and edge (`0..3`).
  void Configure(RECT display_rect, int edge);

  /// Shows or hides the thin edge drop strip based on active drag proximity.
  void UpdateVisibility(bool active_local_phase);

  /// Hides and clears the configured edge geometry.
  void Reset();

 private:
  static LRESULT CALLBACK WndProc(HWND hwnd, UINT msg, WPARAM wp, LPARAM lp);
  void EnsureCreated();
  void HandleDrop(HDROP drop);
  RECT ComputeStripRect() const;
  bool CursorNearEdge(POINT pt) const;

  DropCallback on_drop_;
  HWND hwnd_ = nullptr;
  void* drop_target_ = nullptr;
  bool ole_initialized_ = false;
  ULONGLONG last_offer_tick_ = 0;
  RECT display_rect_{};
  int edge_ = -1;
  bool visible_ = false;
  int hide_countdown_ = 0;
};

}  // namespace input_sharing_clipboard

#endif
