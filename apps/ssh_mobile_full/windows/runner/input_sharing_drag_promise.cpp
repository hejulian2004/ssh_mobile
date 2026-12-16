// Native Windows floating drag-promise card and lazy OLE DoDragDrop
// (CFSTR_FILEDESCRIPTORW + CFSTR_FILECONTENTS) for Mac-to-Windows file drops.

#include "input_sharing_drag_promise.h"

#include <ole2.h>
#include <shlobj.h>
#include <shlwapi.h>

#include <algorithm>
#include <atomic>
#include <cstdio>
#include <cstring>
#include <memory>

namespace input_sharing_drag {

namespace {
constexpr int kCardWidth = 304;
constexpr int kCardHeight = 78;
constexpr int kCloseSize = 24;
constexpr UINT_PTR kDismissTimerId = 0x534d44;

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

std::wstring FormatBytes(int64_t bytes) {
  wchar_t buf[64]{};
  if (bytes < 1024) {
    swprintf_s(buf, L"%lld B", static_cast<long long>(bytes));
  } else if (bytes < 1024 * 1024) {
    swprintf_s(buf, L"%.1f KB", static_cast<double>(bytes) / 1024.0);
  } else {
    swprintf_s(buf, L"%.1f MB",
               static_cast<double>(bytes) / (1024.0 * 1024.0));
  }
  return buf;
}

UINT CfFileGroupDescriptorW() {
  static const UINT fmt = RegisterClipboardFormatW(CFSTR_FILEDESCRIPTORW);
  return fmt;
}

UINT CfFileContents() {
  static const UINT fmt = RegisterClipboardFormatW(CFSTR_FILECONTENTS);
  return fmt;
}

/// Minimal COM `IEnumFORMATETC` enumerating virtual file descriptor + contents.
class PromiseEnumFormatEtc final : public IEnumFORMATETC {
 public:
  explicit PromiseEnumFormatEtc(ULONG index = 0) : index_(index) {
    formats_[0] = {static_cast<CLIPFORMAT>(CfFileGroupDescriptorW()), nullptr,
                   DVASPECT_CONTENT, -1, TYMED_HGLOBAL};
    formats_[1] = {static_cast<CLIPFORMAT>(CfFileContents()), nullptr,
                   DVASPECT_CONTENT, -1, TYMED_ISTREAM};
  }

  HRESULT STDMETHODCALLTYPE QueryInterface(REFIID riid, void** ppv) override {
    if (!ppv) return E_POINTER;
    if (riid == IID_IUnknown || riid == IID_IEnumFORMATETC) {
      *ppv = static_cast<IEnumFORMATETC*>(this);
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
    const ULONG c = static_cast<ULONG>(InterlockedDecrement(&refs_));
    if (c == 0) delete this;
    return c;
  }

  HRESULT STDMETHODCALLTYPE Next(ULONG celt, FORMATETC* rgelt,
                                 ULONG* fetched) override {
    if (!rgelt) return E_POINTER;
    ULONG count = 0;
    while (count < celt && index_ < 2) {
      rgelt[count++] = formats_[index_++];
    }
    if (fetched) *fetched = count;
    return count == celt ? S_OK : S_FALSE;
  }

  HRESULT STDMETHODCALLTYPE Skip(ULONG celt) override {
    index_ = std::min<ULONG>(2, index_ + celt);
    return index_ < 2 ? S_OK : S_FALSE;
  }

  HRESULT STDMETHODCALLTYPE Reset() override {
    index_ = 0;
    return S_OK;
  }

  HRESULT STDMETHODCALLTYPE Clone(IEnumFORMATETC** ppenum) override {
    if (!ppenum) return E_POINTER;
    *ppenum = new PromiseEnumFormatEtc(index_);
    return S_OK;
  }

 private:
  LONG refs_ = 1;
  ULONG index_ = 0;
  FORMATETC formats_[2]{};
};

/// Minimal COM `IDropSource` that drops on mouse-up and cancels on Escape.
class PromiseDropSource final : public IDropSource {
 public:
  HRESULT STDMETHODCALLTYPE QueryInterface(REFIID riid, void** ppv) override {
    if (!ppv) return E_POINTER;
    if (riid == IID_IUnknown || riid == IID_IDropSource) {
      *ppv = static_cast<IDropSource*>(this);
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
    const ULONG c = static_cast<ULONG>(InterlockedDecrement(&refs_));
    if (c == 0) delete this;
    return c;
  }

  HRESULT STDMETHODCALLTYPE QueryContinueDrag(BOOL escape_pressed,
                                              DWORD key_state) override {
    if (escape_pressed) return DRAGDROP_S_CANCEL;
    if ((key_state & MK_LBUTTON) == 0) return DRAGDROP_S_DROP;
    return S_OK;
  }

  HRESULT STDMETHODCALLTYPE GiveFeedback(DWORD) override {
    return DRAGDROP_S_USEDEFAULTCURSORS;
  }

 private:
  LONG refs_ = 1;
};

/// COM `IDataObject` serving `CFSTR_FILEDESCRIPTORW` immediately and fetching
/// `CFSTR_FILECONTENTS` streams lazily only when Explorer drops the files.
class PromiseDataObject final : public IDataObject {
 public:
  using SyncFetchFn =
      std::function<bool(const std::string&, int, const std::string&)>;

