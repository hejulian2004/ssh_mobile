import 'package:app_ui/app_ui.dart' show AppTextSize;
import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../../../../domain/lan_share_ports.dart';
import '../../../../services/lan_share/lan_share_models.dart';
import '../../viewmodels/lan_share_viewmodel.dart';
import '../../viewmodels/lan_ui_outcome.dart';

/// 本机媒体发送失败或取消时，显示失败状态和可重试操作。
class LanOutgoingFileStatus extends StatelessWidget {
  const LanOutgoingFileStatus({
    super.key,
    required this.message,
    required this.strings,
    required this.foreground,
    required this.onRetry,
  });

  final LanMessage message;
  final LanShareStrings strings;
  final Color foreground;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    if (!showsOutgoingFileFailure(message)) return const SizedBox.shrink();
    final path = message.localPath;
    final sourceExists =
        path != null && path.isNotEmpty && File(path).existsSync();
    final canRetry = canRetryOutgoingLanFile(
      message,
      sourceExists: sourceExists,
    );
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.error_rounded, size: 14, color: foreground),
          const SizedBox(width: 4),
          Text(
            strings.lanShareFailed,
            style: TextStyle(fontSize: AppTextSize.caption, color: foreground),
          ),
          if (canRetry) ...[
            const SizedBox(width: 4),
            TextButton(
              onPressed: onRetry,
              style: TextButton.styleFrom(
                foregroundColor: foreground,
                minimumSize: const Size(0, 28),
                padding: const EdgeInsets.symmetric(horizontal: 8),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              child: Text(strings.retry),
            ),
          ],
        ],
      ),
    );
  }
}

/// 一次本机媒体重试需要的界面和消息。发现记录是可选的另一条路径。
final class LanOutgoingRetryTarget {
  const LanOutgoingRetryTarget({
    required this.context,
    required this.strings,
    required this.viewModel,
    required this.message,
  });

  final BuildContext context;
  final LanShareStrings strings;
  final LanShareViewModel viewModel;
  final LanMessage message;
}

/// 重发一条已经结束的本机媒体消息，并把即时失败显示出来。
Future<void> retryOutgoingLanFile(
  LanOutgoingRetryTarget target, {
  LanDiscoveredPeer? discovery,
}) async {
  final result = await lanUiIgnored(
    target.viewModel.retryOutgoingFile(target.message, discovery: discovery),
  );
  if (!target.context.mounted || result.failure == null) return;
  final failure = result.failure!;
  ScaffoldMessenger.of(target.context).showSnackBar(
    SnackBar(
      // ui-consistency: allow raw-ui-copy: Already localized notice joined to runtime failure detail.
      content: Text('${target.strings.lanShareFailed}: ${failure.message}'),
    ),
  );
}
