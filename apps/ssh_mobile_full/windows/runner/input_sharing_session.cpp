#include "input_sharing_session.h"
#include "input_sharing_bluetooth.h"

#include <algorithm>
#include <chrono>
#include <utility>

namespace {
using Clock = std::chrono::steady_clock;
using input_sharing::Stage;
constexpr ULONG_PTR kInjected = 0x534d4950;
constexpr wchar_t kWindowClass[] = L"SSHMobileInputSharing";
thread_local WindowsInputSharingSession* current = nullptr;

INPUT Pointer(DWORD flags, LONG x = 0, LONG y = 0, DWORD data = 0) {
  INPUT input{};
  input.type = INPUT_MOUSE;
  input.mi = {x, y, data, flags, 0, kInjected};
  return input;
}

bool Submit(INPUT input) { return SendInput(1, &input, sizeof(INPUT)) == 1; }

// Compare with the low 32 bits used by MSG.time and MSLLHOOKSTRUCT.time.
uint32_t MessageClock() { return static_cast<uint32_t>(GetTickCount64()); }
}  // namespace

WindowsInputSharingSession::WindowsInputSharingSession(uint64_t token, InputSharingApi api,
    std::vector<int32_t> settings, std::vector<InputSharingDisplay> displays,
    std::vector<int32_t> networks, std::unordered_map<int32_t, int32_t> usages, int polling_hz)
    : token_(token), api_(api), settings_(std::move(settings)), displays_(std::move(displays)),
      networks_(std::move(networks)), usages_(std::move(usages)),
      polling_hz_(std::clamp(polling_hz, 125, 1000)) {
  for (const auto& [scan, usage] : usages_) {
    auto [it, created] = native_keys_.try_emplace(usage, scan);
    if (!created && scan < it->second) it->second = scan;
  }
}

WindowsInputSharingSession::~WindowsInputSharingSession() {
  stopping_ = true;
  env_cv_.notify_all();
  radio_.reset();
  api_.close(token_);
  if (const auto id = thread_id_.load()) PostThreadMessageW(id, WM_QUIT, 0, 0);
  if (thread_.joinable()) thread_.join();
  if (env_thread_.joinable()) env_thread_.join();
}

bool WindowsInputSharingSession::Attach() {
  std::promise<bool> ready;
  auto pending = ready.get_future();
  thread_ = std::thread([this, ready = std::move(ready)]() mutable { Run(std::move(ready)); });
  const bool ok = pending.get();
  if (ok) {
    env_thread_ = std::thread([this]() { WatchEnvironment(); });
  }
  return ok;
}

void WindowsInputSharingSession::WatchEnvironment() {
  std::unique_lock<std::mutex> lock(env_mutex_);
  while (!stopping_) {
    if (env_cv_.wait_for(lock, std::chrono::milliseconds(1000), [this]() { return stopping_.load(); })) {
      return;
    }
    lock.unlock();
    const bool changed = InputSharingDisplays() != displays_ || InputSharingNetworks() != networks_;
    if (changed) {
      environment_changed_.store(true, std::memory_order_relaxed);
      if (const auto id = thread_id_.load()) PostThreadMessageW(id, WM_NULL, 0, 0);
      return;
    }
    lock.lock();
  }
}

// Radio availability never gates a LAN-only desktop session.
bool WindowsInputSharingSession::EnableBluetooth(bool enabled) {
  if (!enabled) radio_.reset();
  if (!enabled || stopping_ || !api_.open_radio || !api_.read_radio ||
      !api_.write_radio || !api_.close_radio) return false;
  if (!radio_) radio_ = std::make_unique<InputBluetooth>(token_, api_);
  return true;
}

// Never offer the system picker during an active or connecting session.
bool WindowsInputSharingSession::CanPairBluetooth() const {
  const int phase = Status();
  return radio_ && (phase == 1 || phase == -2);
}

// Pass the one-shot selection to the socket worker after Dart rechecks trust.
bool WindowsInputSharingSession::StartBluetooth(uint64_t selected) const {
  return !stopping_ && radio_ && radio_->Start(selected);
}

