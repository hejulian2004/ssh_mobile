// Native Windows clipboard (text, PNG/DIB image, CF_HDROP files) and edge
// drag-and-drop capture for desktop collaboration.

#include "input_sharing_clipboard.h"

#include <gdiplus.h>
#include <objidl.h>
#include <ole2.h>
#include <shellapi.h>
#include <shlobj.h>

#include <algorithm>
#include <cstring>
#include <memory>

namespace input_sharing_clipboard {

namespace {
using flutter::EncodableList;
using flutter::EncodableMap;
using flutter::EncodableValue;

constexpr size_t kMaxImageBytes = 32 * 1024 * 1024;
constexpr size_t kMaxTextChars = 256 * 1024;
constexpr int kEdgeStripThickness = 12;
constexpr int kEdgeProximityPx = 64;
constexpr int kHideDelayTicks = 4;

std::string WideToUtf8(const std::wstring& wide) {
  if (wide.empty()) return {};
  const int needed = WideCharToMultiByte(
      CP_UTF8, 0, wide.data(), static_cast<int>(wide.size()), nullptr, 0,
      nullptr, nullptr);
  if (needed <= 0) return {};
  std::string out(static_cast<size_t>(needed), '\0');
  WideCharToMultiByte(CP_UTF8, 0, wide.data(), static_cast<int>(wide.size()),
                      out.data(), needed, nullptr, nullptr);
  return out;
}

std::wstring Utf8ToWide(const std::string& utf8) {
  if (utf8.empty()) return {};
  const int needed = MultiByteToWideChar(
      CP_UTF8, 0, utf8.data(), static_cast<int>(utf8.size()), nullptr, 0);
  if (needed <= 0) return {};
  std::wstring out(static_cast<size_t>(needed), L'\0');
  MultiByteToWideChar(CP_UTF8, 0, utf8.data(), static_cast<int>(utf8.size()),
                      out.data(), needed);
  return out;
}

struct GdiplusRuntime {
  GdiplusRuntime() {
    Gdiplus::GdiplusStartupInput input;
    if (Gdiplus::GdiplusStartup(&token, &input, nullptr) == Gdiplus::Ok) {
      ready = true;
    }
  }
  ~GdiplusRuntime() {
    if (ready) Gdiplus::GdiplusShutdown(token);
  }
  ULONG_PTR token = 0;
  bool ready = false;
};

bool EnsureGdiplus() {
  static GdiplusRuntime runtime;
  return runtime.ready;
}

bool GetPngEncoderClsid(CLSID* out_clsid) {
  UINT num = 0;
  UINT size = 0;
  if (Gdiplus::GetImageEncodersSize(&num, &size) != Gdiplus::Ok || size == 0) {
    return false;
  }
  std::vector<uint8_t> buf(size);
  auto* info = reinterpret_cast<Gdiplus::ImageCodecInfo*>(buf.data());
  if (Gdiplus::GetImageEncoders(num, size, info) != Gdiplus::Ok) return false;
  for (UINT i = 0; i < num; ++i) {
    if (info[i].MimeType && wcscmp(info[i].MimeType, L"image/png") == 0) {
      *out_clsid = info[i].Clsid;
      return true;
    }
  }
  return false;
}

UINT PngClipboardFormat() {
  static const UINT fmt = RegisterClipboardFormatW(L"PNG");
  return fmt;
}

std::vector<std::string> ExtractDropFiles(HDROP drop) {
  std::vector<std::string> files;
  const UINT count = DragQueryFileW(drop, 0xFFFFFFFF, nullptr, 0);
  for (UINT i = 0; i < count && files.size() < 32; ++i) {
    const UINT len = DragQueryFileW(drop, i, nullptr, 0);
    if (len == 0) continue;
    std::wstring path(len, L'\0');
    DragQueryFileW(drop, i, path.data(), len + 1);
    const DWORD attrs = GetFileAttributesW(path.c_str());
    if (attrs != INVALID_FILE_ATTRIBUTES &&
        (attrs & FILE_ATTRIBUTE_DIRECTORY) == 0) {
      files.push_back(WideToUtf8(path));
    }
  }
  return files;
}

std::optional<std::vector<uint8_t>> EncodeBitmapToPng(HBITMAP hbitmap) {
  if (!hbitmap || !EnsureGdiplus()) return std::nullopt;
  CLSID png_clsid{};
  if (!GetPngEncoderClsid(&png_clsid)) return std::nullopt;
  std::unique_ptr<Gdiplus::Bitmap> bitmap(
      Gdiplus::Bitmap::FromHBITMAP(hbitmap, nullptr));
  if (!bitmap || bitmap->GetLastStatus() != Gdiplus::Ok) return std::nullopt;

  IStream* stream = nullptr;
  if (FAILED(CreateStreamOnHGlobal(nullptr, TRUE, &stream)) || !stream) {
    return std::nullopt;
  }
  std::optional<std::vector<uint8_t>> result;
  if (bitmap->Save(stream, &png_clsid, nullptr) == Gdiplus::Ok) {
    HGLOBAL mem = nullptr;
    if (SUCCEEDED(GetHGlobalFromStream(stream, &mem)) && mem) {
      const SIZE_T sz = GlobalSize(mem);
      if (sz > 0 && sz <= kMaxImageBytes) {
        if (const void* ptr = GlobalLock(mem)) {
          std::vector<uint8_t> bytes(sz);
          std::memcpy(bytes.data(), ptr, sz);
          GlobalUnlock(mem);
          result = std::move(bytes);
        }
      }
    }
  }
  stream->Release();
  return result;
}

HGLOBAL DecodePngToDib(const std::vector<uint8_t>& png_bytes) {
  if (png_bytes.empty() || !EnsureGdiplus()) return nullptr;
  HGLOBAL src_mem = GlobalAlloc(GMEM_MOVEABLE, png_bytes.size());
  if (!src_mem) return nullptr;
  if (void* ptr = GlobalLock(src_mem)) {
    std::memcpy(ptr, png_bytes.data(), png_bytes.size());
    GlobalUnlock(src_mem);
  }
  IStream* stream = nullptr;
  if (FAILED(CreateStreamOnHGlobal(src_mem, TRUE, &stream)) || !stream) {
    GlobalFree(src_mem);
    return nullptr;
  }
  std::unique_ptr<Gdiplus::Bitmap> bitmap(Gdiplus::Bitmap::FromStream(stream));
  stream->Release();
  if (!bitmap || bitmap->GetLastStatus() != Gdiplus::Ok) return nullptr;

  const UINT width = bitmap->GetWidth();
  const UINT height = bitmap->GetHeight();
  if (width == 0 || height == 0 || width > 16384 || height > 16384) {
    return nullptr;
  }
  Gdiplus::Rect rect(0, 0, static_cast<INT>(width), static_cast<INT>(height));
  Gdiplus::BitmapData locked{};
  if (bitmap->LockBits(&rect, Gdiplus::ImageLockModeRead, PixelFormat32bppARGB,
                       &locked) != Gdiplus::Ok) {
    return nullptr;
  }

  const size_t row_bytes = static_cast<size_t>(width) * 4;
  const size_t pixel_bytes = row_bytes * height;
  HGLOBAL dib = GlobalAlloc(GMEM_MOVEABLE, sizeof(BITMAPINFOHEADER) + pixel_bytes);
  if (dib) {
    if (auto* out = static_cast<uint8_t*>(GlobalLock(dib))) {
      auto* hdr = reinterpret_cast<BITMAPINFOHEADER*>(out);
      std::memset(hdr, 0, sizeof(BITMAPINFOHEADER));
      hdr->biSize = sizeof(BITMAPINFOHEADER);
      hdr->biWidth = static_cast<LONG>(width);
      hdr->biHeight = -static_cast<LONG>(height);  // Top-down DIB.
      hdr->biPlanes = 1;
      hdr->biBitCount = 32;
      hdr->biCompression = BI_RGB;
      hdr->biSizeImage = static_cast<DWORD>(pixel_bytes);
      uint8_t* dst = out + sizeof(BITMAPINFOHEADER);
      const auto* src = static_cast<const uint8_t*>(locked.Scan0);
      for (UINT y = 0; y < height; ++y) {
        std::memcpy(dst + y * row_bytes, src + y * locked.Stride, row_bytes);
      }
      GlobalUnlock(dib);
    }
  }
  bitmap->UnlockBits(&locked);
  return dib;
}

class EdgeComDropTarget final : public IDropTarget {
 public:
  using OfferCallback = std::function<void(std::vector<std::string>)>;

