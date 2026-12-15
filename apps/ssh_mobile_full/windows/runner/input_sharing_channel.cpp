#include <winsock2.h>

#include "input_sharing_channel.h"

#include <flutter/standard_method_codec.h>
#include <shellapi.h>
#include <wtsapi32.h>

#include <algorithm>
#include <cstdint>
#include <limits>
#include <optional>
#include <string>
#include <utility>
#include <vector>

namespace {
using flutter::EncodableList;
using flutter::EncodableMap;
using flutter::EncodableValue;
constexpr UINT kTrayMessage = WM_APP + 0x145;
constexpr UINT kTrayID = 0x49;
constexpr UINT_PTR kTrayTimer = 0x534d49;

const EncodableValue* Value(const EncodableMap& args, const char* name) {
  const auto it = args.find(EncodableValue(name));
  return it == args.end() ? nullptr : &it->second;
}

int64_t Integer(const EncodableValue* value) {
  if (value) {
    if (const auto* integer = std::get_if<int32_t>(value)) return *integer;
    if (const auto* integer = std::get_if<int64_t>(value)) return *integer;
  }
  return -1;
}

int PrivateClass(uint32_t ip) {
  const int first = static_cast<int>((ip >> 24) & 0xFF);
  const int second = static_cast<int>((ip >> 16) & 0xFF);
  if (first == 10) return 10;
  if (first == 172 && second >= 16 && second <= 31) return 172;
  if (first == 192 && second == 168) return 192;
  return 0;
}

// One aligned private prefix. A public or unaligned value fails the attach.
std::optional<std::pair<int32_t, int32_t>> ParseAllowedPrefix(const std::string& raw) {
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

// Count word followed by network/prefix pairs. Missing or invalid text fails closed.
std::optional<std::vector<int32_t>> AllowedNetworkWords(const EncodableMap& args) {
  const auto* value = Value(args, "allowedNetworks");
  const auto* list = value ? std::get_if<EncodableList>(value) : nullptr;
  if (!list || list->size() > 8) return std::nullopt;
  std::vector<int32_t> words;
  words.push_back(static_cast<int32_t>(list->size()));
  for (const auto& item : *list) {
    const auto* text = std::get_if<std::string>(&item);
    if (!text) return std::nullopt;
    const auto pair = ParseAllowedPrefix(*text);
    if (!pair) return std::nullopt;
    words.push_back(pair->first);
    words.push_back(pair->second);
  }
  return words;
}

NOTIFYICONDATAW Tray(HWND window) {
  NOTIFYICONDATAW tray{};
  tray.cbSize = sizeof(tray);
  tray.hWnd = window;
  tray.uID = kTrayID;
  return tray;
}
}  // namespace

InputSharingChannel::InputSharingChannel(HWND window, flutter::BinaryMessenger* messenger)
    : window_(window), chinese_(PRIMARYLANGID(GetUserDefaultUILanguage()) == LANG_CHINESE),
      channel_(messenger, "ssh_mobile/input_sharing", &flutter::StandardMethodCodec::GetInstance()) {
  WTSRegisterSessionNotification(window_, NOTIFY_FOR_THIS_SESSION);
  channel_.SetMethodCallHandler([this](const auto& call, auto result) {
    const auto& method = call.method_name();
    if (method == "displays") {
      EncodableList values;
      for (const auto& display : InputSharingDisplays()) {
        values.emplace_back(EncodableMap{
            {EncodableValue("id"), EncodableValue(display.id)},
            {EncodableValue("label"), EncodableValue(display.label)},
            {EncodableValue("x"), EncodableValue(int32_t(display.rect.left))},
            {EncodableValue("y"), EncodableValue(int32_t(display.rect.top))},
            {EncodableValue("width"), EncodableValue(int32_t(display.rect.right - display.rect.left))},
            {EncodableValue("height"), EncodableValue(int32_t(display.rect.bottom - display.rect.top))},
        });
      }
      result->Success(EncodableValue(std::move(values)));
    } else if (method == "missingPermissions") {
      EncodableList values;
      if (!IsInputSharingDesktop()) values.emplace_back(EncodableValue("desktop"));
      result->Success(EncodableValue(std::move(values)));
    } else if (method == "permitted" || method == "requestPermission") {
      result->Success(EncodableValue(IsInputSharingDesktop()));
    } else if (method == "attach") {
      const auto* args = call.arguments() ? std::get_if<EncodableMap>(call.arguments()) : nullptr;
      result->Success(EncodableValue(args && Attach(*args)));
    } else if (method == "status") {
      result->Success(EncodableValue(int32_t(session_ ? session_->Status() : -1)));
    } else if (method == "start") {
      result->Success(EncodableValue(session_ && session_->Start()));
    } else if (method == "end") {
      if (session_) session_->End();
      result->Success();
    } else if (method == "close") {
      Close();
      result->Success();
    } else {
      result->NotImplemented();
    }
  });
}

InputSharingChannel::~InputSharingChannel() {
  channel_.SetMethodCallHandler(nullptr);
  Release(false);
  WTSUnRegisterSessionNotification(window_);
}

bool InputSharingChannel::HideWhileSharing() {
  if (!session_) return false;
  ShowWindow(window_, SW_HIDE);
  hidden_ = true;
  return true;
}

bool InputSharingChannel::Attach(const EncodableMap& args) {
  if (session_) return false;
  const auto token = Integer(Value(args, "owner"));
  const auto edge = Integer(Value(args, "edge"));
  const auto low = Integer(Value(args, "low"));
  const auto high = Integer(Value(args, "high"));
  const auto shortcuts = Integer(Value(args, "shortcuts"));
  const auto* id = Value(args, "display");
  const auto* map = Value(args, "keys");
  const auto* display_id = id ? std::get_if<std::string>(id) : nullptr;
  const auto* keys = map ? std::get_if<EncodableList>(map) : nullptr;
  if (token <= 0 || edge < 0 || edge > 3 || low < 0 || high <= low || high > 65535 ||
      (shortcuts != 0 && shortcuts != 1) || !display_id || !keys || keys->size() > 512 ||
      keys->size() % 2) {
    return false;
  }
  std::unordered_map<int32_t, int32_t> usages;
  for (size_t i = 0; i < keys->size(); i += 2) {
    const auto scan = Integer(&(*keys)[i]);
    const auto usage = Integer(&(*keys)[i + 1]);
    if (scan < 0 || scan > 0xffff || usage < 4 || usage > 0xe7) return false;
    usages[static_cast<int32_t>(scan)] = static_cast<int32_t>(usage);
  }
  auto displays = InputSharingDisplays();
  auto networks = InputSharingNetworks();
  auto api = InputSharingApi::Resolve();
  const auto selected = std::find_if(displays.begin(), displays.end(),
      [&](const auto& display) { return display.id == *display_id; });
  if (!api || selected == displays.end() || displays.size() > 16 || networks.empty()) return false;
  std::vector<int32_t> settings{
      int32_t(edge), int32_t(low), int32_t(high), int32_t(shortcuts), 2,
      int32_t(selected - displays.begin()), int32_t(displays.size())};
  for (const auto& display : displays) {
    const auto& rect = display.rect;
    settings.insert(settings.end(), {rect.left, rect.top, rect.right - rect.left, rect.bottom - rect.top});
  }
  if (networks.size() % 2 != 0 || networks.size() > 64) return false;
  settings.push_back(static_cast<int32_t>(networks.size() / 2));
  settings.insert(settings.end(), networks.begin(), networks.end());
  const auto extras = AllowedNetworkWords(args);
  if (!extras) return false;
  settings.insert(settings.end(), extras->begin(), extras->end());
  auto session = std::make_unique<WindowsInputSharingSession>(static_cast<uint64_t>(token), api,
      std::move(settings), std::move(displays), std::move(networks), std::move(usages));
  if (!session->Attach()) return false;
  session_ = std::move(session);
  UpdateTray();
  SetTimer(window_, kTrayTimer, 250, nullptr);
  return true;
}

bool InputSharingChannel::HandleMessage(UINT message, WPARAM wparam, LPARAM lparam) {
  if ((message == WM_WTSSESSION_CHANGE &&
       (wparam == WTS_SESSION_LOCK || wparam == WTS_CONSOLE_DISCONNECT || wparam == WTS_SESSION_LOGOFF)) ||
      (message == WM_POWERBROADCAST && wparam == PBT_APMSUSPEND) ||
      message == WM_DISPLAYCHANGE || message == WM_ENDSESSION) {
    Close();
  }
  if (message == WM_TIMER && wparam == kTrayTimer) {
    UpdateTray();
    return true;
  }
  if (message != kTrayMessage) return false;
  if (lparam == WM_LBUTTONUP || lparam == WM_LBUTTONDBLCLK) {
    ShowWindow(window_, SW_RESTORE);
    SetForegroundWindow(window_);
  } else if (lparam == WM_RBUTTONUP) {
    POINT point{};
    GetCursorPos(&point);
    HMENU menu = CreatePopupMenu();
    AppendMenuW(menu, MF_STRING, 1, chinese_ ? L"打开 SSH Mobile" : L"Open SSH Mobile");
    AppendMenuW(menu, MF_STRING, 2, chinese_ ? L"停止键鼠共享" : L"End keyboard and mouse sharing");
    SetForegroundWindow(window_);
    const UINT choice = TrackPopupMenu(menu, TPM_RETURNCMD | TPM_NONOTIFY,
                                      point.x, point.y, 0, window_, nullptr);
    DestroyMenu(menu);
    PostMessageW(window_, WM_NULL, 0, 0);
    if (choice == 1) ShowWindow(window_, SW_RESTORE);
    if (choice == 2 && session_) session_->End();
  }
  return true;
}

void InputSharingChannel::UpdateTray() {
  const auto phase = session_ ? session_->Status() : -1;
  if (phase == -1) {
    Close();
    return;
  }
  if (tray_ && phase == phase_) return;
  phase_ = phase;
  auto tray = Tray(window_);
  tray.uFlags = NIF_MESSAGE | NIF_ICON | NIF_TIP;
  tray.uCallbackMessage = kTrayMessage;
  tray.hIcon = LoadIconW(nullptr, IDI_APPLICATION);
  const wchar_t* label = chinese_ ? L"SSH Mobile 键鼠共享" : L"SSH Mobile Keyboard & Mouse";
  if (phase == 5) label = chinese_ ? L"键鼠正在控制另一台电脑" : L"Controlling the other computer";
  if (phase == 6) label = chinese_ ? L"本机正在接收共享键鼠" : L"Receiving shared keyboard and mouse";
  wcsncpy_s(tray.szTip, label, _TRUNCATE);
  tray_ = Shell_NotifyIconW(tray_ ? NIM_MODIFY : NIM_ADD, &tray) != FALSE;
}

void InputSharingChannel::Close() { Release(true); }

void InputSharingChannel::Release(bool reopen) {
  if (tray_) {
    auto tray = Tray(window_);
    Shell_NotifyIconW(NIM_DELETE, &tray);
    tray_ = false;
  }
  KillTimer(window_, kTrayTimer);
  session_.reset();
  if (reopen && hidden_) {
    hidden_ = false;
    ShowWindow(window_, SW_SHOW);
    SetForegroundWindow(window_);
  }
  hidden_ = false;
}
