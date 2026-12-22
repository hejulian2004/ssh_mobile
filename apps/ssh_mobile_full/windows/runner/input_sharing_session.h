#ifndef RUNNER_INPUT_SHARING_SESSION_H_
#define RUNNER_INPUT_SHARING_SESSION_H_

#include <array>
#include <atomic>
#include <chrono>
#include <condition_variable>
#include <future>
#include <memory>
#include <mutex>
#include <thread>
#include <unordered_map>
#include <unordered_set>

#include "input_sharing_environment.h"
#include "input_sharing_pump.h"

class InputBluetooth;

class WindowsInputSharingSession {
 public:
  static constexpr ULONG_PTR kInjected = 0x534d4950;
  WindowsInputSharingSession(uint64_t token, InputSharingApi api,
      std::vector<int32_t> layout, std::vector<InputSharingDisplay> displays,
      std::vector<int32_t> networks, std::unordered_map<int32_t, int32_t> usages,
      int polling_hz);
  ~WindowsInputSharingSession();
  bool Attach();
  bool EnableBluetooth(bool enabled);
  bool CanPairBluetooth() const;
  bool StartBluetooth(uint64_t selected) const;
  bool Start() const;
  void End() const;
  /// Request a focus transition before publishing drag metadata.
  bool CrossWithFiles() const;
  /// Synchronize pointer restoration and press injection with the input pump.
  bool PrepareDragHold();
  bool PressDragHold(HWND catcher);
  int Status() const;
  std::array<int32_t, 30> TakeMotionStats();

 private:
  static LRESULT CALLBACK Message(HWND window, UINT message, WPARAM wparam, LPARAM lparam);
  static LRESULT CALLBACK Keyboard(int code, WPARAM wparam, LPARAM lparam);
  static LRESULT CALLBACK Mouse(int code, WPARAM wparam, LPARAM lparam);

  static constexpr UINT kMsgDragPrepare = WM_APP + 80;
  static constexpr UINT kMsgDragPress = WM_APP + 81;
  bool RequestDrag(UINT message, HWND catcher);
  bool HandleDrag(UINT message, HWND catcher);
  input_sharing::DragPress drag_press_;
  std::atomic<UINT> drag_request_{0};
  std::atomic<HWND> catcher_{nullptr};
  void Run(std::promise<bool> ready);
  void WatchEnvironment();
  bool Install();
  void Pump();
  void MouseLoop(std::promise<bool> ready);
  int ReadPhase();
  void RawMotion(HRAWINPUT input);
  bool OnKey(const KBDLLHOOKSTRUCT& event);
  bool OnMouse(WPARAM type, const MSLLHOOKSTRUCT& event);
  bool Apply(const std::array<int32_t, 5>& action);
  bool SendKey(int usage, bool down);
  bool SendButton(int button, bool down);
  bool Warp(int x, int y);
  void Release();
  void Capture(int phase);

  std::unique_ptr<InputBluetooth> radio_;
  const uint64_t token_;
  const InputSharingApi api_;
  const std::vector<int32_t> settings_;
  const std::vector<InputSharingDisplay> displays_;
  const std::vector<int32_t> networks_;
  const std::unordered_map<int32_t, int32_t> usages_;
  const int polling_hz_;
  std::unordered_map<int32_t, int32_t> native_keys_;
  std::unordered_set<int32_t> keys_;
  std::unordered_set<int32_t> buttons_;
  std::unordered_set<int32_t> suppressed_keys_;
  std::unordered_set<int32_t> suppressed_buttons_;
  HHOOK keyboard_ = nullptr;
  std::thread mouse_thread_;
  std::atomic<DWORD> mouse_thread_id_{0};
  HWND cursor_window_ = nullptr;
  POINT anchor_{};
  POINT last_pointer_{};
  input_sharing::CursorParking parking_;
  WindowsInputScroll scroll_;
  bool check_restore_ = false;
  int phase_ = 0;
  // Only the mouse thread writes sent motion. Only the pump injects.
  std::atomic<uint32_t> epoch_{0};
  input_sharing::MotionBucket sent_, received_;
  ULONGLONG environment_check_ = 0;
  std::atomic<bool> environment_changed_{false};
  std::atomic<bool> stopping_{false};
  std::atomic<DWORD> thread_id_{0};
  std::mutex env_mutex_;
  std::condition_variable env_cv_;
  std::thread env_thread_;
  std::thread thread_;
};

#endif