  explicit EdgeComDropTarget(OfferCallback on_offer)
      : on_offer_(std::move(on_offer)) {}

  HRESULT STDMETHODCALLTYPE QueryInterface(REFIID riid, void** ppv) override {
    if (!ppv) return E_POINTER;
    if (riid == IID_IUnknown || riid == IID_IDropTarget) {
      *ppv = static_cast<IDropTarget*>(this);
      AddRef();
      return S_OK;
    }
    *ppv = nullptr;
    return E_NOINTERFACE;
  }

  ULONG STDMETHODCALLTYPE AddRef() override {
    return static_cast<ULONG>(InterlockedIncrement(&refs_));
  }

  ULONG STDMETHODCALLTYPE Release() override {
    const ULONG count = static_cast<ULONG>(InterlockedDecrement(&refs_));
    if (count == 0) delete this;
    return count;
  }

  HRESULT STDMETHODCALLTYPE DragEnter(IDataObject* data, DWORD, POINTL,
                                      DWORD* effect) override {
    auto files = ExtractFromDataObject(data);
    has_files_ = !files.empty();
    if (effect) *effect = has_files_ ? DROPEFFECT_COPY : DROPEFFECT_NONE;
    if (has_files_ && on_offer_) on_offer_(std::move(files));
    return S_OK;
  }

