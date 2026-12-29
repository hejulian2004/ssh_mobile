// Classic Bluetooth SDP and RFCOMM. Only opaque Rust records touch the socket.
#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#include <winsock2.h>
#include <ws2bth.h>
#include <bluetoothapis.h>
#include "input_sharing_bluetooth.h"
#include <array>
#include <vector>

namespace {
// Same UUID as the Mac service, in Windows GUID byte order.
constexpr GUID kService{0x17baa128, 0xb212, 0x42c1, {0x95,0x6d,0x8b,0xb3,0x63,0x50,0xf4,0xc6}};

// Never touch another application's sockets or radio state.
void Drop(SOCKET& value) {
  if (value != INVALID_SOCKET) closesocket(value);
  value = INVALID_SOCKET;
}

// Require system authentication and encryption in addition to application Noise.
SOCKET RadioSocket() {
  SOCKET result = socket(AF_BTH, SOCK_STREAM, BTHPROTO_RFCOMM);
  if (result == INVALID_SOCKET) return result;
  const ULONG yes = 1;
  const auto* option = reinterpret_cast<const char*>(&yes);
  u_long nonblocking = 1;
  if (setsockopt(result, SOL_RFCOMM, SO_BTH_AUTHENTICATE, option, sizeof(yes)) ||
      setsockopt(result, SOL_RFCOMM, SO_BTH_ENCRYPT, option, sizeof(yes)) ||
      ioctlsocket(result, FIONBIO, &nonblocking)) Drop(result);
  return result;
}

// Register or delete exactly this nonpersistent SDP service record.
bool Publish(SOCKADDR_BTH& address, WSAESETSERVICEOP operation) {
  CSADDR_INFO info{};
  info.LocalAddr.lpSockaddr = reinterpret_cast<sockaddr*>(&address);
  info.LocalAddr.iSockaddrLength = sizeof(address);
  info.iSocketType = SOCK_STREAM;
  info.iProtocol = BTHPROTO_RFCOMM;
  auto service = kService;
  wchar_t name[] = L"SSH Mobile Input";
  WSAQUERYSETW record{};
  record.dwSize = sizeof(record);
  record.dwNameSpace = NS_BTH;
  record.lpszServiceInstanceName = name;
  record.lpServiceClassId = &service;
  record.dwNumberOfCsAddrs = 1;
  record.lpcsaBuffer = &info;
  return WSASetServiceW(&record, operation, 0) == 0;
}

// The OS selects a free channel, so no fixed RFCOMM port is reserved.
SOCKET Listen(SOCKADDR_BTH& local) {
  SOCKET server = RadioSocket();
  if (server == INVALID_SOCKET) return server;
  local = {};
  local.addressFamily = AF_BTH;
  local.port = BT_PORT_ANY;
  auto* address = reinterpret_cast<sockaddr*>(&local);
  int size = sizeof(local);
  if (bind(server, address, size) || getsockname(server, address, &size) ||
      listen(server, 1) || !Publish(local, RNRSERVICE_REGISTER)) Drop(server);
  return server;
}

// Filter the picker and the cache identically, including unclassified PCs.
BOOL CALLBACK IsComputer(LPVOID, const BLUETOOTH_DEVICE_INFO* device) {
  if (!device) return FALSE;
  const auto major = (device->ulClassofDevice >> 8) & 31;
  return major == 1 || major == 0;
}

// Trust neither a dialog success alone nor an unconfirmed selection.
BTH_ADDR SelectedComputer(const BLUETOOTH_SELECT_DEVICE_PARAMS& selection) {
  const auto* device = selection.pDevices;
  if (selection.cNumDevices != 1 || !IsComputer(nullptr, device) ||
      !device->fAuthenticated || !device->fRemembered) return 0;
  return device->Address.ullLong;
}

// Read the pairing cache without an inquiry. A selected dial cannot spill
// onto another paired device, even if its original bond has been removed.
std::vector<BTH_ADDR> Computers(BTH_ADDR selected = 0) {
  BLUETOOTH_DEVICE_SEARCH_PARAMS query{};
  query.dwSize = sizeof(query);
  query.fReturnAuthenticated = TRUE;
  query.fReturnConnected = TRUE;
  BLUETOOTH_DEVICE_INFO device{};
  device.dwSize = sizeof(device);
  std::vector<BTH_ADDR> result;
  auto list = BluetoothFindFirstDevice(&query, &device);
  if (list) {
    do {
      if (device.fAuthenticated && IsComputer(nullptr, &device) &&
          (!selected || device.Address.ullLong == selected)) {
        result.push_back(device.Address.ullLong);
        if (selected) break;
      }
    } while (result.size() < 8 && BluetoothFindNextDevice(list, &device));
    BluetoothFindDeviceClose(list);
  }
  return result;
}

// Poll a pending connect without blocking the low-level input hook.
int Connected(SOCKET link) {
  fd_set good, bad;
  FD_ZERO(&good);
  FD_ZERO(&bad);
  FD_SET(link, &good);
  FD_SET(link, &bad);
  timeval now{};
  const int count = select(0, nullptr, &good, &bad, &now);
  if (count < 0 || FD_ISSET(link, &bad)) return -1;
  return count;
}

// Retain the exact unsent tail across partial writes or flow control.
struct RadioBuffer {
  std::array<uint8_t, 8192> rx{}, tx{};
  int offset = 0;
  int size = 0;
  ULONGLONG since = 0;

