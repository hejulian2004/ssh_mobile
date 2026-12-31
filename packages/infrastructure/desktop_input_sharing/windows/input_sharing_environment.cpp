#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#include <winsock2.h>
#include <ws2tcpip.h>

#include "input_sharing_environment.h"
#include "input_sharing_session.h"

#include <iphlpapi.h>
#include <shellapi.h>

#include <algorithm>
#include <chrono>
#include <utility>

bool InputSharingDisplay::operator==(const InputSharingDisplay& other) const {
  return id == other.id && EqualRect(&rect, &other.rect);
}

namespace {
/// Converts a null-terminated UTF-16 string to UTF-8, returning empty on error.
std::string Utf8FromUtf16(const wchar_t* utf16_string) {
  if (utf16_string == nullptr) return {};
  const int required = WideCharToMultiByte(
      CP_UTF8, WC_ERR_INVALID_CHARS, utf16_string, -1, nullptr, 0, nullptr,
      nullptr);
  if (required <= 1) return {};
  const size_t target_length = static_cast<size_t>(required - 1);
  std::string out(target_length, '\0');
  const int written = WideCharToMultiByte(
      CP_UTF8, WC_ERR_INVALID_CHARS, utf16_string,
      static_cast<int>(wcslen(utf16_string)), out.data(), required - 1, nullptr,
      nullptr);
  return written == 0 ? std::string{} : out;
}

BOOL CALLBACK ReadDisplay(HMONITOR monitor, HDC, LPRECT, LPARAM argument) {
  MONITORINFOEXW info{};
  info.cbSize = sizeof(info);
  if (!GetMonitorInfoW(monitor, &info)) return TRUE;
  DISPLAY_DEVICEW display{};
  display.cb = sizeof(display);
  const auto found = EnumDisplayDevicesW(info.szDevice, 0, &display,
                                         EDD_GET_DEVICE_INTERFACE_NAME);
  auto* displays = reinterpret_cast<std::vector<InputSharingDisplay>*>(argument);
  const auto label = found && display.DeviceString[0] ? display.DeviceString : info.szDevice;
  auto id = found && display.DeviceID[0] ? Utf8FromUtf16(display.DeviceID) : std::string{};
  if (id.empty()) return TRUE;
  int32_t width_mm = 0;
  int32_t height_mm = 0;
  if (HDC dc = CreateDCW(L"DISPLAY", info.szDevice, nullptr, nullptr)) {
    width_mm = std::max(0, GetDeviceCaps(dc, HORZSIZE));
    height_mm = std::max(0, GetDeviceCaps(dc, VERTSIZE));
    DeleteDC(dc);
  }
  const bool is_primary = (info.dwFlags & MONITORINFOF_PRIMARY) != 0;
  displays->push_back({std::move(id), Utf8FromUtf16(label), info.szDevice,
                       info.rcMonitor, width_mm, height_mm, is_primary});
  return TRUE;
}
// True when `ip` (host byte order) is a usable non-loopback unicast IPv4
// on an active OS adapter (physical or virtual/TUN) without hardcoding ranges.
bool IsRoutableUnicast(uint32_t ip) {
  const uint32_t first = (ip >> 24) & 0xFF;
  return first != 0 && first != 127 && first < 224;
}

int PrivateClass(uint32_t ip) {
  const int first = static_cast<int>((ip >> 24) & 0xFF);
  const int second = static_cast<int>((ip >> 16) & 0xFF);
  if (first == 0 || first == 127 || first >= 224) return 0;
  if (first == 169 && second == 254) return 0;
  if (first == 10) return 1000;
  if (first == 172) return (second >= 16 && second <= 31) ? 1001 : (second < 16 ? 1002 : 1003);
  if (first == 192 && second == 168) return 1004;
  return first;
}
}  // namespace

