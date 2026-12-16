#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#include <winsock2.h>
#include <ws2tcpip.h>

#include "input_sharing_environment.h"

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
  displays->push_back({std::move(id), Utf8FromUtf16(label), info.rcMonitor});
  return TRUE;
}
// True when `ip` (host byte order) is RFC6598 shared address space (100.64.0.0/10).
bool IsSharedCgnat(uint32_t ip) {
  const uint32_t first = (ip >> 24) & 0xFF;
  const uint32_t second = (ip >> 16) & 0xFF;
  return first == 100 && second >= 64 && second <= 127;
}

// True when `ip` (host byte order) is RFC1918 private, RFC6598 shared, or link-local.
bool IsPrivateOrLinkLocal(uint32_t ip) {
  const uint32_t first = (ip >> 24) & 0xFF;
  const uint32_t second = (ip >> 16) & 0xFF;
  return first == 10 || (first == 172 && second >= 16 && second <= 31) ||
         (first == 192 && second == 168) || (first == 169 && second == 254) ||
         IsSharedCgnat(ip);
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
      if (!addr->Address.lpSockaddr || addr->Address.lpSockaddr->sa_family != AF_INET) {
        continue;
      }
      const auto* native = reinterpret_cast<sockaddr_in*>(addr->Address.lpSockaddr);
      const uint32_t ip = ntohl(native->sin_addr.s_addr);
      if (!IsPrivateOrLinkLocal(ip)) continue;
      int32_t prefix = addr->OnLinkPrefixLength;
      if (prefix == 32 && IsSharedCgnat(ip)) {
        prefix = 10;
      } else if (prefix < 8 || prefix > 31) {
        continue;
      }
      endpoints.emplace_back(ip, prefix);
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
  };
}

InputSharingApi::operator bool() const {
  return attach && report && next && status && start && end && close;
}
