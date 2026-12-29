// Registers the Linux desktop input sharing plugin, bridges MethodChannel
// calls to LinuxInputBackend/LinuxClipboard/LinuxTray, and hides on close.

#include "include/desktop_input_sharing/desktop_input_sharing_plugin.h"

#include <flutter_linux/flutter_linux.h>
#include <gtk/gtk.h>

#include <cstring>
#include <memory>
#include <string>
#include <unordered_map>
#include <vector>

#include "linux_clipboard.h"
#include "linux_input_backend.h"
#include "linux_input_utils.h"
#include "linux_tray.h"
#include "x11_input_backend.h"

#define DESKTOP_INPUT_SHARING_PLUGIN(obj)                                     \
  (G_TYPE_CHECK_INSTANCE_CAST((obj), desktop_input_sharing_plugin_get_type(), \
                              DesktopInputSharingPlugin))

struct _DesktopInputSharingPlugin {
  GObject parent_instance;
  FlMethodChannel* channel;
  GtkWindow* window;
  gulong delete_handler;
  guint tray_timer_id;
  bool keep_alive_reconnecting;
  std::unique_ptr<desktop_input_sharing::LinuxInputBackend> backend;
  std::unique_ptr<desktop_input_sharing::LinuxClipboard> clipboard;
  std::unique_ptr<desktop_input_sharing::LinuxTray> tray;
};

G_DEFINE_TYPE(DesktopInputSharingPlugin, desktop_input_sharing_plugin,
              g_object_get_type())