// One aligned unicast prefix. Invalid or mixed address classes fail the attach.
std::optional<std::pair<int32_t, int32_t>> ParseInputSharingAllowedPrefix(
    const std::string& raw) {
  std::string text = raw;
  while (!text.empty() && (text.front() == ' ' || text.front() == '\t')) text.erase(text.begin());
  while (!text.empty() && (text.back() == ' ' || text.back() == '\t')) text.pop_back();
  const auto slash = text.find('/');
  if (slash == std::string::npos || text.find('/', slash + 1) != std::string::npos) return std::nullopt;
  const auto address = text.substr(0, slash);
  const auto prefix_text = text.substr(slash + 1);
  if (prefix_text.empty() || prefix_text.size() > 2) return std::nullopt;
  if (prefix_text.size() > 1 && prefix_text[0] == '0') return std::nullopt;
  int prefix = 0;
  for (const char ch : prefix_text) {
    if (ch < '0' || ch > '9') return std::nullopt;
    prefix = prefix * 10 + (ch - '0');
  }
  if (prefix < 8 || prefix > 32) return std::nullopt;
  uint32_t ip = 0;
  int octets = 0;
  std::string part;
  for (size_t i = 0; i <= address.size(); ++i) {
    if (i == address.size() || address[i] == '.') {
      if (octets == 4 || part.empty() || part.size() > 3) return std::nullopt;
      if (part.size() > 1 && part[0] == '0') return std::nullopt;
      int octet = 0;
      for (const char ch : part) {
        if (ch < '0' || ch > '9') return std::nullopt;
        octet = octet * 10 + (ch - '0');
      }
      if (octet > 255) return std::nullopt;
      ip = (ip << 8) | static_cast<uint32_t>(octet);
      ++octets;
      part.clear();
    } else {
      part.push_back(address[i]);
    }
  }
  if (octets != 4) return std::nullopt;
  const uint32_t mask = prefix == 32 ? 0xFFFFFFFFu : (0xFFFFFFFFu << (32 - prefix));
  if ((ip & ~mask) != 0) return std::nullopt;
  const uint32_t last = ip | ~mask;
  const int klass = PrivateClass(ip);
  if (klass == 0 || klass != PrivateClass(last)) return std::nullopt;
  return std::make_pair(static_cast<int32_t>(ip), prefix);
}

std::vector<InputSharingDisplay> InputSharingDisplays() {
  std::vector<InputSharingDisplay> displays;
  EnumDisplayMonitors(nullptr, nullptr, ReadDisplay, reinterpret_cast<LPARAM>(&displays));
  std::sort(displays.begin(), displays.end(), [](const auto& a, const auto& b) { return a.id < b.id; });
  return displays;
}

/// Applies staged non-primary display origins and commits them in one call.
bool RestoreInputSharingDisplayOrigins(
    const std::vector<InputSharingDisplayOrigin>& snapshot) {
  std::vector<InputSharingDisplayOrigin> staged;
  for (const auto& entry : snapshot) {
    if (entry.is_primary) continue;
    DEVMODEW mode{};
    mode.dmSize = sizeof(mode);
    if (!EnumDisplaySettingsExW(entry.device_name.c_str(),
                                ENUM_CURRENT_SETTINGS, &mode, 0)) {
      return false;
    }
    mode.dmFields = DM_POSITION;
    mode.dmPosition.x = entry.x;
    mode.dmPosition.y = entry.y;
    const LONG status = ChangeDisplaySettingsExW(
        entry.device_name.c_str(), &mode, nullptr,
        CDS_UPDATEREGISTRY | CDS_NORESET, nullptr);
    if (status != DISP_CHANGE_SUCCESSFUL) return false;
    staged.push_back(entry);
  }
  if (staged.empty()) return true;
  return ChangeDisplaySettingsExW(nullptr, nullptr, nullptr, 0, nullptr) ==
         DISP_CHANGE_SUCCESSFUL;
}

/// Validates [targets] against live monitors, snapshots current origins, and
/// commits the new coordinates atomically with rollback on failure.
std::string ApplyInputSharingDisplayOrigins(
    const std::vector<input_sharing::DisplayOriginTarget>& targets,
    std::vector<InputSharingDisplayOrigin>* previous) {
  const auto current = InputSharingDisplays();
  std::vector<input_sharing::DisplayGeometry> geometries;
  geometries.reserve(current.size());
  std::vector<InputSharingDisplayOrigin> rollback;
  rollback.reserve(current.size());
  for (const auto& display : current) {
    geometries.push_back({
        display.id,
        int32_t(display.rect.left),
        int32_t(display.rect.top),
        int32_t(display.rect.right - display.rect.left),
        int32_t(display.rect.bottom - display.rect.top),
        display.is_primary,
    });
    rollback.push_back({
        display.device_name,
        int32_t(display.rect.left),
        int32_t(display.rect.top),
        display.is_primary,
    });
  }
  const auto validation =
      input_sharing::ValidateDisplayOrigins(geometries, targets);
  if (validation != "ok") return validation;

  std::vector<InputSharingDisplayOrigin> updates;
  updates.reserve(targets.size());
  for (const auto& target : targets) {
    for (const auto& display : current) {
      if (display.id == target.id && !display.is_primary) {
        updates.push_back({display.device_name, target.x, target.y, false});
        break;
      }
    }
  }
  if (!RestoreInputSharingDisplayOrigins(updates)) {
    RestoreInputSharingDisplayOrigins(rollback);
    return "failed";
  }
  if (previous) *previous = std::move(rollback);
  return "ok";
}

