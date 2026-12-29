// An almost transparent hit target captures the handoff press for OLE.
#include "input_sharing_drag_promise.h"
#include "input_sharing_drag_image.h"
#include "input_sharing_session.h"

#include <atomic>
#include <utility>
#include <wrl/client.h>

/// The injected mouse returns to its owner. A physical mouse crosses outwards.
bool WindowsInputSharingSession::CrossWithFiles() const {
  const int phase = Status();
  if (phase != 3 && phase != 6 && phase != 7) return false;
  api_.report(token_, phase == 6 ? 12 : 13, 0, 0, 0, 0);
  return true;
}

/// No stack addresses cross the timed synchronous message boundary.
bool WindowsInputSharingSession::RequestDrag(UINT message, HWND catcher) {
  if (stopping_ || !cursor_window_) return false;
  catcher_ = catcher;
  drag_request_ = message;
  DWORD_PTR result = 0;
  const auto sent = SendMessageTimeoutW(cursor_window_, message, 0, 0,
      SMTO_ABORTIFHUNG | SMTO_BLOCK, 200, &result);
  drag_request_ = 0;
  return sent && result;
}

/// Drain queued restore actions before the UI places its temporary target.
bool WindowsInputSharingSession::PrepareDragHold() { return RequestDrag(kMsgDragPrepare, nullptr); }

/// Only press over the exact catcher that the application just displayed.
bool WindowsInputSharingSession::PressDragHold(HWND catcher) { return RequestDrag(kMsgDragPress, catcher); }

