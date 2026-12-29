// Render shell icons from extensions, without probing a peer-supplied path.
#ifndef RUNNER_INPUT_SHARING_DRAG_IMAGE_H_
#define RUNNER_INPUT_SHARING_DRAG_IMAGE_H_
#include "input_sharing_drag_data_object.h"

namespace input_sharing_drag {
/// Attach an Explorer drag bitmap to the OLE object before DoDragDrop.
HRESULT AttachShellDragImage(IDataObject* data, const std::vector<DragPromiseFile>& files);
}  // namespace input_sharing_drag
#endif