std::vector<int32_t> InputSharingNetworks() {
  ULONG size = 16384;
  std::vector<uint64_t> buffer((size + 7) / 8);
  auto read = [&]() {
    return GetAdaptersAddresses(AF_INET,
      GAA_FLAG_SKIP_ANYCAST | GAA_FLAG_SKIP_MULTICAST | GAA_FLAG_SKIP_DNS_SERVER,
      nullptr, reinterpret_cast<IP_ADAPTER_ADDRESSES*>(buffer.data()), &size);
  };
  auto status = read();
  if (status == ERROR_BUFFER_OVERFLOW && size <= 1024 * 1024) {
    buffer.resize((size + 7) / 8);
    status = read();
  }
  if (status != ERROR_SUCCESS) return {};
  std::vector<std::pair<uint32_t, int32_t>> endpoints;
  for (auto* adapter = reinterpret_cast<IP_ADAPTER_ADDRESSES*>(buffer.data()); adapter; adapter = adapter->Next) {
    if (adapter->OperStatus != IfOperStatusUp ||
        adapter->IfType == IF_TYPE_SOFTWARE_LOOPBACK) {
      continue;
    }
    const bool is_lan_adapter = adapter->IfType == IF_TYPE_ETHERNET_CSMACD ||
                                adapter->IfType == IF_TYPE_IEEE80211;
    const bool is_virtual_adapter = adapter->IfType == IF_TYPE_PROP_VIRTUAL ||
                                    adapter->IfType == IF_TYPE_TUNNEL;
    if (!is_lan_adapter && !is_virtual_adapter) continue;
    for (auto* addr = adapter->FirstUnicastAddress; addr; addr = addr->Next) {
      if (!addr->Address.lpSockaddr || addr->Address.lpSockaddr->sa_family != AF_INET ||
          addr->OnLinkPrefixLength < 8 || addr->OnLinkPrefixLength > 32) {
        continue;
      }
      const auto* native = reinterpret_cast<sockaddr_in*>(addr->Address.lpSockaddr);
      const uint32_t ip = ntohl(native->sin_addr.s_addr);
      if (!IsRoutableUnicast(ip)) continue;
      endpoints.emplace_back(ip, addr->OnLinkPrefixLength);
    }
  }
  std::sort(endpoints.begin(), endpoints.end());
  endpoints.erase(std::unique(endpoints.begin(), endpoints.end()), endpoints.end());
  std::vector<int32_t> words;
  for (const auto& [ip, prefix] : endpoints) {
    if (words.size() == 64) break;
    words.push_back(static_cast<int32_t>(ip));
    words.push_back(prefix);
  }
  return words;
}

bool IsInputSharingDesktop() {
  HDESK desktop = OpenInputDesktop(0, FALSE, DESKTOP_READOBJECTS);
  if (!desktop) return false;
  wchar_t name[64]{};
  const bool available = GetUserObjectInformationW(desktop, UOI_NAME, name, sizeof(name), nullptr)
      && wcscmp(name, L"Default") == 0;
  CloseDesktop(desktop);
  return available;
}