namespace {

/// Looks up an integer value from a Flutter map, returning [fallback] if absent.
int64_t MapInt(FlValue* map, const char* key, int64_t fallback = -1) {
  FlValue* val = fl_value_lookup_string(map, key);
  if (!val || fl_value_get_type(val) != FL_VALUE_TYPE_INT) return fallback;
  return fl_value_get_int(val);
}

/// Looks up a string value from a Flutter map, returning empty when absent.
std::string MapString(FlValue* map, const char* key) {
  FlValue* val = fl_value_lookup_string(map, key);
  if (!val || fl_value_get_type(val) != FL_VALUE_TYPE_STRING) return {};
  return fl_value_get_string(val);
}

/// Brings the host GTK window to the foreground.
void ShowHostWindow(DesktopInputSharingPlugin* self) {
  if (!self->window) return;
  gtk_window_deiconify(self->window);
  gtk_widget_show(GTK_WIDGET(self->window));
  gtk_window_present(self->window);
}

/// Parses and validates `allowedNetworks` CIDR entries into native ABI words.
bool ParseAllowedNetworkWords(FlValue* args, std::vector<int32_t>* out) {
  FlValue* list = fl_value_lookup_string(args, "allowedNetworks");
  if (!list || fl_value_get_type(list) != FL_VALUE_TYPE_LIST) return false;
  const size_t count = fl_value_get_length(list);
  if (count > 8) return false;
  out->clear();
  out->push_back(static_cast<int32_t>(count));
  for (size_t i = 0; i < count; ++i) {
    FlValue* item = fl_value_get_list_value(list, i);
    if (!item || fl_value_get_type(item) != FL_VALUE_TYPE_STRING) return false;
    const auto parsed =
        desktop_input_sharing::ParseAllowedPrefix(fl_value_get_string(item));
    if (!parsed) return false;
    out->push_back(parsed->first);
    out->push_back(parsed->second);
  }
  return true;
}

/// Parses a validated `attach` call map into [LinuxAttachConfig].
bool ParseAttachConfig(FlValue* args,
                       desktop_input_sharing::LinuxAttachConfig* out) {
  if (!args || fl_value_get_type(args) != FL_VALUE_TYPE_MAP) return false;
  const int64_t token = MapInt(args, "owner");
  const int64_t edge = MapInt(args, "edge");
  const int64_t low = MapInt(args, "low");
  const int64_t high = MapInt(args, "high");
  const int64_t shortcuts = MapInt(args, "shortcuts", 0);
  const std::string display = MapString(args, "display");
  FlValue* keys = fl_value_lookup_string(args, "keys");
  if (token <= 0 || edge < 0 || edge > 3 || low < 0 || high <= low ||
      high > 65535 || (shortcuts != 0 && shortcuts != 1) || display.empty() ||
      !keys || fl_value_get_type(keys) != FL_VALUE_TYPE_LIST) {
    return false;
  }
  const size_t key_len = fl_value_get_length(keys);
  if (key_len > 512 || (key_len % 2) != 0) return false;
  out->key_usages.clear();
  for (size_t i = 0; i < key_len; i += 2) {
    FlValue* scan_val = fl_value_get_list_value(keys, i);
    FlValue* usage_val = fl_value_get_list_value(keys, i + 1);
    if (!scan_val || !usage_val ||
        fl_value_get_type(scan_val) != FL_VALUE_TYPE_INT ||
        fl_value_get_type(usage_val) != FL_VALUE_TYPE_INT) {
      return false;
    }
    const int64_t scan = fl_value_get_int(scan_val);
    const int64_t usage = fl_value_get_int(usage_val);
    if (scan < 0 || scan > 0xffff || usage < 4 || usage > 0xe7) return false;
    out->key_usages[static_cast<int32_t>(scan)] = static_cast<int32_t>(usage);
  }
  if (!ParseAllowedNetworkWords(args, &out->allowed_network_words)) return false;
  out->owner = static_cast<uint64_t>(token);
  out->display_id = display;
  out->edge = static_cast<int32_t>(edge);
  out->low = static_cast<int32_t>(low);
  out->high = static_cast<int32_t>(high);
  out->shortcuts = static_cast<int32_t>(shortcuts);
  const int64_t hz = MapInt(args, "pollingRateHz", 1000);
  out->polling_rate_hz = hz > 0 ? static_cast<int32_t>(hz) : 1000;
  return true;
}

/// Refreshes tray menu state periodically while a slot is attached.
gboolean OnTrayTimer(gpointer user_data) {
  auto* self = DESKTOP_INPUT_SHARING_PLUGIN(user_data);
  if (self->backend && self->tray) {
    self->tray->Update(self->backend->Status(), self->keep_alive_reconnecting);
  }
  return G_SOURCE_CONTINUE;
}

/// Hides the window to the tray instead of destroying an active session.
gboolean OnWindowDeleteEvent(GtkWidget* widget, GdkEvent*, gpointer) {
  gtk_widget_hide(widget);
  return TRUE;
}

/// Callback invoked after Dart responds to `trayToggleSharing`.
void OnTrayToggleReply(GObject*, GAsyncResult* res, gpointer user_data) {
  auto* self = DESKTOP_INPUT_SHARING_PLUGIN(user_data);
  g_autoptr(FlMethodResponse) response =
      fl_method_channel_invoke_method_finish(self->channel, res, nullptr);
  bool ok = false;
  if (response && FL_IS_METHOD_SUCCESS_RESPONSE(response)) {
    FlValue* result =
        fl_method_success_response_get_result(FL_METHOD_SUCCESS_RESPONSE(response));
    ok = result && fl_value_get_type(result) == FL_VALUE_TYPE_BOOL &&
         fl_value_get_bool(result);
  }
  if (!ok) ShowHostWindow(self);
}

/// Dispatches all `ssh_mobile/input_sharing` MethodChannel requests on Linux.
void HandleMethodCall(DesktopInputSharingPlugin* self,
                      FlMethodCall* method_call) {
  const gchar* method = fl_method_call_get_name(method_call);
  FlValue* args = fl_method_call_get_args(method_call);
  g_autoptr(FlMethodResponse) response = nullptr;

  if (std::strcmp(method, "configure") == 0) {
    if (args && fl_value_get_type(args) == FL_VALUE_TYPE_MAP && self->tray) {
      self->tray->Configure(MapString(args, "appName"),
                            MapString(args, "appNameZh"));
    }
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(nullptr));
  } else if (std::strcmp(method, "displays") == 0) {
    g_autoptr(FlValue) list = fl_value_new_list();
    for (const auto& d : self->backend->Displays()) {
      FlValue* map = fl_value_new_map();
      fl_value_set_string_take(map, "id", fl_value_new_string(d.id.c_str()));
      fl_value_set_string_take(map, "label",
                               fl_value_new_string(d.label.c_str()));
      fl_value_set_string_take(map, "x", fl_value_new_int(d.rect.x));
      fl_value_set_string_take(map, "y", fl_value_new_int(d.rect.y));
      fl_value_set_string_take(map, "width", fl_value_new_int(d.rect.width));
      fl_value_set_string_take(map, "height", fl_value_new_int(d.rect.height));
      fl_value_set_string_take(map, "widthMm", fl_value_new_int(d.width_mm));
      fl_value_set_string_take(map, "heightMm", fl_value_new_int(d.height_mm));
      fl_value_set_string_take(
          map, "isPrimary",
          fl_value_new_bool(d.rect.x == 0 && d.rect.y == 0));
      fl_value_append_take(list, map);
    }
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(list));
  } else if (std::strcmp(method, "canArrangeDisplays") == 0 ||
             std::strcmp(method, "confirmDisplayArrangement") == 0) {
    // M1 scope: XRandR layout writes are not yet supported on Linux.
    g_autoptr(FlValue) val = fl_value_new_bool(FALSE);
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(val));
  } else if (std::strcmp(method, "applyDisplayArrangement") == 0) {
    g_autoptr(FlValue) val = fl_value_new_string("unsupported");
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(val));
  } else if (std::strcmp(method, "revertDisplayArrangement") == 0) {
    g_autoptr(FlValue) val = fl_value_new_string("none");
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(val));
  } else if (std::strcmp(method, "missingPermissions") == 0) {
    g_autoptr(FlValue) list = fl_value_new_list();
    for (const auto& missing : self->backend->MissingPermissions()) {
      fl_value_append_take(list, fl_value_new_string(missing.c_str()));
    }
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(list));
  } else if (std::strcmp(method, "permitted") == 0 ||
             std::strcmp(method, "requestPermission") == 0) {
    g_autoptr(FlValue) val = fl_value_new_bool(self->backend->Permitted());
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(val));
  } else if (std::strcmp(method, "attach") == 0) {
    desktop_input_sharing::LinuxAttachConfig config;
    const bool ok =
        ParseAttachConfig(args, &config) && self->backend->Attach(config);
    g_autoptr(FlValue) val = fl_value_new_bool(ok);
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(val));
  } else if (std::strcmp(method, "motionStats") == 0) {
    g_autoptr(FlValue) list = fl_value_new_list();
    for (int64_t n : self->backend->TakeMotionStats()) {
      fl_value_append_take(list, fl_value_new_int(n));
    }
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(list));
  } else if (std::strcmp(method, "status") == 0) {
    g_autoptr(FlValue) val = fl_value_new_int(self->backend->Status());
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(val));
  } else if (std::strcmp(method, "enableBluetooth") == 0 ||
             std::strcmp(method, "startBluetooth") == 0) {
    // M1 scope: BlueZ RFCOMM fallback is scheduled for M2.
    g_autoptr(FlValue) val = fl_value_new_bool(FALSE);
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(val));
  } else if (std::strcmp(method, "prepareBluetooth") == 0) {
    g_autoptr(FlValue) val = fl_value_new_string("failed");
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(val));
  } else if (std::strcmp(method, "start") == 0) {
    g_autoptr(FlValue) val = fl_value_new_bool(self->backend->Start());
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(val));
  } else if (std::strcmp(method, "end") == 0) {
    self->backend->End();
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(nullptr));
  } else if (std::strcmp(method, "close") == 0) {
    self->backend->Close();
    if (self->tray) self->tray->Update(-1, self->keep_alive_reconnecting);
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(nullptr));
  } else if (std::strcmp(method, "setKeepAliveState") == 0) {
    if (args && fl_value_get_type(args) == FL_VALUE_TYPE_MAP) {
      FlValue* rec = fl_value_lookup_string(args, "reconnecting");
      if (rec && fl_value_get_type(rec) == FL_VALUE_TYPE_BOOL) {
        self->keep_alive_reconnecting = fl_value_get_bool(rec);
      }
    }
    if (self->tray) {
      self->tray->Update(self->backend->Status(),
                         self->keep_alive_reconnecting);
    }
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(nullptr));
  } else if (std::strcmp(method, "clipboardSequence") == 0) {
    g_autoptr(FlValue) val = fl_value_new_int(self->clipboard->Sequence());
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(val));
  } else if (std::strcmp(method, "clipboardSnapshot") == 0) {
    bool has_seq = false;
    int64_t last_seq = -1;
    if (args && fl_value_get_type(args) == FL_VALUE_TYPE_MAP) {
      FlValue* seq_val = fl_value_lookup_string(args, "lastSeq");
      if (seq_val && fl_value_get_type(seq_val) == FL_VALUE_TYPE_INT) {
        has_seq = true;
        last_seq = fl_value_get_int(seq_val);
      }
    }
    g_autoptr(FlValue) snap = self->clipboard->ReadSnapshot(has_seq, last_seq);
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(snap));
  } else if (std::strcmp(method, "writeClipboardText") == 0) {
    const std::string text =
        (args && fl_value_get_type(args) == FL_VALUE_TYPE_MAP)
            ? MapString(args, "text")
            : std::string();
    g_autoptr(FlValue) seq = fl_value_new_int(self->clipboard->WriteText(text));
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(seq));
  } else if (std::strcmp(method, "writeClipboardImage") == 0) {
    int64_t seq = self->clipboard->Sequence();
    if (args && fl_value_get_type(args) == FL_VALUE_TYPE_MAP) {
      FlValue* bytes = fl_value_lookup_string(args, "bytes");
      if (bytes && fl_value_get_type(bytes) == FL_VALUE_TYPE_UINT8_LIST) {
        seq = self->clipboard->WriteImage(fl_value_get_uint8_list(bytes),
                                          fl_value_get_length(bytes));
      }
    }
    g_autoptr(FlValue) val = fl_value_new_int(seq);
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(val));
  } else if (std::strcmp(method, "writeClipboardFiles") == 0) {
    std::vector<std::string> paths;
    if (args && fl_value_get_type(args) == FL_VALUE_TYPE_MAP) {
      FlValue* list = fl_value_lookup_string(args, "paths");
      if (list && fl_value_get_type(list) == FL_VALUE_TYPE_LIST) {
        const size_t n = fl_value_get_length(list);
        for (size_t i = 0; i < n; ++i) {
          FlValue* item = fl_value_get_list_value(list, i);
          if (item && fl_value_get_type(item) == FL_VALUE_TYPE_STRING) {
            paths.emplace_back(fl_value_get_string(item));
          }
        }
      }
    }
    g_autoptr(FlValue) val =
        fl_value_new_int(self->clipboard->WriteFiles(paths));
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(val));
  } else if (std::strcmp(method, "presentDragOffer") == 0 ||
             std::strcmp(method, "dismissDragOffer") == 0 ||
             std::strcmp(method, "openFolder") == 0) {
    // M1 scope: XDND lazy drag promises are scheduled for M2.
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(nullptr));
  } else {
    response = FL_METHOD_RESPONSE(fl_method_not_implemented_response_new());
  }

  fl_method_call_respond(method_call, response, nullptr);
}

