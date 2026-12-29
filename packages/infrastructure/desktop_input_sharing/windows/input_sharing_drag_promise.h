// UI-thread host for native Explorer drags and deferred file promises.
#ifndef RUNNER_INPUT_SHARING_DRAG_PROMISE_H_
#define RUNNER_INPUT_SHARING_DRAG_PROMISE_H_
#include "input_sharing_drag_data_object.h"
#include <flutter/encodable_value.h>

namespace input_sharing_drag {
struct DragHoldPort {
  std::function<bool()> prepare;
  std::function<bool(HWND)> press;
  std::function<void()> return_to_peer;
};

struct DragOffer {
  std::string id;
  std::vector<DragPromiseFile> files;
};

/// Reject invalid channel metadata before touching the desktop.
DragOffer ParseDragOffer(const flutter::EncodableMap& args);

class WindowsDragPromiseHost : public std::enable_shared_from_this<WindowsDragPromiseHost> {
 public:
  using DoneCallback = std::function<void(bool)>;
  using FulfillHandler = std::function<void(
      const std::string&, int, const std::string&, DoneCallback)>;
  WindowsDragPromiseHost(DragHoldPort hold, FulfillHandler fulfill);
  ~WindowsDragPromiseHost();
  void ConfigureEdge(RECT rect, int edge);
  void Begin(const std::string& offer_id, std::vector<DragPromiseFile> files);
  void Dismiss();
  bool Active() const { return state_ != nullptr; }

 private:
  static LRESULT CALLBACK WndProc(HWND hwnd, UINT message, WPARAM wp, LPARAM lp);
  bool EnsureCreated();
  void BeginOleDrag();
  bool FetchPromisedFileSync(const std::string& id, int index, const std::string& path);
  DragHoldPort hold_;
  FulfillHandler on_fulfill_;
  HWND hwnd_ = nullptr;
  bool ole_initialized_ = false;
  RECT edge_rect_{};
  int edge_ = -1;
  std::shared_ptr<DragState> state_;
  std::string offer_id_;
  std::vector<DragPromiseFile> files_;
};
}  // namespace input_sharing_drag
#endif
