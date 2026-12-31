#include <winsock2.h>

#include "input_sharing_channel.h"
#include "input_sharing_bluetooth.h"
#include "input_sharing_wallpaper.h"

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
constexpr WORD kDefaultAppIconId = 101;

/// Converts a bounded UTF-8 string into UTF-16 for Win32 tray labels.
std::wstring Utf8ToWide(const std::string& input) {
  if (input.empty()) return {};
  const int size = MultiByteToWideChar(
      CP_UTF8, 0, input.c_str(), static_cast<int>(input.size()), nullptr, 0);
  if (size <= 0) return {};
  std::wstring out(static_cast<size_t>(size), L'\0');
  MultiByteToWideChar(
      CP_UTF8, 0, input.c_str(), static_cast<int>(input.size()), out.data(), size);
  return out;
}

const EncodableValue* Value(const EncodableMap& args, const char* name) {
  const auto it = args.find(EncodableValue(name));
  return it == args.end() ? nullptr : &it->second;
}

/// Strictly extracts an integer value, returning `std::nullopt` for non-integers.
std::optional<int64_t> StrictInteger(const EncodableValue* value) {
  if (!value) return std::nullopt;
  if (const auto* integer = std::get_if<int32_t>(value)) return *integer;
  if (const auto* integer = std::get_if<int64_t>(value)) return *integer;
  return std::nullopt;
}

int64_t Integer(const EncodableValue* value) {
  return StrictInteger(value).value_or(-1);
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
    const auto pair = ParseInputSharingAllowedPrefix(*text);
    if (!pair) return std::nullopt;
    words.push_back(pair->first);
    words.push_back(pair->second);
  }
  return words;
}