  HRESULT STDMETHODCALLTYPE DragOver(DWORD, POINTL, DWORD* effect) override {
    if (effect) *effect = has_files_ ? DROPEFFECT_COPY : DROPEFFECT_NONE;
    return S_OK;
  }

  HRESULT STDMETHODCALLTYPE DragLeave() override {
    has_files_ = false;
    return S_OK;
  }

  HRESULT STDMETHODCALLTYPE Drop(IDataObject* data, DWORD, POINTL,
                                 DWORD* effect) override {
    auto files = ExtractFromDataObject(data);
    has_files_ = false;
    if (effect) *effect = files.empty() ? DROPEFFECT_NONE : DROPEFFECT_COPY;
    if (!files.empty() && on_offer_) on_offer_(std::move(files));
    return S_OK;
  }

 private:
  static std::vector<std::string> ExtractFromDataObject(IDataObject* data) {
    if (!data) return {};
    FORMATETC fmt{CF_HDROP, nullptr, DVASPECT_CONTENT, -1, TYMED_HGLOBAL};
    STGMEDIUM stg{};
    if (FAILED(data->GetData(&fmt, &stg))) return {};
    std::vector<std::string> files;
    if (stg.tymed == TYMED_HGLOBAL && stg.hGlobal) {
      if (auto drop = static_cast<HDROP>(GlobalLock(stg.hGlobal))) {
        files = ExtractDropFiles(drop);
        GlobalUnlock(stg.hGlobal);
      }
    }
    ReleaseStgMedium(&stg);
    return files;
  }

