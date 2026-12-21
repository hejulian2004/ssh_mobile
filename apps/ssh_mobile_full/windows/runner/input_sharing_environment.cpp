#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#include <winsock2.h>
#include <ws2tcpip.h>

#include "input_sharing_environment.h"
#include "input_sharing_pump.h"

#include <iphlpapi.h>

#include <algorithm>
#include <utility>

#include "utils.h"

bool InputSharingDisplay::operator==(const InputSharingDisplay& other) const {
  return id == other.id && EqualRect(&rect, &other.rect);
}

namespace {
BOOL CALLBACK ReadDisplay(HMONITOR monitor, HDC, LPRECT, LPARAM argument) {
  MONITORINFOEXW info{};
  info.cbSize = sizeof(info);
  if (!GetMonitorInfoW(monitor, &info)) return TRUE;
  DISPLAY_DEVICEW display{};
  display.cb = sizeof(display);
  const auto found = EnumDisplayDevicesW(info.szDevice, 0, &display,
                                         EDD_GET_DEVICE_INTERFACE_NAME);
  auto* displays = reinterpret_cast<std::vector<InputSharingDisplay>*>(argument);
  const auto label = found && display.DeviceString[0] ? display.DeviceString : info.szDevice;
  auto id = found && display.DeviceID[0] ? Utf8FromUtf16(display.DeviceID) : std::string{};
  if (id.empty()) return TRUE;
  int32_t width_mm = 0;
  int32_t height_mm = 0;
  if (HDC dc = CreateDCW(L"DISPLAY", info.szDevice, nullptr, nullptr)) {
    width_mm = std::max(0, GetDeviceCaps(dc, HORZSIZE));
    height_mm = std::max(0, GetDeviceCaps(dc, VERTSIZE));
    DeleteDC(dc);
  }
  displays->push_back({std::move(id), Utf8FromUtf16(label), info.rcMonitor, width_mm, height_mm});
  return TRUE;
}
// True when `ip` (host byte order) is a usable non-loopback unicast IPv4
// on an active OS adapter (physical or virtual/TUN) without hardcoding ranges.
bool IsRoutableUnicast(uint32_t ip) {
  const uint32_t first = (ip >> 24) & 0xFF;
  return first != 0 && first != 127 && first < 224;
}
}  // namespace

std::vector<InputSharingDisplay> InputSharingDisplays() {
  std::vector<InputSharingDisplay> displays;
  EnumDisplayMonitors(nullptr, nullptr, ReadDisplay, reinterpret_cast<LPARAM>(&displays));
  std::sort(displays.begin(), displays.end(), [](const auto& a, const auto& b) { return a.id < b.id; });
  return displays;
}

std::vector<int32_t> InputSharingNetworks() {
  ULONG size = 16384;
  std::vector<uint64_t> buffer((size + 7) / 8);
  auto read = [&]() {
    return GetAdaptersAddresses(AF_INET,
      GAA_FLAG_SKIP_ANYCAST | GAA_FLAG_SKIP_MULTICAST | GAA_FLAG_SKIP_DNS_SERVER,
      nullptr, reinterpret_cast<IP_ADAPTER_ADDRESSES*>(buffer.data()), &size);
  };
  auto status = read();
  if (status == ERROR_BUFFER_OVERFLOW && size <= 1024 * 1024) {
    buffer.resize((size + 7) / 8);
    status = read();
  }
  if (status != ERROR_SUCCESS) return {};
  std::vector<std::pair<uint32_t, int32_t>> endpoints;
  for (auto* adapter = reinterpret_cast<IP_ADAPTER_ADDRESSES*>(buffer.data()); adapter; adapter = adapter->Next) {
    if (adapter->OperStatus != IfOperStatusUp ||
        adapter->IfType == IF_TYPE_SOFTWARE_LOOPBACK) {
      continue;
    }
    const bool is_lan_adapter = adapter->IfType == IF_TYPE_ETHERNET_CSMACD ||
                                adapter->IfType == IF_TYPE_IEEE80211;
    const bool is_virtual_adapter = adapter->IfType == IF_TYPE_PROP_VIRTUAL ||
                                    adapter->IfType == IF_TYPE_TUNNEL;
    if (!is_lan_adapter && !is_virtual_adapter) continue;
    for (auto* addr = adapter->FirstUnicastAddress; addr; addr = addr->Next) {
      if (!addr->Address.lpSockaddr || addr->Address.lpSockaddr->sa_family != AF_INET ||
          addr->OnLinkPrefixLength < 8 || addr->OnLinkPrefixLength > 32) {
        continue;
      }
      const auto* native = reinterpret_cast<sockaddr_in*>(addr->Address.lpSockaddr);
      const uint32_t ip = ntohl(native->sin_addr.s_addr);
      if (!IsRoutableUnicast(ip)) continue;
      endpoints.emplace_back(ip, addr->OnLinkPrefixLength);
    }
  }
  std::sort(endpoints.begin(), endpoints.end());
  endpoints.erase(std::unique(endpoints.begin(), endpoints.end()), endpoints.end());
  std::vector<int32_t> words;
  for (const auto& [ip, prefix] : endpoints) {
    if (words.size() == 64) break;
    words.push_back(static_cast<int32_t>(ip));
    words.push_back(prefix);
  }
  return words;
}

