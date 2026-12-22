#ifndef RUNNER_INPUT_SHARING_CHANNEL_H_
#define RUNNER_INPUT_SHARING_CHANNEL_H_

#include <flutter/encodable_value.h>
#include <flutter/method_channel.h>

#include <memory>

#include "input_sharing_clipboard.h"
#include "input_sharing_drag_promise.h"
#include "input_sharing_session.h"

class InputSharingChannel {
 public:
  InputSharingChannel(HWND window, flutter::BinaryMessenger* messenger);
  ~InputSharingChannel();
  bool HandleMessage(UINT message, WPARAM wparam, LPARAM lparam);
  bool HideWhileSharing();

 private:
  bool Attach(const flutter::EncodableMap& args);
  void UpdateTray();
  void Close();
  void Release(bool reopen);

  const HWND window_;
  const bool chinese_;
  flutter::MethodChannel<flutter::EncodableValue> channel_;
  std::unique_ptr<WindowsInputSharingSession> session_;
  std::unique_ptr<input_sharing_clipboard::EdgeDropWindow> edge_drop_;
  std::shared_ptr<input_sharing_drag::WindowsDragPromiseHost> drag_promise_;
  // A nested system modal loop can process window destruction and detach.
  std::shared_ptr<bool> pairing_;
  uint64_t selected_ = 0;
  bool tray_ = false;
  bool hidden_ = false;
  bool keep_alive_reconnecting_ = false;
  bool tray_reconnecting_ = false;
  int phase_ = 0;
};

#endif
