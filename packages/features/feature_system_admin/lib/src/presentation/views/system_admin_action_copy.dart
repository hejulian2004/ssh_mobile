// Client support for system admin action copy.
import 'package:material_ui/material_ui.dart';

/// Localized feedback from System Administration operations.
final class SystemAdminActionCopy {
  const SystemAdminActionCopy(this.english);

  factory SystemAdminActionCopy.of(BuildContext context) =>
      SystemAdminActionCopy(
        Localizations.localeOf(context).languageCode != 'zh',
      );

  final bool english;

  /// Localized power executed label.
  String get powerExecuted =>
      english ? 'Command executed. Disconnecting...' : '命令已执行，正在断开连接…';

  /// Localized power failed message.
  String powerFailed(Object error) =>
      english ? 'Failed to execute power action: $error' : '电源操作执行失败：$error';

  /// Localized failed message.
  String failed(Object error) => english ? 'Failed: $error' : '操作失败：$error';

  /// Localized service failed message.
  String serviceFailed(Object error) =>
      english ? 'Action failed: $error' : '服务操作失败：$error';

  /// Localized no services label.
  String get noServices => english ? 'No services found.' : '未找到服务。';

  /// Localized no matching services label.
  String get noMatchingServices =>
      english ? 'No matching services found.' : '未找到匹配的服务。';

  /// Localized confirm service message.
  String confirmService(String action, String service) {
    if (english) return 'Are you sure you want to $action service "$service"?';
    return action == 'stop' ? '确定要停止服务“$service”吗？' : '确定要禁用服务“$service”吗？';
  }

  /// Localized custom duration message.
  String customDuration(String title) =>
      english ? 'Custom $title' : '自定义$title';

  /// Localized verify privileges label.
  String get verifyPrivileges =>
      english ? 'Verifying root & sudo privileges' : '正在验证 root 和 sudo 权限';

  /// Localized checking remote permissions label.
  String get checkingRemotePermissions => english
      ? 'Checking execution permissions on remote host...'
      : '正在检查远程主机的执行权限…';

  /// Localized file list error message.
  String fileListError(Object? error) =>
      english ? 'Error listing files:\n$error' : '无法列出文件：\n$error';

  /// Localized file size message.
  String fileSize(String size) => english ? 'Size: $size' : '大小：$size';

  /// Localized last modified message.
  String lastModified(String value) =>
      english ? 'Last Modified: $value' : '最后修改：$value';
}
