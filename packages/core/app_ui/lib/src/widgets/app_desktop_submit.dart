// 桌面文本输入的回车提交与多行换行处理。
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../utils/responsive.dart';

/// 仅接管子树中文本编辑器的桌面回车，按钮和弹窗保留自己的快捷键。
/// 输入法组词期间交给平台处理，Shift/Ctrl + 回车在多行编辑器内换行。
class AppDesktopSubmit extends StatelessWidget {
  const AppDesktopSubmit({
    super.key,
    required this.onSubmit,
    required this.child,
  });

  final VoidCallback onSubmit;
  final Widget child;

  /// 移动端保留原有软键盘动作。
  @override
  Widget build(BuildContext context) {
    if (!isDesktopInputPlatform()) return child;
    return Focus(
      canRequestFocus: false,
      includeSemantics: false,
      onKeyEvent: _handleKey,
      child: child,
    );
  }

  /// 只处理可编辑文本的回车，并将组词确认留给输入法。
  KeyEventResult _handleKey(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent ||
        (event.logicalKey != LogicalKeyboardKey.enter &&
            event.logicalKey != LogicalKeyboardKey.numpadEnter)) {
      return KeyEventResult.ignored;
    }
    final editor = FocusManager.instance.primaryFocus?.context
        ?.findAncestorStateOfType<EditableTextState>();
    if (editor == null || editor.widget.readOnly) return KeyEventResult.ignored;
    final value = editor.textEditingValue;
    final keyboard = HardwareKeyboard.instance;
    if (!value.composing.isCollapsed ||
        keyboard.isAltPressed ||
        keyboard.isMetaPressed) {
      return KeyEventResult.skipRemainingHandlers;
    }
    if (event is KeyRepeatEvent) return KeyEventResult.handled;
    if (keyboard.isShiftPressed || keyboard.isControlPressed) {
      if (editor.widget.maxLines != 1 && value.selection.isValid) {
        editor.userUpdateTextEditingValue(
          value
              .replaced(value.selection, '\n')
              .copyWith(
                selection: TextSelection.collapsed(
                  offset: value.selection.start + 1,
                ),
              ),
          SelectionChangedCause.keyboard,
        );
      }
    } else {
      onSubmit();
    }
    return KeyEventResult.handled;
  }
}