namespace input_sharing_drag {
namespace {
constexpr UINT_PTR kTimeout = 1;
constexpr int kSide = 96;

/// Return a missing value as a null variant.
const flutter::EncodableValue& Field(const flutter::EncodableMap& args, const char* key) {
  static const flutter::EncodableValue missing;
  const auto it = args.find(flutter::EncodableValue(key));
  return it == args.end() ? missing : it->second;
}

/// Preserve the full 64-bit size for virtual file descriptors.
int64_t Number(const flutter::EncodableValue& value) {
  if (const auto* n = std::get_if<int32_t>(&value)) return *n;
  if (const auto* n = std::get_if<int64_t>(&value)) return *n;
  return -1;
}
}  // namespace

/// Keep indices bound to their original offer. A descriptor is always a basename.
DragOffer ParseDragOffer(const flutter::EncodableMap& args) {
  const auto* id = std::get_if<std::string>(&Field(args, "offerId"));
  const auto* list = std::get_if<flutter::EncodableList>(&Field(args, "files"));
  if (!id || id->empty() || !list) return {};
  DragOffer offer{*id, {}};
  for (const auto& entry : *list) {
    const auto* map = std::get_if<flutter::EncodableMap>(&entry);
    if (!map) return {};
    const auto index = Number(Field(*map, "index"));
    const auto size = Number(Field(*map, "size"));
    const auto* name = std::get_if<std::string>(&Field(*map, "name"));
    if (index < 0 || index > INT_MAX || size <= 0 || !name || name->empty() ||
        *name == "." || *name == ".." || name->find_first_of("/\\:") != std::string::npos ||
        name->find(char(0)) != std::string::npos) return {};
    offer.files.push_back({static_cast<int>(index), *name, size});
  }
  return offer;
}

/// Both callbacks belong to the channel that owns this host.
WindowsDragPromiseHost::WindowsDragPromiseHost(DragHoldPort hold, FulfillHandler fulfill)
    : hold_(std::move(hold)), on_fulfill_(std::move(fulfill)) {}

WindowsDragPromiseHost::~WindowsDragPromiseHost() {
  Dismiss();
  if (hwnd_) DestroyWindow(hwnd_);
  if (ole_initialized_) OleUninitialize();
}

/// A painted, layered window with alpha one is hit-testable without taking focus.
bool WindowsDragPromiseHost::EnsureCreated() {
  if (hwnd_) return true;
  if (!ole_initialized_) ole_initialized_ = SUCCEEDED(OleInitialize(nullptr));
  if (!ole_initialized_) return false;
  WNDCLASSW wc{};
  wc.lpfnWndProc = WndProc;
  wc.hInstance = GetModuleHandleW(nullptr);
  wc.hbrBackground = static_cast<HBRUSH>(GetStockObject(BLACK_BRUSH));
  wc.lpszClassName = L"SshMobileDragCatcher";
  if (!RegisterClassW(&wc) && GetLastError() != ERROR_CLASS_ALREADY_EXISTS) return false;
  hwnd_ = CreateWindowExW(WS_EX_TOPMOST | WS_EX_TOOLWINDOW | WS_EX_NOACTIVATE | WS_EX_LAYERED,
      wc.lpszClassName, L"", WS_POPUP, 0, 0, kSide, kSide, nullptr, nullptr, wc.hInstance, this);
  if (!hwnd_) return false;
  if (SetLayeredWindowAttributes(hwnd_, 0, 1, LWA_ALPHA)) return true;
  DestroyWindow(hwnd_);
  hwnd_ = nullptr;
  return false;
}

/// Records the shared monitor bounds and crossing edge for drag-back return.
void WindowsDragPromiseHost::ConfigureEdge(RECT rect, int edge) {
  edge_rect_ = rect;
  edge_ = edge;
}

/// Restore first, then claim the still-held press over this window only.
void WindowsDragPromiseHost::Begin(const std::string& id, std::vector<DragPromiseFile> files) {
  POINT pt{};
  if (Active() || files.empty() || !hold_.prepare() || !GetCursorPos(&pt) || !EnsureCreated()) return;
  state_ = std::make_shared<DragState>();
  offer_id_ = id;
  files_ = std::move(files);
  if (!SetWindowPos(hwnd_, HWND_TOPMOST, pt.x - kSide / 2, pt.y - kSide / 2, kSide, kSide,
                    SWP_NOACTIVATE | SWP_SHOWWINDOW) ||
      !SetTimer(hwnd_, kTimeout, 400, nullptr) || !hold_.press(hwnd_)) Dismiss();
}

/// Cancel also works inside the nested OLE message loop.
void WindowsDragPromiseHost::Dismiss() {
  if (state_) state_->cancel = true;
  state_.reset();
  files_.clear();
  offer_id_.clear();
  if (hwnd_) {
    KillTimer(hwnd_, kTimeout);
    ShowWindow(hwnd_, SW_HIDE);
  }
}

/// Pump Flutter replies while Explorer waits for the promised stream.
bool WindowsDragPromiseHost::FetchPromisedFileSync(
    const std::string& offer_id, int file_index,
    const std::string& temp_path) {
  if (!state_ || state_->cancel || !on_fulfill_) return false;
  auto done = std::make_shared<std::atomic<bool>>(false);
  auto success = std::make_shared<std::atomic<bool>>(false);
  on_fulfill_(offer_id, file_index, temp_path, [done, success](bool ok) {
    success->store(ok);
    done->store(true);
    PostThreadMessageW(GetCurrentThreadId(), WM_NULL, 0, 0);
  });
  const ULONGLONG start = GetTickCount64();
  while (state_ && !state_->cancel && !done->load() && (GetTickCount64() - start < 60000)) {
    MsgWaitForMultipleObjects(0, nullptr, FALSE, 20, QS_ALLINPUT);
    MSG msg{};
    while (PeekMessageW(&msg, nullptr, 0, 0, PM_REMOVE)) {
      if (msg.message == WM_QUIT) { PostQuitMessage(static_cast<int>(msg.wParam)); return false; }
      TranslateMessage(&msg);
      DispatchMessageW(&msg);
    }
  }
  return done->load() && success->load();
}

/// Keep the host alive during DoDragDrop, but invalidate outstanding fetches on detach.
void WindowsDragPromiseHost::BeginOleDrag() {
  if (!Active() || files_.empty()) return;
  const auto state = state_;
  KillTimer(hwnd_, kTimeout);
  ShowWindow(hwnd_, SW_HIDE);
  auto files = std::move(files_);
  files_.clear();
  Microsoft::WRL::ComPtr<IDataObject> data;
  data.Attach(CreatePromiseData(offer_id_, files, state,
      [weak = weak_from_this(), state](const std::string& id, int index, const std::string& path) {
        const auto host = weak.lock();
        return host && host->state_ == state && host->FetchPromisedFileSync(id, index, path);
      }));
  Microsoft::WRL::ComPtr<IDropSource> source;
  source.Attach(CreatePromiseSource(state));
  AttachShellDragImage(data.Get(), files);
  state->edge_rect = edge_rect_;
  state->edge = edge_;
  DWORD effect = DROPEFFECT_NONE;
  if (!state->cancel) DoDragDrop(data.Get(), source.Get(), DROPEFFECT_COPY, &effect);
  const bool returned = state->returned_to_edge;
  if (state_ == state) Dismiss();
  if (returned && hold_.return_to_peer) hold_.return_to_peer();
}

/// Only the application's marked injection can start the pending offer.
LRESULT CALLBACK WindowsDragPromiseHost::WndProc(HWND hwnd, UINT msg, WPARAM wp, LPARAM lp) {
  if (msg == WM_NCCREATE) {
    auto* cs = reinterpret_cast<CREATESTRUCTW*>(lp);
    SetWindowLongPtrW(hwnd, GWLP_USERDATA, reinterpret_cast<LONG_PTR>(cs->lpCreateParams));
    return TRUE;
  }
  auto* self = reinterpret_cast<WindowsDragPromiseHost*>(GetWindowLongPtrW(hwnd, GWLP_USERDATA));
  if (self && msg == WM_TIMER && wp == kTimeout && !self->files_.empty()) {
    self->Dismiss();
    return 0;
  }
  if (self && msg == WM_LBUTTONDOWN) {
    if (static_cast<ULONG_PTR>(GetMessageExtraInfo()) == WindowsInputSharingSession::kInjected) {
      self->shared_from_this()->BeginOleDrag();
    }
    return 0;
  }
  return DefWindowProcW(hwnd, msg, wp, lp);
}
}  // namespace input_sharing_drag
