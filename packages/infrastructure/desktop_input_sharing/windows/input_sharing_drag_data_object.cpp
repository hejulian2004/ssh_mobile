// OLE virtual files expose names immediately and render content only after release.
#include "input_sharing_drag_data_object.h"

#include <shlobj.h>
#include <shlwapi.h>
#include <wrl/client.h>
#include <cstring>
#include <map>
#include <utility>

namespace input_sharing_drag {
namespace {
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

UINT CfFileGroupDescriptorW() {
  static const UINT fmt = RegisterClipboardFormatW(CFSTR_FILEDESCRIPTORW);
  return fmt;
}

UINT CfFileContents() {
  static const UINT fmt = RegisterClipboardFormatW(CFSTR_FILECONTENTS);
  return fmt;
}


/// Shell helpers can mutate their private formats. Always return an independent copy.
HGLOBAL Duplicate(HGLOBAL source, CLIPFORMAT format) {
  return static_cast<HGLOBAL>(OleDuplicateData(source, format, 0));
}

/// Snapshot a private Shell stream without sharing its seek cursor or taking
/// ownership of the caller's buffer. Never used to render promised file data.
HRESULT Snapshot(IStream* source, IStream** result) {
  STATSTG info{};
  ULARGE_INTEGER position{};
  if (FAILED(source->Stat(&info, STATFLAG_NONAME)) ||
      FAILED(source->Seek({}, STREAM_SEEK_CUR, &position)) ||
      FAILED(source->Seek({}, STREAM_SEEK_SET, nullptr))) return STG_E_READFAULT;
  Microsoft::WRL::ComPtr<IStream> copy;
  HRESULT hr = CreateStreamOnHGlobal(nullptr, TRUE, &copy);
  ULARGE_INTEGER written{};
  if (SUCCEEDED(hr)) hr = source->CopyTo(copy.Get(), info.cbSize, nullptr, &written);
  LARGE_INTEGER saved{};
  saved.QuadPart = static_cast<LONGLONG>(position.QuadPart);
  source->Seek(saved, STREAM_SEEK_SET, nullptr);
  if (FAILED(hr) || written.QuadPart != info.cbSize.QuadPart ||
      FAILED(copy->Seek({}, STREAM_SEEK_SET, nullptr))) return STG_E_READFAULT;
  *result = copy.Detach();
  return S_OK;
}

/// Minimal COM `IDropSource` that drops on mouse-up and cancels on Escape.
class PromiseDropSource final : public IDropSource {
 public:
  explicit PromiseDropSource(std::shared_ptr<DragState> state) : state_(std::move(state)) {}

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

  /// Signed inward pixel distance from the configured shared monitor edge,
  /// or a large value when [pt] lies outside the edge's orthogonal span.
  static int DistanceFromEdge(POINT pt, const RECT& r, int edge) {
    constexpr int kOutside = 10000;
    switch (edge) {
      case 0:
        return (pt.y >= r.top && pt.y <= r.bottom) ? (pt.x - r.left) : kOutside;
      case 1:
        return (pt.y >= r.top && pt.y <= r.bottom) ? ((r.right - 1) - pt.x) : kOutside;
      case 2:
        return (pt.x >= r.left && pt.x <= r.right) ? (pt.y - r.top) : kOutside;
      case 3:
        return (pt.x >= r.left && pt.x <= r.right) ? ((r.bottom - 1) - pt.y) : kOutside;
      default:
        return kOutside;
    }
  }

  HRESULT STDMETHODCALLTYPE QueryContinueDrag(BOOL escape_pressed,
                                              DWORD key_state) override {
    if (escape_pressed || state_->cancel) {
      state_->cancel = true;
      return DRAGDROP_S_CANCEL;
    }
    if (key_state & MK_LBUTTON) {
      if (state_->edge >= 0 && state_->edge <= 3) {
        POINT pt{};
        if (GetCursorPos(&pt)) {
          const int dist = DistanceFromEdge(pt, state_->edge_rect, state_->edge);
          // Require moving at least 24px inward before arming return-to-edge
          // so entry jitter at the border does not immediately cancel the drag.
          if (dist >= 24) {
            state_->return_armed = true;
          } else if (state_->return_armed && dist <= 2) {
            state_->cancel = true;
            state_->returned_to_edge = true;
            return DRAGDROP_S_CANCEL;
          }
        }
      }
      return S_OK;
    }
    state_->dropped = true;
    return DRAGDROP_S_DROP;
  }