// Clear any previous radio discovery failure before trying LAN.
bool WindowsInputSharingSession::Start() const {
  if (radio_) radio_->Cancel();
  return !stopping_ && api_.start(token_);
}

// Cancel pending radio work as well as the native link.
void WindowsInputSharingSession::End() const {
  if (radio_) radio_->Cancel();
  api_.end(token_);
}
void WindowsInputSharingSession::EnterRemote() const {
  if (!stopping_) api_.report(token_, 13, 0, 0, 0, 0);
}
// Include the time spent discovering a physical service before Rust claims it.
int WindowsInputSharingSession::Status() const {
  return stopping_ ? -1 : (radio_ ? radio_->Status() : api_.status(token_));
}

void WindowsInputSharingSession::Run(std::promise<bool> ready) {
  MSG message{};
  PeekMessageW(&message, nullptr, 0, 0, PM_NOREMOVE);
  thread_id_ = GetCurrentThreadId();
  current = this;
  const bool installed = IsInputSharingDesktop() && Install();
  ready.set_value(installed);
  if (installed) {
    HANDLE pump_timer = CreateWaitableTimerExW(
        nullptr, nullptr, CREATE_WAITABLE_TIMER_HIGH_RESOLUTION, TIMER_ALL_ACCESS);
    if (!pump_timer) {
      pump_timer = CreateWaitableTimerExW(nullptr, nullptr, 0, TIMER_ALL_ACCESS);
    }
    input_sharing::PumpDeadline deadline(polling_hz_);
    const auto arm = [&]() {
      deadline.Arm(std::chrono::steady_clock::now(), pump_timer != nullptr);
      if (!pump_timer) return;
      LARGE_INTEGER due{};
      due.QuadPart = -10000000LL / polling_hz_;  // 100ns units matching configured Hz.
      if (!SetWaitableTimer(pump_timer, &due, 0, nullptr, nullptr, FALSE)) {
        CloseHandle(pump_timer);
        pump_timer = nullptr;
        deadline.Arm(std::chrono::steady_clock::now(), false);
      }
    };
    arm();
    while (!stopping_) {
      const auto dispatch_start = Clock::now();
      const bool busy = input_sharing::DispatchBatch([&]() {
        if (!PeekMessageW(&message, nullptr, 0, 0, PM_REMOVE)) return false;
        if (message.message == WM_QUIT) {
          stopping_ = true;
          return false;
        }
        TranslateMessage(&message);
        DispatchMessageW(&message);
        return !stopping_;
      });
      if (phase_ == 5 || phase_ == 6) {
        (phase_ == 5 ? sent_ : received_).Measure(Stage::Dispatch, dispatch_start, Clock::now());
      }
      if (stopping_) break;
      const DWORD remaining = deadline.Remaining(std::chrono::steady_clock::now());
      if (!remaining || (pump_timer && WaitForSingleObject(pump_timer, 0) == WAIT_OBJECT_0)) {
        Pump();
        arm();
        continue;
      }
      if (busy) continue;
      const DWORD waited = MsgWaitForMultipleObjectsEx(
          pump_timer ? 1 : 0, pump_timer ? &pump_timer : nullptr,
          remaining, QS_ALLINPUT, MWMO_INPUTAVAILABLE);
      if (waited == WAIT_TIMEOUT || (pump_timer && waited == WAIT_OBJECT_0)) {
        Pump();
        arm();
      } else if (waited == WAIT_FAILED) {
        break;
      }
    }
    if (pump_timer) CloseHandle(pump_timer);
  }
  stopping_ = true;
  if (const auto id = mouse_thread_id_.load()) PostThreadMessageW(id, WM_QUIT, 0, 0);
  if (mouse_thread_.joinable()) mouse_thread_.join();
  api_.close(token_);
  Capture(-1);
  if (check_restore_ && IsInputSharingDesktop()) Warp(anchor_.x, anchor_.y);
  Release();
  if (keyboard_) UnhookWindowsHookEx(keyboard_);
  if (cursor_window_) DestroyWindow(cursor_window_);
  UnregisterClassW(kWindowClass, GetModuleHandleW(nullptr));
  current = nullptr;
  thread_id_ = 0;
}

