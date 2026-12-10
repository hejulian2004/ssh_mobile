/// 确认框共用的四段文案。倒计时和必填文本由各自对话框单独接收。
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
