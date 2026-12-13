import 'package:material_ui/material_ui.dart';

import '../theme/app_theme.dart';
import 'app_loading.dart';

/// 连接准备阶段使用的进度 UI 和动画时序工具。
const Duration _connectionProgressAnimationDuration = Duration(
  milliseconds: 180,
);

/// 等待进度框首帧与入场动画完成，避免连接流程抢占 UI 转场。
Future<void> waitForConnectionProgressFrame() async {
  await WidgetsBinding.instance.endOfFrame;
  // Let the entrance animation settle before SSH setup starts.
  await Future<void>.delayed(_connectionProgressAnimationDuration);
  await Future<void>.delayed(const Duration(milliseconds: 16));
}

/// 只移除本次操作的路由，不弹出主机指纹确认或其他页面。
Future<String?> runConnectionProgress(
  BuildContext context, {
  required String title,
  required String message,
  required ({Future<String?> Function() open, VoidCallback cancel}) attempt,
}) async {
  final navigator = Navigator.of(context, rootNavigator: true);
  var finished = false;

  /// 返回键和取消按钮共用一次取消。
  void cancel() {
    if (!finished) attempt.cancel();
  }

  final route = DialogRoute<void>(
    context: context,
    barrierDismissible: false,
    useSafeArea: false,
    builder: (_) => ConnectionProgressDialog(
      title: title,
      message: message,
      onCancel: cancel,
    ),
  );
  navigator.push(route).then((_) => cancel());
  try {
    return await attempt.open();
  } finally {
    finished = true;
    if (route.isActive) navigator.removeRoute(route);
  }
}

/// 只有调用方能够取消实际操作时才允许用户中断。
class ConnectionProgressDialog extends StatelessWidget {
  final String title;
  final String message;
  final VoidCallback? onCancel;

  const ConnectionProgressDialog({
    super.key,
    required this.title,
    required this.message,
    this.onCancel,
  });

  /// 仅替换进度框底板，取消逻辑仍由操作的发起方持有。
  Widget _panel(BuildContext context, Widget content) {
    final colors = Theme.of(context).colorScheme;
    final panel = appSurfaceStyleOf(context)?.overlaySurface(
      context,
      radius: AppTheme.radiusLarge,
      child: Material(type: MaterialType.transparency, child: content),
    );
    return panel ??
        Material(
          color: colors.surface,
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppTheme.radiusLarge),
            side: BorderSide(color: colors.outline, width: 1),
          ),
          child: content,
        );
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return PopScope<dynamic>(
      canPop: false,
      onPopInvokedWithResult: (popped, _) {
        if (!popped) onCancel?.call();
      },
      child: Center(
        child: TweenAnimationBuilder<double>(
          tween: Tween(begin: 0, end: 1),
          duration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : _connectionProgressAnimationDuration,
          curve: Curves.easeOutCubic,
          builder: (context, value, child) {
            return Opacity(
              opacity: value,
              child: Transform.scale(scale: 0.96 + value * 0.04, child: child),
            );
          },
          child: _panel(
            context,
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 300),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(22, 22, 22, 20),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    AppLoadingIndicator(
                      size: 42,
                      strokeWidth: 3,
                      color:
                          Theme.of(
                            context,
                          ).extension<ExtendedColors>()?.success ??
                          AppTheme.terminalGreen,
                    ),
                    const SizedBox(height: 18),
                    Text(
                      title,
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      message,
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        color: colorScheme.onSurface.withValues(alpha: 0.7),
                        height: 1.35,
                      ),
                    ),
                    if (onCancel != null) ...[
                      const SizedBox(height: 12),
                      TextButton(
                        key: const ValueKey('connection-progress-cancel'),
                        onPressed: onCancel,
                        child: Text(
                          MaterialLocalizations.of(context).cancelButtonLabel,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
