// Verify native OLE metadata, delayed rendering and cancellation without real user input.
#include "../../windows/runner/input_sharing_drag_data_object.h"
#include "../../windows/runner/input_sharing_drag_image.h"

#include <shlobj.h>
#include <wrl/client.h>
#include <cassert>
#include <cstdio>
#include <cstring>

using namespace input_sharing_drag;
using Microsoft::WRL::ComPtr;

namespace {
/// Request one registered OLE clipboard format.
FORMATETC Format(const wchar_t* name, LONG index = -1, DWORD medium = TYMED_HGLOBAL) {
  return {static_cast<CLIPFORMAT>(RegisterClipboardFormatW(name)), nullptr,
          DVASPECT_CONTENT, index, medium};
}

/// The drag helper must be able to store private formats with both ownership modes.
void CheckShellFormats(IDataObject* data) {
  auto fmt = Format(L"SSH Mobile test");
  for (BOOL transfer : {FALSE, TRUE}) {
    STGMEDIUM in{};
    in.tymed = TYMED_HGLOBAL;
    in.hGlobal = GlobalAlloc(GMEM_MOVEABLE, sizeof(DWORD));
    *static_cast<DWORD*>(GlobalLock(in.hGlobal)) = 31 + transfer;
    GlobalUnlock(in.hGlobal);
    assert(data->SetData(&fmt, &in, transfer) == S_OK);
    if (!transfer) ReleaseStgMedium(&in);
    assert(data->QueryGetData(&fmt) == S_OK);
    STGMEDIUM copy{};
    assert(data->GetData(&fmt, &copy) == S_OK);
    assert(*static_cast<DWORD*>(GlobalLock(copy.hGlobal)) == 31u + transfer);
    GlobalUnlock(copy.hGlobal);
    ReleaseStgMedium(&copy);
  }
  auto effect = Format(CFSTR_PREFERREDDROPEFFECT);
  STGMEDIUM out{};
  assert(data->GetData(&effect, &out) == S_OK);
  assert(*static_cast<DWORD*>(GlobalLock(out.hGlobal)) == DROPEFFECT_COPY);
  GlobalUnlock(out.hGlobal);
  ReleaseStgMedium(&out);
  ComPtr<IEnumFORMATETC> formats;
  assert(data->EnumFormatEtc(DATADIR_GET, &formats) == S_OK);
  FORMATETC current{};
  bool found = false;
  while (formats->Next(1, &current, nullptr) == S_OK) {
    if (current.cfFormat == fmt.cfFormat) found = true;
  }
  assert(found);
  // Standard COM identity, rejected mutations, and unsupported advisory operations.
  ComPtr<IDataObject> identity;
  assert(SUCCEEDED(data->QueryInterface(IID_PPV_ARGS(&identity))) && identity.Get() == data);
  ComPtr<IDropSource> invalid;
  assert(data->QueryInterface(IID_PPV_ARGS(&invalid)) == E_NOINTERFACE && !invalid);
  assert(data->SetData(&effect, &out, FALSE) == DV_E_FORMATETC);
  assert(data->GetDataHere(&fmt, &out) == E_NOTIMPL);
  assert(data->GetCanonicalFormatEtc(&fmt, &current) == DATA_S_SAMEFORMATETC);
  assert(data->DAdvise(&fmt, 0, nullptr, nullptr) == OLE_E_ADVISENOTSUPPORTED);
  assert(data->DUnadvise(1) == OLE_E_ADVISENOTSUPPORTED);
  assert(data->EnumDAdvise(nullptr) == OLE_E_ADVISENOTSUPPORTED);
  auto missing = Format(CFSTR_FILECONTENTS, 40, TYMED_ISTREAM);
  assert(data->QueryGetData(&missing) == DV_E_FORMATETC);
  // The Shell can supply an IStream instead of an HGLOBAL for a private format.
  auto stream = Format(L"SSH Mobile stream", -1, TYMED_ISTREAM);
  STGMEDIUM in{};
  in.tymed = TYMED_ISTREAM;
  assert(CreateStreamOnHGlobal(nullptr, TRUE, &in.pstm) == S_OK);
  const DWORD payload = 789;
  assert(in.pstm->Write(&payload, sizeof(payload), nullptr) == S_OK);
  assert(data->SetData(&stream, &in, TRUE) == S_OK);
  for (int i = 0; i < 2; ++i) {
    assert(data->GetData(&stream, &out) == S_OK && out.tymed == TYMED_ISTREAM);
    DWORD read = 0;
    assert(out.pstm->Read(&read, sizeof(read), nullptr) == S_OK && read == payload);
    ReleaseStgMedium(&out);
  }
}
}  // namespace

