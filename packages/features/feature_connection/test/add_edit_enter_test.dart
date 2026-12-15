// 验证 SSH 表单的键盘提交、错误定位和凭据保护。
import 'dart:async';

import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:feature_connection/feature_connection.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

import 'fakes/protected_credentials_fakes.dart';

/// 根据表单字段标识获取实际持有焦点的编辑器。
Finder field(String id) => find.descendant(
  of: find.byWidgetPredicate((w) => w is ShadInputFormField && w.id == id),
  matching: find.byType(EditableText),
);

/// 以较小的窗口打开新增或受保护的编辑页面，模拟屏幕外字段。
Future<ConnectionVerificationFake> openForm(
  WidgetTester tester, {
  ProtectedCredentialFake? protectedEdit,
}) async {
  await tester.binding.setSurfaceSize(const Size(900, 440));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  final repository = ConnectionRepositoryFake();
  final verification = ConnectionVerificationFake();
  final vm = ConnectionViewModel(
    connectionRepository: repository,
    credentialRepository:
        protectedEdit ?? (ProtectedCredentialFake()..protected = false),
    hostKeyRepository: repository,
    runtimePort: ConnectionRuntimeFake(),
    verificationPort: verification,
  );
  addTearDown(vm.dispose);
  await tester.pumpWidget(
    ChangeNotifierProvider.value(
      value: vm,
      child: ShadTheme(
        data: ShadThemeData(brightness: Brightness.light),
        child: MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => Navigator.of(context).push<String>(
                  MaterialPageRoute(
                    builder: (_) => AddEditScreen(
                      editId: protectedEdit != null ? 'server-1' : null,
                    ),
                  ),
                ),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('Open'));
  await tester.pumpAndSettle();
  return verification;
}

/// 滚动到目标输入框并等待校验提示完成布局。
Future<void> fill(WidgetTester tester, String id, String text) async {
  await tester.ensureVisible(field(id));
  await tester.enterText(field(id), text);
  await tester.pumpAndSettle();
}

/// 检查错误提示可见且偏红，同时光标已定位到对应字段。
void expectError(WidgetTester tester, String id, String message) {
  expect(find.text(message).hitTestable(), findsOneWidget);
  expect(
    tester.widget<EditableText>(field(id)).focusNode.hasPrimaryFocus,
    isTrue,
  );
  final error = tester
      .renderObject<RenderParagraph>(find.text(message))
      .text
      .style!
      .color!;
  expect(error.r, greaterThan(error.g));
  expect(error.r, greaterThan(error.b));
}

/// 覆盖普通回车、小键盘、折叠分组和提交期间的重复按键。
void main() {
  final desktop = TargetPlatformVariant.only(TargetPlatform.windows);
  testWidgets('Enter follows missing fields in order and verifies just once', (
    tester,
  ) async {
    final verification = await openForm(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expectError(tester, 'name', '请输入连接名称');
    await fill(tester, 'name', 'Demo');
    expect(find.text('请输入连接名称'), findsNothing);
    // flutter_test has no Windows keyCode for numpad Enter.
    await tester.sendKeyEvent(
      LogicalKeyboardKey.numpadEnter,
      platform: 'linux',
    );
    await tester.pumpAndSettle();
    expectError(tester, 'host', '请输入主机地址');
    await fill(tester, 'host', 'demo.invalid');
    await fill(tester, 'port', '65536');
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expectError(tester, 'port', '请输入 1 到 65535 之间的端口号');
    await fill(tester, 'port', '22');
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expectError(tester, 'username', '请输入用户名');
    await fill(tester, 'username', 'demo');
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expectError(tester, 'password', '密码认证需要输入密码');
    expect(verification.calls, 0);
    await fill(tester, 'password', 'fixture');
    final pending = Completer<void>();
    verification.beforeVerify = () => pending.future;
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(verification.calls, 1);
    pending.complete();
    await tester.pumpAndSettle();
    expect(find.byType(AddEditScreen), findsNothing);
    expect(verification.calls, 1);
  }, variant: desktop);

  testWidgets('save finds offscreen required fields and private key', (
    tester,
  ) async {
    final verification = await openForm(tester);
    await fill(tester, 'host', 'demo.invalid');
    await fill(tester, 'username', 'demo');
    final chip = find.widgetWithText(FilterChip, '私钥');
    await tester.ensureVisible(chip);
    await tester.tap(chip);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('connection-save-button')));
    await tester.pumpAndSettle();
    expectError(tester, 'name', '请输入连接名称');
    await fill(tester, 'name', 'Demo');
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expectError(tester, 'privateKey', '私钥认证需要输入私钥内容');
    expect(verification.calls, 0);
    await fill(tester, 'privateKey', 'fixture');
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(verification.calls, 1);
  }, variant: desktop);

  testWidgets('a collapsed jump host reveals its invalid port on submit', (
    tester,
  ) async {
    final verification = await openForm(tester);
    await fill(tester, 'name', 'Demo');
    await fill(tester, 'host', 'demo.invalid');
    await fill(tester, 'username', 'demo');
    await fill(tester, 'password', 'fixture');
    final header = find.text('跳板机（可选）');
    await tester.ensureVisible(header);
    await tester.tap(header);
    await tester.pumpAndSettle();
    await fill(tester, 'jumpHost', 'jump.invalid');
    await fill(tester, 'jumpPort', '');
    await tester.ensureVisible(header);
    await tester.tap(header);
    await tester.pumpAndSettle();
    expect(field('jumpPort'), findsNothing);
    await fill(tester, 'name', 'Demo');
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(verification.calls, 0);
    expectError(tester, 'jumpPort', '请输入 1 到 65535 之间的端口号');
  }, variant: desktop);

  testWidgets('an incomplete interface selection reopens advanced options', (
    tester,
  ) async {
    final verification = await openForm(tester);
    await fill(tester, 'name', 'Demo');
    await fill(tester, 'host', 'demo.invalid');
    await fill(tester, 'username', 'demo');
    await fill(tester, 'password', 'fixture');
    final header = find.text('高级选项');
    await tester.ensureVisible(header);
    await tester.tap(header);
    await tester.pumpAndSettle();
    final interface = find.text('指定网卡');
    await tester.ensureVisible(interface);
    await tester.tap(interface);
    await tester.pumpAndSettle();
    await tester.ensureVisible(header);
    await tester.tap(header);
    await tester.pumpAndSettle();
    expect(field('outboundInterfaceName'), findsNothing);
    await fill(tester, 'name', 'Demo');
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(verification.calls, 0);
    expectError(tester, 'outboundInterfaceName', '请选择或输入网卡名称（如 en0）');
  }, variant: desktop);

  testWidgets(
    'repeated Enter cannot interrupt a protected edit during commit',
    (tester) async {
      final pending = Completer<void>();
      final credentials = ProtectedCredentialFake()
        ..beforeMutation = () => pending.future;
      final verification = await openForm(tester, protectedEdit: credentials);
      final unlock = find.byKey(const ValueKey('credential-unlock'));
      await tester.ensureVisible(unlock);
      await tester.tap(unlock);
      await tester.pumpAndSettle();
      await fill(tester, 'name', 'Renamed');
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      expect(credentials.protectedWrites, 1);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      pending.complete();
      await tester.pumpAndSettle();
      expect(verification.calls, 1);
      expect(credentials.restores, 0);
      expect(find.byType(AddEditScreen), findsNothing);
    },
    variant: desktop,
  );

  testWidgets('Enter cannot submit locked credentials', (tester) async {
    final verification = await openForm(
      tester,
      protectedEdit: ProtectedCredentialFake(),
    );
    await fill(tester, 'name', 'Demo');
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(verification.calls, 0);
    expect(find.byType(AddEditScreen), findsOneWidget);
  }, variant: desktop);
}
