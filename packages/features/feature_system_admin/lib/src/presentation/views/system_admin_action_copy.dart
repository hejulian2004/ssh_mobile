import 'package:material_ui/material_ui.dart';

/// Localized feedback from System Administration operations.
final class SystemAdminActionCopy {
  const SystemAdminActionCopy(this.english);

  factory SystemAdminActionCopy.of(BuildContext context) =>
      SystemAdminActionCopy(
        Localizations.localeOf(context).languageCode != 'zh',
      );

  final bool english;

  String get powerExecuted =>
      english ? 'Command executed. Disconnecting...' : '命令已执行，正在断开连接…';
  String powerFailed(Object error) =>
      english ? 'Failed to execute power action: $error' : '电源操作执行失败：$error';
  String failed(Object error) => english ? 'Failed: $error' : '操作失败：$error';
  String serviceFailed(Object error) =>
      english ? 'Action failed: $error' : '服务操作失败：$error';
  String get noServices => english ? 'No services found.' : '未找到服务。';
  String get noMatchingServices =>
      english ? 'No matching services found.' : '未找到匹配的服务。';
  String confirmService(String action, String service) {
    if (english) return 'Are you sure you want to $action service "$service"?';
    return action == 'stop' ? '确定要停止服务“$service”吗？' : '确定要禁用服务“$service”吗？';
  }

  String customDuration(String title) =>
      english ? 'Custom $title' : '自定义$title';
  String get verifyPrivileges =>
      english ? 'Verifying root & sudo privileges' : '正在验证 root 和 sudo 权限';
  String get checkingRemotePermissions => english
      ? 'Checking execution permissions on remote host...'
      : '正在检查远程主机的执行权限…';
  String fileListError(Object? error) =>
      english ? 'Error listing files:\n$error' : '无法列出文件：\n$error';
  String fileSize(String size) => english ? 'Size: $size' : '大小：$size';
  String lastModified(String value) =>
      english ? 'Last Modified: $value' : '最后修改：$value';
}
