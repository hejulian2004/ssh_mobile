// Implementation of the optional Linux AppIndicator tray menu.

#include "linux_tray.h"

#include <cstdlib>
#include <cstring>

namespace desktop_input_sharing {
namespace {

/// Invokes a heap-allocated std::function when a GtkMenuItem activates.
void OnMenuItemActivate(GtkMenuItem*, gpointer user_data) {
  auto* fn = static_cast<std::function<void()>*>(user_data);
  if (fn && *fn) (*fn)();
}

/// Frees a heap-allocated callback when the menu item is destroyed.
void DestroyCallback(gpointer user_data, GClosure*) {
  delete static_cast<std::function<void()>*>(user_data);
}

/// Appends one labeled item bound to [callback] into [menu].
void AddMenuItem(GtkWidget* menu, const std::string& label,
                 std::function<void()> callback, bool sensitive = true) {
  GtkWidget* item = gtk_menu_item_new_with_label(label.c_str());
  gtk_widget_set_sensitive(item, sensitive ? TRUE : FALSE);
  if (sensitive && callback) {
    auto* copy = new std::function<void()>(std::move(callback));
    g_signal_connect_data(item, "activate", G_CALLBACK(OnMenuItemActivate),
                          copy, DestroyCallback, static_cast<GConnectFlags>(0));
  }
  gtk_menu_shell_append(GTK_MENU_SHELL(menu), item);
  gtk_widget_show(item);
}

}  // namespace

/// Initializes the AppIndicator handle when compiled with ayatana support.
LinuxTray::LinuxTray(LinuxTrayCallbacks callbacks)
    : callbacks_(std::move(callbacks)), chinese_(DetectChinese()) {
#ifdef HAVE_AYATANA_APPINDICATOR
  indicator_ = app_indicator_new("flow-link-input", "input-keyboard",
                                 APP_INDICATOR_CATEGORY_APPLICATION_STATUS);
  app_indicator_set_status(indicator_, APP_INDICATOR_STATUS_ACTIVE);
#endif
  Update(-1, false);
}

/// Releases the GTK menu and indicator references.
LinuxTray::~LinuxTray() {
  if (menu_) {
    gtk_widget_destroy(menu_);
    menu_ = nullptr;
  }
#ifdef HAVE_AYATANA_APPINDICATOR
  if (indicator_) {
    g_object_unref(indicator_);
    indicator_ = nullptr;
  }
#endif
}

/// Checks `LC_ALL`, `LC_MESSAGES`, and `LANG` for a Chinese locale prefix.
bool LinuxTray::DetectChinese() {
  const char* vars[] = {"LC_ALL", "LC_MESSAGES", "LANG"};
  for (const char* name : vars) {
    const char* value = std::getenv(name);
    if (value && std::strncmp(value, "zh", 2) == 0) return true;
  }
  return false;
}

/// Updates stored English and Chinese display labels and refreshes the menu.
void LinuxTray::Configure(const std::string& app_name,
                          const std::string& app_name_zh) {
  if (!app_name.empty()) app_name_ = app_name;
  if (!app_name_zh.empty()) app_name_zh_ = app_name_zh;
  Update(-1, false);
}

/// Produces a concise localized tooltip describing current sharing state.
std::string LinuxTray::Tooltip(int32_t phase, bool reconnecting) const {
  const std::string& name = chinese_ ? app_name_zh_ : app_name_;
  if (reconnecting && !(phase >= 3 && phase <= 7)) {
    return chinese_ ? "正在自动重连键鼠共享…" : "Reconnecting keyboard & mouse…";
  }
  if (phase == 5) {
    return chinese_ ? "键鼠正在控制另一台电脑" : "Controlling the other computer";
  }
  if (phase == 6) {
    return chinese_ ? "本机正在接收共享键鼠"
                    : "Receiving shared keyboard and mouse";
  }
  return chinese_ ? (name + " 键鼠共享") : (name + " Keyboard & Mouse");
}

/// Rebuilds the GTK context menu reflecting current session flags.
void LinuxTray::Update(int32_t phase, bool reconnecting) {
#ifdef HAVE_AYATANA_APPINDICATOR
  if (!indicator_) return;
  if (menu_) {
    gtk_widget_destroy(menu_);
    menu_ = nullptr;
  }
  const std::string& name = chinese_ ? app_name_zh_ : app_name_;
  const bool active = phase >= 3 && phase <= 7;
  const bool retrying = !active && (phase == 2 || reconnecting);

  menu_ = gtk_menu_new();
  AddMenuItem(menu_, (chinese_ ? "打开 " : "Open ") + name, callbacks_.on_open);
  if (active) {
    AddMenuItem(menu_,
                chinese_ ? "关闭键鼠共享" : "Stop Keyboard & Mouse Sharing",
                callbacks_.on_stop);
  } else if (retrying) {
    AddMenuItem(menu_, chinese_ ? "正在自动重连…" : "Reconnecting automatically…",
                nullptr, false);
    AddMenuItem(menu_, chinese_ ? "立即重试连接" : "Retry Now",
                callbacks_.on_retry);
    AddMenuItem(menu_, chinese_ ? "停止自动重连" : "Stop Auto-Reconnect",
                callbacks_.on_stop);
  } else {
    AddMenuItem(menu_,
                chinese_ ? "开启键鼠共享" : "Start Keyboard & Mouse Sharing",
                callbacks_.on_toggle);
  }
  GtkWidget* sep = gtk_separator_menu_item_new();
  gtk_menu_shell_append(GTK_MENU_SHELL(menu_), sep);
  gtk_widget_show(sep);
  AddMenuItem(menu_, (chinese_ ? "退出 " : "Quit ") + name, callbacks_.on_quit);

  app_indicator_set_menu(indicator_, GTK_MENU(menu_));
  app_indicator_set_title(indicator_, Tooltip(phase, reconnecting).c_str());
#else
  (void)phase;
  (void)reconnecting;
#endif
}

}  // namespace desktop_input_sharing
