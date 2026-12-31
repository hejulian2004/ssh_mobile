// Implements the non-activating, click-through blue edge alignment bar on Windows.
#include <winsock2.h>

#include "input_sharing_edge_overlay.h"
#include "input_sharing_environment.h"

#include <algorithm>

namespace {
constexpr wchar_t kEdgeOverlayClass[] = L"SSHMobileEdgeHighlightOverlay";
constexpr int kBarThicknessPx = 10;

/// Resolves the target monitor rectangle matching [display_id], falling back to
/// the primary monitor when empty or not found.
bool ResolveMonitorRect(const std::string& display_id, RECT* out_rect) {
  const auto displays = InputSharingDisplays();
  if (displays.empty()) return false;
  if (!display_id.empty()) {
    for (const auto& display : displays) {
      if (display.id == display_id) {
        *out_rect = display.rect;
        return true;
      }
    }
  }
  for (const auto& display : displays) {
    if (display.is_primary) {
      *out_rect = display.rect;
      return true;
    }
  }
  *out_rect = displays.front().rect;
  return true;
}
}  // namespace

InputSharingEdgeOverlay::~InputSharingEdgeOverlay() {
  if (hwnd_) {
    KillTimer(hwnd_, kHideTimerId);
    DestroyWindow(hwnd_);
    hwnd_ = nullptr;
  }
}

bool InputSharingEdgeOverlay::EnsureWindow() {
  if (hwnd_) return true;
  const auto module = GetModuleHandleW(nullptr);
  WNDCLASSW wc{};
  if (!GetClassInfoW(module, kEdgeOverlayClass, &wc)) {
    wc.lpfnWndProc = WndProc;
    wc.hInstance = module;
    wc.lpszClassName = kEdgeOverlayClass;
    if (!RegisterClassW(&wc)) return false;
  }
  hwnd_ = CreateWindowExW(
      WS_EX_TOPMOST | WS_EX_TOOLWINDOW | WS_EX_NOACTIVATE |
          WS_EX_TRANSPARENT | WS_EX_LAYERED,
      kEdgeOverlayClass, L"", WS_POPUP, 0, 0, 1, 1, nullptr, nullptr, module,
      this);
  if (!hwnd_) return false;
  SetLayeredWindowAttributes(hwnd_, 0, 232, LWA_ALPHA);
  return true;
}

void InputSharingEdgeOverlay::Show(const std::string& display_id,
                                   int edge,
                                   int low,
                                   int high,
                                   int duration_ms) {
  const int clamped_low = std::clamp(low, 0, 65535);
  const int clamped_high = std::clamp(high, clamped_low, 65535);
  if (clamped_high <= clamped_low) {
    Hide();
    return;
  }
  RECT mon{};
  if (!ResolveMonitorRect(display_id, &mon) || !EnsureWindow()) {
    Hide();
    return;
  }
  const int mon_w = std::max<int>(1, mon.right - mon.left);
  const int mon_h = std::max<int>(1, mon.bottom - mon.top);
  int x = mon.left;
  int y = mon.top;
  int w = kBarThicknessPx;
  int h = kBarThicknessPx;
  if (edge == 0 || edge == 1) {
    const int y0 = mon.top + static_cast<int>(int64_t(clamped_low) * mon_h / 65535);
    const int y1 = mon.top + static_cast<int>(int64_t(clamped_high) * mon_h / 65535);
    x = edge == 1 ? mon.right - kBarThicknessPx : mon.left;
    y = y0;
    w = kBarThicknessPx;
    h = std::max(kBarThicknessPx, y1 - y0);
  } else {
    const int x0 = mon.left + static_cast<int>(int64_t(clamped_low) * mon_w / 65535);
    const int x1 = mon.left + static_cast<int>(int64_t(clamped_high) * mon_w / 65535);
    x = x0;
    y = edge == 3 ? mon.bottom - kBarThicknessPx : mon.top;
    w = std::max(kBarThicknessPx, x1 - x0);
    h = kBarThicknessPx;
  }
  HRGN region = CreateRoundRectRgn(0, 0, w + 1, h + 1, 8, 8);
  SetWindowRgn(hwnd_, region, TRUE);
  SetWindowPos(hwnd_, HWND_TOPMOST, x, y, w, h,
               SWP_SHOWWINDOW | SWP_NOACTIVATE);
  InvalidateRect(hwnd_, nullptr, TRUE);
  UpdateWindow(hwnd_);
  const UINT timeout = static_cast<UINT>(std::clamp(duration_ms, 300, 10000));
  SetTimer(hwnd_, kHideTimerId, timeout, nullptr);
}

void InputSharingEdgeOverlay::Hide() {
  if (!hwnd_) return;
  KillTimer(hwnd_, kHideTimerId);
  ShowWindow(hwnd_, SW_HIDE);
}

LRESULT CALLBACK InputSharingEdgeOverlay::WndProc(HWND hwnd,
                                                  UINT msg,
                                                  WPARAM wp,
                                                  LPARAM lp) {
  if (msg == WM_CREATE) {
    const auto* cs = reinterpret_cast<const CREATESTRUCTW*>(lp);
    SetWindowLongPtrW(hwnd, GWLP_USERDATA,
                      reinterpret_cast<LONG_PTR>(cs->lpCreateParams));
    return 0;
  }
  if (msg == WM_TIMER && wp == kHideTimerId) {
    KillTimer(hwnd, kHideTimerId);
    ShowWindow(hwnd, SW_HIDE);
    return 0;
  }
  if (msg == WM_ERASEBKGND) return 1;
  if (msg == WM_PAINT) {
    PAINTSTRUCT ps{};
    HDC dc = BeginPaint(hwnd, &ps);
    RECT rc{};
    GetClientRect(hwnd, &rc);
    HBRUSH fill = CreateSolidBrush(RGB(37, 128, 255));
    FillRect(dc, &rc, fill);
    DeleteObject(fill);
    HBRUSH border = CreateSolidBrush(RGB(170, 218, 255));
    FrameRect(dc, &rc, border);
    DeleteObject(border);
    EndPaint(hwnd, &ps);
    return 0;
  }
  if (msg == WM_NCHITTEST) return HTTRANSPARENT;
  return DefWindowProcW(hwnd, msg, wp, lp);
}