bool IsInputSharingDesktop() {
  HDESK desktop = OpenInputDesktop(0, FALSE, DESKTOP_READOBJECTS);
  if (!desktop) return false;
  wchar_t name[64]{};
  const bool available = GetUserObjectInformationW(desktop, UOI_NAME, name, sizeof(name), nullptr)
      && wcscmp(name, L"Default") == 0;
  CloseDesktop(desktop);
  return available;
}

/// A failed visibility query is not permission to move a pointer on another desktop.
bool InputSharingCursorHidden() {
  CURSORINFO cursor{};
  cursor.cbSize = sizeof(cursor);
  return !GetCursorInfo(&cursor) || !(cursor.flags & CURSOR_SHOWING);
}

/// A popup at the boundary can lose hit testing to the shell even while topmost.
/// Use absolute pixels inside the work area so pointer acceleration cannot move
/// the cursor out of the popup. Never change system cursor schemes or clip input.
void ParkInputSharingCursor(HWND window, POINT anchor) {
  MONITORINFO monitor{};
  monitor.cbSize = sizeof(monitor);
  if (!GetMonitorInfoW(MonitorFromPoint(anchor, MONITOR_DEFAULTTONEAREST), &monitor)) return;
  const auto& work = monitor.rcWork;
  const int x = input_sharing::ParkCoordinate(anchor.x, work.left, work.right);
  const int y = input_sharing::ParkCoordinate(anchor.y, work.top, work.bottom);
  if (!SetWindowPos(window, HWND_TOPMOST, x - 8, y - 8, 16, 16,
                    SWP_SHOWWINDOW | SWP_NOACTIVATE)) return;
  UpdateWindow(window);
  SetCursorPos(x, y);
  SetCursor(nullptr);
}

InputSharingApi InputSharingApi::Resolve() {
  const HMODULE module = GetModuleHandleW(L"network_ffi.dll");
  if (!module) return {};
  return {
      reinterpret_cast<Attach>(GetProcAddress(module, "ssh_net_input_attach")),
      reinterpret_cast<Report>(GetProcAddress(module, "ssh_net_input_local")),
      reinterpret_cast<Next>(GetProcAddress(module, "ssh_net_input_next")),
      reinterpret_cast<Status>(GetProcAddress(module, "ssh_net_input_status")),
      reinterpret_cast<Start>(GetProcAddress(module, "ssh_net_input_start")),
      reinterpret_cast<End>(GetProcAddress(module, "ssh_net_input_end")),
      reinterpret_cast<End>(GetProcAddress(module, "ssh_net_input_close")),
      reinterpret_cast<OpenRadio>(GetProcAddress(module, "ssh_net_input_bt_open")),
      reinterpret_cast<ReadRadio>(GetProcAddress(module, "ssh_net_input_bt_read")),
      reinterpret_cast<WriteRadio>(GetProcAddress(module, "ssh_net_input_bt_write")),
      reinterpret_cast<CloseRadio>(GetProcAddress(module, "ssh_net_input_bt_close")),
  };
}

InputSharingApi::operator bool() const {
  return attach && report && next && status && start && end && close;
}
