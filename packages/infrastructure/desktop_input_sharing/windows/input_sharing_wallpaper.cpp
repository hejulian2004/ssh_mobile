// Reads per-monitor Windows desktop wallpapers via IDesktopWallpaper (with
// SPI_GETDESKWALLPAPER fallback) and downscales them with GDI+ to <= 64 KB JPEG.
#include "input_sharing_wallpaper.h"

#include <objbase.h>
#include <objidl.h>
#include <shobjidl.h>
#include <gdiplus.h>

#include <algorithm>
#include <cstring>
#include <memory>

namespace {
constexpr int kMaxThumbPx = 280;
constexpr size_t kMaxThumbBytes = 65536;

/// Finds the GDI+ encoder CLSID matching [mime_type] (e.g. `image/jpeg`).
bool FindEncoderClsid(const wchar_t* mime_type, CLSID* out_clsid) {
  UINT count = 0;
  UINT size = 0;
  if (Gdiplus::GetImageEncodersSize(&count, &size) != Gdiplus::Ok ||
      size == 0) {
    return false;
  }
  std::vector<uint8_t> buffer(size);
  auto* codecs = reinterpret_cast<Gdiplus::ImageCodecInfo*>(buffer.data());
  if (Gdiplus::GetImageEncoders(count, size, codecs) != Gdiplus::Ok) {
    return false;
  }
  for (UINT i = 0; i < count; ++i) {
    if (codecs[i].MimeType && wcscmp(codecs[i].MimeType, mime_type) == 0) {
      *out_clsid = codecs[i].Clsid;
      return true;
    }
  }
  return false;
}

/// Loads [path], downscales proportionally to [kMaxThumbPx], and encodes JPEG.
std::vector<uint8_t> EncodeWallpaperThumbnail(const std::wstring& path,
                                              const CLSID& jpeg_clsid) {
  if (path.empty()) return {};
  std::unique_ptr<Gdiplus::Bitmap> source(Gdiplus::Bitmap::FromFile(path.c_str()));
  if (!source || source->GetLastStatus() != Gdiplus::Ok) return {};
  const UINT src_w = source->GetWidth();
  const UINT src_h = source->GetHeight();
  if (src_w == 0 || src_h == 0) return {};

  const UINT max_dim = std::max(src_w, src_h);
  const double scale = max_dim > static_cast<UINT>(kMaxThumbPx)
                           ? static_cast<double>(kMaxThumbPx) / max_dim
                           : 1.0;
  const int dst_w = std::max(1, static_cast<int>(src_w * scale + 0.5));
  const int dst_h = std::max(1, static_cast<int>(src_h * scale + 0.5));

  Gdiplus::Bitmap thumb(dst_w, dst_h, PixelFormat24bppRGB);
  if (thumb.GetLastStatus() != Gdiplus::Ok) return {};
  {
    Gdiplus::Graphics graphics(&thumb);
    graphics.SetInterpolationMode(Gdiplus::InterpolationModeHighQualityBicubic);
    if (graphics.DrawImage(source.get(), 0, 0, dst_w, dst_h) != Gdiplus::Ok) {
      return {};
    }
  }

  IStream* stream = nullptr;
  if (FAILED(CreateStreamOnHGlobal(nullptr, TRUE, &stream)) || !stream) {
    return {};
  }
  ULONG quality = 72;
  Gdiplus::EncoderParameters params{};
  params.Count = 1;
  params.Parameter[0].Guid = Gdiplus::EncoderQuality;
  params.Parameter[0].Type = Gdiplus::EncoderParameterValueTypeLong;
  params.Parameter[0].NumberOfValues = 1;
  params.Parameter[0].Value = &quality;

  std::vector<uint8_t> bytes;
  if (thumb.Save(stream, &jpeg_clsid, &params) == Gdiplus::Ok) {
    HGLOBAL hglobal = nullptr;
    if (SUCCEEDED(GetHGlobalFromStream(stream, &hglobal)) && hglobal) {
      const SIZE_T size = GlobalSize(hglobal);
      if (size > 0 && size <= kMaxThumbBytes) {
        if (const void* ptr = GlobalLock(hglobal)) {
          bytes.resize(size);
          std::memcpy(bytes.data(), ptr, size);
          GlobalUnlock(hglobal);
        }
      }
    }
  }
  stream->Release();
  return bytes;
}

/// Reads the shared system wallpaper path via `SPI_GETDESKWALLPAPER`.
std::wstring ReadFallbackWallpaperPath() {
  wchar_t path[MAX_PATH]{};
  if (SystemParametersInfoW(SPI_GETDESKWALLPAPER, MAX_PATH, path, 0) &&
      path[0] != L'\0') {
    return std::wstring(path);
  }
  return {};
}

/// Collects `(RECT, wallpaperPath)` pairs via `IDesktopWallpaper` when available.
std::vector<std::pair<RECT, std::wstring>> ReadPerMonitorWallpapers() {
  std::vector<std::pair<RECT, std::wstring>> entries;
  IDesktopWallpaper* wallpaper = nullptr;
  const HRESULT hr = CoCreateInstance(
      CLSID_DesktopWallpaper, nullptr, CLSCTX_ALL, IID_PPV_ARGS(&wallpaper));
  if (FAILED(hr) || !wallpaper) return entries;
  UINT count = 0;
  if (SUCCEEDED(wallpaper->GetMonitorDevicePathCount(&count))) {
    for (UINT i = 0; i < count; ++i) {
      LPWSTR monitor_id = nullptr;
      if (FAILED(wallpaper->GetMonitorDevicePathAt(i, &monitor_id)) ||
          !monitor_id) {
        continue;
      }
      RECT rect{};
      LPWSTR path = nullptr;
      if (SUCCEEDED(wallpaper->GetMonitorRECT(monitor_id, &rect)) &&
          SUCCEEDED(wallpaper->GetWallpaper(monitor_id, &path)) && path &&
          path[0] != L'\0') {
        entries.emplace_back(rect, std::wstring(path));
      }
      if (path) CoTaskMemFree(path);
      CoTaskMemFree(monitor_id);
    }
  }
  wallpaper->Release();
  return entries;
}
}  // namespace