bool WindowsInputSharingSession::Install() {
  const auto module = GetModuleHandleW(nullptr);
  WNDCLASSW definition{};
  definition.lpfnWndProc = Message;
  // A layered window with no painted surface can be skipped by hit testing.
  definition.hbrBackground = static_cast<HBRUSH>(GetStockObject(BLACK_BRUSH));
  definition.hInstance = module;
  definition.lpszClassName = kWindowClass;
  if (!RegisterClassW(&definition)) return false;
  cursor_window_ = CreateWindowExW(WS_EX_TOOLWINDOW | WS_EX_NOACTIVATE | WS_EX_LAYERED,
      kWindowClass, L"", WS_POPUP, 0, 0, 1, 1, nullptr, nullptr, module, nullptr);
  if (!cursor_window_) return false;
  if (!SetLayeredWindowAttributes(cursor_window_, 0, 1, LWA_ALPHA)) return false;
  keyboard_ = SetWindowsHookExW(WH_KEYBOARD_LL, Keyboard, module, 0);
  if (!keyboard_ || !api_.attach(token_, settings_.data(), settings_.size())) return false;
  std::promise<bool> ready;
  auto pending = ready.get_future();
  mouse_thread_ = std::thread(&WindowsInputSharingSession::MouseLoop, this, std::move(ready));
  if (!pending.get()) return false;
  for (const auto& [scan, usage] : usages_) {
    const auto vkey = MapVirtualKeyW(scan, MAPVK_VSC_TO_VK_EX);
    if (vkey && (GetAsyncKeyState(vkey) & 0x8000)) {
      api_.report(token_, 10, usage, 1, 0, 0);
    }
  }
  return true;
}

// This queue never owns a visible window or dispatches synthetic input.
// GetMessage sleeps until input arrives. Shutdown posts WM_QUIT before join.
void WindowsInputSharingSession::MouseLoop(std::promise<bool> ready) {
  current = this;
  SetThreadPriority(GetCurrentThread(), THREAD_PRIORITY_ABOVE_NORMAL);
  const auto module = GetModuleHandleW(nullptr);
  HWND sink = CreateWindowExW(0, kWindowClass, L"", 0, 0, 0, 0, 0,
                              HWND_MESSAGE, nullptr, module, nullptr);
  RAWINPUTDEVICE raw{1, 2, RIDEV_INPUTSINK, sink};
  const bool registered = sink && IsInputSharingDesktop() &&
      RegisterRawInputDevices(&raw, 1, sizeof(raw));
  GetCursorPos(&last_pointer_);
  HHOOK hook = registered ? SetWindowsHookExW(WH_MOUSE_LL, Mouse, module, 0) : nullptr;
  mouse_thread_id_ = GetCurrentThreadId();
  ready.set_value(hook != nullptr);
  MSG message{};
  while (hook && !stopping_ && GetMessageW(&message, nullptr, 0, 0) > 0) {
    DispatchMessageW(&message);
  }
  stopping_ = true;
  mouse_thread_id_ = 0;
  if (hook) UnhookWindowsHookEx(hook);
  if (registered) {
    raw = {1, 2, RIDEV_REMOVE, nullptr};
    RegisterRawInputDevices(&raw, 1, sizeof(raw));
  }
  if (sink) DestroyWindow(sink);
  current = nullptr;
}

LRESULT CALLBACK WindowsInputSharingSession::Message(HWND window, UINT message,
    WPARAM wparam, LPARAM lparam) {
  if (current) {
    if (message == WM_INPUT) current->RawMotion(reinterpret_cast<HRAWINPUT>(lparam));
    if (message == WM_SETCURSOR && window == current->cursor_window_ && current->parking_.active()) {
      SetCursor(nullptr);
      return TRUE;
    }
  }
  return DefWindowProcW(window, message, wparam, lparam);
}

LRESULT CALLBACK WindowsInputSharingSession::Keyboard(int code, WPARAM wparam, LPARAM lparam) {
  if (code == HC_ACTION && current && current->OnKey(*reinterpret_cast<const KBDLLHOOKSTRUCT*>(lparam))) return 1;
  return CallNextHookEx(nullptr, code, wparam, lparam);
}

