import 'package:material_ui/material_ui.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

import 'countdown_confirm_dialog.dart';

class TypedConfirmDialog extends StatefulWidget {
  final ConfirmDialogCopy copy;
  final String requiredText;

  const TypedConfirmDialog({
    super.key,
    required this.copy,
    required this.requiredText,
  });

  static Future<bool> show(
    BuildContext context,
    ConfirmDialogCopy copy, {
    required String requiredText,
  }) async {
    final result = await showDialog<bool>(
      context: context,
      builder: (context) =>
          TypedConfirmDialog(copy: copy, requiredText: requiredText),
    );
    return result ?? false;
  }

  @override
  State<TypedConfirmDialog> createState() => _TypedConfirmDialogState();
}

class _TypedConfirmDialogState extends State<TypedConfirmDialog> {
  late final TextEditingController _controller;

  bool get _matchesRequiredText => _controller.text == widget.requiredText;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController()..addListener(_onTextChanged);
  }

  @override
  void dispose() {
    _controller.removeListener(_onTextChanged);
    _controller.dispose();
    super.dispose();
  }

  void _onTextChanged() {
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    return ShadDialog(
      title: Text(widget.copy.title),
      actions: [
        ShadButton.outline(
          onPressed: () => Navigator.pop(context, false),
          child: Text(widget.copy.cancelLabel),
        ),
        ShadButton.destructive(
          onPressed: _matchesRequiredText
              ? () => Navigator.pop(context, true)
              : null,
          child: Text(widget.copy.confirmLabel),
        ),
      ],
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(widget.copy.content),
          const SizedBox(height: 12),
          ShadInput(
            controller: _controller,
            autofocus: true,
            placeholder: Text(widget.requiredText),
          ),
        ],
      ),
    );
  }
}
