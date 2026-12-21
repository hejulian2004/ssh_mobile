#include <winsock2.h>

#include "input_sharing_channel.h"
#include "resource.h"
#include "input_sharing_bluetooth.h"

#include <flutter/method_result_functions.h>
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
  if (first == 0 || first == 127 || first >= 224) return 0;
  if (first == 169 && second == 254) return 0;
  if (first == 10) return 1000;
  if (first == 172) return (second >= 16 && second <= 31) ? 1001 : (second < 16 ? 1002 : 1003);
  if (first == 192 && second == 168) return 1004;
  return first;
}

// One aligned unicast prefix. Invalid or mixed address classes fail the attach.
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
  edge_drop_ = std::make_unique<input_sharing_clipboard::EdgeDropWindow>(
      [this](std::vector<std::string> paths) {
        EncodableList list;
        for (const auto& path : paths) list.emplace_back(EncodableValue(path));
        channel_.InvokeMethod("dragFilesCrossed",
                              std::make_unique<EncodableValue>(std::move(list)));
        if (session_) {
          const int status = session_->Status();
          if (status == 3 || status == 7) {
            session_->EnterRemote();
          }
        }
      });
  drag_promise_ = std::make_unique<input_sharing_drag::WindowsDragPromiseHost>(
      chinese_, [this](const std::string& offer_id, int file_index,
                       const std::string& temp_path,
                       input_sharing_drag::WindowsDragPromiseHost::DoneCallback done) {
        EncodableMap payload{
            {EncodableValue("offerId"), EncodableValue(offer_id)},
            {EncodableValue("fileIndex"), EncodableValue(int32_t(file_index))},
            {EncodableValue("targetPath"), EncodableValue(temp_path)},
        };
        auto result_handler =
            std::make_unique<flutter::MethodResultFunctions<EncodableValue>>(
                [done](const EncodableValue* val) {
                  const bool ok = val && std::get_if<bool>(val) && *std::get_if<bool>(val);
                  done(ok);
                },
                [done](const std::string&, const std::string&, const EncodableValue*) {
                  done(false);
                },
                [done]() { done(false); });
        channel_.InvokeMethod("fulfillDragPromise",
                              std::make_unique<EncodableValue>(std::move(payload)),
                              std::move(result_handler));
      });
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
            {EncodableValue("widthMm"), EncodableValue(display.width_mm)},
            {EncodableValue("heightMm"), EncodableValue(display.height_mm)},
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
    } else if (method == "motionStats") {
      EncodableList counts;
      if (session_) for (auto n : session_->TakeMotionStats()) counts.emplace_back(n);
      result->Success(EncodableValue(std::move(counts)));
    } else if (method == "status") {
      result->Success(EncodableValue(int32_t(session_ ? session_->Status() : -1)));
    } else if (method == "enableBluetooth") {
      if (pairing_) *pairing_ = false;
      selected_ = 0;
      const auto* enabled = call.arguments() ? std::get_if<bool>(call.arguments()) : nullptr;
      result->Success(EncodableValue(session_ && enabled && session_->EnableBluetooth(*enabled)));
    } else if (method == "prepareBluetooth") {
      const auto* choose = call.arguments() ? std::get_if<bool>(call.arguments()) : nullptr;
      if (!choose || pairing_ || !session_ || !session_->CanPairBluetooth()) {
        result->Success(EncodableValue(std::string("failed")));
        return;
      }
      // The modal wizard pumps messages. A detach must invalidate its result.
      pairing_ = std::make_shared<bool>(true);
      const std::weak_ptr<bool> operation = pairing_;
      uint64_t address = 0;
      const auto outcome = InputBluetooth::Prepare(window_, *choose, address);
      if (operation.expired()) return;  // The window is shutting down.
      const bool valid = *pairing_;
      pairing_.reset();
      selected_ = valid ? address : 0;
      result->Success(EncodableValue(std::string(valid ? outcome : "cancelled")));
    } else if (method == "startBluetooth") {
      const auto* use = call.arguments() ? std::get_if<bool>(call.arguments()) : nullptr;
      const auto address = std::exchange(selected_, uint64_t{0});
      const bool chosen = use && *use;
      result->Success(EncodableValue(session_ && (!chosen || address) &&
          session_->StartBluetooth(chosen ? address : 0)));
    } else if (method == "start") {
      result->Success(EncodableValue(session_ && session_->Start()));
    } else if (method == "end") {
      if (session_) session_->End();
      result->Success();
    } else if (method == "close") {
      Close();
      result->Success();
    } else if (method == "clipboardSequence") {
      result->Success(EncodableValue(static_cast<int64_t>(GetClipboardSequenceNumber())));
    } else if (method == "clipboardSnapshot") {
      std::optional<int64_t> last_seq;
      if (const auto* args = call.arguments() ? std::get_if<EncodableMap>(call.arguments()) : nullptr) {
        if (const auto* seq_val = Value(*args, "lastSeq")) {
          const auto seq = Integer(seq_val);
          if (seq >= 0) last_seq = seq;
        }
      }
      result->Success(EncodableValue(input_sharing_clipboard::ReadClipboardSnapshot(last_seq)));
    } else if (method == "writeClipboardText") {
      std::string text;
      if (const auto* args = call.arguments() ? std::get_if<EncodableMap>(call.arguments()) : nullptr) {
        if (const auto* v = Value(*args, "text")) {
          if (const auto* s = std::get_if<std::string>(v)) text = *s;
        }
      }
      result->Success(EncodableValue(input_sharing_clipboard::WriteClipboardText(text)));
    } else if (method == "writeClipboardImage") {
      std::vector<uint8_t> bytes;
      if (const auto* args = call.arguments() ? std::get_if<EncodableMap>(call.arguments()) : nullptr) {
        if (const auto* v = Value(*args, "bytes")) {
          if (const auto* b = std::get_if<std::vector<uint8_t>>(v)) bytes = *b;
        }
      }
      result->Success(EncodableValue(input_sharing_clipboard::WriteClipboardImage(bytes)));
    } else if (method == "writeClipboardFiles") {
      std::vector<std::string> paths;
      if (const auto* args = call.arguments() ? std::get_if<EncodableMap>(call.arguments()) : nullptr) {
        if (const auto* v = Value(*args, "paths")) {
          if (const auto* list = std::get_if<EncodableList>(v)) {
            for (const auto& item : *list) {
              if (const auto* s = std::get_if<std::string>(&item)) paths.push_back(*s);
            }
          }
        }
      }
      result->Success(EncodableValue(input_sharing_clipboard::WriteClipboardFiles(paths)));
    } else if (method == "openFolder") {
      if (const auto* args = call.arguments() ? std::get_if<EncodableMap>(call.arguments()) : nullptr) {
        if (const auto* v = Value(*args, "path")) {
          if (const auto* s = std::get_if<std::string>(v)) {
            input_sharing_clipboard::OpenLocalFolder(*s);
          }
        }
      }
      result->Success();
    } else if (method == "presentDragOffer") {
      if (drag_promise_) {
        if (const auto* args = call.arguments() ? std::get_if<EncodableMap>(call.arguments()) : nullptr) {
          const auto* oid_v = Value(*args, "offerId");
          const auto* files_v = Value(*args, "files");
          const auto* oid = oid_v ? std::get_if<std::string>(oid_v) : nullptr;
          const auto* list = files_v ? std::get_if<EncodableList>(files_v) : nullptr;
          if (oid && !oid->empty() && list) {
            std::vector<input_sharing_drag::DragPromiseFile> files;
            for (const auto& entry : *list) {
              const auto* m = std::get_if<EncodableMap>(&entry);
              if (!m) continue;
              const auto idx = Integer(Value(*m, "index"));
              const auto sz = Integer(Value(*m, "size"));
              const auto* nv = Value(*m, "name");
              const auto* name = nv ? std::get_if<std::string>(nv) : nullptr;
              if (idx >= 0 && sz > 0 && name && !name->empty()) {
                files.push_back({static_cast<int>(idx), *name, sz});
              }
            }
            if (!files.empty()) drag_promise_->Present(*oid, std::move(files));
          }
        }
      }
      result->Success();
    } else if (method == "dismissDragOffer") {
      if (drag_promise_) drag_promise_->Dismiss();
      result->Success();
    } else {
      result->NotImplemented();
    }
  });
  UpdateTray();
}

