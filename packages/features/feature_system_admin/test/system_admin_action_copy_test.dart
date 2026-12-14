// Regression coverage for system admin action copy.
import 'package:feature_system_admin/src/presentation/views/system_admin_action_copy.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// Exercise system admin action copy behavior and failure cases.
void main() {
  test('retains action, service and file values in localized feedback', () {
    const english = SystemAdminActionCopy(true);
    const chinese = SystemAdminActionCopy(false);

    expect(english.powerExecuted, 'Command executed. Disconnecting...');
    expect(chinese.powerFailed('fixture'), '电源操作执行失败：fixture');
    expect(english.failed('fixture'), 'Failed: fixture');
    expect(chinese.serviceFailed('fixture'), '服务操作失败：fixture');
    expect(english.noServices, 'No services found.');
    expect(chinese.noMatchingServices, '未找到匹配的服务。');
    expect(
      english.confirmService('stop', 'sample'),
      'Are you sure you want to stop service "sample"?',
    );
    expect(chinese.confirmService('stop', 'sample'), '确定要停止服务“sample”吗？');
    expect(chinese.confirmService('disable', 'sample'), '确定要禁用服务“sample”吗？');
    expect(chinese.customDuration('采样间隔'), '自定义采样间隔');
    expect(english.verifyPrivileges, 'Verifying root & sudo privileges');
    expect(chinese.checkingRemotePermissions, '正在检查远程主机的执行权限…');
    expect(english.fileListError('fixture'), 'Error listing files:\nfixture');
    expect(chinese.fileSize('12 KiB'), '大小：12 KiB');
    expect(english.lastModified('today'), 'Last Modified: today');
  });

  testWidgets('uses the active Material locale', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('zh'),
        supportedLocales: const [Locale('en'), Locale('zh')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: Builder(
          builder: (context) =>
              Text(SystemAdminActionCopy.of(context).noServices),
        ),
      ),
    );
    expect(find.text('未找到服务。'), findsOneWidget);
  });
}
