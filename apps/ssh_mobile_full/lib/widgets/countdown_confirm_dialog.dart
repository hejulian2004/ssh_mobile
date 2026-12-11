import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

/// Four labels shared by the app confirm dialogs.
/// Countdown seconds and typed text stay on the dialog that needs them.
final class ConfirmDialogCopy {
  const ConfirmDialogCopy({
    required this.title,
    required this.content,
    required this.cancelLabel,
    required this.confirmLabel,
  });

  final String title;
  final String content;
  final String cancelLabel;
  final String confirmLabel;
}

class CountdownConfirmDialog extends StatefulWidget {
  final ConfirmDialogCopy copy;
  final int seconds;

  const CountdownConfirmDialog({
    super.key,
    required this.copy,
    this.seconds = 10,
  });

  static Future<bool> show(
    BuildContext context,
    ConfirmDialogCopy copy, {
    int seconds = 10,
  }) async {
    final result = await showDialog<bool>(
      context: context,
      builder: (context) =>
          CountdownConfirmDialog(copy: copy, seconds: seconds),
    );
    return result ?? false;
  }

  @override
  State<CountdownConfirmDialog> createState() => _CountdownConfirmDialogState();
}

class _CountdownConfirmDialogState extends State<CountdownConfirmDialog> {
  Timer? _timer;
  late int _remainingSeconds;

  bool get _canConfirm => _remainingSeconds <= 0;

  @override
  void initState() {
    super.initState();
    _remainingSeconds = widget.seconds < 0 ? 0 : widget.seconds;
    if (_remainingSeconds > 0) {
      _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
        if (_remainingSeconds <= 1) {
          timer.cancel();
          setState(() => _remainingSeconds = 0);
          return;
        }
        setState(() => _remainingSeconds -= 1);
      });
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final confirmText = _canConfirm
        ? widget.copy.confirmLabel
        : '${widget.copy.confirmLabel} ($_remainingSeconds)';
    return ShadDialog(
      title: Text(widget.copy.title),
      actions: [
        ShadButton.outline(
          onPressed: () => Navigator.pop(context, false),
          child: Text(widget.copy.cancelLabel),
        ),
        ShadButton.destructive(
          onPressed: _canConfirm ? () => Navigator.pop(context, true) : null,
          child: Text(confirmText),
        ),
      ],
      child: Text(widget.copy.content),
    );
  }
}
