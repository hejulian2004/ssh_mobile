// Implementation of the X11 M1 input capture and injection backend.

#include "x11_input_backend.h"

#include <arpa/inet.h>
#include <ifaddrs.h>
#include <netinet/in.h>
#include <poll.h>
#include <sys/socket.h>

#include <X11/Xlib.h>
#include <X11/extensions/XInput2.h>
#include <X11/extensions/XTest.h>
#include <X11/extensions/Xfixes.h>
#include <X11/extensions/Xrandr.h>

#include <algorithm>
#include <chrono>
#include <cstdlib>
#include <cstring>

namespace desktop_input_sharing {
namespace {

constexpr int32_t kKindMove = 7;
constexpr int32_t kKindButton = 8;
constexpr int32_t kKindScroll = 9;
constexpr int32_t kKindKey = 10;
constexpr int32_t kOsLinux = 3;

/// Maps a 1-based protocol mouse button index to an X11 button number.
unsigned int ToX11Button(int32_t button) {
  switch (button) {
    case 1:
      return Button1;
    case 2:
      return Button3;  // Protocol 2 = right, X11 Button3 = right.
    case 3:
      return Button2;  // Protocol 3 = middle, X11 Button2 = middle.
    default:
      return static_cast<unsigned int>(button);
  }
}

/// Maps an X11 button number back to the 1-based protocol button index.
int32_t FromX11Button(int button) {
  switch (button) {
    case Button1:
      return 1;
    case Button3:
      return 2;
    case Button2:
      return 3;
    default:
      return button;
  }
}

/// Counts leading 1-bits in an IPv4 netmask.
int32_t NetmaskPrefix(uint32_t mask_host) {
  int32_t prefix = 0;
  for (int i = 31; i >= 0; --i) {
    if ((mask_host & (1u << i)) != 0) {
      prefix++;
    } else {
      break;
    }
  }
  return prefix;
}

}  // namespace

/// Constructs an idle X11 backend.
X11InputBackend::X11InputBackend() = default;

/// Ensures the background worker exits and releases all X11 grabs before return.
X11InputBackend::~X11InputBackend() { Close(); }

/// Checks whether the current process runs inside an X11 session.
bool X11InputBackend::Permitted() {
  return IsX11Session(std::getenv("XDG_SESSION_TYPE"), std::getenv("DISPLAY"));
}

/// Returns `x11_session` when running on Wayland or without DISPLAY.
std::vector<std::string> X11InputBackend::MissingPermissions() {
  if (!Permitted()) return {"x11_session"};
  return {};
}

/// Opens a transient Display handle to enumerate XRandR monitors.
std::vector<LinuxDisplay> X11InputBackend::Displays() {
  if (!Permitted()) return {};
  Display* display = XOpenDisplay(nullptr);
  if (!display) return {};
  auto result = QueryDisplays(display);
  XCloseDisplay(display);
  return result;
}

/// Queries connected CRTC/output monitors via XRandR 1.5+.
std::vector<LinuxDisplay> X11InputBackend::QueryDisplays(void* display_ptr) {
  auto* display = static_cast<Display*>(display_ptr);
  std::vector<LinuxDisplay> displays;
  Window root = DefaultRootWindow(display);
  int count = 0;
  XRRMonitorInfo* monitors = XRRGetMonitors(display, root, True, &count);
  if (!monitors || count <= 0) {
    if (monitors) XRRFreeMonitors(monitors);
    LinuxDisplay fallback;
    fallback.id = "x11-default";
    fallback.label = "Display";
    fallback.rect = {0, 0, DisplayWidth(display, DefaultScreen(display)),
                     DisplayHeight(display, DefaultScreen(display))};
    displays.push_back(std::move(fallback));
    return displays;
  }
  for (int i = 0; i < count && displays.size() < 16; ++i) {
    const auto& m = monitors[i];
    if (m.width <= 0 || m.height <= 0) continue;
    char* atom_name = XGetAtomName(display, m.name);
    std::string label = atom_name ? atom_name : ("Display " + std::to_string(i + 1));
    if (atom_name) XFree(atom_name);
    LinuxDisplay item;
    item.id = label;
    item.label = label;
    item.rect = {m.x, m.y, m.width, m.height};
    item.width_mm = m.mwidth;
    item.height_mm = m.mheight;
    displays.push_back(std::move(item));
  }
  XRRFreeMonitors(monitors);
  return displays;
}

/// Collects non-loopback IPv4 interface network/prefix pairs for direct checks.
std::vector<int32_t> X11InputBackend::LocalNetworks() {
  std::vector<int32_t> words;
  ifaddrs* list = nullptr;
  if (getifaddrs(&list) != 0 || !list) return words;
  for (ifaddrs* it = list; it && words.size() < 64; it = it->ifa_next) {
    if (!it->ifa_addr || !it->ifa_netmask) continue;
    if (it->ifa_addr->sa_family != AF_INET) continue;
    const auto* addr = reinterpret_cast<const sockaddr_in*>(it->ifa_addr);
    const auto* mask = reinterpret_cast<const sockaddr_in*>(it->ifa_netmask);
    const uint32_t ip_host = ntohl(addr->sin_addr.s_addr);
    const uint32_t mask_host = ntohl(mask->sin_addr.s_addr);
    const uint32_t first = (ip_host >> 24) & 0xff;
    if (first == 0 || first == 127 || first >= 224) continue;
    const uint32_t net_host = ip_host & mask_host;
    words.push_back(static_cast<int32_t>(net_host));
    words.push_back(NetmaskPrefix(mask_host));
  }
  freeifaddrs(list);
  return words;
}

/// Validates X11 session, resolves Rust ABI, attaches slot, and spawns worker.
bool X11InputBackend::Attach(const LinuxAttachConfig& config) {
  std::lock_guard<std::mutex> lock(mutex_);
  if (owner_.load() != 0 || !Permitted() || config.owner == 0) return false;
  auto abi = LinuxInputAbi::Resolve();
  if (!abi) return false;

  Display* probe = XOpenDisplay(nullptr);
  if (!probe) return false;
  int xi_opcode = 0;
  int event = 0;
  int error = 0;
  const bool has_xi = XQueryExtension(probe, "XInputExtension", &xi_opcode,
                                      &event, &error) != False;
  auto displays = QueryDisplays(probe);
  XCloseDisplay(probe);
  if (!has_xi || displays.empty() || displays.size() > 16) return false;

  const auto selected = std::find_if(
      displays.begin(), displays.end(),
      [&](const LinuxDisplay& d) { return d.id == config.display_id; });
  if (selected == displays.end()) return false;

  auto networks = LocalNetworks();
  if (networks.size() % 2 != 0 || networks.size() > 64) return false;

  std::vector<int32_t> words{
      config.edge,
      config.low,
      config.high,
      config.shortcuts,
      kOsLinux,
      static_cast<int32_t>(selected - displays.begin()),
      static_cast<int32_t>(displays.size()),
  };
  for (const auto& d : displays) {
    words.insert(words.end(),
                 {d.rect.x, d.rect.y, d.rect.width, d.rect.height});
  }
  words.push_back(static_cast<int32_t>(networks.size() / 2));
  words.insert(words.end(), networks.begin(), networks.end());
  words.insert(words.end(), config.allowed_network_words.begin(),
               config.allowed_network_words.end());

  if (!abi.attach(config.owner, words.data(), words.size())) return false;

  abi_ = abi;
  owner_.store(config.owner);
  stopping_.store(false);
  status_.store(abi.status(config.owner));
  moves_.store(0);
  LinuxRect rect = selected->rect;
  worker_ = std::thread(&X11InputBackend::RunLoop, this, config, abi,
                        std::move(displays), std::move(networks), rect);
  return true;
}

/// Returns the cached Rust status code (`-1` when detached).
int32_t X11InputBackend::Status() { return status_.load(); }

/// Initiates a direct session on the attached Rust owner.
bool X11InputBackend::Start() {
  const uint64_t token = owner_.load();
  return token != 0 && abi_.start && abi_.start(token);
}

/// Requests graceful stop of the active session while keeping the slot attached.
void X11InputBackend::End() {
  const uint64_t token = owner_.load();
  if (token != 0 && abi_.end) abi_.end(token);
}

/// Signals worker exit, joins thread, and closes the Rust owner token.
void X11InputBackend::Close() {
  std::thread to_join;
  uint64_t token = 0;
  LinuxInputAbi abi{};
  {
    std::lock_guard<std::mutex> lock(mutex_);
    stopping_.store(true);
    token = owner_.exchange(0);
    abi = abi_;
    to_join = std::move(worker_);
  }
  if (to_join.joinable()) to_join.join();
  if (token != 0 && abi.close) abi.close(token);
  status_.store(-1);
}

/// Returns minimal aggregate motion counters matching the journal format.
std::vector<int64_t> X11InputBackend::TakeMotionStats() {
  const int64_t m = moves_.exchange(0);
  return {m, 0, 0, 0};
}

/// Releases grabbed pointer/keyboard, cursor visibility, and any held XTest keys.
void X11InputBackend::ReleaseInputState(
    void* display_ptr, bool& grabbed, bool& cursor_hidden,
    std::set<int32_t>& held_keys, std::set<int32_t>& held_buttons,
    const std::unordered_map<int32_t, int32_t>& usage_to_code) {
  auto* display = static_cast<Display*>(display_ptr);
  for (int32_t usage : held_keys) {
    const auto it = usage_to_code.find(usage);
    if (it != usage_to_code.end()) {
      XTestFakeKeyEvent(display, static_cast<unsigned int>(it->second), False,
                        CurrentTime);
    }
  }
  held_keys.clear();
  for (int32_t button : held_buttons) {
    XTestFakeButtonEvent(display, ToX11Button(button), False, CurrentTime);
  }
  held_buttons.clear();
  if (grabbed) {
    XUngrabPointer(display, CurrentTime);
    XUngrabKeyboard(display, CurrentTime);
    grabbed = false;
  }
  if (cursor_hidden) {
    XFixesShowCursor(display, DefaultRootWindow(display));
    cursor_hidden = false;
  }
  XFlush(display);
}

/// Applies one Rust action packet via XTest or updates pointer grab state.
bool X11InputBackend::ExecuteAction(
    void* display_ptr, const int32_t action[5],
    const std::unordered_map<int32_t, int32_t>& usage_to_code,
    std::set<int32_t>& held_keys, std::set<int32_t>& held_buttons,
    int32_t& last_phase, bool& grabbed, bool& cursor_hidden,
    const LinuxRect& selected_rect, int32_t edge) {
  auto* display = static_cast<Display*>(display_ptr);
  switch (action[0]) {
    case kKindMove: {
      if (last_phase != 6) {
        XTestFakeMotionEvent(display, DefaultScreen(display), action[1],
                             action[2], CurrentTime);
        if (grabbed) {
          XUngrabPointer(display, CurrentTime);
          XUngrabKeyboard(display, CurrentTime);
          grabbed = false;
        }
        if (cursor_hidden) {
          XFixesShowCursor(display, DefaultRootWindow(display));
          cursor_hidden = false;
        }
      } else {
        XTestFakeMotionEvent(display, DefaultScreen(display), action[1],
                             action[2], CurrentTime);
      }
      break;
    }
    case kKindButton: {
      const unsigned int btn = ToX11Button(action[1]);
      const bool down = action[2] != 0;
      XTestFakeButtonEvent(display, btn, down ? True : False, CurrentTime);
      if (down) {
        held_buttons.insert(action[1]);
      } else {
        held_buttons.erase(action[1]);
      }
      break;
    }
    case kKindScroll: {
      const int vertical = action[2];
      const int horizontal = action[1];
      if (vertical != 0) {
        const unsigned int btn = vertical > 0 ? 4 : 5;
        const int steps = std::min(10, std::max(1, std::abs(vertical) / 24));
        for (int i = 0; i < steps; ++i) {
          XTestFakeButtonEvent(display, btn, True, CurrentTime);
          XTestFakeButtonEvent(display, btn, False, CurrentTime);
        }
      }
      if (horizontal != 0) {
        const unsigned int btn = horizontal > 0 ? 7 : 6;
        const int steps = std::min(10, std::max(1, std::abs(horizontal) / 24));
        for (int i = 0; i < steps; ++i) {
          XTestFakeButtonEvent(display, btn, True, CurrentTime);
          XTestFakeButtonEvent(display, btn, False, CurrentTime);
        }
      }
      break;
    }
    case kKindKey: {
      const auto it = usage_to_code.find(action[1]);
      if (it == usage_to_code.end()) break;
      const bool down = action[2] != 0;
      XTestFakeKeyEvent(display, static_cast<unsigned int>(it->second),
                        down ? True : False, CurrentTime);
      if (down) {
        held_keys.insert(action[1]);
      } else {
        held_keys.erase(action[1]);
      }
      break;
    }
    default:
      (void)selected_rect;
      (void)edge;
      break;
  }
  XFlush(display);
  return true;
}

/// Pumps XInput2 raw input events, Rust actions, and topology/network checks.
void X11InputBackend::RunLoop(LinuxAttachConfig config, LinuxInputAbi abi,
                              std::vector<LinuxDisplay> displays,
                              std::vector<int32_t> networks,
                              LinuxRect selected_rect) {
  Display* display = XOpenDisplay(nullptr);
  if (!display) {
    status_.store(-1);
    owner_.store(0);
    return;
  }
  int xi_opcode = 0;
  int ev = 0;
  int err = 0;
  if (!XQueryExtension(display, "XInputExtension", &xi_opcode, &ev, &err)) {
    XCloseDisplay(display);
    status_.store(-1);
    owner_.store(0);
    return;
  }

  Window root = DefaultRootWindow(display);
  unsigned char mask_bytes[XIMaskLen(XI_LASTEVENT)] = {0};
  XISetMask(mask_bytes, XI_RawMotion);
  XISetMask(mask_bytes, XI_RawButtonPress);
  XISetMask(mask_bytes, XI_RawButtonRelease);
  XISetMask(mask_bytes, XI_RawKeyPress);
  XISetMask(mask_bytes, XI_RawKeyRelease);
  XIEventMask event_mask{};
  event_mask.deviceid = XIAllMasterDevices;
  event_mask.mask_len = sizeof(mask_bytes);
  event_mask.mask = mask_bytes;
  XISelectEvents(display, root, &event_mask, 1);
  XFlush(display);

  std::unordered_map<int32_t, int32_t> usage_to_code;
  for (const auto& [code, usage] : config.key_usages) {
    usage_to_code.emplace(usage, code);
  }

  // Identify virtual XTEST slave devices so injected events never echo back.
  std::set<int> xtest_device_ids;
  int device_count = 0;
  if (XIDeviceInfo* devices = XIQueryDevice(display, XIAllDevices, &device_count)) {
    for (int i = 0; i < device_count; ++i) {
      if (devices[i].name && std::strstr(devices[i].name, "XTEST") != nullptr) {
        xtest_device_ids.insert(devices[i].deviceid);
      }
    }
    XIFreeDeviceInfo(devices);
  }

  bool grabbed = false;
  bool cursor_hidden = false;
  std::set<int32_t> held_keys;
  std::set<int32_t> held_buttons;
  int32_t last_phase = 0;
  const int x_fd = ConnectionNumber(display);
  auto last_env_check = std::chrono::steady_clock::now();
  const auto poll_ms =
      std::clamp(1000 / std::max(60, config.polling_rate_hz), 1, 8);
  const auto [park_x, park_y] = ParkPoint(selected_rect, config.edge);

  while (!stopping_.load()) {
    const uint64_t token = config.owner;
    const int32_t current = abi.status(token);
    status_.store(current);
    if (current == -1) break;

    if (current != last_phase) {
      if (current == 4 || current == 5) {
        if (!grabbed) {
          XGrabPointer(display, root, True,
                       PointerMotionMask | ButtonPressMask | ButtonReleaseMask,
                       GrabModeAsync, GrabModeAsync, None, None, CurrentTime);
          XGrabKeyboard(display, root, True, GrabModeAsync, GrabModeAsync,
                        CurrentTime);
          grabbed = true;
        }
        if (!cursor_hidden) {
          XFixesHideCursor(display, root);
          cursor_hidden = true;
        }
        XWarpPointer(display, None, root, 0, 0, 0, 0, park_x, park_y);
        XFlush(display);
      } else if (last_phase == 4 || last_phase == 5 || last_phase == 6) {
        ReleaseInputState(display, grabbed, cursor_hidden, held_keys,
                          held_buttons, usage_to_code);
      }
      last_phase = current;
    }

    // Drain pending X11 raw events without blocking long so actions stay crisp.
    pollfd pfd{x_fd, POLLIN, 0};
    if (poll(&pfd, 1, poll_ms) > 0) {
      while (XPending(display) > 0) {
        XEvent xev{};
        XNextEvent(display, &xev);
        if (xev.type != GenericEvent || xev.xcookie.extension != xi_opcode) {
          continue;
        }
        if (!XGetEventData(display, &xev.xcookie)) continue;
        const auto* raw = static_cast<const XIRawEvent*>(xev.xcookie.data);
        if (xtest_device_ids.count(raw->sourceid) > 0 ||
            xtest_device_ids.count(raw->deviceid) > 0) {
          XFreeEventData(display, &xev.xcookie);
          continue;
        }
        switch (xev.xcookie.evtype) {
          case XI_RawMotion: {
            double dx = 0;
            double dy = 0;
            int idx = 0;
            if (XIMaskIsSet(raw->valuators.mask, 0)) dx = raw->raw_values[idx++];
            if (XIMaskIsSet(raw->valuators.mask, 1)) dy = raw->raw_values[idx];
            Window ret_root = None;
            Window ret_child = None;
            int root_x = 0;
            int root_y = 0;
            int win_x = 0;
            int win_y = 0;
            unsigned int mask = 0;
            XQueryPointer(display, root, &ret_root, &ret_child, &root_x,
                          &root_y, &win_x, &win_y, &mask);
            abi.report(token, kKindMove, root_x, root_y,
                       static_cast<int32_t>(dx), static_cast<int32_t>(dy));
            if (current == 5) moves_.fetch_add(1);
            break;
          }
          case XI_RawButtonPress:
          case XI_RawButtonRelease: {
            const bool down = xev.xcookie.evtype == XI_RawButtonPress;
            if (raw->detail >= 4 && raw->detail <= 7) {
              if (down) {
                const int32_t sx =
                    raw->detail == 6 ? -24 : (raw->detail == 7 ? 24 : 0);
                const int32_t sy =
                    raw->detail == 4 ? 24 : (raw->detail == 5 ? -24 : 0);
                abi.report(token, kKindScroll, sx, sy, 0, 0);
              }
            } else {
              abi.report(token, kKindButton, FromX11Button(raw->detail),
                         down ? 1 : 0, 0, 0);
            }
            break;
          }
          case XI_RawKeyPress:
          case XI_RawKeyRelease: {
            const auto it = config.key_usages.find(raw->detail);
            if (it != config.key_usages.end()) {
              abi.report(token, kKindKey, it->second,
                         xev.xcookie.evtype == XI_RawKeyPress ? 1 : 0, 0, 0);
            }
            break;
          }
          default:
            break;
        }
        XFreeEventData(display, &xev.xcookie);
      }
    }

    // Drain up to 64 pending injection actions per tick.
    int32_t action[5] = {0};
    for (int i = 0; i < 64 && abi.next(token, action); ++i) {
      ExecuteAction(display, action, usage_to_code, held_keys, held_buttons,
                    last_phase, grabbed, cursor_hidden, selected_rect,
                    config.edge);
    }

    // Watch display topology and local subnets once per second.
    const auto now = std::chrono::steady_clock::now();
    if (now - last_env_check >= std::chrono::seconds(1)) {
      last_env_check = now;
      if (QueryDisplays(display) != displays || LocalNetworks() != networks) {
        status_.store(-1);
        break;
      }
    }
  }

  ReleaseInputState(display, grabbed, cursor_hidden, held_keys, held_buttons,
                    usage_to_code);
  XCloseDisplay(display);
}

}  // namespace desktop_input_sharing