  PromiseDataObject(std::string offer_id, std::vector<DragPromiseFile> files,
                    SyncFetchFn fetch_fn)
      : offer_id_(std::move(offer_id)),
        files_(std::move(files)),
        fetch_fn_(std::move(fetch_fn)) {}

  ~PromiseDataObject() {
    for (const auto& path : temp_files_) {
      DeleteFileW(path.c_str());
    }
  }

  HRESULT STDMETHODCALLTYPE QueryInterface(REFIID riid, void** ppv) override {
    if (!ppv) return E_POINTER;
    if (riid == IID_IUnknown || riid == IID_IDataObject) {
      *ppv = static_cast<IDataObject*>(this);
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
    const ULONG c = static_cast<ULONG>(InterlockedDecrement(&refs_));
    if (c == 0) delete this;
    return c;
  }

  HRESULT STDMETHODCALLTYPE QueryGetData(FORMATETC* fmt) override {
    if (!fmt || fmt->dwAspect != DVASPECT_CONTENT) return DV_E_FORMATETC;
    if (fmt->cfFormat == CfFileGroupDescriptorW() &&
        (fmt->tymed & TYMED_HGLOBAL)) {
      return S_OK;
    }
    if (fmt->cfFormat == CfFileContents() && (fmt->tymed & TYMED_ISTREAM) &&
        fmt->lindex >= 0 &&
        static_cast<size_t>(fmt->lindex) < files_.size()) {
      return S_OK;
    }
    return DV_E_FORMATETC;
  }

  HRESULT STDMETHODCALLTYPE GetData(FORMATETC* fmt, STGMEDIUM* stg) override {
    if (!fmt || !stg) return E_POINTER;
    std::memset(stg, 0, sizeof(STGMEDIUM));

    if (fmt->cfFormat == CfFileGroupDescriptorW() &&
        (fmt->tymed & TYMED_HGLOBAL)) {
      const size_t total_bytes =
          sizeof(UINT) + files_.size() * sizeof(FILEDESCRIPTORW);
      HGLOBAL mem = GlobalAlloc(GMEM_MOVEABLE | GMEM_ZEROINIT, total_bytes);
      if (!mem) return E_OUTOFMEMORY;
      if (auto* group = static_cast<FILEGROUPDESCRIPTORW*>(GlobalLock(mem))) {
        group->cItems = static_cast<UINT>(files_.size());
        for (size_t i = 0; i < files_.size(); ++i) {
          auto& fd = group->fgd[i];
          fd.dwFlags = FD_FILESIZE | FD_PROGRESSUI;
          fd.nFileSizeLow = static_cast<DWORD>(files_[i].size & 0xFFFFFFFF);
          fd.nFileSizeHigh =
              static_cast<DWORD>((files_[i].size >> 32) & 0xFFFFFFFF);
          const auto wide_name = Utf8ToWide(files_[i].name);
          wcsncpy_s(fd.cFileName, wide_name.c_str(), _TRUNCATE);
        }
        GlobalUnlock(mem);
      }
      stg->tymed = TYMED_HGLOBAL;
      stg->hGlobal = mem;
      return S_OK;
    }

    if (fmt->cfFormat == CfFileContents() && (fmt->tymed & TYMED_ISTREAM) &&
        fmt->lindex >= 0 &&
        static_cast<size_t>(fmt->lindex) < files_.size()) {
      const auto& file = files_[static_cast<size_t>(fmt->lindex)];
      wchar_t temp_dir[MAX_PATH]{};
      wchar_t temp_file[MAX_PATH]{};
      if (!GetTempPathW(MAX_PATH, temp_dir) ||
          !GetTempFileNameW(temp_dir, L"shm", 0, temp_file)) {
        return E_FAIL;
      }
      std::wstring temp_path(temp_file);
      if (!fetch_fn_(offer_id_, file.index, WideToUtf8(temp_path))) {
        DeleteFileW(temp_path.c_str());
        return E_FAIL;
      }
      temp_files_.push_back(temp_path);
      IStream* stream = nullptr;
      const HRESULT hr = SHCreateStreamOnFileEx(
          temp_path.c_str(), STGM_READ | STGM_SHARE_DENY_WRITE,
          FILE_ATTRIBUTE_NORMAL, FALSE, nullptr, &stream);
      if (FAILED(hr) || !stream) return E_FAIL;
      stg->tymed = TYMED_ISTREAM;
      stg->pstm = stream;
      return S_OK;
    }

    return DV_E_FORMATETC;
  }

  HRESULT STDMETHODCALLTYPE GetDataHere(FORMATETC*, STGMEDIUM*) override {
    return E_NOTIMPL;
  }
  HRESULT STDMETHODCALLTYPE GetCanonicalFormatEtc(FORMATETC*,
                                                  FORMATETC* out) override {
    if (out) out->ptd = nullptr;
    return DATA_S_SAMEFORMATETC;
  }
  HRESULT STDMETHODCALLTYPE SetData(FORMATETC*, STGMEDIUM*, BOOL) override {
    return E_NOTIMPL;
  }
  HRESULT STDMETHODCALLTYPE EnumFormatEtc(DWORD dir,
                                          IEnumFORMATETC** ppenum) override {
    if (!ppenum) return E_POINTER;
    if (dir != DATADIR_GET) return E_NOTIMPL;
    *ppenum = new PromiseEnumFormatEtc();
    return S_OK;
  }
  HRESULT STDMETHODCALLTYPE DAdvise(FORMATETC*, DWORD, IAdviseSink*,
                                    DWORD*) override {
    return OLE_E_ADVISENOTSUPPORTED;
  }
  HRESULT STDMETHODCALLTYPE DUnadvise(DWORD) override {
    return OLE_E_ADVISENOTSUPPORTED;
  }
  HRESULT STDMETHODCALLTYPE EnumDAdvise(IEnumSTATDATA**) override {
    return OLE_E_ADVISENOTSUPPORTED;
  }

 private:
  LONG refs_ = 1;
  std::string offer_id_;
  std::vector<DragPromiseFile> files_;
  SyncFetchFn fetch_fn_;
  std::vector<std::wstring> temp_files_;
};

}  // namespace

WindowsDragPromiseHost::WindowsDragPromiseHost(bool chinese,
                                               FulfillHandler on_fulfill)
    : chinese_(chinese), on_fulfill_(std::move(on_fulfill)) {}

WindowsDragPromiseHost::~WindowsDragPromiseHost() {
  Dismiss();
  if (hwnd_) {
    DestroyWindow(hwnd_);
    hwnd_ = nullptr;
  }
  if (ole_initialized_) {
    OleUninitialize();
    ole_initialized_ = false;
  }
}

void WindowsDragPromiseHost::Configure(RECT display_rect, int edge) {
  display_rect_ = display_rect;
  edge_ = edge;
}

void WindowsDragPromiseHost::EnsureCreated() {
  if (hwnd_) return;
  if (!ole_initialized_) {
    ole_initialized_ = SUCCEEDED(OleInitialize(nullptr));
  }
  static bool registered = false;
  const wchar_t* kClassName = L"SshMobileDragPromiseCard";
  if (!registered) {
    WNDCLASSW wc{};
    wc.lpfnWndProc = &WindowsDragPromiseHost::WndProc;
    wc.hInstance = GetModuleHandleW(nullptr);
    wc.hCursor = LoadCursorW(nullptr, IDC_HAND);
    wc.lpszClassName = kClassName;
    RegisterClassW(&wc);
    registered = true;
  }
  hwnd_ = CreateWindowExW(
      WS_EX_TOPMOST | WS_EX_TOOLWINDOW | WS_EX_NOACTIVATE, kClassName, L"",
      WS_POPUP, 0, 0, kCardWidth, kCardHeight, nullptr, nullptr,
      GetModuleHandleW(nullptr), this);
  if (hwnd_) {
    HRGN rgn = CreateRoundRectRgn(0, 0, kCardWidth + 1, kCardHeight + 1, 18, 18);
    SetWindowRgn(hwnd_, rgn, TRUE);
  }
}

RECT WindowsDragPromiseHost::ComputeCardRect() const {
  POINT pt{};
  GetCursorPos(&pt);
  RECT area = display_rect_;
  if (area.right <= area.left || area.bottom <= area.top) {
    SystemParametersInfoW(SPI_GETWORKAREA, 0, &area, 0);
  }
  const int margin = 20;
  int x = pt.x - kCardWidth / 2;
  int y = pt.y - kCardHeight / 2;
  switch (edge_) {
    case 0:
      x = area.left + margin;
      break;
    case 1:
      x = area.right - kCardWidth - margin;
      break;
    case 2:
      y = area.top + margin;
      break;
    case 3:
      y = area.bottom - kCardHeight - margin;
      break;
    default:
      break;
  }
  x = std::clamp<int>(x, area.left + margin, area.right - kCardWidth - margin);
  y = std::clamp<int>(y, area.top + margin, area.bottom - kCardHeight - margin);
  return {x, y, x + kCardWidth, y + kCardHeight};
}

void WindowsDragPromiseHost::Present(const std::string& offer_id,
                                     std::vector<DragPromiseFile> files) {
  if (files.empty()) return;
  offer_id_ = offer_id;
  files_ = std::move(files);
  mouse_down_ = false;
  dragging_ = false;
  EnsureCreated();
  if (!hwnd_) return;
  const RECT r = ComputeCardRect();
  SetWindowPos(hwnd_, HWND_TOPMOST, r.left, r.top, kCardWidth, kCardHeight,
               SWP_NOACTIVATE | SWP_SHOWWINDOW);
  InvalidateRect(hwnd_, nullptr, TRUE);
  SetTimer(hwnd_, kDismissTimerId, 45000, nullptr);
}

void WindowsDragPromiseHost::Dismiss() {
  mouse_down_ = false;
  dragging_ = false;
  if (hwnd_) {
    KillTimer(hwnd_, kDismissTimerId);
    ShowWindow(hwnd_, SW_HIDE);
  }
}

void WindowsDragPromiseHost::Paint(HDC hdc) {
  RECT rc{0, 0, kCardWidth, kCardHeight};
  HBRUSH bg = CreateSolidBrush(RGB(246, 248, 252));
  FillRect(hdc, &rc, bg);
  DeleteObject(bg);

  HPEN border = CreatePen(PS_SOLID, 1, RGB(196, 206, 224));
  HGDIOBJ old_pen = SelectObject(hdc, border);
  HGDIOBJ old_brush = SelectObject(hdc, GetStockObject(NULL_BRUSH));
  RoundRect(hdc, 0, 0, kCardWidth - 1, kCardHeight - 1, 18, 18);
  SelectObject(hdc, old_brush);
  SelectObject(hdc, old_pen);
  DeleteObject(border);

  HICON icon = LoadIconW(nullptr, IDI_APPLICATION);
  DrawIconEx(hdc, 14, 21, icon, 36, 36, 0, nullptr, DI_NORMAL);

  SetBkMode(hdc, TRANSPARENT);
  HFONT title_font = CreateFontW(18, 0, 0, 0, FW_SEMIBOLD, FALSE, FALSE, FALSE,
                                 DEFAULT_CHARSET, 0, 0, CLEARTYPE_QUALITY, 0,
                                 L"Segoe UI");
  HFONT sub_font = CreateFontW(14, 0, 0, 0, FW_NORMAL, FALSE, FALSE, FALSE,
                               DEFAULT_CHARSET, 0, 0, CLEARTYPE_QUALITY, 0,
                               L"Segoe UI");

  std::wstring title;
  int64_t total = 0;
  for (const auto& f : files_) total += f.size;
  if (!files_.empty()) {
    title = Utf8ToWide(files_[0].name);
    if (files_.size() > 1) {
      title += chinese_
                   ? (L" 等 " + std::to_wstring(files_.size()) + L" 个文件")
                   : (L" +" + std::to_wstring(files_.size() - 1) + L" more");
    }
  }
  const std::wstring sub =
      FormatBytes(total) +
      (chinese_ ? L" · 按住拖到桌面或文件夹" : L" · Drag to Desktop or Folder");

  HGDIOBJ old_font = SelectObject(hdc, title_font);
  SetTextColor(hdc, RGB(24, 28, 36));
  RECT title_rc{60, 16, kCardWidth - 32, 38};
  DrawTextW(hdc, title.c_str(), -1, &title_rc,
            DT_LEFT | DT_VCENTER | DT_SINGLELINE | DT_END_ELLIPSIS);

  SelectObject(hdc, sub_font);
  SetTextColor(hdc, RGB(96, 106, 122));
  RECT sub_rc{60, 42, kCardWidth - 16, 62};
  DrawTextW(hdc, sub.c_str(), -1, &sub_rc,
            DT_LEFT | DT_VCENTER | DT_SINGLELINE | DT_END_ELLIPSIS);

  RECT close_rc{kCardWidth - kCloseSize - 4, 4, kCardWidth - 4, 4 + kCloseSize};
  DrawTextW(hdc, L"×", -1, &close_rc, DT_CENTER | DT_VCENTER | DT_SINGLELINE);

  SelectObject(hdc, old_font);
  DeleteObject(title_font);
  DeleteObject(sub_font);
}

bool WindowsDragPromiseHost::FetchPromisedFileSync(
    const std::string& offer_id, int file_index,
    const std::string& temp_path) {
  if (!on_fulfill_) return false;
  auto done = std::make_shared<std::atomic<bool>>(false);
  auto success = std::make_shared<std::atomic<bool>>(false);
  on_fulfill_(offer_id, file_index, temp_path, [done, success](bool ok) {
    success->store(ok);
    done->store(true);
    PostThreadMessageW(GetCurrentThreadId(), WM_NULL, 0, 0);
  });
  const ULONGLONG start = GetTickCount64();
  while (!done->load() && (GetTickCount64() - start < 60000)) {
    MsgWaitForMultipleObjects(0, nullptr, FALSE, 20, QS_ALLINPUT);
    MSG msg{};
    while (PeekMessageW(&msg, nullptr, 0, 0, PM_REMOVE)) {
      TranslateMessage(&msg);
      DispatchMessageW(&msg);
    }
  }
  return done->load() && success->load();
}

void WindowsDragPromiseHost::BeginOleDrag() {
  if (dragging_ || files_.empty()) return;
  dragging_ = true;
  if (hwnd_) {
    KillTimer(hwnd_, kDismissTimerId);
    ShowWindow(hwnd_, SW_HIDE);
  }
  auto* data_obj = new PromiseDataObject(
      offer_id_, files_,
      [this](const std::string& oid, int idx, const std::string& temp_path) {
        return FetchPromisedFileSync(oid, idx, temp_path);
      });
  auto* source = new PromiseDropSource();
  DWORD effect = DROPEFFECT_NONE;
  DoDragDrop(data_obj, source, DROPEFFECT_COPY, &effect);
  source->Release();
  data_obj->Release();
  dragging_ = false;
}

LRESULT CALLBACK WindowsDragPromiseHost::WndProc(HWND hwnd, UINT msg,
                                                 WPARAM wp, LPARAM lp) {
  auto* self = reinterpret_cast<WindowsDragPromiseHost*>(
      GetWindowLongPtrW(hwnd, GWLP_USERDATA));
  if (msg == WM_NCCREATE) {
    auto* cs = reinterpret_cast<CREATESTRUCTW*>(lp);
    self = static_cast<WindowsDragPromiseHost*>(cs->lpCreateParams);
    SetWindowLongPtrW(hwnd, GWLP_USERDATA, reinterpret_cast<LONG_PTR>(self));
    return TRUE;
  }
  if (!self) return DefWindowProcW(hwnd, msg, wp, lp);
  switch (msg) {
    case WM_PAINT: {
      PAINTSTRUCT ps{};
      HDC hdc = BeginPaint(hwnd, &ps);
      self->Paint(hdc);
      EndPaint(hwnd, &ps);
      return 0;
    }
    case WM_TIMER:
      if (wp == kDismissTimerId) self->Dismiss();
      return 0;
    case WM_LBUTTONDOWN: {
      const int x = static_cast<int>(static_cast<short>(LOWORD(lp)));
      const int y = static_cast<int>(static_cast<short>(HIWORD(lp)));
      if (x >= kCardWidth - kCloseSize - 6 && y <= kCloseSize + 6) {
        self->Dismiss();
        return 0;
      }
      self->mouse_down_ = true;
      self->down_pt_ = {x, y};
      SetCapture(hwnd);
      return 0;
    }
    case WM_MOUSEMOVE: {
      if (self->mouse_down_ && !self->dragging_) {
        const int x = static_cast<int>(static_cast<short>(LOWORD(lp)));
        const int y = static_cast<int>(static_cast<short>(HIWORD(lp)));
        if (abs(x - self->down_pt_.x) >= 4 || abs(y - self->down_pt_.y) >= 4) {
          self->mouse_down_ = false;
          ReleaseCapture();
          self->BeginOleDrag();
        }
      }
      return 0;
    }
    case WM_LBUTTONUP:
      if (self->mouse_down_) {
        self->mouse_down_ = false;
        ReleaseCapture();
      }
      return 0;
    default:
      return DefWindowProcW(hwnd, msg, wp, lp);
  }
}

}  // namespace input_sharing_drag