LRESULT CALLBACK WindowsInputSharingSession::Mouse(int code, WPARAM wparam, LPARAM lparam) {
  if (code == HC_ACTION && current && current->OnMouse(wparam, *reinterpret_cast<const MSLLHOOKSTRUCT*>(lparam))) return 1;
  return CallNextHookEx(nullptr, code, wparam, lparam);
}

bool WindowsInputSharingSession::OnKey(const KBDLLHOOKSTRUCT& event) {
  if (stopping_ || (event.flags & LLKHF_INJECTED)) return false;
  const auto scan = static_cast<int32_t>(event.scanCode | ((event.flags & LLKHF_EXTENDED) ? 0xe000 : 0));
  const auto usage = usages_.find(scan);
  if (usage == usages_.end()) return api_.status(token_) == 5;
  const bool down = !(event.flags & LLKHF_UP);
  bool suppress = api_.report(token_, 10, usage->second, down, 0, 0);
  if (down && suppress) suppressed_keys_.insert(usage->second);
  if (!down && suppressed_keys_.erase(usage->second)) suppress = true;
  // Pump releases injected keys after a handoff, outside the hook.
  return suppress;
}

bool WindowsInputSharingSession::OnMouse(WPARAM type, const MSLLHOOKSTRUCT& event) {
  if (stopping_ || (event.flags & LLMHF_INJECTED)) return false;
  const auto arrival = MessageClock();
  const auto before = ReadPhase();
  bool suppress = false;
  if (type == WM_MOUSEMOVE) {
    if (before == 5) sent_.timing.Hook(event.time, arrival, epoch_.load());
    // Pump owns the cursor window and SendInput outside WH_MOUSE_LL.
    if (input_sharing::UsesRawMotion(before)) return true;
    suppress = api_.report(token_, 7, event.pt.x, event.pt.y,
        event.pt.x - last_pointer_.x, event.pt.y - last_pointer_.y);
    if (!suppress) last_pointer_ = event.pt;
  } else if (type == WM_MOUSEWHEEL || type == WM_MOUSEHWHEEL) {
    const auto delta = static_cast<short>(HIWORD(event.mouseData));
    suppress = api_.report(token_, 9, type == WM_MOUSEHWHEEL ? delta : 0,
                           type == WM_MOUSEWHEEL ? delta : 0, 0, 0);
  } else {
    int button = 0;
    bool down = false;
    switch (type) {
      case WM_LBUTTONDOWN: down = true; [[fallthrough]];
      case WM_LBUTTONUP: button = 1; break;
      case WM_RBUTTONDOWN: down = true; [[fallthrough]];
      case WM_RBUTTONUP: button = 2; break;
      case WM_MBUTTONDOWN: down = true; [[fallthrough]];
      case WM_MBUTTONUP: button = 3; break;
      case WM_XBUTTONDOWN: down = true; [[fallthrough]];
      case WM_XBUTTONUP: button = HIWORD(event.mouseData) == XBUTTON1 ? 4 : 5; break;
      default: return false;
    }
    suppress = api_.report(token_, 8, button, down, 0, 0);
    if (down && suppress) suppressed_buttons_.insert(button);
    if (!down && suppressed_buttons_.erase(button)) suppress = true;
  }
  return suppress;
}

void WindowsInputSharingSession::RawMotion(HRAWINPUT input) {
  const auto arrival = MessageClock();
  const auto stamp = static_cast<uint32_t>(GetMessageTime());
  const int status = ReadPhase();
  if (stopping_ || status < 3 || status > 7) return;
  RAWINPUT data{};
  UINT count = sizeof(data);
  if (GetRawInputData(input, RID_INPUT, &data, &count, sizeof(RAWINPUTHEADER)) == UINT(-1) ||
      data.header.dwType != RIM_TYPEMOUSE || !data.header.hDevice ||
      (data.data.mouse.usFlags & MOUSE_MOVE_ABSOLUTE)) return;
  if (input_sharing::UsesRawMotion(status)) {
    if (status == 5 && (data.data.mouse.lLastX || data.data.mouse.lLastY)) {
      sent_.timing.Raw(stamp, arrival);
      sent_.Move(Clock::now(), epoch_.load());
    }
    const auto start = Clock::now();
    api_.report(token_, 7, 0, 0, data.data.mouse.lLastX, data.data.mouse.lLastY);
    sent_.Measure(Stage::Report, start, Clock::now());
    return;
  }
  POINT point{};
  if (GetCursorPos(&point)) {
    api_.report(token_, 7, point.x, point.y, data.data.mouse.lLastX, data.data.mouse.lLastY);
  }
}

