// Build a 96px premultiplied Shell drag image using only local file associations.
#include "input_sharing_drag_image.h"

#include <shlobj.h>
#include <commoncontrols.h>
#include <gdiplus.h>
#include <wrl/client.h>
#include <algorithm>

namespace input_sharing_drag {
namespace {
using Microsoft::WRL::ComPtr;
constexpr int kSide = 96;

/// Decode only a suffix. Never ask the shell to open or thumbnail a remote path.
HICON FileIcon(const std::string& name, IImageList* images) {
  const auto dot = name.find_last_of('.');
  wchar_t suffix[64]{};
  if (dot == std::string::npos ||
      !MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, name.c_str() + dot, -1, suffix, 64)) {
    wcscpy_s(suffix, L".bin");
  }
  SHFILEINFOW info{};
  if (SHGetFileInfoW(suffix, FILE_ATTRIBUTE_NORMAL, &info, sizeof(info),
                     SHGFI_SYSICONINDEX | SHGFI_USEFILEATTRIBUTES)) {
    HICON icon = nullptr;
    if (images && SUCCEEDED(images->GetIcon(info.iIcon, ILD_TRANSPARENT, &icon))) return icon;
  }
  SHGetFileInfoW(suffix, FILE_ATTRIBUTE_NORMAL, &info, sizeof(info),
                 SHGFI_ICON | SHGFI_LARGEICON | SHGFI_USEFILEATTRIBUTES);
  return info.hIcon;
}

/// Draw over the DIB's existing alpha channel, including anti-aliased text edges.
void DrawCount(BYTE* pixels, size_t count) {
  using namespace Gdiplus;
  Bitmap bitmap(kSide, kSide, kSide * 4, PixelFormat32bppPARGB, pixels);
  Graphics graphics(&bitmap);
  graphics.SetSmoothingMode(SmoothingModeAntiAlias);
  graphics.SetTextRenderingHint(TextRenderingHintAntiAliasGridFit);
  const SolidBrush blue(Color(255, 0, 103, 192));
  const SolidBrush white(Color(255, 255, 255, 255));
  const RectF bounds(61, 61, 34, 34);
  graphics.FillEllipse(&blue, bounds);
  Font font(L"Segoe UI", count < 100 ? 18.0f : 13.0f, FontStyleBold, UnitPixel);
  StringFormat format;
  format.SetAlignment(StringAlignmentCenter);
  format.SetLineAlignment(StringAlignmentCenter);
  graphics.DrawString(std::to_wstring(count).c_str(), -1, &font, bounds, &format, &white);
}
}  // namespace

/// InitializeFromBitmap takes ownership of the bitmap on success.
HRESULT AttachShellDragImage(IDataObject* data, const std::vector<DragPromiseFile>& files) {
  if (!data || files.empty()) return E_INVALIDARG;
  ComPtr<IDragSourceHelper2> helper;
  HRESULT hr = CoCreateInstance(CLSID_DragDropHelper, nullptr, CLSCTX_INPROC_SERVER,
                                IID_PPV_ARGS(&helper));
  if (FAILED(hr)) return hr;
  helper->SetFlags(DSH_ALLOWDROPDESCRIPTIONTEXT);
  BITMAPINFO info{};
  info.bmiHeader.biSize = sizeof(BITMAPINFOHEADER);
  info.bmiHeader.biWidth = kSide;
  info.bmiHeader.biHeight = -kSide;
  info.bmiHeader.biPlanes = 1;
  info.bmiHeader.biBitCount = 32;
  void* pixels = nullptr;
  HBITMAP bitmap = CreateDIBSection(nullptr, &info, DIB_RGB_COLORS, &pixels, nullptr, 0);
  if (!bitmap) return E_OUTOFMEMORY;
  ZeroMemory(pixels, kSide * kSide * 4);
  HDC dc = CreateCompatibleDC(nullptr);
  if (!dc) { DeleteObject(bitmap); return E_OUTOFMEMORY; }
  HGDIOBJ old = SelectObject(dc, bitmap);
  ComPtr<IImageList> images;
  SHGetImageList(SHIL_JUMBO, IID_PPV_ARGS(&images));
  const int layers = static_cast<int>(std::min<size_t>(3, files.size()));
  for (int i = layers - 1; i >= 0; --i) {
    if (HICON icon = FileIcon(files[i].name, images.Get())) {
      const int size = layers > 1 ? 74 : 88;
      DrawIconEx(dc, 4 + i * 7, 4 + i * 7, icon, size, size, 0, nullptr, DI_NORMAL);
      DestroyIcon(icon);
    }
  }
  SelectObject(dc, old);
  DeleteDC(dc);
  GdiFlush();
  if (files.size() > 1) {
    Gdiplus::GdiplusStartupInput input;
    ULONG_PTR token = 0;
    if (Gdiplus::GdiplusStartup(&token, &input, nullptr) == Gdiplus::Ok) {
      DrawCount(static_cast<BYTE*>(pixels), files.size());
      Gdiplus::GdiplusShutdown(token);
    }
  }
  SHDRAGIMAGE drag{{kSide, kSide}, {kSide / 2, kSide / 2}, bitmap, CLR_NONE};
  hr = helper->InitializeFromBitmap(&drag, data);
  if (FAILED(hr)) DeleteObject(bitmap);
  return hr;
}
}  // namespace input_sharing_drag
