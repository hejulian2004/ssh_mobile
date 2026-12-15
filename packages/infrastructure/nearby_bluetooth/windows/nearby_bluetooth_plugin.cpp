// Per-engine WinRT BLE watcher and optional GATT publisher for Flutter desktop.
#include "include/nearby_bluetooth/nearby_bluetooth_plugin_c_api.h"
#include <flutter/method_channel.h>
#include <flutter/plugin_registrar_windows.h>
#include <flutter/standard_method_codec.h>
#include <winrt/Windows.Foundation.h>
#include <winrt/Windows.Foundation.Collections.h>
#include <winrt/Windows.Devices.Bluetooth.h>
#include <winrt/Windows.Devices.Bluetooth.Advertisement.h>
#include <winrt/Windows.Devices.Bluetooth.GenericAttributeProfile.h>
#include <winrt/Windows.Storage.Streams.h>
#include "nearby_hotspot.h"
#include <chrono>
#include <map>
#include <mutex>
#include <memory>
#include <vector>

namespace {
using namespace winrt::Windows::Devices::Bluetooth;
using namespace winrt::Windows::Devices::Bluetooth::Advertisement;
using namespace winrt::Windows::Devices::Bluetooth::GenericAttributeProfile;
using namespace winrt::Windows::Storage::Streams;
using Value = flutter::EncodableValue;
using Map = flutter::EncodableMap;
using Bytes = std::vector<uint8_t>;
using Clock = std::chrono::steady_clock;
using Channel = flutter::MethodChannel<Value>;
const winrt::guid service{"343654ca-f0a9-49fd-90ab-4bd98149aa21"};
const winrt::guid field{"343654ca-f0a9-49fd-90ab-4bd98149aa22"};
const UINT ready = RegisterWindowMessageW(L"SSHMobile.Nearby.Bluetooth.Ready");

struct Radio {
  int generation;
  HWND window;
  std::mutex lock;
  bool active = true;
  int pending = 0;
  std::map<uint64_t, Clock::time_point> cooldown;
  std::vector<Value> queue;
  BluetoothLEAdvertisementWatcher watcher{nullptr};
  GattServiceProvider publisher{nullptr};

  /// Queue bounded events for the platform thread without transferring pointers.
  void Emit(Value value) {
    std::lock_guard guard(lock);
    if (!active || queue.size() >= 32) return;
    queue.push_back(std::move(value));
    PostMessageW(window, ready, 0, 0);
  }