int WindowsInputSharingSession::ReadPhase() {
  const auto start = Clock::now();
  const int phase = api_.status(token_);
  if (phase == 5 || phase == 6) {
    (phase == 5 ? sent_ : received_).Measure(Stage::Status, start, Clock::now());
  }
  return phase;
}

std::array<int32_t, 30> WindowsInputSharingSession::TakeMotionStats() {
  std::array<int32_t, 30> result{};
  const auto sent = sent_.Take();
  const auto received = received_.Take();
  std::copy(sent.begin(), sent.end(), result.begin());
  std::copy(received.begin(), received.end(), result.begin() + sent.size());
  return result;
}

void WindowsInputSharingSession::Pump() {
  if (environment_changed_.load(std::memory_order_relaxed)) {
    stopping_ = true;
    return;
  }
  if (const auto now = GetTickCount64(); now >= environment_check_) {
    environment_check_ = now + 250;
    const auto started = Clock::now();
    if (!IsInputSharingDesktop()) {
      stopping_ = true;
      return;
    }
    if (phase_ == 5 || phase_ == 6) {
      (phase_ == 5 ? sent_ : received_).Measure(Stage::Desktop, started, Clock::now());
    }
  }
  const int phase = ReadPhase();
  if (phase == -1) {
    stopping_ = true;
    return;
  }
  if (phase_ == 6 && phase != 6) Release();
  if (phase != phase_) ++epoch_;
  phase_ = phase;
  auto& stats = phase == 5 ? sent_ : received_;
  if (phase == 5 || phase == 6) stats.Pump(Clock::now(), epoch_.load());
  Capture(phase);
  if (phase == 6) scroll_.Tick();
  const auto started = Clock::now();
  std::array<int32_t, 5> action{};
  for (int i = 0; i < 64 && api_.next(token_, action.data()); ++i) {
    if (phase == 6 && action[0] == 7) received_.Move(Clock::now(), epoch_.load());
    if (!Apply(action)) {
      stopping_ = true;
      return;
    }
  }
  if (phase == 5 || phase == 6) stats.Measure(Stage::Action, started, Clock::now());
}

bool WindowsInputSharingSession::Apply(const std::array<int32_t, 5>& action) {
  if (action[0] == 8 || action[0] == 10) scroll_.Finish();
  switch (action[0]) {
    case 6: Release(); return true;
    case 7:
      if (!Warp(action[1], action[2])) return false;
      // A received move replaces the saved anchor once control is back here.
      if (phase_ != 5) check_restore_ = false;
      return true;
    case 8: return SendButton(action[1], action[2] == 1);
    case 9:
      if (phase_ == 6 && keys_.empty() && buttons_.empty() &&
          scroll_.Pan(action[1], action[2])) return true;
      return (action[1] == 0 || Submit(Pointer(MOUSEEVENTF_HWHEEL, 0, 0, static_cast<DWORD>(action[1]))))
          && (action[2] == 0 || Submit(Pointer(MOUSEEVENTF_WHEEL, 0, 0, static_cast<DWORD>(action[2]))));
    case 10: return SendKey(action[1], action[2] == 1);
    default: return false;
  }
}