  // Bound each burst so both directions and shutdown keep making progress.
  // Drain TX before RX so an explicit STOP flushes even if a heartbeat arrives.
  bool Pump(SOCKET link, const InputSharingApi& api, uint64_t owner, uint64_t serial) {
    for (int i = 0; i < 16; ++i) {
      if (offset == size) {
        offset = 0;
        size = api.read_radio(owner, serial, tx.data(), tx.size());
        if (size < 0) return false;
        if (size == 0) break;
        since = GetTickCount64();
      }
      if (GetTickCount64() - since > 120) return false;
      const int n = send(link, reinterpret_cast<const char*>(tx.data() + offset), size - offset, 0);
      if (n == SOCKET_ERROR && WSAGetLastError() == WSAEWOULDBLOCK) break;
      if (n <= 0) return false;
      offset += n;
    }
    for (int i = 0; i < 16; ++i) {
      const int n = recv(link, reinterpret_cast<char*>(rx.data()), static_cast<int>(rx.size()), 0);
      if (n == SOCKET_ERROR && WSAGetLastError() == WSAEWOULDBLOCK) break;
      if (n <= 0) return false;
      if (!api.write_radio(owner, serial, rx.data(), static_cast<size_t>(n))) {
        if (api.status && api.status(owner) == 1) break;
        return false;
      }
    }
    return true;
  }
};
}  // namespace

// Own all socket operations on a dedicated thread.
InputBluetooth::InputBluetooth(uint64_t owner, InputSharingApi api)
    : owner_(owner), api_(api), worker_([this]() { Run(); }) {}

// Release the service and join before the input DLL can be unloaded.
InputBluetooth::~InputBluetooth() {
  stop_ = true;
  if (worker_.joinable()) worker_.join();
}

// The system owns discovery, authentication UI and the persistent bond.
// No address, name, PIN or authentication callback is exposed to Flutter.
const char* InputBluetooth::Prepare(HWND parent, bool choose, uint64_t& selected) {
  selected = 0;
  if (!choose && !Computers().empty()) return "ready";
  BLUETOOTH_SELECT_DEVICE_PARAMS picker{};
  picker.dwSize = sizeof(picker);
  picker.hwndParent = IsWindowVisible(parent) ? parent : nullptr;
  picker.fShowAuthenticated = TRUE;
  picker.fShowRemembered = TRUE;
  picker.fShowUnknown = TRUE;
  picker.fForceAuthentication = TRUE;
  picker.fSkipServicesPage = TRUE;
  picker.pfnDeviceCallback = IsComputer;
  picker.cNumDevices = 1;
  if (!BluetoothSelectDevices(&picker)) {
    return GetLastError() == ERROR_CANCELLED ? "cancelled" : "failed";
  }
  selected = SelectedComputer(picker);
  BluetoothSelectDevicesFree(&picker);
  return selected ? "selected" : "failed";
}

// Request a single bounded outgoing attempt.
bool InputBluetooth::Start(uint64_t selected) {
  const auto status = Status();
  if (stop_ || (status != 1 && status != -2)) return false;
  selected_ = selected;
  ++generation_;
  search_ = 2;
  return true;
}