  LONG refs_ = 1;
  bool has_files_ = false;
  OfferCallback on_offer_;
};

}  // namespace

EncodableMap ReadClipboardSnapshot(std::optional<int64_t> last_seq) {
  const int64_t seq = static_cast<int64_t>(GetClipboardSequenceNumber());
  if (last_seq && *last_seq == seq) {
    return EncodableMap{
        {EncodableValue("unchanged"), EncodableValue(true)},
        {EncodableValue("seq"), EncodableValue(seq)},
        {EncodableValue("kind"), EncodableValue("none")},
    };
  }
  EncodableMap empty{
      {EncodableValue("unchanged"), EncodableValue(false)},
      {EncodableValue("seq"), EncodableValue(seq)},
      {EncodableValue("kind"), EncodableValue("none")},
  };
  if (!OpenClipboard(nullptr)) return empty;

  EncodableMap result = empty;
  if (IsClipboardFormatAvailable(CF_HDROP)) {
    if (HANDLE h = GetClipboardData(CF_HDROP)) {
      if (auto drop = static_cast<HDROP>(GlobalLock(h))) {
        auto files = ExtractDropFiles(drop);
        GlobalUnlock(h);
        if (!files.empty()) {
          EncodableList list;
          for (const auto& path : files) list.emplace_back(EncodableValue(path));
          result[EncodableValue("kind")] = EncodableValue("files");
          result[EncodableValue("paths")] = EncodableValue(std::move(list));
          CloseClipboard();
          return result;
        }
      }
    }
  }

  const UINT png_fmt = PngClipboardFormat();
  if (png_fmt && IsClipboardFormatAvailable(png_fmt)) {
    if (HANDLE h = GetClipboardData(png_fmt)) {
      const SIZE_T sz = GlobalSize(h);
      if (sz > 0 && sz <= kMaxImageBytes) {
        if (const void* ptr = GlobalLock(h)) {
          std::vector<uint8_t> bytes(sz);
          std::memcpy(bytes.data(), ptr, sz);
          GlobalUnlock(h);
          result[EncodableValue("kind")] = EncodableValue("image");
          result[EncodableValue("bytes")] = EncodableValue(std::move(bytes));
          CloseClipboard();
          return result;
        }
      }
    }
  }

  if (IsClipboardFormatAvailable(CF_BITMAP)) {
    if (auto hbmp = static_cast<HBITMAP>(GetClipboardData(CF_BITMAP))) {
      if (auto png = EncodeBitmapToPng(hbmp)) {
        result[EncodableValue("kind")] = EncodableValue("image");
        result[EncodableValue("bytes")] = EncodableValue(std::move(*png));
        CloseClipboard();
        return result;
      }
    }
  }

  if (IsClipboardFormatAvailable(CF_UNICODETEXT)) {
    if (HANDLE h = GetClipboardData(CF_UNICODETEXT)) {
      if (const auto* ptr = static_cast<const wchar_t*>(GlobalLock(h))) {
        std::wstring wide(ptr);
        GlobalUnlock(h);
        auto text = WideToUtf8(wide);
        if (!text.empty() && text.size() <= kMaxTextChars) {
          result[EncodableValue("kind")] = EncodableValue("text");
          result[EncodableValue("text")] = EncodableValue(std::move(text));
        }
      }
    }
  }

  CloseClipboard();
  return result;
}

int64_t WriteClipboardText(const std::string& text) {
  const auto wide = Utf8ToWide(text);
  if (wide.empty() || !OpenClipboard(nullptr)) {
    return static_cast<int64_t>(GetClipboardSequenceNumber());
  }
  EmptyClipboard();
  const size_t bytes = (wide.size() + 1) * sizeof(wchar_t);
  if (HGLOBAL mem = GlobalAlloc(GMEM_MOVEABLE, bytes)) {
    if (void* ptr = GlobalLock(mem)) {
      std::memcpy(ptr, wide.c_str(), bytes);
      GlobalUnlock(mem);
    }
    if (!SetClipboardData(CF_UNICODETEXT, mem)) GlobalFree(mem);
  }
  CloseClipboard();
  return static_cast<int64_t>(GetClipboardSequenceNumber());
}

int64_t WriteClipboardImage(const std::vector<uint8_t>& png_bytes) {
  if (png_bytes.empty() || png_bytes.size() > kMaxImageBytes ||
      !OpenClipboard(nullptr)) {
    return static_cast<int64_t>(GetClipboardSequenceNumber());
  }
  EmptyClipboard();
  const UINT png_fmt = PngClipboardFormat();
  if (png_fmt) {
    if (HGLOBAL mem = GlobalAlloc(GMEM_MOVEABLE, png_bytes.size())) {
      if (void* ptr = GlobalLock(mem)) {
        std::memcpy(ptr, png_bytes.data(), png_bytes.size());
        GlobalUnlock(mem);
      }
      if (!SetClipboardData(png_fmt, mem)) GlobalFree(mem);
    }
  }
  if (HGLOBAL dib = DecodePngToDib(png_bytes)) {
    if (!SetClipboardData(CF_DIB, dib)) GlobalFree(dib);
  }
  CloseClipboard();
  return static_cast<int64_t>(GetClipboardSequenceNumber());
}

int64_t WriteClipboardFiles(const std::vector<std::string>& paths) {
  std::vector<std::wstring> wide_paths;
  size_t total_chars = 1;  // Final double-NUL terminator.
  for (const auto& path : paths) {
    auto wide = Utf8ToWide(path);
    const DWORD attrs = GetFileAttributesW(wide.c_str());
    if (attrs != INVALID_FILE_ATTRIBUTES) {
      total_chars += wide.size() + 1;
      wide_paths.push_back(std::move(wide));
    }
  }
  if (wide_paths.empty() || !OpenClipboard(nullptr)) {
    return static_cast<int64_t>(GetClipboardSequenceNumber());
  }
  EmptyClipboard();
  const size_t total_bytes = sizeof(DROPFILES) + total_chars * sizeof(wchar_t);
  if (HGLOBAL mem = GlobalAlloc(GMEM_MOVEABLE | GMEM_ZEROINIT, total_bytes)) {
    if (auto* base = static_cast<uint8_t*>(GlobalLock(mem))) {
      auto* df = reinterpret_cast<DROPFILES*>(base);
      df->pFiles = sizeof(DROPFILES);
      df->fWide = TRUE;
      auto* cursor = reinterpret_cast<wchar_t*>(base + sizeof(DROPFILES));
      for (const auto& wide : wide_paths) {
        std::memcpy(cursor, wide.c_str(), (wide.size() + 1) * sizeof(wchar_t));
        cursor += wide.size() + 1;
      }
      *cursor = L'\0';
      GlobalUnlock(mem);
    }
    if (!SetClipboardData(CF_HDROP, mem)) GlobalFree(mem);
  }
  CloseClipboard();
  return static_cast<int64_t>(GetClipboardSequenceNumber());
}

void OpenLocalFolder(const std::string& path) {
  const auto wide = Utf8ToWide(path);
  if (wide.empty()) return;
  ShellExecuteW(nullptr, L"open", wide.c_str(), nullptr, nullptr,
                SW_SHOWNORMAL);
}

EdgeDropWindow::EdgeDropWindow(DropCallback on_drop)
    : on_drop_(std::move(on_drop)) {}

EdgeDropWindow::~EdgeDropWindow() {
  if (hwnd_) {
    if (drop_target_) {
      RevokeDragDrop(hwnd_);
      static_cast<IDropTarget*>(drop_target_)->Release();
      drop_target_ = nullptr;
    }
    DestroyWindow(hwnd_);
    hwnd_ = nullptr;
  }
  if (ole_initialized_) {
    OleUninitialize();
    ole_initialized_ = false;
  }
}

void EdgeDropWindow::Configure(RECT display_rect, int edge) {
  display_rect_ = display_rect;
  edge_ = edge;
  visible_ = false;
  hide_countdown_ = 0;
  if (hwnd_) ShowWindow(hwnd_, SW_HIDE);
}

void EdgeDropWindow::Reset() {
  edge_ = -1;
  visible_ = false;
  hide_countdown_ = 0;
  if (hwnd_) ShowWindow(hwnd_, SW_HIDE);
}

void EdgeDropWindow::EnsureCreated() {
  if (hwnd_) return;
  static bool registered = false;
  const wchar_t* kClassName = L"SshMobileEdgeDropTarget";
  if (!registered) {
    WNDCLASSW wc{};
    wc.lpfnWndProc = &EdgeDropWindow::WndProc;
    wc.hInstance = GetModuleHandleW(nullptr);
    wc.hbrBackground = CreateSolidBrush(RGB(56, 132, 244));
    wc.lpszClassName = kClassName;
    RegisterClassW(&wc);
    registered = true;
  }
  hwnd_ = CreateWindowExW(
      WS_EX_TOPMOST | WS_EX_TOOLWINDOW | WS_EX_NOACTIVATE | WS_EX_LAYERED |
          WS_EX_ACCEPTFILES,
      kClassName, L"", WS_POPUP, 0, 0, 1, 1, nullptr, nullptr,
      GetModuleHandleW(nullptr), this);
  if (hwnd_) {
    DragAcceptFiles(hwnd_, TRUE);
    ChangeWindowMessageFilterEx(hwnd_, WM_DROPFILES, MSGFLT_ALLOW, nullptr);
    ChangeWindowMessageFilterEx(hwnd_, 0x0049 /*WM_COPYGLOBALDATA*/,
                                MSGFLT_ALLOW, nullptr);
    SetLayeredWindowAttributes(hwnd_, 0, 115, LWA_ALPHA);
    if (!ole_initialized_) {
      const HRESULT hr = OleInitialize(nullptr);
      ole_initialized_ = SUCCEEDED(hr);
    }
    if (!drop_target_) {
      auto* target = new EdgeComDropTarget([this](std::vector<std::string> files) {
        const ULONGLONG now = GetTickCount64();
        if (now - last_offer_tick_ < 800) return;
        last_offer_tick_ = now;
        if (hwnd_) ShowWindow(hwnd_, SW_HIDE);
        visible_ = false;
        hide_countdown_ = 0;
        // Cleanly cancel the local Explorer drag loop so the cursor can cross
        // immediately back to macOS without releasing the physical left button.
        INPUT esc[2]{};
        esc[0].type = INPUT_KEYBOARD;
        esc[0].ki.wVk = VK_ESCAPE;
        esc[1].type = INPUT_KEYBOARD;
        esc[1].ki.wVk = VK_ESCAPE;
        esc[1].ki.dwFlags = KEYEVENTF_KEYUP;
        SendInput(2, esc, sizeof(INPUT));
        if (on_drop_) on_drop_(std::move(files));
      });
      if (SUCCEEDED(RegisterDragDrop(hwnd_, target))) {
        drop_target_ = target;
      } else {
        target->Release();
      }
    }
  }
}

RECT EdgeDropWindow::ComputeStripRect() const {
  RECT r = display_rect_;
  switch (edge_) {
    case 0:
      r.right = r.left + kEdgeStripThickness;
      break;
    case 1:
      r.left = r.right - kEdgeStripThickness;
      break;
    case 2:
      r.bottom = r.top + kEdgeStripThickness;
      break;
    case 3:
      r.top = r.bottom - kEdgeStripThickness;
      break;
    default:
      break;
  }
  return r;
}

bool EdgeDropWindow::CursorNearEdge(POINT pt) const {
  const bool in_y = pt.y >= display_rect_.top && pt.y <= display_rect_.bottom;
  const bool in_x = pt.x >= display_rect_.left && pt.x <= display_rect_.right;
  switch (edge_) {
    case 0:
      return in_y && pt.x >= display_rect_.left &&
             pt.x <= display_rect_.left + kEdgeProximityPx;
    case 1:
      return in_y && pt.x <= display_rect_.right &&
             pt.x >= display_rect_.right - kEdgeProximityPx;
    case 2:
      return in_x && pt.y >= display_rect_.top &&
             pt.y <= display_rect_.top + kEdgeProximityPx;
    case 3:
      return in_x && pt.y <= display_rect_.bottom &&
             pt.y >= display_rect_.bottom - kEdgeProximityPx;
    default:
      return false;
  }
}

void EdgeDropWindow::UpdateVisibility(bool active_local_phase) {
  const bool in_cooldown =
      last_offer_tick_ != 0 && (GetTickCount64() - last_offer_tick_ < 1500);
  const bool dragging = (GetAsyncKeyState(VK_LBUTTON) & 0x8000) != 0;
  POINT pt{};
  const bool should_show = active_local_phase && !in_cooldown && edge_ >= 0 &&
                           edge_ <= 3 && dragging && GetCursorPos(&pt) &&
                           CursorNearEdge(pt);
  if (should_show) {
    hide_countdown_ = kHideDelayTicks;
    EnsureCreated();
    if (hwnd_ && !visible_) {
      const RECT strip = ComputeStripRect();
      SetWindowPos(hwnd_, HWND_TOPMOST, strip.left, strip.top,
                   strip.right - strip.left, strip.bottom - strip.top,
                   SWP_NOACTIVATE | SWP_SHOWWINDOW);
      visible_ = true;
    }
  } else if (visible_ && hwnd_) {
    if (!active_local_phase || hide_countdown_ <= 1) {
      ShowWindow(hwnd_, SW_HIDE);
      visible_ = false;
      hide_countdown_ = 0;
    } else {
      --hide_countdown_;
    }
  }
}

void EdgeDropWindow::HandleDrop(HDROP drop) {
  auto files = ExtractDropFiles(drop);
  DragFinish(drop);
  if (hwnd_) ShowWindow(hwnd_, SW_HIDE);
  visible_ = false;
  hide_countdown_ = 0;
  if (!files.empty() && on_drop_) {
    on_drop_(std::move(files));
  }
}

LRESULT CALLBACK EdgeDropWindow::WndProc(HWND hwnd, UINT msg, WPARAM wp,
                                         LPARAM lp) {
  auto* self =
      reinterpret_cast<EdgeDropWindow*>(GetWindowLongPtrW(hwnd, GWLP_USERDATA));
  if (msg == WM_NCCREATE) {
    auto* cs = reinterpret_cast<CREATESTRUCTW*>(lp);
    self = static_cast<EdgeDropWindow*>(cs->lpCreateParams);
    SetWindowLongPtrW(hwnd, GWLP_USERDATA, reinterpret_cast<LONG_PTR>(self));
    return TRUE;
  }
  if (msg == WM_DROPFILES && self) {
    self->HandleDrop(reinterpret_cast<HDROP>(wp));
    return 0;
  }
  return DefWindowProcW(hwnd, msg, wp, lp);
}

}  // namespace input_sharing_clipboard
