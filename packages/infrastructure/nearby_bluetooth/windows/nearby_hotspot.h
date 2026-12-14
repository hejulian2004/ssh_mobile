// A self-contained, per-engine Wi-Fi Direct legacy AP reservation.
#pragma once
#include <flutter/method_channel.h>
#include <flutter/plugin_registrar_windows.h>
#include <flutter/standard_method_codec.h>
#include <winrt/Windows.Devices.WiFiDirect.h>
#include <winrt/Windows.Security.Credentials.h>
#include <winrt/Windows.Security.Cryptography.h>
#include <winrt/Windows.Storage.Streams.h>

namespace nearby {
using namespace winrt::Windows::Devices::WiFiDirect;
using winrt::Windows::Security::Cryptography::CryptographicBuffer;
using V = flutter::EncodableValue;

/// Windows owns the group. Never change the user's Mobile Hotspot settings.
class Hotspot {
 public:
  /// Marshal state changes to Flutter's UI thread without sending credentials in messages.
  explicit Hotspot(flutter::PluginRegistrarWindows* registrar)
      : registrar_(registrar),
        channel_(registrar->messenger(), "ssh_mobile/nearby_network",
                 &flutter::StandardMethodCodec::GetInstance()) {
    delegate_ = registrar->RegisterTopLevelWindowProcDelegate(
        [this](HWND, UINT msg, WPARAM id, LPARAM) -> std::optional<LRESULT> {
          if (msg == message_ && id == current_ && publisher_) Status();
          return std::nullopt;
        });
    channel_.SetMethodCallHandler([this](const auto& call, auto reply) {
      if (!call.arguments() || !std::holds_alternative<int32_t>(*call.arguments())) {
        return reply->Error("invalid");
      }
      int id = std::get<int32_t>(*call.arguments());
      if (call.method_name() == "release") {
        if (current_ == static_cast<WPARAM>(id)) Stop();
        return reply->Success();
      }
      if (call.method_name() != "create") return reply->NotImplemented();
      if (publisher_) return reply->Error("busy");
      pending_ = std::move(reply);
      current_ = id;
      try {
        auto window = GetAncestor(registrar_->GetView()->GetNativeWindow(), GA_ROOT);
        publisher_ = WiFiDirectAdvertisementPublisher();
        auto ad = publisher_.Advertisement();
        ad.IsAutonomousGroupOwnerEnabled(true);
        auto settings = ad.LegacySettings();
        settings.IsEnabled(true);
        settings.Ssid(winrt::to_hstring("DIRECT-" + RandomHex(2) + "-SSHMobile"));
        winrt::Windows::Security::Credentials::PasswordCredential key;
        key.Password(winrt::to_hstring(RandomHex(16)));
        settings.Passphrase(key);
        publisher_.StatusChanged([window, id, msg = message_](auto const&, auto const&) {
          PostMessageW(window, msg, id, 0);
        });
        publisher_.Start();
      } catch (...) { Stop(); }
    });
  }

  /// Release only this engine's reservation.
  ~Hotspot() {
    registrar_->UnregisterTopLevelWindowProcDelegate(delegate_);
    channel_.SetMethodCallHandler(nullptr);
    Stop();
  }

 private:
  /// Generate distinct temporary credentials for each advertising generation.
  static std::string RandomHex(uint32_t count) {
    return winrt::to_string(CryptographicBuffer::EncodeToHexString(
        CryptographicBuffer::GenerateRandom(count)));
  }

  /// Do not expose a password until the publisher confirms the network.
  void Status() {
    try {
      auto status = publisher_.Status();
      if (status == WiFiDirectAdvertisementPublisherStatus::Started) {
        if (pending_) {
          auto settings = publisher_.Advertisement().LegacySettings();
          pending_->Success(V(flutter::EncodableMap{
              {V("ssid"), V(winrt::to_string(settings.Ssid()))},
              {V("password"), V(winrt::to_string(settings.Passphrase().Password()))}}));
          pending_.reset();
        }
        return;
      }
      if (status == WiFiDirectAdvertisementPublisherStatus::Created) return;
    } catch (...) {}
    if (!pending_) channel_.InvokeMethod("lost", std::make_unique<V>(static_cast<int32_t>(current_)));
    Stop();
  }

  /// Invalidate callback correlation before stopping the group.
  void Stop() {
    current_ = 0;
    if (pending_) {
      pending_->Error("unavailable");
      pending_.reset();
    }
    try { if (publisher_) publisher_.Stop(); } catch (...) {}
    publisher_ = nullptr;
  }
  flutter::PluginRegistrarWindows* registrar_;
  flutter::MethodChannel<V> channel_;
  const UINT message_ = RegisterWindowMessageW(L"SSHMobile.Nearby.Hotspot.State");
  WPARAM current_ = 0;
  int delegate_;
  WiFiDirectAdvertisementPublisher publisher_{nullptr};
  std::unique_ptr<flutter::MethodResult<V>> pending_;
};
}  // namespace nearby
