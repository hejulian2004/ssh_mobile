// Desktop radio lifetime is bounded by the authorized input session.
#pragma once
#include "input_sharing_environment.h"
#include <atomic>
#include <thread>

class InputBluetooth {
 public:
  InputBluetooth(uint64_t owner, InputSharingApi api);
  ~InputBluetooth();
  static const char* Prepare(HWND parent, bool choose, uint64_t& selected);
  bool Start(uint64_t selected);
  int Status() const;
  void Cancel();

 private:
  void Run();
  const uint64_t owner_;
  const InputSharingApi api_;
  std::atomic<bool> stop_{false};
  std::atomic<int> search_{0};
  std::atomic<uint64_t> selected_{0};
  std::atomic<uint64_t> generation_{0};
  std::thread worker_;
};