namespace {
std::optional<DWORD> ReadTokenIntegrityLevel(HANDLE token) {
  DWORD required = 0;
  GetTokenInformation(token, TokenIntegrityLevel, nullptr, 0, &required);
  if (required == 0 || required > 4096) return std::nullopt;
  std::vector<uint8_t> buffer(required);
  if (!GetTokenInformation(token, TokenIntegrityLevel, buffer.data(), required,
                           &required)) {
    return std::nullopt;
  }
  const auto* label =
      reinterpret_cast<const TOKEN_MANDATORY_LABEL*>(buffer.data());
  if (!label->Label.Sid) return std::nullopt;
  const auto* count = GetSidSubAuthorityCount(label->Label.Sid);
  if (!count || *count == 0) return std::nullopt;
  return *GetSidSubAuthority(label->Label.Sid, static_cast<DWORD>(*count - 1));
}

DWORD CurrentProcessIntegrityLevel() {
  static const DWORD level = []() -> DWORD {
    HANDLE token = nullptr;
    if (!OpenProcessToken(GetCurrentProcess(), TOKEN_QUERY, &token)) {
      return SECURITY_MANDATORY_MEDIUM_RID;
    }
    const auto il = ReadTokenIntegrityLevel(token);
    CloseHandle(token);
    return il.value_or(SECURITY_MANDATORY_MEDIUM_RID);
  }();
  return level;
}
}  // namespace

bool IsCurrentProcessElevated() {
  return CurrentProcessIntegrityLevel() >= SECURITY_MANDATORY_HIGH_RID;
}

bool IsForegroundWindowElevated() {
  const DWORD self_il = CurrentProcessIntegrityLevel();
  if (self_il >= SECURITY_MANDATORY_HIGH_RID) return false;
  HWND foreground = GetForegroundWindow();
  if (!foreground) return false;
  DWORD pid = 0;
  GetWindowThreadProcessId(foreground, &pid);
  if (pid == 0 || pid == GetCurrentProcessId()) return false;
  HANDLE process =
      OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, FALSE, pid);
  if (!process) {
    return GetLastError() == ERROR_ACCESS_DENIED;
  }
  HANDLE token = nullptr;
  if (!OpenProcessToken(process, TOKEN_QUERY, &token)) {
    const DWORD err = GetLastError();
    CloseHandle(process);
    return err == ERROR_ACCESS_DENIED;
  }
  const auto fg_il = ReadTokenIntegrityLevel(token);
  CloseHandle(token);
  CloseHandle(process);
  return fg_il.has_value() && *fg_il > self_il;
}

bool RelaunchCurrentProcessElevated() {
  std::wstring exe_path(32768, L'\0');
  const DWORD len = GetModuleFileNameW(
      nullptr, exe_path.data(), static_cast<DWORD>(exe_path.size()));
  if (len == 0 || len >= exe_path.size()) return false;
  exe_path.resize(len);

  SHELLEXECUTEINFOW info{};
  info.cbSize = sizeof(info);
  info.fMask = SEE_MASK_NOASYNC;
  info.lpVerb = L"runas";
  info.lpFile = exe_path.c_str();
  info.nShow = SW_SHOWNORMAL;
  return ShellExecuteExW(&info) != FALSE;
}

/// A failed visibility query is not permission to move a pointer on another desktop.
bool InputSharingCursorHidden() {
  CURSORINFO cursor{};
  cursor.cbSize = sizeof(cursor);
  return !GetCursorInfo(&cursor) || !(cursor.flags & CURSOR_SHOWING);
}

/// A popup at the boundary can lose hit testing to the shell even while topmost.
/// Use absolute pixels inside the work area so pointer acceleration cannot move
/// the cursor out of the popup, nudge when already at the target so Win32
/// re-runs WM_SETCURSOR, and fall back away from the taskbar if obstructed.
void ParkInputSharingCursor(HWND window, POINT anchor, int attempt) {
  MONITORINFO monitor{};
  monitor.cbSize = sizeof(monitor);
  if (!GetMonitorInfoW(MonitorFromPoint(anchor, MONITOR_DEFAULTTONEAREST), &monitor)) return;
  const auto& work = monitor.rcWork;
  int x = 0;
  int y = 0;
  for (int step = 0; step < 4; ++step) {
    const auto pt = input_sharing::ParkCandidatePoint(
        anchor.x, anchor.y, work.left, work.top, work.right, work.bottom,
        attempt + step);
    x = pt[0];
    y = pt[1];
    if (!SetWindowPos(window, HWND_TOPMOST, x - 16, y - 16, 32, 32,
                      SWP_SHOWWINDOW | SWP_NOACTIVATE)) {
      return;
    }
    UpdateWindow(window);
    if (WindowFromPoint(POINT{x, y}) == window) break;
  }
  POINT current_pos{};
  if (GetCursorPos(&current_pos) && current_pos.x == x && current_pos.y == y) {
    // Win32 ignores a SetCursorPos to the current coordinate; nudge 1px inside
    // the 32x32 popup so the OS re-evaluates hit-testing and fires WM_SETCURSOR.
    SetCursorPos(x + 1, y);
  }
  SetCursorPos(x, y);
  SendMessageW(window, WM_SETCURSOR, reinterpret_cast<WPARAM>(window),
               MAKELPARAM(HTCLIENT, WM_MOUSEMOVE));
  SetCursor(nullptr);
}

