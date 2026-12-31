#ifndef RUNNER_INPUT_SHARING_CHANNEL_H_
#define RUNNER_INPUT_SHARING_CHANNEL_H_

#include <flutter/encodable_value.h>
#include <flutter/method_channel.h>

#include <memory>
#include <optional>
#include <string>
#include <vector>

#include "input_sharing_clipboard.h"
#include "input_sharing_drag_promise.h"
#include "input_sharing_edge_overlay.h"
#include "input_sharing_session.h"
#include "input_sharing_uipi.h"

class InputSharingChannel {
 public:
  InputSharingChannel(HWND window, flutter::BinaryMessenger* messenger);
  ~InputSharingChannel();
  bool HandleMessage(UINT message, WPARAM wparam, LPARAM lparam);
  bool HideWhileSharing();
  void EnsureTopLevelWindow(HWND hwnd);

 private:
  bool Attach(const flutter::EncodableMap& args);
  void UpdateTray();
  void CheckElevatedForeground(bool active);
  void Close();
  void Release(bool reopen);

  HWND window_;
  const bool chinese_;
  flutter::MethodChannel<flutter::EncodableValue> channel_;
  std::unique_ptr<WindowsInputSharingSession> session_;
  std::unique_ptr<input_sharing_clipboard::EdgeDropWindow> edge_drop_;
  InputSharingEdgeOverlay edge_overlay_;
  std::shared_ptr<input_sharing_drag::WindowsDragPromiseHost> drag_promise_;
  // A nested system modal loop can process window destruction and detach.
  std::shared_ptr<bool> pairing_;
  std::optional<std::vector<InputSharingDisplayOrigin>> pending_display_snapshot_;
  uint64_t selected_ = 0;
  bool tray_ = false;
  bool hidden_ = false;
  bool keep_alive_reconnecting_ = false;
  bool tray_reconnecting_ = false;
  int phase_ = 0;
  uint64_t last_uipi_check_ms_ = 0;
  input_sharing::ElevatedForegroundNotifier uipi_notifier_;
  std::wstring app_name_ = L"SSH Mobile";
  std::wstring app_name_zh_ = L"SSH Mobile";
};

#endif
