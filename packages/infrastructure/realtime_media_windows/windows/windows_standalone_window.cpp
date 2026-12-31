// Win32 standalone display window implementation (D3D11 swap chain + GDI fallback).
#include "windows_standalone_window.h"

#include <algorithm>
#include <cstring>

namespace realtime_media_windows {
namespace {

constexpr wchar_t kWindowClassName[] = L"SSHMobileStandaloneVideoWindow";
constexpr UINT kMsgDestroyWindow = WM_APP + 0x41;
constexpr int kDefaultWindowWidth = 1280;
constexpr int kDefaultWindowHeight = 720;
constexpr int kMinWindowWidth = 320;
constexpr int kMinWindowHeight = 200;

std::wstring Utf8ToWide(const std::string& utf8) {
  if (utf8.empty()) return L"SSH Mobile - Shared Window";
  const int required = MultiByteToWideChar(
      CP_UTF8, 0, utf8.data(), static_cast<int>(utf8.size()), nullptr, 0);
  if (required <= 0) return L"SSH Mobile - Shared Window";
  std::wstring wide(static_cast<size_t>(required), L'\0');
  MultiByteToWideChar(CP_UTF8, 0, utf8.data(), static_cast<int>(utf8.size()),
                      wide.data(), required);
  return wide;
}

bool RegisterStandaloneWindowClass(HINSTANCE instance) {
  static std::once_flag once;
  static bool registered = false;
  std::call_once(once, [instance] {
    WNDCLASSEXW wc{};
    wc.cbSize = sizeof(wc);
    wc.style = CS_HREDRAW | CS_VREDRAW;
    wc.lpfnWndProc = &WindowsStandaloneWindow::WindowProc;
    wc.hInstance = instance;
    wc.hCursor = LoadCursorW(nullptr, IDC_ARROW);
    wc.hbrBackground = static_cast<HBRUSH>(GetStockObject(BLACK_BRUSH));
    wc.lpszClassName = kWindowClassName;
    const ATOM atom = RegisterClassExW(&wc);
    registered = (atom != 0) || (GetLastError() == ERROR_CLASS_ALREADY_EXISTS);
  });
  return registered;
}

void FillBlackRect(HDC hdc, int left, int top, int right, int bottom) {
  if (right <= left || bottom <= top) return;
  RECT rect{left, top, right, bottom};
  FillRect(hdc, &rect, static_cast<HBRUSH>(GetStockObject(BLACK_BRUSH)));
}

}  // namespace

WindowsStandaloneWindow::WindowsStandaloneWindow(
    StandaloneWindowIdentity identity, std::string title,
    StandaloneWindowClosedCallback on_closed)
    : identity_(std::move(identity)),
      title_(std::move(title)),
      on_closed_(std::move(on_closed)) {}

WindowsStandaloneWindow::~WindowsStandaloneWindow() { Close(); }

bool WindowsStandaloneWindow::Open() {
  if (hwnd_.load() != nullptr) return true;
  if (!identity_.valid()) return false;
  closed_.store(false);
  close_gate_.Bind(identity_);
  auto startup = std::make_shared<StandaloneWindowStartupCoordinator>();
  {
    std::lock_guard<std::mutex> lock(hwnd_mutex_);
    startup_ = startup;
  }

  ui_thread_ = std::thread([this, startup] { RunUiThread(); });
  const bool ready = startup->WaitForReady(std::chrono::milliseconds(5000));
  if (!ready || hwnd_.load() == nullptr) {
    // Cancel startup so a late UI thread destroys its HWND and exits promptly.
    // Detach only if startup timed out and UI thread is still blocked in Win32
    // so Flutter's platform thread is never hung indefinitely.
    Close();
    return false;
  }
  return true;
}

void WindowsStandaloneWindow::Focus() {
  const HWND hwnd = hwnd_.load();
  if (hwnd == nullptr || closed_.load()) return;
  if (IsIconic(hwnd)) {
    ShowWindowAsync(hwnd, SW_RESTORE);
  } else {
    ShowWindowAsync(hwnd, SW_SHOW);
  }
  SetForegroundWindow(hwnd);
}

void WindowsStandaloneWindow::Close() {
  close_gate_.Clear();
  closed_.store(true);
  HWND hwnd = nullptr;
  std::shared_ptr<StandaloneWindowStartupCoordinator> startup;
  {
    std::lock_guard<std::mutex> lock(hwnd_mutex_);
    hwnd = hwnd_.load();
    startup = startup_;
  }
  if (startup != nullptr) {
    startup->Cancel();
  }
  if (hwnd != nullptr) {
    PostMessageW(hwnd, kMsgDestroyWindow, 0, 0);
  }
  if (ui_thread_.joinable() &&
      ui_thread_.get_id() != std::this_thread::get_id()) {
    ui_thread_.join();
  }
  {
    std::lock_guard<std::mutex> lock(hwnd_mutex_);
    hwnd_.store(nullptr);
    startup_.reset();
  }
  std::lock_guard<std::mutex> lock(render_mutex_);
  ReleaseSwapChainResourcesLocked();
  gdi_bgra_scratch_.clear();
}

void WindowsStandaloneWindow::RunUiThread() {
  std::shared_ptr<StandaloneWindowStartupCoordinator> startup;
  {
    std::lock_guard<std::mutex> lock(hwnd_mutex_);
    startup = startup_;
  }
  if (startup == nullptr || startup->IsCancelled() || closed_.load()) {
    if (startup != nullptr) startup->Complete(false);
    return;
  }

  const HINSTANCE instance = GetModuleHandleW(nullptr);
  if (!RegisterStandaloneWindowClass(instance) || startup->IsCancelled() ||
      closed_.load()) {
    startup->Complete(false);
    return;
  }

  const std::wstring wide_title = Utf8ToWide(title_);
  const HWND hwnd = CreateWindowExW(
      WS_EX_APPWINDOW, kWindowClassName, wide_title.c_str(),
      WS_OVERLAPPEDWINDOW | WS_VISIBLE, CW_USEDEFAULT, CW_USEDEFAULT,
      kDefaultWindowWidth, kDefaultWindowHeight, nullptr, nullptr, instance,
      this);
  if (hwnd == nullptr) {
    startup->Complete(false);
    return;
  }

  bool accepted = false;
  {
    std::lock_guard<std::mutex> lock(hwnd_mutex_);
    if (!closed_.load() && !startup->IsCancelled()) {
      hwnd_.store(hwnd);
      accepted = startup->Complete(true);
    } else {
      startup->Complete(false);
    }
  }
  if (!accepted) {
    DestroyWindow(hwnd);
    hwnd_.store(nullptr);
    return;
  }

  ShowWindow(hwnd, SW_SHOWNORMAL);
  UpdateWindow(hwnd);

  MSG msg{};
  while (GetMessageW(&msg, nullptr, 0, 0) > 0) {
    TranslateMessage(&msg);
    DispatchMessageW(&msg);
  }
  std::lock_guard<std::mutex> lock(hwnd_mutex_);
  hwnd_.store(nullptr);
}

LRESULT CALLBACK WindowsStandaloneWindow::WindowProc(HWND hwnd, UINT message,
                                                     WPARAM wparam,
                                                     LPARAM lparam) {
  WindowsStandaloneWindow* self = nullptr;
  if (message == WM_NCCREATE) {
    const auto* create = reinterpret_cast<CREATESTRUCTW*>(lparam);
    self = static_cast<WindowsStandaloneWindow*>(create->lpCreateParams);
    SetWindowLongPtrW(hwnd, GWLP_USERDATA, reinterpret_cast<LONG_PTR>(self));
  } else {
    self = reinterpret_cast<WindowsStandaloneWindow*>(
        GetWindowLongPtrW(hwnd, GWLP_USERDATA));
  }
  if (self != nullptr) {
    return self->HandleMessage(hwnd, message, wparam, lparam);
  }
  return DefWindowProcW(hwnd, message, wparam, lparam);
}

LRESULT WindowsStandaloneWindow::HandleMessage(HWND hwnd, UINT message,
                                               WPARAM wparam, LPARAM lparam) {
  switch (message) {
    case WM_GETMINMAXINFO: {
      auto* info = reinterpret_cast<MINMAXINFO*>(lparam);
      info->ptMinTrackSize.x = kMinWindowWidth;
      info->ptMinTrackSize.y = kMinWindowHeight;
      return 0;
    }
    case WM_ERASEBKGND:
      return 1;
    case WM_CLOSE: {
      StandaloneWindowIdentity closed_identity;
      if (close_gate_.TryEmitClose(&closed_identity)) {
        // Hide immediately for responsive UX; Dart stop() drives detach/release
        // which calls Close() to destroy the HWND cleanly without racing frames.
        ShowWindow(hwnd, SW_HIDE);
        if (on_closed_) {
          on_closed_(closed_identity);
        }
      }
      return 0;
    }
    case kMsgDestroyWindow:
      DestroyWindow(hwnd);
      return 0;
    case WM_DESTROY:
      PostQuitMessage(0);
      return 0;
    default:
      return DefWindowProcW(hwnd, message, wparam, lparam);
  }
}

bool WindowsStandaloneWindow::PresentTexture(ID3D11Device* device,
                                             ID3D11DeviceContext* context,
                                             ID3D11Texture2D* texture,
                                             uint32_t frame_width,
                                             uint32_t frame_height) {
  const HWND hwnd = hwnd_.load();
  if (hwnd == nullptr || closed_.load() || device == nullptr ||
      context == nullptr || texture == nullptr || frame_width == 0 ||
      frame_height == 0 || IsIconic(hwnd) || !IsWindowVisible(hwnd)) {
    return false;
  }
  RECT client{};
  if (!GetClientRect(hwnd, &client)) return false;
  const int client_w = client.right - client.left;
  const int client_h = client.bottom - client.top;
  if (client_w <= 0 || client_h <= 0) return false;

  const AspectFitRect fit = ComputeAspectFitRect(
      client_w, client_h, static_cast<int>(frame_width),
      static_cast<int>(frame_height));
  if (fit.empty()) return false;

  std::lock_guard<std::mutex> lock(render_mutex_);
  if (closed_.load()) return false;
  if (!EnsureSwapChainLocked(device, static_cast<uint32_t>(client_w),
                             static_cast<uint32_t>(client_h))) {
    return false;
  }
  if (!EnsureVideoProcessorLocked(device, context, frame_width, frame_height,
                                  static_cast<uint32_t>(client_w),
                                  static_cast<uint32_t>(client_h))) {
    return false;
  }

  winrt::com_ptr<ID3D11Texture2D> backbuffer;
  if (FAILED(swap_chain_->GetBuffer(0, IID_PPV_ARGS(backbuffer.put()))) ||
      backbuffer == nullptr) {
    return false;
  }

  D3D11_VIDEO_PROCESSOR_INPUT_VIEW_DESC input_desc{};
  input_desc.FourCC = 0;
  input_desc.ViewDimension = D3D11_VPIV_DIMENSION_TEXTURE2D;
  input_desc.Texture2D.MipSlice = 0;
  input_desc.Texture2D.ArraySlice = 0;
  winrt::com_ptr<ID3D11VideoProcessorInputView> input_view;
  if (FAILED(video_device_->CreateVideoProcessorInputView(
          texture, video_enumerator_.get(), &input_desc, input_view.put()))) {
    return false;
  }

  D3D11_VIDEO_PROCESSOR_OUTPUT_VIEW_DESC output_desc{};
  output_desc.ViewDimension = D3D11_VPOV_DIMENSION_TEXTURE2D;
  output_desc.Texture2D.MipSlice = 0;
  winrt::com_ptr<ID3D11VideoProcessorOutputView> output_view;
  if (FAILED(video_device_->CreateVideoProcessorOutputView(
          backbuffer.get(), video_enumerator_.get(), &output_desc,
          output_view.put()))) {
    return false;
  }

  D3D11_VIDEO_COLOR black{};
  black.RGBA = {0.0f, 0.0f, 0.0f, 1.0f};
  video_context_->VideoProcessorSetOutputBackgroundColor(video_processor_.get(),
                                                         FALSE, &black);
  RECT src_rect{0, 0, static_cast<LONG>(frame_width),
                static_cast<LONG>(frame_height)};
  RECT dst_rect{fit.x, fit.y, fit.x + fit.width, fit.y + fit.height};
  video_context_->VideoProcessorSetStreamSourceRect(video_processor_.get(), 0,
                                                    TRUE, &src_rect);
  video_context_->VideoProcessorSetStreamDestRect(video_processor_.get(), 0,
                                                  TRUE, &dst_rect);
  RECT target_rect{0, 0, client_w, client_h};
  video_context_->VideoProcessorSetOutputTargetRect(video_processor_.get(),
                                                    TRUE, &target_rect);

  D3D11_VIDEO_PROCESSOR_STREAM stream{};
  stream.Enable = TRUE;
  stream.pInputSurface = input_view.get();
  if (FAILED(video_context_->VideoProcessorBlt(
          video_processor_.get(), output_view.get(), 0, 1, &stream))) {
    return false;
  }

  const HRESULT present_hr = swap_chain_->Present(0, 0);
  if (present_hr == DXGI_ERROR_DEVICE_REMOVED ||
      present_hr == DXGI_ERROR_DEVICE_RESET) {
    ReleaseSwapChainResourcesLocked();
    return false;
  }
  return SUCCEEDED(present_hr) && present_hr != DXGI_STATUS_OCCLUDED;
}

bool WindowsStandaloneWindow::PresentPixels(const uint8_t* rgba_pixels,
                                            uint32_t frame_width,
                                            uint32_t frame_height) {
  const HWND hwnd = hwnd_.load();
  if (hwnd == nullptr || closed_.load() || rgba_pixels == nullptr ||
      frame_width == 0 || frame_height == 0 || IsIconic(hwnd) ||
      !IsWindowVisible(hwnd)) {
    return false;
  }
  RECT client{};
  if (!GetClientRect(hwnd, &client)) return false;
  const int client_w = client.right - client.left;
  const int client_h = client.bottom - client.top;
  if (client_w <= 0 || client_h <= 0) return false;

  const AspectFitRect fit = ComputeAspectFitRect(
      client_w, client_h, static_cast<int>(frame_width),
      static_cast<int>(frame_height));
  if (fit.empty()) return false;

  std::lock_guard<std::mutex> lock(render_mutex_);
  if (closed_.load()) return false;

  const size_t pixel_count =
      static_cast<size_t>(frame_width) * static_cast<size_t>(frame_height);
  const size_t byte_count = pixel_count * 4;
  gdi_bgra_scratch_.resize(byte_count);
  // Convert RGBA (Flutter PixelBufferTexture) to BGRA for Win32 GDI BI_RGB DIB.
  for (size_t i = 0; i < byte_count; i += 4) {
    gdi_bgra_scratch_[i + 0] = rgba_pixels[i + 2];
    gdi_bgra_scratch_[i + 1] = rgba_pixels[i + 1];
    gdi_bgra_scratch_[i + 2] = rgba_pixels[i + 0];
    gdi_bgra_scratch_[i + 3] = 255;
  }

  HDC hdc = GetDC(hwnd);
  if (hdc == nullptr) return false;
  FillBlackRect(hdc, 0, 0, client_w, fit.y);
  FillBlackRect(hdc, 0, fit.y + fit.height, client_w, client_h);
  FillBlackRect(hdc, 0, fit.y, fit.x, fit.y + fit.height);
  FillBlackRect(hdc, fit.x + fit.width, fit.y, client_w, fit.y + fit.height);

  BITMAPINFO bmi{};
  bmi.bmiHeader.biSize = sizeof(BITMAPINFOHEADER);
  bmi.bmiHeader.biWidth = static_cast<LONG>(frame_width);
  bmi.bmiHeader.biHeight = -static_cast<LONG>(frame_height);  // Top-down DIB.
  bmi.bmiHeader.biPlanes = 1;
  bmi.bmiHeader.biBitCount = 32;
  bmi.bmiHeader.biCompression = BI_RGB;

  SetStretchBltMode(hdc, HALFTONE);
  const int drawn = StretchDIBits(
      hdc, fit.x, fit.y, fit.width, fit.height, 0, 0,
      static_cast<int>(frame_width), static_cast<int>(frame_height),
      gdi_bgra_scratch_.data(), &bmi, DIB_RGB_COLORS, SRCCOPY);
  ReleaseDC(hwnd, hdc);
  return drawn > 0;
}

bool WindowsStandaloneWindow::EnsureSwapChainLocked(ID3D11Device* device,
                                                    uint32_t width,
                                                    uint32_t height) {
  if (swap_chain_ != nullptr) {
    if (swap_width_ == width && swap_height_ == height) return true;
    video_processor_ = nullptr;
    video_enumerator_ = nullptr;
    proc_dst_width_ = 0;
    proc_dst_height_ = 0;
    if (FAILED(swap_chain_->ResizeBuffers(0, width, height,
                                          DXGI_FORMAT_UNKNOWN, 0))) {
      ReleaseSwapChainResourcesLocked();
      return false;
    }
    swap_width_ = width;
    swap_height_ = height;
    return true;
  }

  winrt::com_ptr<IDXGIDevice> dxgi_device;
  winrt::com_ptr<IDXGIAdapter> dxgi_adapter;
  winrt::com_ptr<IDXGIFactory2> dxgi_factory;
  if (FAILED(device->QueryInterface(IID_PPV_ARGS(dxgi_device.put()))) ||
      FAILED(dxgi_device->GetAdapter(dxgi_adapter.put())) ||
      FAILED(dxgi_adapter->GetParent(IID_PPV_ARGS(dxgi_factory.put())))) {
    return false;
  }

  DXGI_SWAP_CHAIN_DESC1 desc{};
  desc.Width = width;
  desc.Height = height;
  desc.Format = DXGI_FORMAT_B8G8R8A8_UNORM;
  desc.SampleDesc.Count = 1;
  desc.BufferUsage = DXGI_USAGE_RENDER_TARGET_OUTPUT;
  desc.BufferCount = 2;
  desc.Scaling = DXGI_SCALING_STRETCH;
  desc.SwapEffect = DXGI_SWAP_EFFECT_FLIP_DISCARD;
  desc.AlphaMode = DXGI_ALPHA_MODE_IGNORE;

  const HWND hwnd = hwnd_.load();
  HRESULT hr = dxgi_factory->CreateSwapChainForHwnd(device, hwnd, &desc,
                                                    nullptr, nullptr,
                                                    swap_chain_.put());
  if (FAILED(hr)) {
    desc.SwapEffect = DXGI_SWAP_EFFECT_DISCARD;
    desc.BufferCount = 1;
    hr = dxgi_factory->CreateSwapChainForHwnd(device, hwnd, &desc, nullptr,
                                              nullptr, swap_chain_.put());
  }
  if (FAILED(hr) || swap_chain_ == nullptr) return false;
  dxgi_factory->MakeWindowAssociation(hwnd, DXGI_MWA_NO_ALT_ENTER);
  swap_width_ = width;
  swap_height_ = height;
  return true;
}

bool WindowsStandaloneWindow::EnsureVideoProcessorLocked(
    ID3D11Device* device, ID3D11DeviceContext* context, uint32_t src_width,
    uint32_t src_height, uint32_t dst_width, uint32_t dst_height) {
  if (video_processor_ != nullptr && proc_src_width_ == src_width &&
      proc_src_height_ == src_height && proc_dst_width_ == dst_width &&
      proc_dst_height_ == dst_height) {
    return true;
  }
  video_processor_ = nullptr;
  video_enumerator_ = nullptr;
  if (video_device_ == nullptr &&
      FAILED(device->QueryInterface(IID_PPV_ARGS(video_device_.put())))) {
    return false;
  }
  if (video_context_ == nullptr &&
      FAILED(context->QueryInterface(IID_PPV_ARGS(video_context_.put())))) {
    return false;
  }
  D3D11_VIDEO_PROCESSOR_CONTENT_DESC content{};
  content.InputFrameFormat = D3D11_VIDEO_FRAME_FORMAT_PROGRESSIVE;
  content.InputWidth = src_width;
  content.InputHeight = src_height;
  content.OutputWidth = dst_width;
  content.OutputHeight = dst_height;
  content.Usage = D3D11_VIDEO_USAGE_PLAYBACK_NORMAL;
  if (FAILED(video_device_->CreateVideoProcessorEnumerator(
          &content, video_enumerator_.put())) ||
      FAILED(video_device_->CreateVideoProcessor(video_enumerator_.get(), 0,
                                                 video_processor_.put()))) {
    return false;
  }
  proc_src_width_ = src_width;
  proc_src_height_ = src_height;
  proc_dst_width_ = dst_width;
  proc_dst_height_ = dst_height;
  return true;
}

void WindowsStandaloneWindow::ReleaseSwapChainResourcesLocked() {
  video_processor_ = nullptr;
  video_enumerator_ = nullptr;
  video_context_ = nullptr;
  video_device_ = nullptr;
  swap_chain_ = nullptr;
  swap_width_ = 0;
  swap_height_ = 0;
  proc_src_width_ = 0;
  proc_src_height_ = 0;
  proc_dst_width_ = 0;
  proc_dst_height_ = 0;
}

}  // namespace realtime_media_windows