namespace {
// The Windows 11 runtime can support this ABI even when the SDK predates
// SYNTHETIC_DEVICE_CREATION_PARAMS. Resolve the named exports at first use.
struct TouchpadParams {
  POINTER_INPUT_TYPE type = PT_TOUCHPAD;
  ULONG contacts = 2;
  POINTER_FEEDBACK_MODE feedback = POINTER_FEEDBACK_NONE;
  HMONITOR monitor = nullptr;
  ULONG width = input_sharing::ScrollGesture::extent;
  ULONG height = input_sharing::ScrollGesture::extent;
  ULONG options = 1 | 2;  // SDCO_PHYSICAL_SIZE | SDCO_TOUCHPAD_GESTURE_ONLY
};

/// Track real inter-frame intervals independently of the Windows timer quantum.
uint64_t ScrollTime() {
  using namespace std::chrono;
  return duration_cast<milliseconds>(steady_clock::now().time_since_epoch()).count();
}
}  // namespace

/// Unsupported systems continue to receive normal mouse wheel events.
bool WindowsInputScroll::Open() {
  if (attempted_) return device_ != nullptr;
  attempted_ = true;
  const auto module = GetModuleHandleW(L"user32.dll");
  if (!module) return false;
  using Create = HSYNTHETICPOINTERDEVICE(WINAPI*)(TouchpadParams*);
  const auto create = reinterpret_cast<Create>(GetProcAddress(module, "CreateSyntheticPointerDevice2"));
  inject_ = reinterpret_cast<decltype(inject_)>(GetProcAddress(module, "InjectSyntheticPointerInput"));
  destroy_ = reinterpret_cast<decltype(destroy_)>(GetProcAddress(module, "DestroySyntheticPointerDevice"));
  if (!create || !inject_ || !destroy_) return false;
  TouchpadParams params;
  device_ = create(&params);
#ifdef TOUCHPAD_PARAMETERS_VERSION_1
  TOUCHPAD_PARAMETERS_V1 settings{};
  settings.versionNumber = TOUCHPAD_PARAMETERS_VERSION_1;
  reversed_ = SystemParametersInfoW(SPI_GETTOUCHPADPARAMETERS, sizeof(settings), &settings, 0) &&
              settings.scrollDirectionReversed;
#endif
  return device_ != nullptr;
}

/// Parallel contacts pan under the pointer without emitting a click or moving it.
bool WindowsInputScroll::Frame(int x, int y, uint32_t time, bool contact) {
  if (!Open()) return false;
  POINTER_TYPE_INFO frame[2]{};
  for (UINT32 i = 0; i < 2; ++i) {
    frame[i].type = PT_TOUCHPAD;
    auto& finger = frame[i].touchInfo.pointerInfo;
    finger.pointerId = i;
    finger.pointerFlags = POINTER_FLAG_CONFIDENCE;
    if (contact) finger.pointerFlags |= POINTER_FLAG_INRANGE | POINTER_FLAG_INCONTACT;
    // The sender already applied its natural scrolling preference.
    const int center = reversed_ ? input_sharing::ScrollGesture::extent - x : x;
    finger.ptHimetricLocation.x = center + (i == 0 ? -2000 : 2000);
    finger.ptHimetricLocation.y = reversed_ ? input_sharing::ScrollGesture::extent - y : y;
    finger.dwTime = time;
  }
  if (inject_(device_, frame, 2)) return true;
  // Destroy also releases any partially injected contacts. Do not retry
  // a failing API on every sample or duplicate already accepted motion.
  destroy_(device_);
  device_ = nullptr;
  return false;
}