bool WindowsInputSharingSession::Warp(int x, int y) {
  // SetCursorPos uses the exact rcMonitor virtual-screen coordinate space and
  // avoids MOUSEEVENTF_VIRTUALDESK multi-monitor / mixed-DPI coordinate jumps.
  if (SetCursorPos(x, y)) return true;
  const int left = GetSystemMetrics(SM_XVIRTUALSCREEN);
  const int top = GetSystemMetrics(SM_YVIRTUALSCREEN);
  const int width = GetSystemMetrics(SM_CXVIRTUALSCREEN);
  const int height = GetSystemMetrics(SM_CYVIRTUALSCREEN);
  const auto absolute = [](int value, int start, int extent) -> LONG {
    if (extent < 1) return 0;
    return static_cast<LONG>(std::clamp<int64_t>((int64_t(value) - start) * 65536 / extent + 32768 / extent, 0, 65535));
  };
  return Submit(Pointer(MOUSEEVENTF_MOVE | MOUSEEVENTF_ABSOLUTE | MOUSEEVENTF_VIRTUALDESK,
      absolute(x, left, width), absolute(y, top, height)));
}

bool WindowsInputSharingSession::SendKey(int usage, bool down) {
  const auto key = native_keys_.find(usage);
  if (key == native_keys_.end() || (!down && !keys_.count(usage))) return true;
  INPUT input{};
  input.type = INPUT_KEYBOARD;
  input.ki.wScan = static_cast<WORD>(key->second & 0xff);
  input.ki.dwFlags = KEYEVENTF_SCANCODE | (down ? 0 : KEYEVENTF_KEYUP);
  if ((key->second & 0xff00) == 0xe000) input.ki.dwFlags |= KEYEVENTF_EXTENDEDKEY;
  input.ki.dwExtraInfo = kInjected;
  if (!Submit(input)) return false;
  if (down) keys_.insert(usage); else keys_.erase(usage);
  return true;
}

bool WindowsInputSharingSession::SendButton(int button, bool down) {
  static constexpr DWORD down_flags[] = {0, MOUSEEVENTF_LEFTDOWN, MOUSEEVENTF_RIGHTDOWN,
      MOUSEEVENTF_MIDDLEDOWN, MOUSEEVENTF_XDOWN, MOUSEEVENTF_XDOWN};
  static constexpr DWORD up_flags[] = {0, MOUSEEVENTF_LEFTUP, MOUSEEVENTF_RIGHTUP,
      MOUSEEVENTF_MIDDLEUP, MOUSEEVENTF_XUP, MOUSEEVENTF_XUP};
  if (button < 1 || button > 5) return false;
  if (!down && !buttons_.count(button)) return true;
  if (!Submit(Pointer(down ? down_flags[button] : up_flags[button], 0, 0,
      button < 4 ? 0 : button == 4 ? XBUTTON1 : XBUTTON2))) return false;
  if (down) buttons_.insert(button); else buttons_.erase(button);
  return true;
}

void WindowsInputSharingSession::Release() {
  scroll_.Reset();
  const auto keys = keys_;
  const auto buttons = buttons_;
  for (const auto key : keys) SendKey(key, false);
  for (const auto button : buttons) SendButton(button, false);
}

/// Leave mouse capture and injection on separate queues. Only remember the
/// return point once, even if the shell takes the cursor back mid-session.
void WindowsInputSharingSession::Capture(int phase) {
  using input_sharing::CursorAction;
  const auto action = parking_.Update(phase, GetTickCount64(), InputSharingCursorHidden);
  if (action == CursorAction::None) return;
  const auto started = MessageClock();
  if (action == CursorAction::Restore) {
    SetThreadPriority(GetCurrentThread(), THREAD_PRIORITY_NORMAL);
    ShowWindow(cursor_window_, SW_HIDE);
    SetCursor(LoadCursorW(nullptr, IDC_ARROW));
  } else {
    if (action == CursorAction::Park) {
      SetThreadPriority(GetCurrentThread(), THREAD_PRIORITY_ABOVE_NORMAL);
      check_restore_ = false;
    }
    if (!check_restore_) check_restore_ = GetCursorPos(&anchor_) != FALSE;
    if (check_restore_) ParkInputSharingCursor(cursor_window_, anchor_);
  }
  (phase == 5 ? sent_ : received_).timing.Capture(MessageClock() - started);
}
