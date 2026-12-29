// Implementation of GTK clipboard sequence tracking and text/PNG/file sync.

#include "linux_clipboard.h"

#include <sys/stat.h>

#include <algorithm>
#include <cstring>

#include "linux_input_utils.h"

namespace desktop_input_sharing {
namespace {

constexpr size_t kMaxTextBytes = 256 * 1024;
constexpr size_t kMaxImageBytes = 32 * 1024 * 1024;

/// Returns true only when [path] refers to an existing regular file.
bool IsRegularFile(const std::string& path) {
  struct stat st {};
  return lstat(path.c_str(), &st) == 0 && S_ISREG(st.st_mode);
}

/// Callback supplying `text/uri-list` data for clipboard file writes.
void GetUriListData(GtkClipboard*, GtkSelectionData* selection_data, guint,
                    gpointer user_data) {
  const auto* payload = static_cast<std::string*>(user_data);
  const GdkAtom atom = gdk_atom_intern_static_string("text/uri-list");
  gtk_selection_data_set(
      selection_data, atom, 8,
      reinterpret_cast<const guchar*>(payload->data()),
      static_cast<gint>(payload->size()));
}

/// Frees the heap-allocated URI-list string when clipboard ownership changes.
void ClearUriListData(GtkClipboard*, gpointer user_data) {
  delete static_cast<std::string*>(user_data);
}

}  // namespace

/// Connects to GTK's default clipboard owner-change signal.
LinuxClipboard::LinuxClipboard() {
  clipboard_ = gtk_clipboard_get(GDK_SELECTION_CLIPBOARD);
  if (clipboard_) {
    owner_change_handler_ = g_signal_connect(
        clipboard_, "owner-change", G_CALLBACK(OnOwnerChange), this);
  }
}

/// Disconnects signal handlers safely during plugin shutdown.
LinuxClipboard::~LinuxClipboard() {
  if (clipboard_ && owner_change_handler_ != 0) {
    g_signal_handler_disconnect(clipboard_, owner_change_handler_);
    owner_change_handler_ = 0;
  }
}

/// Increments the synthetic counter whenever clipboard ownership changes.
void LinuxClipboard::OnOwnerChange(GtkClipboard*, GdkEvent*,
                                   gpointer user_data) {
  auto* self = static_cast<LinuxClipboard*>(user_data);
  self->sequence_++;
}

/// Extracts unchanged, files, PNG image, or UTF-8 text clipboard snapshots.
FlValue* LinuxClipboard::ReadSnapshot(bool has_last_seq, int64_t last_seq) {
  FlValue* map = fl_value_new_map();
  fl_value_set_string_take(map, "seq", fl_value_new_int(sequence_));
  if (!clipboard_ || (has_last_seq && last_seq == sequence_)) {
    fl_value_set_string_take(map, "unchanged", fl_value_new_bool(TRUE));
    fl_value_set_string_take(map, "kind", fl_value_new_string("none"));
    return map;
  }
  fl_value_set_string_take(map, "unchanged", fl_value_new_bool(FALSE));

  // Prefer file URIs when present so file copies do not downgrade to filename text.
  const GdkAtom uri_atom = gdk_atom_intern_static_string("text/uri-list");
  if (GtkSelectionData* uri_data =
          gtk_clipboard_wait_for_contents(clipboard_, uri_atom)) {
    const gint len = gtk_selection_data_get_length(uri_data);
    if (len > 0) {
      std::string raw(
          reinterpret_cast<const char*>(gtk_selection_data_get_data(uri_data)),
          static_cast<size_t>(len));
      std::vector<std::string> files;
      for (const auto& path : ParseFileUriList(raw)) {
        if (IsRegularFile(path)) files.push_back(path);
      }
      if (!files.empty()) {
        gtk_selection_data_free(uri_data);
        FlValue* list = fl_value_new_list();
        for (const auto& path : files) {
          fl_value_append_take(list, fl_value_new_string(path.c_str()));
        }
        fl_value_set_string_take(map, "kind", fl_value_new_string("files"));
        fl_value_set_string_take(map, "paths", list);
        return map;
      }
    }
    gtk_selection_data_free(uri_data);
  }

  // Check PNG image payload before plain text.
  if (GdkPixbuf* pixbuf = gtk_clipboard_wait_for_image(clipboard_)) {
    gchar* buffer = nullptr;
    gsize buffer_size = 0;
    const gboolean ok = gdk_pixbuf_save_to_buffer(
        pixbuf, &buffer, &buffer_size, "png", nullptr, nullptr);
    g_object_unref(pixbuf);
    if (ok && buffer && buffer_size > 0 && buffer_size <= kMaxImageBytes) {
      fl_value_set_string_take(map, "kind", fl_value_new_string("image"));
      fl_value_set_string_take(
          map, "bytes",
          fl_value_new_uint8_list(reinterpret_cast<const uint8_t*>(buffer),
                                  buffer_size));
      g_free(buffer);
      return map;
    }
    g_free(buffer);
  }

  if (gchar* text = gtk_clipboard_wait_for_text(clipboard_)) {
    const size_t len = std::strlen(text);
    if (len > 0 && len <= kMaxTextBytes) {
      fl_value_set_string_take(map, "kind", fl_value_new_string("text"));
      fl_value_set_string_take(map, "text", fl_value_new_string(text));
      g_free(text);
      return map;
    }
    g_free(text);
  }

  fl_value_set_string_take(map, "kind", fl_value_new_string("none"));
  return map;
}

/// Writes UTF-8 text and advances [sequence_] so pollers ignore self-writes.
int64_t LinuxClipboard::WriteText(const std::string& text) {
  if (!clipboard_ || text.empty() || text.size() > kMaxTextBytes) {
    return sequence_;
  }
  gtk_clipboard_set_text(clipboard_, text.c_str(),
                         static_cast<gint>(text.size()));
  gtk_clipboard_store(clipboard_);
  return ++sequence_;
}

/// Decodes PNG bytes into a GdkPixbuf and publishes it on the clipboard.
int64_t LinuxClipboard::WriteImage(const uint8_t* bytes, size_t length) {
  if (!clipboard_ || !bytes || length == 0 || length > kMaxImageBytes) {
    return sequence_;
  }
  GInputStream* stream = g_memory_input_stream_new_from_data(
      bytes, static_cast<gssize>(length), nullptr);
  GdkPixbuf* pixbuf = gdk_pixbuf_new_from_stream(stream, nullptr, nullptr);
  g_object_unref(stream);
  if (!pixbuf) return sequence_;
  gtk_clipboard_set_image(clipboard_, pixbuf);
  gtk_clipboard_store(clipboard_);
  g_object_unref(pixbuf);
  return ++sequence_;
}

/// Publishes existing regular files as `text/uri-list` on the GTK clipboard.
int64_t LinuxClipboard::WriteFiles(const std::vector<std::string>& paths) {
  if (!clipboard_ || paths.empty()) return sequence_;
  std::vector<std::string> valid;
  for (const auto& path : paths) {
    if (IsRegularFile(path)) valid.push_back(path);
  }
  if (valid.empty()) return sequence_;
  auto* payload = new std::string(FormatFileUriList(valid));
  GtkTargetEntry target{};
  target.target = const_cast<gchar*>("text/uri-list");
  target.flags = 0;
  target.info = 1;
  if (!gtk_clipboard_set_with_data(clipboard_, &target, 1, GetUriListData,
                                   ClearUriListData, payload)) {
    delete payload;
    return sequence_;
  }
  gtk_clipboard_store(clipboard_);
  return ++sequence_;
}

}  // namespace desktop_input_sharing