InputSharingChannel::~InputSharingChannel() {
  channel_.SetMethodCallHandler(nullptr);
  hidden_ = false;
  Release(false);
  WTSUnRegisterSessionNotification(window_);
}

bool InputSharingChannel::HideWhileSharing() {
  ShowWindow(window_, SW_HIDE);
  hidden_ = true;
  UpdateTray();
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
  if (!api || selected == displays.end() || displays.size() > 16) return false;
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
  const auto raw_hz = Integer(Value(args, "pollingRateHz"));
  const int polling_hz = raw_hz > 0 ? static_cast<int>(raw_hz) : 1000;
  auto session = std::make_unique<WindowsInputSharingSession>(static_cast<uint64_t>(token), api,
      std::move(settings), std::move(displays), std::move(networks), std::move(usages), polling_hz);
  if (!session->Attach()) return false;
  if (edge_drop_) edge_drop_->Configure(selected->rect, static_cast<int>(edge));
  if (drag_promise_) drag_promise_->Configure(selected->rect, static_cast<int>(edge));
  session_ = std::move(session);
  UpdateTray();
  SetTimer(window_, kTrayTimer, 100, nullptr);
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
    hidden_ = false;
    ShowWindow(window_, SW_SHOW);
    ShowWindow(window_, SW_RESTORE);
    SetForegroundWindow(window_);
  } else if (lparam == WM_RBUTTONUP) {
    POINT point{};
    GetCursorPos(&point);
    const int status = session_ ? session_->Status() : -1;
    const bool active = status >= 3 && status <= 7;
    HMENU menu = CreatePopupMenu();
    AppendMenuW(menu, MF_STRING, 1, chinese_ ? L"打开 SSH Mobile" : L"Open SSH Mobile");
    AppendMenuW(menu, MF_STRING, 2, active
        ? (chinese_ ? L"关闭键鼠共享" : L"Stop Keyboard & Mouse Sharing")
        : (chinese_ ? L"开启键鼠共享" : L"Start Keyboard & Mouse Sharing"));
    if (session_ && session_->CanPairBluetooth() && !pairing_) {
      AppendMenuW(menu, MF_STRING, 4, chinese_ ? L"蓝牙配对并连接" : L"Pair and connect via Bluetooth");
    }
    AppendMenuW(menu, MF_SEPARATOR, 0, nullptr);
    AppendMenuW(menu, MF_STRING, 3, chinese_ ? L"退出 SSH Mobile" : L"Quit SSH Mobile");
    SetForegroundWindow(window_);
    const UINT choice = TrackPopupMenu(menu, TPM_RETURNCMD | TPM_NONOTIFY,
                                      point.x, point.y, 0, window_, nullptr);
    DestroyMenu(menu);
    PostMessageW(window_, WM_NULL, 0, 0);
    if (choice == 1) {
      hidden_ = false;
      ShowWindow(window_, SW_SHOW);
      ShowWindow(window_, SW_RESTORE);
      SetForegroundWindow(window_);
    } else if (choice == 2 || choice == 4) {
      if (choice == 2 && active && session_) {
        session_->End();
      } else {
        channel_.InvokeMethod(
            "trayToggleSharing", std::make_unique<EncodableValue>(choice == 4),
            std::make_unique<flutter::MethodResultFunctions<EncodableValue>>(
                [this](const EncodableValue* value) {
                  const bool ok = value && std::holds_alternative<bool>(*value) && std::get<bool>(*value);
                  if (!ok) {
                    hidden_ = false;
                    ShowWindow(window_, SW_SHOW);
                    ShowWindow(window_, SW_RESTORE);
                    SetForegroundWindow(window_);
                  }
                },
                nullptr, nullptr));
      }
    } else if (choice == 3) {
      hidden_ = false;
      Release(false);
      DestroyWindow(window_);
    }
  }
  return true;
}

