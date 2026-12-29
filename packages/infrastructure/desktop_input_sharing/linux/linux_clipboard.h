// GTK clipboard adapter tracking a monotonic change sequence and supporting
// UTF-8 text, PNG images (<= 32 MiB), and local regular file URI lists.

#ifndef DESKTOP_INPUT_SHARING_LINUX_CLIPBOARD_H_
#define DESKTOP_INPUT_SHARING_LINUX_CLIPBOARD_H_

#include <flutter_linux/flutter_linux.h>
#include <gtk/gtk.h>

#include <cstdint>
#include <string>
#include <vector>

namespace desktop_input_sharing {

/// Bridges GtkClipboard operations to the input-sharing MethodChannel contract.
class LinuxClipboard {
 public:
  /// Attaches an owner-change listener to the default GTK selection clipboard.
  LinuxClipboard();

  /// Disconnects clipboard listeners before destruction.
  ~LinuxClipboard();

  /// Returns the current synthetic monotonic clipboard change counter.
  int64_t Sequence() const { return sequence_; }

  /// Builds a MethodChannel snapshot map, skipping payload extraction when
  /// [last_seq] matches the current sequence.
  FlValue* ReadSnapshot(bool has_last_seq, int64_t last_seq);

  /// Replaces the clipboard with UTF-8 [text] and returns the new sequence.
  int64_t WriteText(const std::string& text);

  /// Replaces the clipboard with PNG [bytes] and returns the new sequence.
  int64_t WriteImage(const uint8_t* bytes, size_t length);

  /// Replaces the clipboard with local file [paths] and returns the new sequence.
  int64_t WriteFiles(const std::vector<std::string>& paths);

 private:
  /// Bumps [sequence_] when another client updates the X11 clipboard.
  static void OnOwnerChange(GtkClipboard* clipboard, GdkEvent* event,
                            gpointer user_data);

  GtkClipboard* clipboard_ = nullptr;
  gulong owner_change_handler_ = 0;
  int64_t sequence_ = 1;
};

}  // namespace desktop_input_sharing

#endif  // DESKTOP_INPUT_SHARING_LINUX_CLIPBOARD_H_
