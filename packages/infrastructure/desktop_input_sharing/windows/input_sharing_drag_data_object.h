// Delayed-rendering OLE objects for a single authorized drag offer.
#ifndef RUNNER_INPUT_SHARING_DRAG_DATA_OBJECT_H_
#define RUNNER_INPUT_SHARING_DRAG_DATA_OBJECT_H_

#include <windows.h>
#include <ole2.h>

#include <cstdint>
#include <functional>
#include <memory>
#include <string>
#include <vector>

namespace input_sharing_drag {
struct DragPromiseFile {
  int index;
  std::string name;
  int64_t size;
};

/// Shared by the STA source, data object and owner even inside modal callbacks.
struct DragState {
  bool cancel = false;
  bool dropped = false;
  bool returned_to_edge = false;
  bool return_armed = false;
  RECT edge_rect{};
  int edge = -1;
};

using SyncFetchFn = std::function<bool(const std::string&, int, const std::string&)>;

/// Caller owns the initial COM reference returned by each factory.
IDataObject* CreatePromiseData(std::string id, std::vector<DragPromiseFile> files,
                               std::shared_ptr<DragState> state, SyncFetchFn fetch);
IDropSource* CreatePromiseSource(std::shared_ptr<DragState> state);
}  // namespace input_sharing_drag
#endif
