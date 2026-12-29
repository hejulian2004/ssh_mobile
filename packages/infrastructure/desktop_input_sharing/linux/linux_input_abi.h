// Dynamic loader for the Rust ssh_net_input_* C ABI already loaded into the
// process via libnetwork_ffi.so.

#ifndef DESKTOP_INPUT_SHARING_LINUX_INPUT_ABI_H_
#define DESKTOP_INPUT_SHARING_LINUX_INPUT_ABI_H_

#include <cstddef>
#include <cstdint>

namespace desktop_input_sharing {

/// Resolved function pointers for the Rust desktop input sharing C ABI.
struct LinuxInputAbi {
  using Attach = bool (*)(uint64_t, const int32_t*, size_t);
  using Report = bool (*)(uint64_t, int32_t, int32_t, int32_t, int32_t, int32_t);
  using Next = bool (*)(uint64_t, int32_t*);
  using Status = int32_t (*)(uint64_t);
  using Start = bool (*)(uint64_t);
  using End = void (*)(uint64_t);

  Attach attach = nullptr;
  Report report = nullptr;
  Next next = nullptr;
  Status status = nullptr;
  Start start = nullptr;
  End end = nullptr;
  End close = nullptr;

  /// Returns true when every required symbol resolved cleanly.
  explicit operator bool() const {
    return attach && report && next && status && start && end && close;
  }

  /// Resolves symbols from the already-loaded `libnetwork_ffi.so` asset.
  static LinuxInputAbi Resolve();
};

}  // namespace desktop_input_sharing

#endif  // DESKTOP_INPUT_SHARING_LINUX_INPUT_ABI_H_