/// Static trampoline forwarding FlMethodChannel calls to [HandleMethodCall].
void MethodCallCb(FlMethodChannel*, FlMethodCall* method_call,
                  gpointer user_data) {
  HandleMethodCall(DESKTOP_INPUT_SHARING_PLUGIN(user_data), method_call);
}

}  // namespace

/// Releases GTK handlers, timer, backend, clipboard, and tray references.
static void desktop_input_sharing_plugin_dispose(GObject* object) {
  auto* self = DESKTOP_INPUT_SHARING_PLUGIN(object);
  if (self->tray_timer_id != 0) {
    g_source_remove(self->tray_timer_id);
    self->tray_timer_id = 0;
  }
  if (self->window && self->delete_handler != 0) {
    g_signal_handler_disconnect(self->window, self->delete_handler);
    self->delete_handler = 0;
  }
  self->backend.reset();
  self->clipboard.reset();
  self->tray.reset();
  g_clear_object(&self->channel);
  G_OBJECT_CLASS(desktop_input_sharing_plugin_parent_class)->dispose(object);
}

/// Initializes GObject class vtable hooks.
static void desktop_input_sharing_plugin_class_init(
    DesktopInputSharingPluginClass* klass) {
  G_OBJECT_CLASS(klass)->dispose = desktop_input_sharing_plugin_dispose;
}

