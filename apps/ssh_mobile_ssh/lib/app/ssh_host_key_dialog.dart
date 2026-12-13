// SSH-only App 的 Host Key 确认对话框。
//
// 未知主机默认拒绝。对话框只展示非敏感指纹，不接收或回显密码。

import 'package:app_ui/app_ui.dart' show AppDialog;
import 'package:material_ui/material_ui.dart';
import 'package:ssh_core/ssh_core.dart';

import 'ssh_shell_strings.dart';

/// 没有页面绑定时保持失败关闭的 Host Key 提示入口。
final class SshHostKeyPromptGateway {
  /// 当前页面提供的确认回调。
  Future<bool> Function(SshHostKeyPromptRequest request)? prompt;

  /// 请求用户确认；没有页面回调时拒绝。
  Future<bool> confirm(SshHostKeyPromptRequest request) {
    final callback = prompt;
    if (callback == null) return Future<bool>.value(false);
    return callback(request);
  }
}

/// 展示一次 Host Key 信任确认。关闭对话框或拒绝都返回 false。
Future<bool> showSshHostKeyDialog(
  BuildContext context,
  SshHostKeyPromptRequest request,
) async {
  final SshHostKeyPromptRequest(
    :connectionName,
    :host,
    :port,
    :username,
    :algorithm,
    :fingerprint,
  ) = request;
  final accepted = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (context) {
      final strings = SshShellStrings.of(context);
      return AppDialog.alert(
        title: Text(strings.trustHostKey),
        // ui-consistency: allow raw-ui-copy: Runtime SSH host-key values and technical punctuation only.
        content: Text(
          '$connectionName\n$username@$host:$port\n$algorithm\n$fingerprint',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(strings.reject),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(strings.trust),
          ),
        ],
      );
    },
  );
  return accepted ?? false;
}
