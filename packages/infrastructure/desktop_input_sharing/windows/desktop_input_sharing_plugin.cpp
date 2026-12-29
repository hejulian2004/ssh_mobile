// Windows Flutter plugin host forwarding top-level window close, tray, power,
// and display events into InputSharingChannel without host runner boilerplate.

#include "include/desktop_input_sharing/desktop_input_sharing_plugin_c_api.h"

#include <windows.h>

#include <flutter/plugin_registrar_windows.h>

#include <memory>
#include <optional>

#include "input_sharing_channel.h"

namespace {

/// Owns the plugin lifetime and top-level window-proc delegate for one engine.
class DesktopInputSharingPlugin : public flutter::Plugin {
 public:
  /// Registers the plugin with [registrar] and hooks top-level window messages.
  static void RegisterWithRegistrar(
      flutter::PluginRegistrarWindows* registrar) {
    HWND view_window = registrar->GetView()->GetNativeWindow();
    HWND root_window = GetAncestor(view_window, GA_ROOT);
    if (!root_window) root_window = view_window;
    auto plugin = std::make_unique<DesktopInputSharingPlugin>(
        registrar, root_window);
    registrar->AddPlugin(std::move(plugin));
  }

  /// Creates the underlying [InputSharingChannel] and registers its proc hook.
  DesktopInputSharingPlugin(flutter::PluginRegistrarWindows* registrar,
                            HWND root_window)
      : registrar_(registrar),
        channel_(std::make_unique<InputSharingChannel>(
            root_window, registrar->messenger())) {
    proc_id_ = registrar_->RegisterTopLevelWindowProcDelegate(
        // Route close-to-tray, tray menu, lock, power, and display messages.
        [this](HWND hwnd, UINT message, WPARAM wparam,
               LPARAM lparam) -> std::optional<LRESULT> {
          channel_->EnsureTopLevelWindow(hwnd);
          if (message == WM_CLOSE && channel_->HideWhileSharing()) {
            return 0;
          }
          if (channel_->HandleMessage(message, wparam, lparam)) {
            return 0;
          }
          return std::nullopt;
        });
  }

  /// Unregisters the window-proc delegate before tearing down the channel.
  ~DesktopInputSharingPlugin() override {
    if (proc_id_ >= 0) {
      registrar_->UnregisterTopLevelWindowProcDelegate(proc_id_);
    }
    channel_.reset();
  }

 private:
  flutter::PluginRegistrarWindows* registrar_;
  std::unique_ptr<InputSharingChannel> channel_;
  int proc_id_ = -1;
};

}  // namespace

/// C entry point invoked by Flutter's generated Windows plugin registrant.
void DesktopInputSharingPluginRegisterWithRegistrar(
    FlutterDesktopPluginRegistrarRef registrar) {
  DesktopInputSharingPlugin::RegisterWithRegistrar(
      flutter::PluginRegistrarManager::GetInstance()
          ->GetRegistrar<flutter::PluginRegistrarWindows>(registrar));
}
