// Native Win32 standalone receive display window reusing the single existing
// WindowsDecoderManager decoder and D3D11 device (with GDI CPU fallback).
#ifndef REALTIME_MEDIA_WINDOWS_STANDALONE_WINDOW_H_
#define REALTIME_MEDIA_WINDOWS_STANDALONE_WINDOW_H_

#include "windows_standalone_window_logic.h"

#include <d3d11.h>
#include <dxgi1_2.h>
#include <windows.h>

#include <atomic>
#include <cstdint>
#include <functional>
#include <mutex>
#include <string>
#include <thread>
#include <vector>

#include <winrt/base.h>

namespace realtime_media_windows {

using StandaloneWindowClosedCallback =
    std::function<void(const StandaloneWindowIdentity&)>;

/// Owns one resizable native Win32 HWND that renders decoded frames from the
/// existing receive decoder via a D3D11 swap chain (GPU) or GDI StretchDIBits
/// (CPU fallback). Never owns a second endpoint, decoder, or network runtime.
class WindowsStandaloneWindow final {
 public:
  WindowsStandaloneWindow(StandaloneWindowIdentity identity,
                          std::string title,
                          StandaloneWindowClosedCallback on_closed);
  ~WindowsStandaloneWindow();

  WindowsStandaloneWindow(const WindowsStandaloneWindow&) = delete;
  WindowsStandaloneWindow& operator=(const WindowsStandaloneWindow&) = delete;

  /// Creates the Win32 HWND on its dedicated UI thread. Returns false on error.
  bool Open();

  /// Restores and brings the existing window to the foreground.
  void Focus();

  /// Programmatically closes and destroys the HWND without firing on_closed.
  void Close();

  /// Presents a decoded BGRA ID3D11Texture2D into the HWND swap chain.
  /// Returns true only when IDXGISwapChain1::Present genuinely succeeds
  /// (not minimized, not occluded).
  bool PresentTexture(ID3D11Device* device, ID3D11DeviceContext* context,
                      ID3D11Texture2D* texture, uint32_t frame_width,
                      uint32_t frame_height);

  /// Presents a decoded RGBA pixel buffer into the HWND via GDI StretchDIBits.
  /// Returns true only when GDI draws scanlines to a non-minimized window.
  bool PresentPixels(const uint8_t* rgba_pixels, uint32_t frame_width,
                     uint32_t frame_height);

  static LRESULT CALLBACK WindowProc(HWND hwnd, UINT message, WPARAM wparam,
                                     LPARAM lparam);

 private:
  LRESULT HandleMessage(HWND hwnd, UINT message, WPARAM wparam, LPARAM lparam);
  void RunUiThread();
  bool EnsureSwapChainLocked(ID3D11Device* device, uint32_t width,
                             uint32_t height);
  bool EnsureVideoProcessorLocked(ID3D11Device* device,
                                  ID3D11DeviceContext* context,
                                  uint32_t src_width, uint32_t src_height,
                                  uint32_t dst_width, uint32_t dst_height);
  void ReleaseSwapChainResourcesLocked();

  StandaloneWindowIdentity identity_;
  std::string title_;
  StandaloneWindowClosedCallback on_closed_;
  StandaloneWindowCloseGate close_gate_;

  std::thread ui_thread_;
  std::mutex hwnd_mutex_;
  std::atomic<HWND> hwnd_{nullptr};
  std::atomic<bool> closed_{false};
  std::shared_ptr<StandaloneWindowStartupCoordinator> startup_;

  std::mutex render_mutex_;
  winrt::com_ptr<IDXGISwapChain1> swap_chain_;
  winrt::com_ptr<ID3D11VideoDevice> video_device_;
  winrt::com_ptr<ID3D11VideoContext> video_context_;
  winrt::com_ptr<ID3D11VideoProcessorEnumerator> video_enumerator_;
  winrt::com_ptr<ID3D11VideoProcessor> video_processor_;
  uint32_t swap_width_ = 0;
  uint32_t swap_height_ = 0;
  uint32_t proc_src_width_ = 0;
  uint32_t proc_src_height_ = 0;
  uint32_t proc_dst_width_ = 0;
  uint32_t proc_dst_height_ = 0;
  std::vector<uint8_t> gdi_bgra_scratch_;
};

}  // namespace realtime_media_windows

#endif  // REALTIME_MEDIA_WINDOWS_STANDALONE_WINDOW_H_