/// An Explorer preview must never trigger a network transfer or mutate the source.
int main() {
  assert(SUCCEEDED(OleInitialize(nullptr)));
  const std::vector<DragPromiseFile> files{{0,"a.pdf",7},{3,"b.txt",1},{4,"c.png",8}};
  auto state = std::make_shared<DragState>();
  int fetches = 0;
  ComPtr<IDataObject> data;
  data.Attach(CreatePromiseData("offer", files, state,
      [&](const std::string& id, int index, const std::string& path) {
        assert(id == "offer" && index == 3 && !path.empty());
        ++fetches;
        return true;
      }));
  CheckShellFormats(data.Get());
  auto descriptor = Format(CFSTR_FILEDESCRIPTORW);
  STGMEDIUM out{};
  assert(data->GetData(&descriptor, &out) == S_OK);
  auto* group = static_cast<FILEGROUPDESCRIPTORW*>(GlobalLock(out.hGlobal));
  assert(group->cItems == 3 && group->fgd[0].nFileSizeLow == 7);
  assert(wcscmp(group->fgd[1].cFileName, L"b.txt") == 0);
  GlobalUnlock(out.hGlobal);
  ReleaseStgMedium(&out);
  auto file = Format(CFSTR_FILECONTENTS, 1, TYMED_ISTREAM);
  assert(data->QueryGetData(&file) == S_OK);
  assert(FAILED(data->GetData(&file, &out)) && fetches == 0);
  const HRESULT image = AttachShellDragImage(data.Get(), files);
  if (FAILED(image)) {
    BOOL full = FALSE;
    SystemParametersInfoW(SPI_GETDRAGFULLWINDOWS, 0, &full, 0);
    std::fprintf(stderr, "Shell drag image HRESULT %08lx, desktop effects %d\n",
                 static_cast<unsigned long>(image), full);
  }
  auto bits = Format(L"DragImageBits", -1, TYMED_HGLOBAL | TYMED_ISTREAM);
  assert(data->GetData(&bits, &out) == S_OK);
  ReleaseStgMedium(&out);
  assert(fetches == 0);
  ComPtr<IDropSource> source;
  source.Attach(CreatePromiseSource(state));
  ComPtr<IDropSource> identity;
  assert(SUCCEEDED(source.As(&identity)) && identity.Get() == source.Get());
  identity.Reset();
  ComPtr<IDataObject> invalid;
  assert(source.As(&invalid) == E_NOINTERFACE && !invalid);
  assert(source->GiveFeedback(DROPEFFECT_COPY) == DRAGDROP_S_USEDEFAULTCURSORS);
  assert(source->QueryContinueDrag(FALSE, MK_LBUTTON) == S_OK);
  assert(source->QueryContinueDrag(FALSE, 0) == DRAGDROP_S_DROP);
  assert(data->GetData(&file, &out) == S_OK && fetches == 1);
  ReleaseStgMedium(&out);
  state->cancel = true;
  assert(source->QueryContinueDrag(FALSE, 0) == DRAGDROP_S_CANCEL);
  assert(FAILED(data->GetData(&file, &out)) && fetches == 1);
  assert(source->QueryContinueDrag(TRUE, MK_LBUTTON) == DRAGDROP_S_CANCEL);
  data.Reset();
  source.Reset();
  OleUninitialize();
  assert(SUCCEEDED(image));
}
