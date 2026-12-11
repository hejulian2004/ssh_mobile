// 界面体系开关在 MCP 三屏上的落点：MCP 控制台（6 处 AppSectionCard）、
// MCP 设置（4 处）、审批队列（1 处）全部靠共享构件内部翻面，调用点一行不改。
// 这里锁两件事：关掉开关时旧绘制一根线都不许变；打开开关时整屏落到新容器上
// 且内容不丢。
import 'package:app_ui/app_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:feature_mcp/feature_mcp.dart';

import '../../../support/mcp_test_fakes.dart';

void main() {
  late FakeMcpSettingsPort settings;
  late McpServerController controller;
  late McpConsoleViewModel consoleViewModel;
  late McpSettingsViewModel settingsViewModel;

  setUp(() {
    settings = FakeMcpSettingsPort();
    controller = createTestMcpController(settings, FakeMcpToolExecutor.new);
    consoleViewModel = McpConsoleViewModel(controller, settings);
    settingsViewModel = McpSettingsViewModel(
      settingsPort: settings,
      controller: controller,
    );
  });

  tearDown(() {
    settingsViewModel.dispose();
    consoleViewModel.dispose();
    controller.dispose();
    settings.dispose();
  });

  // Provider 按静态类型注册，所以宿主必须泛型：否则注册成 ChangeNotifier，
  // 页面找不到自己的 ViewModel。
  Widget host<T extends ChangeNotifier>({
    required AppUiStyle style,
    required Widget child,
    required T viewModel,
  }) => ChangeNotifierProvider<T>.value(
    value: viewModel,
    child: MaterialApp(
      themeAnimationDuration: Duration.zero,
      theme: AppTheme.lightThemeFor().copyWith(
        extensions: [AppUiStyleExtension(style)],
      ),
      home: child,
    ),
  );

  const shell = ValueKey('app-card-shell');

  void expectLegacy(String screen) {
    expect(find.byKey(shell), findsNothing, reason: '$screen：开关关闭时不得出现新体系容器');
    expect(find.byType(Card), findsWidgets, reason: '$screen：开关关闭时必须还是旧卡片绘制');
  }

  void expectRedesigned(String screen) {
    expect(
      find.byKey(shell),
      findsWidgets,
      reason: '$screen：新体系下分区应落到统一内容面，且不改调用点',
    );
    expect(find.byType(Card), findsNothing, reason: '$screen：翻面之后不该再有旧卡片绘制残留');
  }

  testWidgets('the console flips every section without touching call sites', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      host(
        style: AppUiStyle.legacy,
        child: const McpConsoleScreen(),
        viewModel: consoleViewModel,
      ),
    );
    await tester.pumpAndSettle();
    expectLegacy('MCP 控制台');
    expect(
      find.byKey(const ValueKey('mcp-server-status-card')),
      findsOneWidget,
    );

    await tester.pumpWidget(
      host(
        style: AppUiStyle.redesigned,
        child: const McpConsoleScreen(),
        viewModel: consoleViewModel,
      ),
    );
    await tester.pumpAndSettle();
    expectRedesigned('MCP 控制台');
    // 翻面不许丢内容：工具说明与状态卡仍在。
    expect(find.text('列出 SSH Mobile 中保存的服务器连接。'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('mcp-client-configuration-card')),
      findsOneWidget,
    );
  });

  testWidgets('the settings screen flips its sections too', (tester) async {
    await tester.pumpWidget(
      host(
        style: AppUiStyle.legacy,
        child: const McpSettingsScreen(),
        viewModel: settingsViewModel,
      ),
    );
    await tester.pumpAndSettle();
    expectLegacy('MCP 设置');
    expect(find.byType(McpSettingsScreen), findsOneWidget);

    await tester.pumpWidget(
      host(
        style: AppUiStyle.redesigned,
        child: const McpSettingsScreen(),
        viewModel: settingsViewModel,
      ),
    );
    await tester.pumpAndSettle();
    expectRedesigned('MCP 设置');
    expect(find.byType(McpSettingsScreen), findsOneWidget);
  });

  testWidgets('the approval queue flips its section too', (tester) async {
    // 空队列只有空态，没有分区卡片；要验开关，先放一条待审批。
    final pending = controller.approvalQueue.enqueue(
      request: const McpApprovalRequest(
        toolName: 'run_command',
        approvalType: 'remote_write',
        connectionId: 'server-1',
        connectionName: 'Test server',
        command: 'uptime',
        reason: 'switch contract',
      ),
      executeApproved: () async => 'ok',
    );

    await tester.pumpWidget(
      host(
        style: AppUiStyle.legacy,
        child: const McpApprovalQueueScreen(),
        viewModel: consoleViewModel,
      ),
    );
    await tester.pumpAndSettle();
    expectLegacy('MCP 审批队列');

    await tester.pumpWidget(
      host(
        style: AppUiStyle.redesigned,
        child: const McpApprovalQueueScreen(),
        viewModel: consoleViewModel,
      ),
    );
    await tester.pumpAndSettle();
    expectRedesigned('MCP 审批队列');
    expect(find.byType(McpApprovalQueueScreen), findsOneWidget);

    // 待审批项自带 10 分钟超时 Timer，测试结束前必须结算掉。
    controller.approvalQueue.rejectAll();
    await pending;
    await tester.pumpAndSettle();
  });
}
