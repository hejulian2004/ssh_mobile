// Resolves Rust ssh_net_input_* C symbols on Linux using dlopen/dlsym.

#include "linux_input_abi.h"

#include <dlfcn.h>

namespace desktop_input_sharing {

/// Looks up the already-loaded Flutter native asset without creating a runtime.
LinuxInputAbi LinuxInputAbi::Resolve() {
  void* handle = dlopen("libnetwork_ffi.so", RTLD_NOW | RTLD_NOLOAD);
  if (!handle) handle = dlopen(nullptr, RTLD_NOW);
  if (!handle) return {};
  return {
      reinterpret_cast<Attach>(dlsym(handle, "ssh_net_input_attach")),
      reinterpret_cast<Report>(dlsym(handle, "ssh_net_input_local")),
      reinterpret_cast<Next>(dlsym(handle, "ssh_net_input_next")),
      reinterpret_cast<Status>(dlsym(handle, "ssh_net_input_status")),
      reinterpret_cast<Start>(dlsym(handle, "ssh_net_input_start")),
      reinterpret_cast<End>(dlsym(handle, "ssh_net_input_end")),
      reinterpret_cast<End>(dlsym(handle, "ssh_net_input_close")),
  };
}

}  // namespace desktop_input_sharing