/// Handles `applyDisplayArrangement` method arguments and executes the write.
std::string HandleApplyDisplayArrangement(
    const EncodableMap* args,
    std::optional<std::vector<InputSharingDisplayOrigin>>* pending) {
  if (pending->has_value()) return "failed";
  const auto* list_val = args ? Value(*args, "displays") : nullptr;
  const auto* list = list_val ? std::get_if<EncodableList>(list_val) : nullptr;
  if (!list || list->empty() || list->size() > 16) return "invalid";
  std::vector<input_sharing::DisplayOriginTarget> targets;
  targets.reserve(list->size());
  for (const auto& item : *list) {
    const auto* map = std::get_if<EncodableMap>(&item);
    const auto* id_val = map ? Value(*map, "id") : nullptr;
    const auto* id = id_val ? std::get_if<std::string>(id_val) : nullptr;
    const auto* x_val = map ? Value(*map, "x") : nullptr;
    const auto* y_val = map ? Value(*map, "y") : nullptr;
    const auto x_opt = StrictInteger(x_val);
    const auto y_opt = StrictInteger(y_val);
    if (!id || id->empty() || !x_opt || !y_opt) return "invalid";
    const int64_t x = *x_opt;
    const int64_t y = *y_opt;
    if (x < -100000 || x > 100000 || y < -100000 || y > 100000) {
      return "invalid";
    }
    targets.push_back({*id, static_cast<int32_t>(x), static_cast<int32_t>(y)});
  }
  std::vector<InputSharingDisplayOrigin> snapshot;
  const auto outcome = ApplyInputSharingDisplayOrigins(targets, &snapshot);
  if (outcome == "ok") *pending = std::move(snapshot);
  return outcome;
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
        if (!session_ || !session_->CrossWithFiles()) return;
        EncodableList list;
        for (const auto& path : paths) list.emplace_back(EncodableValue(path));
        channel_.InvokeMethod("dragFilesCrossed",
                              std::make_unique<EncodableValue>(std::move(list)));
      });
  drag_promise_ = std::make_shared<input_sharing_drag::WindowsDragPromiseHost>(
      input_sharing_drag::DragHoldPort{
          [this]() { return session_ && session_->PrepareDragHold(); },
          [this](HWND catcher) { return session_ && session_->PressDragHold(catcher); },
          [this]() { if (session_) session_->CrossWithFiles(); }},
      [this](const std::string& offer_id, int file_index,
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
    if (method == "configure") {
      if (const auto* args = call.arguments() ? std::get_if<EncodableMap>(call.arguments()) : nullptr) {
        if (const auto* name = Value(*args, "appName")) {
          if (const auto* s = std::get_if<std::string>(name); s && !s->empty()) {
            app_name_ = Utf8ToWide(*s);
          }
        }
        if (const auto* name_zh = Value(*args, "appNameZh")) {
          if (const auto* s = std::get_if<std::string>(name_zh); s && !s->empty()) {
            app_name_zh_ = Utf8ToWide(*s);
          }
        }
      }
      UpdateTray();
      result->Success();
    } else if (method == "displays") {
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
            {EncodableValue("isPrimary"), EncodableValue(display.is_primary)},
        });
      }
      result->Success(EncodableValue(std::move(values)));
    } else if (method == "displayWallpapers") {
      EncodableMap wallpapers;
      for (auto& [id, bytes] :
           InputSharingDisplayWallpapers(InputSharingDisplays())) {
        wallpapers[EncodableValue(id)] = EncodableValue(std::move(bytes));
      }
      result->Success(EncodableValue(std::move(wallpapers)));
    } else if (method == "showEdgeHighlight") {
      if (const auto* args = call.arguments() ? std::get_if<EncodableMap>(call.arguments()) : nullptr) {
        std::string display_id;
        if (const auto* id_val = Value(*args, "displayId")) {
          if (const auto* id_str = std::get_if<std::string>(id_val)) {
            display_id = *id_str;
          }
        }
        const int edge = static_cast<int>(StrictInteger(Value(*args, "edge")).value_or(1));
        const int low = static_cast<int>(StrictInteger(Value(*args, "low")).value_or(0));
        const int high = static_cast<int>(StrictInteger(Value(*args, "high")).value_or(65535));
        const int duration_ms = static_cast<int>(StrictInteger(Value(*args, "durationMs")).value_or(2200));
        edge_overlay_.Show(display_id, edge, low, high, duration_ms);
      }
      result->Success();
    } else if (method == "hideEdgeHighlight") {
      edge_overlay_.Hide();
      result->Success();
    } else if (method == "canArrangeDisplays") {
      result->Success(EncodableValue(true));
    } else if (method == "applyDisplayArrangement") {
      const auto* args = call.arguments() ? std::get_if<EncodableMap>(call.arguments()) : nullptr;
      result->Success(EncodableValue(HandleApplyDisplayArrangement(args, &pending_display_snapshot_)));
    } else if (method == "confirmDisplayArrangement") {
      const bool had_pending = pending_display_snapshot_.has_value();
      pending_display_snapshot_.reset();
      result->Success(EncodableValue(had_pending));
    } else if (method == "revertDisplayArrangement") {
      if (!pending_display_snapshot_.has_value()) {
        result->Success(EncodableValue(std::string("none")));
        return;
      }
      // Clear snapshot unconditionally so a failed rollback after hot-plug
      // never deadlocks subsequent display arrangement attempts.
      auto snapshot = std::move(*pending_display_snapshot_);
      pending_display_snapshot_.reset();
      result->Success(EncodableValue(std::string(
          RestoreInputSharingDisplayOrigins(snapshot) ? "ok" : "failed")));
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
      drag_promise_->Dismiss();
      if (session_) session_->End();
      result->Success();
    } else if (method == "close") {
      Close();
      result->Success();
    } else if (method == "clipboardSequence") {
      result->Success(EncodableValue(static_cast<int64_t>(GetClipboardSequenceNumber())));
    } else if (method == "setKeepAliveState") {
      if (const auto* args = call.arguments() ? std::get_if<EncodableMap>(call.arguments()) : nullptr) {
        if (const auto* reconnecting = Value(*args, "reconnecting")) {
          if (const auto* flag = std::get_if<bool>(reconnecting)) keep_alive_reconnecting_ = *flag;
        }
      }
      UpdateTray();
      result->Success();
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
      const auto* args = call.arguments() ? std::get_if<EncodableMap>(call.arguments()) : nullptr;
      if (args && drag_promise_) {
        auto offer = input_sharing_drag::ParseDragOffer(*args);
        if (!offer.files.empty()) drag_promise_->Begin(offer.id, std::move(offer.files));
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

void InputSharingChannel::EnsureTopLevelWindow(HWND hwnd) {
  if (!hwnd || hwnd == window_) return;
  if (tray_) {
    auto old_tray = Tray(window_);
    Shell_NotifyIconW(NIM_DELETE, &old_tray);
    tray_ = false;
  }
  if (session_) KillTimer(window_, kTrayTimer);
  WTSUnRegisterSessionNotification(window_);
  window_ = hwnd;
  WTSRegisterSessionNotification(window_, NOTIFY_FOR_THIS_SESSION);
  if (session_) SetTimer(window_, kTrayTimer, 100, nullptr);
  UpdateTray();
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
  if (drag_promise_) drag_promise_->ConfigureEdge(selected->rect, static_cast<int>(edge));
  session_ = std::move(session);
  UpdateTray();
  SetTimer(window_, kTrayTimer, 100, nullptr);
  return true;
}

bool InputSharingChannel::HandleMessage(UINT message, WPARAM wparam, LPARAM lparam) {
  if (message == WM_ENDSESSION) {
    if (wparam != FALSE) Release(false);
  } else if ((message == WM_WTSSESSION_CHANGE &&
              (wparam == WTS_SESSION_LOCK || wparam == WTS_CONSOLE_DISCONNECT ||
               wparam == WTS_SESSION_LOGOFF)) ||
             (message == WM_POWERBROADCAST && wparam == PBT_APMSUSPEND) ||
             message == WM_DISPLAYCHANGE) {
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
    const bool reconnecting = !active && (status == 2 || keep_alive_reconnecting_);
    const std::wstring& display_name = chinese_ ? app_name_zh_ : app_name_;
    const std::wstring open_label = (chinese_ ? L"打开 " : L"Open ") + display_name;
    const std::wstring quit_label = (chinese_ ? L"退出 " : L"Quit ") + display_name;
    HMENU menu = CreatePopupMenu();
    AppendMenuW(menu, MF_STRING, 1, open_label.c_str());
    if (active) {
      AppendMenuW(menu, MF_STRING, 2,
          chinese_ ? L"关闭键鼠共享" : L"Stop Keyboard & Mouse Sharing");
    } else if (reconnecting) {
      AppendMenuW(menu, MF_STRING | MF_GRAYED, 0,
          chinese_ ? L"正在自动重连…" : L"Reconnecting automatically…");
      AppendMenuW(menu, MF_STRING, 5,
          chinese_ ? L"立即重试连接" : L"Retry Now");
      AppendMenuW(menu, MF_STRING, 6,
          chinese_ ? L"停止自动重连" : L"Stop Auto-Reconnect");
    } else {
      AppendMenuW(menu, MF_STRING, 2,
          chinese_ ? L"开启键鼠共享" : L"Start Keyboard & Mouse Sharing");
    }
    if (!active && session_ && session_->CanPairBluetooth() && !pairing_) {
      AppendMenuW(menu, MF_STRING, 4, chinese_ ? L"蓝牙配对并连接" : L"Pair and connect via Bluetooth");
    }
    if (!IsCurrentProcessElevated()) {
      AppendMenuW(menu, MF_STRING, 7,
          chinese_ ? L"以管理员身份重启" : L"Restart as Administrator");
    }
    AppendMenuW(menu, MF_SEPARATOR, 0, nullptr);
    AppendMenuW(menu, MF_STRING, 3, quit_label.c_str());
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
    } else if (choice == 5) {
      channel_.InvokeMethod("trayRetrySharing", nullptr);
    } else if (choice == 6 || (choice == 2 && active)) {
      if (drag_promise_) drag_promise_->Dismiss();
      if (session_) session_->End();
      channel_.InvokeMethod("trayStopSharing", nullptr);
    } else if (choice == 2 || choice == 4) {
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
    } else if (choice == 7) {
      if (RelaunchCurrentProcessElevated()) {
        hidden_ = false;
        Release(false);
        DestroyWindow(window_);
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
    edge_drop_->UpdateVisibility(allow_edge_drop && !drag_promise_->Active());
  }
  const bool active = phase >= 3 && phase <= 7;
  CheckElevatedForeground(active);
  if (tray_ && phase == phase_ && tray_reconnecting_ == keep_alive_reconnecting_) return;
  phase_ = phase;
  tray_reconnecting_ = keep_alive_reconnecting_;
  auto tray = Tray(window_);
  tray.uFlags = NIF_MESSAGE | NIF_ICON | NIF_TIP;
  tray.uCallbackMessage = kTrayMessage;
  tray.hIcon = LoadIconW(GetModuleHandleW(nullptr), MAKEINTRESOURCEW(kDefaultAppIconId));
  if (!tray.hIcon) tray.hIcon = LoadIconW(nullptr, IDI_APPLICATION);
  const bool reconnecting = !active && (phase == 2 || keep_alive_reconnecting_);
  const std::wstring& display_name = chinese_ ? app_name_zh_ : app_name_;
  const std::wstring sharing_label = chinese_
      ? (display_name + L" 键鼠共享")
      : (display_name + L" Keyboard & Mouse");
  const wchar_t* label = session_ ? sharing_label.c_str() : display_name.c_str();
  if (reconnecting) {
    label = chinese_ ? L"正在自动重连键鼠共享…" : L"Reconnecting keyboard & mouse…";
  }
  if (phase == 5) label = chinese_ ? L"键鼠正在控制另一台电脑" : L"Controlling the other computer";
  if (phase == 6) label = chinese_ ? L"本机正在接收共享键鼠" : L"Receiving shared keyboard and mouse";
  wcsncpy_s(tray.szTip, label, _TRUNCATE);
  tray_ = Shell_NotifyIconW(tray_ ? NIM_MODIFY : NIM_ADD, &tray) != FALSE;
}

void InputSharingChannel::CheckElevatedForeground(bool active) {
  if (!active) {
    uipi_notifier_.Update(false, false, 0);
    return;
  }
  if (!tray_) return;
  const uint64_t now = GetTickCount64();
  if (now >= last_uipi_check_ms_ && now - last_uipi_check_ms_ < 500) return;
  last_uipi_check_ms_ = now;
  if (!uipi_notifier_.Update(true, IsForegroundWindowElevated(), now)) return;
  auto tray = Tray(window_);
  tray.uFlags = NIF_INFO;
  tray.dwInfoFlags = NIIF_WARNING | NIIF_NOSOUND;
  const std::wstring& display_name = chinese_ ? app_name_zh_ : app_name_;
  const std::wstring title = chinese_
      ? (display_name + L" 键鼠共享暂时受限")
      : (display_name + L" Input Sharing Paused");
  const wchar_t* body = chinese_
      ? L"检测到管理员权限窗口位于前台，Windows 会暂时拦截键鼠共享。切换回普通窗口即可恢复，或在托盘菜单选择“以管理员身份重启”。"
      : L"An elevated window is in focus, so Windows temporarily blocks input sharing. Switch to a normal window to resume, or choose \"Restart as Administrator\" from the tray menu.";
  wcsncpy_s(tray.szInfoTitle, title.c_str(), _TRUNCATE);
  wcsncpy_s(tray.szInfo, body, _TRUNCATE);
  Shell_NotifyIconW(NIM_MODIFY, &tray);
}

void InputSharingChannel::Close() { Release(true); }

void InputSharingChannel::Release(bool reopen) {
  uipi_notifier_.Reset();
  last_uipi_check_ms_ = 0;
  if (pairing_) *pairing_ = false;
  if (!reopen) {
    pairing_.reset();
    if (pending_display_snapshot_.has_value()) {
      RestoreInputSharingDisplayOrigins(*pending_display_snapshot_);
      pending_display_snapshot_.reset();
    }
  }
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
