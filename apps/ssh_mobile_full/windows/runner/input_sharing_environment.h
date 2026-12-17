#ifndef RUNNER_INPUT_SHARING_ENVIRONMENT_H_
#define RUNNER_INPUT_SHARING_ENVIRONMENT_H_

// Flutter headers include windows.h before this header. winsock2.h belongs
// in the .cpp files that need it, and only before that first windows.h.
#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#include <windows.h>

#include <cstdint>
#include <string>
#include <vector>

struct InputSharingDisplay {
  std::string id;
  std::string label;
  RECT rect;
  int32_t width_mm = 0;
  int32_t height_mm = 0;
  bool operator==(const InputSharingDisplay& other) const;
};

std::vector<InputSharingDisplay> InputSharingDisplays();
std::vector<int32_t> InputSharingNetworks();
bool IsInputSharingDesktop();

struct InputSharingApi {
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

  static InputSharingApi Resolve();
  explicit operator bool() const;
};

#endif