  /// Stop only this generation, ignoring late callbacks.
  void Stop() {
    BluetoothLEAdvertisementWatcher scan{nullptr};
    GattServiceProvider server{nullptr};
    {
      std::lock_guard guard(lock);
      active = false;
      scan = std::move(watcher);
      server = std::move(publisher);
      queue.clear();
    }
    try { if (scan) scan.Stop(); } catch (...) {}
    try { if (server) server.StopAdvertising(); } catch (...) {}
  }
};

/// WinRT owns the asynchronous operation. Keep at most four reads in flight.
winrt::fire_and_forget Read(std::shared_ptr<Radio> radio, uint64_t address) {
  {
    std::lock_guard guard(radio->lock);
    const auto now = Clock::now();
    std::erase_if(radio->cooldown, [now](const auto& item) { return item.second < now; });
    if (!radio->active || radio->pending >= 4 || radio->cooldown.size() >= 32 ||
        radio->cooldown.contains(address)) co_return;
    radio->cooldown[address] = now + std::chrono::seconds(10);
    ++radio->pending;
  }
  BluetoothLEDevice device{nullptr};
  try {
    device = co_await BluetoothLEDevice::FromBluetoothAddressAsync(address);
    if (device) {
      const auto mode = BluetoothCacheMode::Uncached;
      auto services = co_await device.GetGattServicesForUuidAsync(service, mode);
      if (services.Status() == GattCommunicationStatus::Success && services.Services().Size()) {
        auto record = services.Services().GetAt(0);
        auto fields = co_await record.GetCharacteristicsForUuidAsync(field, mode);
        if (fields.Status() == GattCommunicationStatus::Success && fields.Characteristics().Size()) {
          auto result = co_await fields.Characteristics().GetAt(0).ReadValueAsync(mode);
          if (result.Status() == GattCommunicationStatus::Success && result.Value() &&
              result.Value().Length() > 0 && result.Value().Length() <= 512) {
            Bytes data(result.Value().Length());
            DataReader::FromBuffer(result.Value()).ReadBytes(data);
            radio->Emit(Value(std::move(data)));
          }
        }
        record.Close();
      }
    }
  } catch (...) { /* An out-of-range observation expires independently. */ }
  try { if (device) device.Close(); } catch (...) {}
  std::lock_guard guard(radio->lock);
  --radio->pending;
}

/// Publish the static characteristic only on adapters supporting peripheral mode.
winrt::fire_and_forget Publish(std::shared_ptr<Radio> radio, Bytes bytes) {
  try {
    auto adapter = co_await BluetoothAdapter::GetDefaultAsync();
    if (!adapter || !adapter.IsPeripheralRoleSupported()) co_return;
    auto result = co_await GattServiceProvider::CreateAsync(service);
    if (result.Error() != BluetoothError::Success) co_return;
    auto server = result.ServiceProvider();
    DataWriter writer;
    writer.WriteBytes(bytes);
    GattLocalCharacteristicParameters parameters;
    parameters.CharacteristicProperties(GattCharacteristicProperties::Read);
    parameters.ReadProtectionLevel(GattProtectionLevel::Plain);
    parameters.StaticValue(writer.DetachBuffer());
    auto created = co_await server.Service().CreateCharacteristicAsync(field, parameters);
    if (created.Error() != BluetoothError::Success) co_return;
    GattServiceProviderAdvertisingParameters options;
    options.IsConnectable(true);
    options.IsDiscoverable(true);
    std::lock_guard guard(radio->lock);
    if (!radio->active) co_return;
    server.StartAdvertising(options);
    radio->publisher = server;
  } catch (...) { /* Scanning remains available on central-only radios. */ }
}

/// Use a registered window message to marshal WinRT callbacks to the engine.
class Nearby final : public flutter::Plugin {
 public:
  /// Bind a single instance to the registrar's main window.
  explicit Nearby(flutter::PluginRegistrarWindows* registrar)
      : registrar_(registrar), hotspot_(registrar), channel_(registrar->messenger(), "ssh_mobile/nearby",
                                       &flutter::StandardMethodCodec::GetInstance()) {
    delegate_ = registrar_->RegisterTopLevelWindowProcDelegate(
        [this](HWND, UINT message, WPARAM, LPARAM) -> std::optional<LRESULT> {
          if (message == ready) Drain();
          return std::nullopt;
        });
    channel_.SetMethodCallHandler([this](const auto& call, auto result) {
      try {
        const auto& args = std::get<Map>(*call.arguments());
        const int id = std::get<int32_t>(args.at(Value("generation")));
        if (call.method_name() == "stop") {
          if (radio_ && radio_->generation == id) Stop();
        } else if (call.method_name() == "start") {
          auto bytes = std::get<Bytes>(args.at(Value("value")));
          if (bytes.empty() || bytes.size() > 512) return result->Error("invalid");
          Stop();
          radio_ = std::make_shared<Radio>();
          radio_->generation = id;
          radio_->window = GetAncestor(registrar_->GetView()->GetNativeWindow(), GA_ROOT);
          auto watcher = BluetoothLEAdvertisementWatcher();
          watcher.ScanningMode(BluetoothLEScanningMode::Active);
          watcher.AdvertisementFilter().Advertisement().ServiceUuids().Append(service);
          std::weak_ptr<Radio> weak = radio_;
          watcher.Received([weak](auto const&, auto const& event) {
            if (auto owner = weak.lock()) Read(owner, event.BluetoothAddress());
          });
          watcher.Stopped([weak](auto const&, auto const& event) {
            if (auto owner = weak.lock()) {
              owner->Emit(Value(event.Error() == BluetoothError::RadioNotAvailable
                                    ? "disabled" : "unavailable"));
            }
          });
          radio_->watcher = watcher;
          watcher.Start();
          Publish(radio_, std::move(bytes));
        } else return result->NotImplemented();
        result->Success();
      } catch (...) {
        Stop();
        result->Error("unavailable");
      }
    });
  }

  /// Remove message handlers before the engine destroys its messenger.
  ~Nearby() override {
    Stop();
    registrar_->UnregisterTopLevelWindowProcDelegate(delegate_);
    channel_.SetMethodCallHandler(nullptr);
  }

 private:
  /// Deliver only the current generation's observations.
  void Drain() {
    auto owner = radio_;
    if (!owner) return;
    std::vector<Value> events;
    {
      std::lock_guard guard(owner->lock);
      events.swap(owner->queue);
    }
    for (auto& value : events) {
      const auto name = std::holds_alternative<Bytes>(value) ? "found" : "error";
      channel_.InvokeMethod(name, std::make_unique<Value>(Map{
          {Value("generation"), Value(owner->generation)}, {Value("value"), std::move(value)}}));
    }
  }

  /// The shared radio object may outlive the plugin while reads finish.
  void Stop() {
    if (radio_) radio_->Stop();
    radio_.reset();
  }

  flutter::PluginRegistrarWindows* registrar_;
  nearby::Hotspot hotspot_;
  Channel channel_;
  int delegate_;
  std::shared_ptr<Radio> radio_;
};
}  // namespace

/// Generated Flutter registration entry.
void NearbyBluetoothPluginCApiRegisterWithRegistrar(FlutterDesktopPluginRegistrarRef registrar) {
  auto manager = flutter::PluginRegistrarManager::GetInstance();
  auto windows = manager->GetRegistrar<flutter::PluginRegistrarWindows>(registrar);
  windows->AddPlugin(std::make_unique<Nearby>(windows));
}