void InputSharingChannel::UpdateTray() {
  const auto phase = session_ ? session_->Status() : -2;
  if (session_ && phase == -1) {
    Close();
    return;
  }
  if (edge_drop_) {
    const bool allow_edge_drop = phase == 3 || phase == 6 || phase == 7;
    edge_drop_->UpdateVisibility(allow_edge_drop);
  }
  if (tray_ && phase == phase_) return;
  phase_ = phase;
  auto tray = Tray(window_);
  tray.uFlags = NIF_MESSAGE | NIF_ICON | NIF_TIP;
  tray.uCallbackMessage = kTrayMessage;
  tray.hIcon = LoadIconW(GetModuleHandleW(nullptr), MAKEINTRESOURCEW(IDI_APP_ICON));
  if (!tray.hIcon) tray.hIcon = LoadIconW(nullptr, IDI_APPLICATION);
  const wchar_t* label = session_
      ? (chinese_ ? L"SSH Mobile 键鼠共享" : L"SSH Mobile Keyboard & Mouse")
      : L"SSH Mobile";
  if (phase == 5) label = chinese_ ? L"键鼠正在控制另一台电脑" : L"Controlling the other computer";
  if (phase == 6) label = chinese_ ? L"本机正在接收共享键鼠" : L"Receiving shared keyboard and mouse";
  wcsncpy_s(tray.szTip, label, _TRUNCATE);
  tray_ = Shell_NotifyIconW(tray_ ? NIM_MODIFY : NIM_ADD, &tray) != FALSE;
}

void InputSharingChannel::Close() { Release(true); }

void InputSharingChannel::Release(bool reopen) {
  if (pairing_) *pairing_ = false;
  if (!reopen) pairing_.reset();
  selected_ = 0;
  KillTimer(window_, kTrayTimer);
  if (edge_drop_) edge_drop_->Reset();
  if (drag_promise_) drag_promise_->Dismiss();
  session_.reset();
  if (reopen) {
    phase_ = -1;
    UpdateTray();
    return;
  }
  if (tray_) {
    auto tray = Tray(window_);
    Shell_NotifyIconW(NIM_DELETE, &tray);
    tray_ = false;
  }
  hidden_ = false;
}