// The live Rust session takes precedence over search state.
int InputBluetooth::Status() const {
  const int current = api_.status(owner_);
  const int pending = search_.load();
  return (current == 1 || current == -2) && pending ? pending : current;
}

// Invalidate an outstanding dial during stop or LAN fallback.
void InputBluetooth::Cancel() {
  ++generation_;
  search_ = 0;
  selected_ = 0;
}

// Accept a paired incoming socket while dialing. Windows yields to an
// incoming Mac connection if both desktops auto-connect at the same time.
void InputBluetooth::Run() {
  WSADATA data{};
  if (WSAStartup(MAKEWORD(2, 2), &data)) { stop_ = true; search_ = -2; return; }
  SOCKADDR_BTH local{};
  SOCKET server = Listen(local);
  SOCKET link = INVALID_SOCKET;
  uint64_t serial = 0;
  uint64_t epoch = 0;
  ULONGLONG deadline = 0;
  std::vector<BTH_ADDR> candidates;
  RadioBuffer buffers;
  HANDLE timer = CreateWaitableTimerExW(nullptr, nullptr, CREATE_WAITABLE_TIMER_HIGH_RESOLUTION,
                                       TIMER_ALL_ACCESS);
  while (!stop_) {
    if (serial != 0) {
      if (!buffers.Pump(link, api_, owner_, serial)) {
        api_.close_radio(owner_, serial);
        serial = 0;
        Drop(link);
      }
    } else {
      if (epoch != generation_) {
        epoch = generation_;
        Drop(link);
        candidates.clear();
        deadline = 0;
      }
      const int current = api_.status(owner_);
      if (current == -1) break;
      if (current >= 2) {
        Drop(link);
        search_ = 0;
      } else {
        SOCKET incoming = server == INVALID_SOCKET ? INVALID_SOCKET : accept(server, nullptr, nullptr);
        if (incoming != INVALID_SOCKET) {
          u_long nonblocking = 1;
          if (ioctlsocket(incoming, FIONBIO, &nonblocking)) Drop(incoming);
        }
        bool outgoing = true;
        bool ready = false;
        if (incoming != INVALID_SOCKET) {
          Drop(link);
          link = incoming;
          outgoing = false;
          ready = true;
        } else if (search_ == 2) {
          const auto now = GetTickCount64();
          if (!deadline) {
            if (server == INVALID_SOCKET) server = Listen(local);
            candidates = Computers(selected_.load());
            deadline = now + 6000;
          }
          if (now >= deadline || (link == INVALID_SOCKET && candidates.empty())) {
            Drop(link);
            search_ = -2;
          } else if (link == INVALID_SOCKET) {
            SOCKADDR_BTH address{};
            address.addressFamily = AF_BTH;
            address.btAddr = candidates.back();
            candidates.pop_back();
            address.serviceClassId = kService;
            link = RadioSocket();
            if (link != INVALID_SOCKET &&
                connect(link, reinterpret_cast<sockaddr*>(&address), sizeof(address)) == SOCKET_ERROR &&
                WSAGetLastError() != WSAEWOULDBLOCK) Drop(link);
          } else {
            const int result = Connected(link);
            if (result < 0) Drop(link);
            ready = result > 0;
          }
        }
        if (ready && epoch == generation_ && !stop_) {
          serial = api_.open_radio(owner_, outgoing);
          if (!serial) Drop(link);
          search_ = serial ? 0 : -2;
          buffers = {};
        }
      }
    }
    // A high-resolution timer avoids the system's coarse Sleep(1) quantum.
    if (timer && serial) {
      LARGE_INTEGER due{};
      due.QuadPart = -10000;
      SetWaitableTimer(timer, &due, 0, nullptr, nullptr, FALSE);
      WaitForSingleObject(timer, 10);
    } else {
      Sleep(serial ? 1 : 10);
    }
  }
  if (serial) api_.close_radio(owner_, serial);
  Drop(link);
  if (server != INVALID_SOCKET) Publish(local, RNRSERVICE_DELETE);
  Drop(server);
  if (timer) CloseHandle(timer);
  WSACleanup();
}
