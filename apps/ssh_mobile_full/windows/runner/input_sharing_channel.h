#ifndef RUNNER_INPUT_SHARING_CHANNEL_H_
#define RUNNER_INPUT_SHARING_CHANNEL_H_

#include <flutter/method_channel.h>

#include "input_sharing_session.h"

class InputSharingChannel {
 public:
  InputSharingChannel(HWND window, flutter::BinaryMessenger* messenger);
  ~InputSharingChannel();
  bool HandleMessage(UINT message, WPARAM wparam, LPARAM lparam);

 private:
  bool Attach(const flutter::EncodableMap& args);
  bool HideWhileSharing();
  void UpdateTray();
  void Close();
  void Release(bool reopen);

  const HWND window_;
  const bool chinese_;
  flutter::MethodChannel<flutter::EncodableValue> channel_;
  std::unique_ptr<WindowsInputSharingSession> session_;
  bool tray_ = false;
  bool hidden_ = false;
  int phase_ = 0;
};

#endif
