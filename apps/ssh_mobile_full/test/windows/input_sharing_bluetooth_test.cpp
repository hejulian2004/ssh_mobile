// Standalone MSVC test of the production radio pump using a local stream pair.
// Compile this translation unit alone and link Ws2_32.lib, User32.lib and Bthprops.lib.
#include "../../windows/runner/input_sharing_bluetooth.cpp"
#include <cassert>

// Supply one bounded record. A zero-length poll must leave the channel open.
static int32_t ReadOnce(uint64_t owner, uint64_t serial, uint8_t* output, size_t capacity) {
  assert(owner == 1 && serial == 2 && capacity >= 3);
  static bool sent = false;
  if (sent) return 0;
  sent = true;
  output[0] = 0;
  output[1] = 1;
  output[2] = 42;
  return 3;
}

// Verify that each received chunk belongs to the correct socket generation.
static std::vector<uint8_t> received;
static bool Collect(uint64_t owner, uint64_t serial, const uint8_t* input, size_t count) {
  assert(owner == 1 && serial == 2);
  received.insert(received.end(), input, input + count);
  return true;
}

// No physical radio, desktop input or authenticated production peer is needed.
int main() {
  // A successful picker must still contain a single authenticated computer.
  BLUETOOTH_DEVICE_INFO device{};
  device.ulClassofDevice = 1 << 8;
  device.Address.ullLong = 42;
  BLUETOOTH_SELECT_DEVICE_PARAMS selection{};
  selection.cNumDevices = 1;
  selection.pDevices = &device;
  assert(SelectedComputer(selection) == 0);
  device.fAuthenticated = TRUE;
  device.fRemembered = TRUE;
  assert(SelectedComputer(selection) == 42);
  selection.cNumDevices = 2;
  assert(SelectedComputer(selection) == 0);
  selection.cNumDevices = 1;
  device.ulClassofDevice = 2 << 8;
  assert(SelectedComputer(selection) == 0);
  WSADATA data{};
  assert(WSAStartup(MAKEWORD(2, 2), &data) == 0);
  SOCKET server = socket(AF_INET, SOCK_STREAM, IPPROTO_TCP);
  sockaddr_in local{};
  local.sin_family = AF_INET;
  local.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
  auto* address = reinterpret_cast<sockaddr*>(&local);
  int length = sizeof(local);
  assert(bind(server, address, length) == 0);
  assert(getsockname(server, address, &length) == 0);
  assert(listen(server, 1) == 0);
  SOCKET peer = socket(AF_INET, SOCK_STREAM, IPPROTO_TCP);
  assert(connect(peer, address, length) == 0);
  SOCKET link = accept(server, nullptr, nullptr);
  u_long enabled = 1;
  assert(ioctlsocket(link, FIONBIO, &enabled) == 0);
  assert(Connected(link) == 1);
  InputSharingApi api{};
  api.read_radio = ReadOnce;
  api.write_radio = Collect;
  RadioBuffer pump;
  assert(pump.Pump(link, api, 1, 2));
  char output[3]{};
  DWORD timeout = 1000;
  assert(setsockopt(peer, SOL_SOCKET, SO_RCVTIMEO, reinterpret_cast<char*>(&timeout), sizeof(timeout)) == 0);
  assert(recv(peer, output, 3, MSG_WAITALL) == 3 && output[2] == 42);
  assert(send(peer, output, 3, 0) == 3);
  const auto deadline = GetTickCount64() + 1000;
  while (received.size() < 3 && GetTickCount64() < deadline) {
    assert(pump.Pump(link, api, 1, 2));
    Sleep(1);
  }
  assert(received == std::vector<uint8_t>({0, 1, 42}));
  pump.offset = 0;
  pump.size = 1;
  pump.since = GetTickCount64() - 121;
  assert(!pump.Pump(link, api, 1, 2));
  Drop(link);
  Drop(peer);
  Drop(server);
  WSACleanup();
}