/// Initializes empty plugin fields before registrar setup.
static void desktop_input_sharing_plugin_init(
    DesktopInputSharingPlugin* self) {
  self->channel = nullptr;
  self->window = nullptr;
  self->delete_handler = 0;
  self->tray_timer_id = 0;
  self->keep_alive_reconnecting = false;
}

/// Registers the Linux desktop input sharing plugin with [registrar].
void desktop_input_sharing_plugin_register_with_registrar(
    FlPluginRegistrar* registrar) {
  DesktopInputSharingPlugin* plugin = DESKTOP_INPUT_SHARING_PLUGIN(
      g_object_new(desktop_input_sharing_plugin_get_type(), nullptr));

  plugin->backend = std::make_unique<desktop_input_sharing::X11InputBackend>();
  plugin->clipboard =
      std::make_unique<desktop_input_sharing::LinuxClipboard>();

  g_autoptr(FlStandardMethodCodec) codec = fl_standard_method_codec_new();
  plugin->channel = fl_method_channel_new(
      fl_plugin_registrar_get_messenger(registrar), "ssh_mobile/input_sharing",
      FL_METHOD_CODEC(codec));
  fl_method_channel_set_method_call_handler(
      plugin->channel, MethodCallCb, g_object_ref(plugin), g_object_unref);

  if (FlView* view = fl_plugin_registrar_get_view(registrar)) {
    GtkWidget* top = gtk_widget_get_toplevel(GTK_WIDGET(view));
    if (GTK_IS_WINDOW(top)) {
      plugin->window = GTK_WINDOW(top);
      plugin->delete_handler = g_signal_connect(
          top, "delete-event", G_CALLBACK(OnWindowDeleteEvent), plugin);
    }
  }

  desktop_input_sharing::LinuxTrayCallbacks callbacks;
  callbacks.on_open = [plugin]() { ShowHostWindow(plugin); };
  callbacks.on_toggle = [plugin]() {
    g_autoptr(FlValue) arg = fl_value_new_bool(FALSE);
    fl_method_channel_invoke_method(plugin->channel, "trayToggleSharing", arg,
                                    nullptr, OnTrayToggleReply, plugin);
  };
  callbacks.on_stop = [plugin]() {
    if (plugin->backend) plugin->backend->End();
    fl_method_channel_invoke_method(plugin->channel, "trayStopSharing", nullptr,
                                    nullptr, nullptr, nullptr);
  };
  callbacks.on_retry = [plugin]() {
    fl_method_channel_invoke_method(plugin->channel, "trayRetrySharing",
                                    nullptr, nullptr, nullptr, nullptr);
  };
  callbacks.on_quit = [plugin]() {
    if (plugin->backend) plugin->backend->Close();
    if (plugin->window) gtk_widget_destroy(GTK_WIDGET(plugin->window));
  };
  plugin->tray = std::make_unique<desktop_input_sharing::LinuxTray>(callbacks);
  plugin->tray_timer_id = g_timeout_add(250, OnTrayTimer, plugin);

  g_object_unref(plugin);
}