  HRESULT STDMETHODCALLTYPE GiveFeedback(DWORD) override {
    return DRAGDROP_S_USEDEFAULTCURSORS;
  }

 private:
  LONG refs_ = 1;
  std::shared_ptr<DragState> state_;
};

/// COM `IDataObject` serving `CFSTR_FILEDESCRIPTORW` immediately and fetching
/// `CFSTR_FILECONTENTS` streams lazily only when Explorer drops the files.
class PromiseDataObject final : public IDataObject {
 public:
  /// Bind immutable descriptors and a drop-gated content callback.
  PromiseDataObject(std::string id, std::vector<DragPromiseFile> files,
                    std::shared_ptr<DragState> state, SyncFetchFn fetch)
      : state_(std::move(state)), offer_id_(std::move(id)), files_(std::move(files)),
        fetch_fn_(std::move(fetch)) {}

  ~PromiseDataObject() {
    for (auto& entry : formats_) ReleaseStgMedium(&entry.second);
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
    if ((fmt->tymed & TYMED_HGLOBAL) && fmt->cfFormat == PreferredEffect()) return S_OK;
    const auto it = formats_.find({fmt->cfFormat, fmt->lindex});
    if (it != formats_.end() && (it->second.tymed & fmt->tymed)) return S_OK;
    return DV_E_FORMATETC;
  }

  HRESULT STDMETHODCALLTYPE GetData(FORMATETC* fmt, STGMEDIUM* stg) override {
    if (!fmt || !stg) return E_POINTER;
    std::memset(stg, 0, sizeof(STGMEDIUM));
    if (FAILED(QueryGetData(fmt))) return DV_E_FORMATETC;
    if (fmt->cfFormat == PreferredEffect()) {
      HGLOBAL effect = GlobalAlloc(GMEM_MOVEABLE, sizeof(DWORD));
      auto* value = static_cast<DWORD*>(GlobalLock(effect));
      if (!value) { GlobalFree(effect); return E_OUTOFMEMORY; }
      *value = DROPEFFECT_COPY;
      GlobalUnlock(effect);
      stg->tymed = TYMED_HGLOBAL;
      stg->hGlobal = effect;
      return S_OK;
    }
    const auto found = formats_.find({fmt->cfFormat, fmt->lindex});
    if (found != formats_.end()) {
      if (found->second.tymed == TYMED_ISTREAM) {
        HRESULT hr = found->second.pstm->Clone(&stg->pstm);
        if (FAILED(hr)) return hr;
        stg->tymed = TYMED_ISTREAM;
        return S_OK;
      }
      stg->hGlobal = Duplicate(found->second.hGlobal, fmt->cfFormat);
      if (!stg->hGlobal) return E_OUTOFMEMORY;
      stg->tymed = TYMED_HGLOBAL;
      return S_OK;
    }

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
      } else { GlobalFree(mem); return E_OUTOFMEMORY; }
      stg->tymed = TYMED_HGLOBAL;
      stg->hGlobal = mem;
      return S_OK;
    }