std::unordered_map<std::string, std::vector<uint8_t>>
InputSharingDisplayWallpapers(
    const std::vector<InputSharingDisplay>& displays) {
  std::unordered_map<std::string, std::vector<uint8_t>> out;
  if (displays.empty()) return out;

  const HRESULT com_hr = CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED);
  const bool com_owned = SUCCEEDED(com_hr);

  ULONG_PTR gdiplus_token = 0;
  Gdiplus::GdiplusStartupInput startup_input;
  const bool gdiplus_ok =
      Gdiplus::GdiplusStartup(&gdiplus_token, &startup_input, nullptr) ==
      Gdiplus::Ok;

  CLSID jpeg_clsid{};
  if (gdiplus_ok && FindEncoderClsid(L"image/jpeg", &jpeg_clsid)) {
    const auto per_monitor = ReadPerMonitorWallpapers();
    const auto fallback_path = ReadFallbackWallpaperPath();
    std::unordered_map<std::wstring, std::vector<uint8_t>> encoded_cache;

    for (const auto& display : displays) {
      std::wstring path;
      for (const auto& [rect, monitor_path] : per_monitor) {
        if (EqualRect(&rect, &display.rect)) {
          path = monitor_path;
          break;
        }
      }
      if (path.empty()) path = fallback_path;
      if (path.empty()) continue;
      auto it = encoded_cache.find(path);
      if (it == encoded_cache.end()) {
        it = encoded_cache
                 .emplace(path, EncodeWallpaperThumbnail(path, jpeg_clsid))
                 .first;
      }
      if (!it->second.empty()) out[display.id] = it->second;
    }
  }

  if (gdiplus_ok) Gdiplus::GdiplusShutdown(gdiplus_token);
  if (com_owned) CoUninitialize();
  return out;
}
