// Optional ayatana-appindicator3 tray menu for Linux with graceful fallback
// when no indicator library or status-notifier daemon is available.

#ifndef DESKTOP_INPUT_SHARING_LINUX_TRAY_H_
#define DESKTOP_INPUT_SHARING_LINUX_TRAY_H_

#include <gtk/gtk.h>

#include <functional>
#include <string>

#ifdef HAVE_AYATANA_APPINDICATOR
#include <libayatana-appindicator/app-indicator.h>
#endif

namespace desktop_input_sharing {

/// Host callbacks triggered by Linux tray menu actions.
struct LinuxTrayCallbacks {
  std::function<void()> on_open;
  std::function<void()> on_toggle;
  std::function<void()> on_stop;
  std::function<void()> on_retry;
  std::function<void()> on_quit;
};

/// Owns the optional AppIndicator tray item and localized GTK menu.
class LinuxTray {
 public:
  /// Creates a tray controller invoking [callbacks] on menu selection.
  explicit LinuxTray(LinuxTrayCallbacks callbacks);

  /// Destroys menu widgets and releases indicator references.
  ~LinuxTray();

  /// Updates the app display name shown in menu actions and tooltips.
  void Configure(const std::string& app_name, const std::string& app_name_zh);

  /// Rebuilds menu state and tooltip to reflect the active sharing phase.
  void Update(int32_t phase, bool reconnecting);

 private:
  /// Detects whether the current locale prefers Simplified Chinese.
  static bool DetectChinese();

  /// Returns a localized tooltip matching [phase] and [reconnecting].
  std::string Tooltip(int32_t phase, bool reconnecting) const;

  LinuxTrayCallbacks callbacks_;
  bool chinese_ = false;
  std::string app_name_ = "SSH Mobile";
  std::string app_name_zh_ = "SSH Mobile";
  GtkWidget* menu_ = nullptr;
#ifdef HAVE_AYATANA_APPINDICATOR
  AppIndicator* indicator_ = nullptr;
#endif
};

}  // namespace desktop_input_sharing

#endif  // DESKTOP_INPUT_SHARING_LINUX_TRAY_H_