    if (fmt->cfFormat == CfFileContents() && (fmt->tymed & TYMED_ISTREAM) &&
        fmt->lindex >= 0 &&
        static_cast<size_t>(fmt->lindex) < files_.size()) {
      // A hover preview may request FILECONTENTS before QueryContinueDrag.
      if (state_->cancel || !state_->dropped) return E_ABORT;
      const auto& file = files_[static_cast<size_t>(fmt->lindex)];
      wchar_t temp_dir[MAX_PATH]{};
      wchar_t temp_file[MAX_PATH]{};
      if (!GetTempPathW(MAX_PATH, temp_dir) ||
          !GetTempFileNameW(temp_dir, L"shm", 0, temp_file)) {
        return E_FAIL;
      }
      std::wstring temp_path(temp_file);
      if (!fetch_fn_(offer_id_, file.index, WideToUtf8(temp_path)) || state_->cancel) {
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
  /// Own a copy even if the supplied release owner is a different COM object.
  HRESULT STDMETHODCALLTYPE SetData(FORMATETC* fmt, STGMEDIUM* stg, BOOL release) override {
    if (!fmt || !stg) return E_POINTER;
    if (fmt->dwAspect != DVASPECT_CONTENT || fmt->ptd ||
        fmt->cfFormat == CfFileContents() || fmt->cfFormat == CfFileGroupDescriptorW() ||
        fmt->cfFormat == PreferredEffect()) return DV_E_FORMATETC;
    STGMEDIUM copy{};
    copy.tymed = stg->tymed;
    if (stg->tymed == TYMED_HGLOBAL && stg->hGlobal) {
      copy.hGlobal = Duplicate(stg->hGlobal, fmt->cfFormat);
      if (!copy.hGlobal) return E_OUTOFMEMORY;
    } else if (stg->tymed == TYMED_ISTREAM && stg->pstm) {
      const HRESULT hr = Snapshot(stg->pstm, &copy.pstm);
      if (FAILED(hr)) return hr;
    } else {
      return DV_E_TYMED;
    }
    auto& slot = formats_[{fmt->cfFormat, fmt->lindex}];
    if (slot.tymed) ReleaseStgMedium(&slot);
    slot = copy;
    if (release) ReleaseStgMedium(stg);
    return S_OK;
  }

  /// Include helper-generated formats in the marshalled drag advertisement.
  HRESULT STDMETHODCALLTYPE EnumFormatEtc(DWORD dir, IEnumFORMATETC** result) override {
    if (!result) return E_POINTER;
    if (dir != DATADIR_GET) return E_NOTIMPL;
    std::vector<FORMATETC> formats{
        {static_cast<CLIPFORMAT>(CfFileGroupDescriptorW()), nullptr, DVASPECT_CONTENT, -1, TYMED_HGLOBAL},
        {static_cast<CLIPFORMAT>(CfFileContents()), nullptr, DVASPECT_CONTENT, -1, TYMED_ISTREAM},
        {PreferredEffect(), nullptr, DVASPECT_CONTENT, -1, TYMED_HGLOBAL}};
    for (const auto& entry : formats_) {
      formats.push_back({entry.first.first, nullptr, DVASPECT_CONTENT, entry.first.second, entry.second.tymed});
    }
    return SHCreateStdEnumFmtEtc(static_cast<UINT>(formats.size()), formats.data(), result);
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
  std::shared_ptr<DragState> state_;
  std::string offer_id_;
  std::vector<DragPromiseFile> files_;
  SyncFetchFn fetch_fn_;
  std::vector<std::wstring> temp_files_;
  std::map<std::pair<CLIPFORMAT, LONG>, STGMEDIUM> formats_;

  /// Keep the source intact even when the destination supports moving.
  static CLIPFORMAT PreferredEffect() {
    static const auto format = static_cast<CLIPFORMAT>(RegisterClipboardFormatW(CFSTR_PREFERREDDROPEFFECT));
    return format;
  }
};

}  // namespace

/// Give OLE one reference to the lifetime-bound promise object.
IDataObject* CreatePromiseData(std::string id, std::vector<DragPromiseFile> files,
                               std::shared_ptr<DragState> state, SyncFetchFn fetch) {
  return new PromiseDataObject(std::move(id), std::move(files), std::move(state), std::move(fetch));
}

/// Give OLE one reference to the cancellation-aware source.
IDropSource* CreatePromiseSource(std::shared_ptr<DragState> state) {
  return new PromiseDropSource(std::move(state));
}
}  // namespace input_sharing_drag