/// Preserve modifier-wheel shortcuts, including browser zoom.
bool WindowsInputScroll::Pan(int dx, int dy) {
  if ((GetAsyncKeyState(VK_CONTROL) | GetAsyncKeyState(VK_SHIFT) |
       GetAsyncKeyState(VK_MENU)) & 0x8000) {
    Finish();
    return false;
  }
  return gesture_.Push(dx, dy, ScrollTime(), *this);
}

/// Reuse the existing input pump only while the device exists.
void WindowsInputScroll::Tick() {
  if (device_) gesture_.Tick(ScrollTime(), *this);
}

/// End the current contact sequence before dispatching a different input type.
void WindowsInputScroll::Finish() { gesture_.Finish(*this); }

/// Called on the pump thread before the session lets go of the desktop.
void WindowsInputScroll::Reset() {
  Finish();
  if (device_) destroy_(device_);
  device_ = nullptr;
  attempted_ = false;
}

InputSharingApi InputSharingApi::Resolve() {
  const HMODULE module = GetModuleHandleW(L"network_ffi.dll");
  if (!module) return {};
  return {
      reinterpret_cast<Attach>(GetProcAddress(module, "ssh_net_input_attach")),
      reinterpret_cast<Report>(GetProcAddress(module, "ssh_net_input_local")),
      reinterpret_cast<Next>(GetProcAddress(module, "ssh_net_input_next")),
      reinterpret_cast<Status>(GetProcAddress(module, "ssh_net_input_status")),
      reinterpret_cast<Start>(GetProcAddress(module, "ssh_net_input_start")),
      reinterpret_cast<End>(GetProcAddress(module, "ssh_net_input_end")),
      reinterpret_cast<End>(GetProcAddress(module, "ssh_net_input_close")),
      reinterpret_cast<OpenRadio>(GetProcAddress(module, "ssh_net_input_bt_open")),
      reinterpret_cast<ReadRadio>(GetProcAddress(module, "ssh_net_input_bt_read")),
      reinterpret_cast<WriteRadio>(GetProcAddress(module, "ssh_net_input_bt_write")),
      reinterpret_cast<CloseRadio>(GetProcAddress(module, "ssh_net_input_bt_close")),
  };
}

InputSharingApi::operator bool() const {
  return attach && report && next && status && start && end && close;
}

/// Returns `true` when every approved `(ip, prefix)` pair in [expected] is
/// still present in [current] (and an empty [expected] has not gained one).
static bool InputSharingNetworksPreserved(const std::vector<int32_t>& expected,
                                          const std::vector<int32_t>& current) {
  if (expected.empty()) return current.empty();
  for (size_t i = 0; i + 1 < expected.size(); i += 2) {
    bool found = false;
    for (size_t j = 0; j + 1 < current.size(); j += 2) {
      if (current[j] == expected[i] && current[j + 1] == expected[i + 1]) {
        found = true;
        break;
      }
    }
    if (!found) return false;
  }
  return true;
}

/// Stop the session if displays change or an approved network disappears.
void WindowsInputSharingSession::WatchEnvironment() {
  std::unique_lock<std::mutex> lock(env_mutex_);
  while (!stopping_) {
    if (env_cv_.wait_for(lock, std::chrono::milliseconds(1000), [this]() { return stopping_.load(); })) {
      return;
    }
    lock.unlock();
    const bool changed =
        InputSharingDisplays() != displays_ ||
        !InputSharingNetworksPreserved(networks_, InputSharingNetworks());
    if (changed) {
      environment_changed_.store(true, std::memory_order_relaxed);
      if (const auto id = thread_id_.load()) PostThreadMessageW(id, WM_NULL, 0, 0);
      return;
    }
    lock.lock();
  }
}

/// Leave mouse capture and injection on separate queues. Only remember the
/// return point once, even if the shell takes the cursor back mid-session.
void WindowsInputSharingSession::Capture(int phase) {
  using input_sharing::CursorAction;
  const auto action = parking_.Update(phase, GetTickCount64(), InputSharingCursorHidden);
  if (action == CursorAction::None) return;
  const auto started = static_cast<uint32_t>(GetTickCount64());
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
    if (check_restore_) {
      ParkInputSharingCursor(cursor_window_, anchor_, parking_.repair_attempts());
    }
  }
  (phase == 5 ? sent_ : received_).timing.Capture(static_cast<uint32_t>(GetTickCount64()) - started);
}
