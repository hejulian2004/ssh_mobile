import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:app_ui/app_ui.dart';
import 'package:feature_system_admin/feature_system_admin.dart' as admin;
import 'package:ssh_core/ssh_core.dart' as ssh_core;
import 'package:ssh_mobile/app/system_admin_feature_adapters.dart';
import 'package:ssh_mobile/services/app_settings.dart';
import 'package:connection_core/connection_core.dart';

part 'system_admin_snapshot_stubs.dart';

typedef SystemAdminScreen = admin.SystemAdminScreen;
typedef SystemAdminViewModel = admin.SystemAdminViewModel;
typedef SystemAdminMonitoringPort = admin.SystemAdminMonitoringPort;
typedef PerformanceMonitorViewModel = admin.SystemAdminMonitoringPort;
typedef SshHostKeyConfirmation = ssh_core.SshHostKeyConfirmation;
typedef SystemPowerConfirmationToken = admin.SystemPowerConfirmationToken;
typedef SystemPowerAction = admin.SystemPowerAction;
typedef LinuxUserAccount = admin.LinuxUserAccount;
typedef ActiveSession = admin.ActiveSession;
typedef SystemdService = admin.SystemdService;
typedef ListeningPort = admin.ListeningPort;
typedef LinuxUserProcess = admin.LinuxUserProcess;
typedef MonitorAlert = admin.MonitorAlert;
typedef PerformanceSample = admin.PerformanceSample;
typedef DiskUsageSnapshot = admin.DiskUsageSnapshot;
typedef ServerHealthSnapshot = admin.ServerHealthSnapshot;
typedef ServerHealthLevel = admin.ServerHealthLevel;
typedef PortProcessSnapshot = admin.PortProcessSnapshot;
typedef ApplicationMemorySnapshot = admin.ApplicationMemorySnapshot;
typedef ServiceStatusSnapshot = admin.ServiceStatusSnapshot;

StubSystemAdminViewModel ownedAdminVm() {
  final vm = StubSystemAdminViewModel();
  addTearDown(vm.dispose);
  return vm;
}

StubPerformanceMonitorViewModel ownedMonitorVm() {
  final vm = StubPerformanceMonitorViewModel();
  addTearDown(vm.dispose);
  return vm;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late AppSettings appSettings;
  late AppSystemAdminSettingsAdapter settingsAdapter;
  late List<ConnectionConfig> fakeConnections;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    appSettings = AppSettings();
    await appSettings.init();
    settingsAdapter = AppSystemAdminSettingsAdapter(appSettings);
    addTearDown(settingsAdapter.dispose);

    fakeConnections = [
      ConnectionConfig(
        id: 'conn_123',
        name: 'Test Server',
        host: '127.0.0.1',
        username: 'root',
        serverPlatform: ServerPlatform.linux,
      ),
    ];
  });

  Widget buildTestableWidget({
    required SystemAdminViewModel adminVm,
    required PerformanceMonitorViewModel monitorVm,
    double textScale = 1,
    Color? outline,
    String? monitoringConnectionId,
  }) {
    return MultiProvider(
      providers: [
        ListenableProvider<admin.SystemAdminSettingsPort>.value(
          value: settingsAdapter,
        ),
        ChangeNotifierProvider<SystemAdminViewModel>.value(value: adminVm),
        ListenableProvider<admin.SystemAdminMonitoringPort>.value(
          value: monitorVm,
        ),
      ],
      child: MaterialApp(
        theme: ThemeData(
          useMaterial3: true,
          colorScheme: outline == null
              ? null
              : const ColorScheme.light().copyWith(outlineVariant: outline),
          splashFactory: InkRipple.splashFactory,
        ),
        builder: (context, child) {
          final mediaQuery = MediaQuery.of(context);
          return MediaQuery(
            data: mediaQuery.copyWith(textScaler: TextScaler.linear(textScale)),
            child: child!,
          );
        },
        home: SystemAdminScreen(monitoringConnectionId: monitoringConnectionId),
      ),
    );
  }

  testWidgets(
    'widget focus shows only its server without changing sampling or connecting',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final adminVm = ownedAdminVm();
      final monitorVm = ownedMonitorVm();
      adminVm.connections = [
        ...fakeConnections,
        ConnectionConfig(
          id: 'conn_456',
          name: 'Second Server',
          host: 'example.invalid',
          username: 'fixture-user',
        ),
      ];
      monitorVm.isRunning = true;
      monitorVm.selectedConnectionIds = {'conn_123', 'conn_456'};
      monitorVm.monitoringConnectionIds = {'conn_123', 'conn_456'};
      for (final id in monitorVm.monitoringConnectionIds) {
        monitorVm.sampleOverrides[id] = [
          PerformanceSample(
            connectionId: id,
            time: DateTime.utc(2026, 10, 29),
            cpuPercent: 42,
            memoryPercent: 63,
            diskBytesPerSecond: 2048,
            networkBytesPerSecond: 1024,
          ),
        ];
      }
      await tester.pumpWidget(
        buildTestableWidget(
          adminVm: adminVm,
          monitorVm: monitorVm,
          monitoringConnectionId: 'conn_123',
        ),
      );
      // The running monitor deliberately animates its live indicator forever.
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      // Wide monitor panes compare CPU and memory on the same row.
      final cpu = tester.getCenter(find.text('CPU'));
      final memory = tester.getCenter(find.text('内存'));
      expect(cpu.dy, closeTo(memory.dy, 1));
      expect(memory.dx, greaterThan(cpu.dx));
      expect(find.textContaining('Test Server 42'), findsWidgets);
      expect(find.textContaining('Second Server '), findsNothing);
      expect(monitorVm.selectedConnectionIds, {'conn_123', 'conn_456'});
      expect(monitorVm.monitoringConnectionIds, {'conn_123', 'conn_456'});
      expect(adminVm.connectIfNeededCalls, 0);
      expect(monitorVm.fetchPortsCalls, isEmpty);

      final cpuHeader = find
          .ancestor(of: find.text('CPU'), matching: find.byType(InkWell))
          .first;
      findIcon(IconData icon) =>
          find.descendant(of: cpuHeader, matching: find.byIcon(icon));
      expect(findIcon(Icons.expand_less_rounded), findsOneWidget);
      await tester.tap(find.text('CPU'));
      await tester.pump();
      expect(findIcon(Icons.expand_more_rounded), findsOneWidget);
      expect(find.text('42.0%'), findsOneWidget);
      await tester.tap(find.text('CPU'));
      await tester.pump();
      expect(findIcon(Icons.expand_less_rounded), findsOneWidget);

      // Reflow the same live session without changing the focused server.
      tester.view.physicalSize = const Size(390, 1400);
      await tester.pumpWidget(
        buildTestableWidget(
          adminVm: adminVm,
          monitorVm: monitorVm,
          monitoringConnectionId: 'conn_123',
          textScale: 1.4,
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));
      expect(tester.takeException(), isNull);
      expect(
        tester.getCenter(find.text('内存')).dy,
        greaterThan(tester.getCenter(find.text('CPU')).dy),
      );
      expect(monitorVm.monitoringConnectionIds, {'conn_123', 'conn_456'});
    },
  );

  testWidgets(
    'SystemAdminScreen displays empty state when no server selected',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final adminVm = ownedAdminVm();
      final monitorVm = ownedMonitorVm();
      adminVm.connections = fakeConnections;

      await tester.pumpWidget(
        buildTestableWidget(adminVm: adminVm, monitorVm: monitorVm),
      );

      expect(find.text('选择要监控的服务器'), findsOneWidget);

      // Desktop selection collapses the rail without starting a session.
      final tile = find.byKey(const ValueKey('admin-server-tile-conn_123'));
      await tester.tap(tile);
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('admin-server-rail-collapsed')),
        findsOneWidget,
      );
      expect(monitorVm.selectedConnectionIds, {'conn_123'});
      expect(monitorVm.isRunning, isFalse);
      expect(adminVm.connectIfNeededCalls, 0);
      await tester.tap(
        find.byKey(const ValueKey('admin-server-expand-desktop')),
      );
      await tester.pumpAndSettle();
      await tester.tap(tile);
      await tester.pumpAndSettle();
      expect(monitorVm.selectedConnectionIds, isEmpty);
      expect(adminVm.serversCollapsed, isFalse);
    },
  );

  testWidgets(
    'Monitor displays 4 metric charts skeleton when running before first sample arrives',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1280, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final adminVm = ownedAdminVm();
      final monitorVm = ownedMonitorVm();
      adminVm.connections = fakeConnections;
      adminVm.selectedConnectionId = 'conn_123';
      monitorVm.isRunning = true;
      monitorVm.monitoringConnectionIds = {'conn_123'};

      await tester.pumpWidget(
        buildTestableWidget(adminVm: adminVm, monitorVm: monitorVm),
      );
      await tester.pump();

      expect(find.byType(AppSkeletonizer), findsOneWidget);
      for (var i = 0; i < 4; i++) {
        expect(
          find.byKey(ValueKey('monitor-skeleton-chart-$i')),
          findsOneWidget,
        );
      }
    },
  );

  testWidgets(
    'Monitor collapses on selection and supports adding servers after reopening',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final adminVm = ownedAdminVm();
      final monitorVm = ownedMonitorVm();
      adminVm.connections = [
        ...fakeConnections,
        ConnectionConfig(
          id: 'conn_456',
          name: 'Second Server',
          host: '127.0.0.2',
          username: 'operator',
          serverPlatform: ServerPlatform.linux,
        ),
      ];

      await tester.pumpWidget(
        buildTestableWidget(adminVm: adminVm, monitorVm: monitorVm),
      );
      await tester.pumpAndSettle();

      expect(
        find.descendant(
          of: find.byKey(const ValueKey('admin-server-collapse-mobile')),
          matching: find.byIcon(Icons.keyboard_double_arrow_up_rounded),
        ),
        findsOneWidget,
      );

      await tester.tap(
        find.byKey(const ValueKey('admin-server-tile-conn_123')),
      );
      await tester.pumpAndSettle();
      expect(adminVm.serversCollapsed, isTrue);
      expect(monitorVm.selectedConnectionIds, {'conn_123'});
      expect(monitorVm.isRunning, isFalse);
      await tester.tap(
        find.byKey(const ValueKey('admin-server-expand-mobile')),
      );
      await tester.pumpAndSettle();
      await tester.ensureVisible(
        find.byKey(const ValueKey('admin-server-tile-conn_456')),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey('admin-server-tile-conn_456')),
      );
      await tester.pumpAndSettle();

      expect(monitorVm.selectedConnectionIds, {'conn_123', 'conn_456'});
      expect(find.text('已选 2 台服务器'), findsOneWidget);
      expect(monitorVm.isRunning, isFalse);
      expect(adminVm.serversCollapsed, isTrue);

      // Starting with the list open still collapses it.
      await tester.tap(
        find.byKey(const ValueKey('admin-server-expand-mobile')),
      );
      await tester.pumpAndSettle();
      expect(adminVm.serversCollapsed, isFalse);
      await tester.tap(find.byKey(const ValueKey('monitor-start')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));

      expect(monitorVm.monitoringConnectionIds, {'conn_123', 'conn_456'});
      expect(adminVm.serversCollapsed, isTrue);
      expect(
        find.byKey(const ValueKey('admin-server-collapsed')),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('admin-server-expand-mobile')),
          matching: find.byIcon(Icons.keyboard_double_arrow_down_rounded),
        ),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'SystemAdminScreen displays Ports snapshot when server is selected',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final adminVm = ownedAdminVm();
      final monitorVm = ownedMonitorVm();
      adminVm.connections = fakeConnections;

      adminVm.selectConnection('conn_123');

      await tester.pumpWidget(
        buildTestableWidget(adminVm: adminVm, monitorVm: monitorVm),
      );

      await tester.pumpAndSettle();

      // Verify TabBar is present
      expect(find.byType(TabBar), findsOneWidget);

      // Switch to Tab 1 (listeningPorts)
      await tester.tap(find.text('监听端口'));
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey('system-admin-workspace-header')),
        findsNothing,
      );
      // Snapshot mode is the default and does not root-connect automatically.
      expect(find.text('快照模式'), findsOneWidget);
      expect(find.text('nginx'), findsWidgets);
      expect(find.byKey(const ValueKey('header-conn_123')), findsNothing);
      final portsModeCenter = tester.getCenter(
        find.byType(SegmentedButton<bool>),
      );
      final portsRefreshCenter = tester.getCenter(
        find.byKey(const ValueKey('system-admin-tab-refresh')),
      );
      expect(portsRefreshCenter.dx, greaterThan(portsModeCenter.dx));
      expect(portsRefreshCenter.dy, lessThan(portsModeCenter.dy));
      expect(find.text('连接 Root'), findsNothing);
      expect(adminVm.connectIfNeededCalls, 0);
      expect(monitorVm.fetchPortsCalls, ['conn_123']);

      await tester.tap(find.byKey(const ValueKey('system-admin-tab-refresh')));
      await tester.pumpAndSettle();
      expect(monitorVm.fetchPortsCalls, ['conn_123', 'conn_123']);

      await tester.tap(
        find.byKey(const ValueKey('admin-server-tile-conn_123')),
      );
      await tester.pumpAndSettle();
      expect(adminVm.serversCollapsed, isTrue);
    },
  );

  testWidgets(
    'SystemAdminScreen displays Applications snapshot when server is selected',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final adminVm = ownedAdminVm();
      final monitorVm = ownedMonitorVm();
      adminVm.connections = fakeConnections;

      adminVm.selectConnection('conn_123');

      await tester.pumpWidget(
        buildTestableWidget(adminVm: adminVm, monitorVm: monitorVm),
      );

      await tester.pumpAndSettle();

      // Switch to Tab 2 (applications)
      await tester.tap(find.text('应用/进程'));
      await tester.pumpAndSettle();

      // Verify snapshot shows process 'nginx' and 'PID 101'
      expect(find.text('nginx'), findsWidgets);
      expect(find.textContaining('PID 101'), findsOneWidget);
      expect(find.byKey(const ValueKey('header-conn_123')), findsNothing);
      expect(
        find.byKey(const ValueKey('system-admin-tab-refresh')),
        findsOneWidget,
      );
      // Applications does not display a manage mode or Connect Root warning
      expect(find.textContaining('管理模式'), findsNothing);
      expect(find.text('连接 Root'), findsNothing);
    },
  );

  testWidgets(
    'SystemAdminScreen displays Services snapshot when server is selected but not connected',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final adminVm = ownedAdminVm();
      final monitorVm = ownedMonitorVm();
      adminVm.connections = fakeConnections;

      adminVm.selectConnection('conn_123');

      await tester.pumpWidget(
        buildTestableWidget(adminVm: adminVm, monitorVm: monitorVm),
      );

      await tester.pumpAndSettle();

      // Switch to Tab 3 (systemServices)
      await tester.tap(find.text('系统服务'));
      await tester.pumpAndSettle();

      // Verify service card nginx.service exists
      expect(find.text('快照模式'), findsOneWidget);
      expect(find.text('nginx.service'), findsWidgets);
      expect(find.byKey(const ValueKey('header-conn_123')), findsNothing);
      final servicesModeCenter = tester.getCenter(
        find.byType(SegmentedButton<bool>),
      );
      final servicesRefreshCenter = tester.getCenter(
        find.byKey(const ValueKey('system-admin-tab-refresh')),
      );
      expect(servicesRefreshCenter.dx, greaterThan(servicesModeCenter.dx));
      expect(servicesRefreshCenter.dy, lessThan(servicesModeCenter.dy));
      expect(find.text('连接 Root'), findsNothing);
      expect(adminVm.connectIfNeededCalls, 0);
      expect(monitorVm.fetchServicesCalls, ['conn_123']);

      // Snapshot mode does not have the trailing actions PopMenuButton
      expect(find.byType(PopupMenuButton<String>), findsNothing);
    },
  );

  testWidgets(
    'SystemAdminScreen displays Services manage mode when root connected',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final adminVm = ownedAdminVm();
      final monitorVm = ownedMonitorVm();
      adminVm.connections = fakeConnections;

      // Simulate root connected
      adminVm.selectedConnectionId = 'conn_123';
      adminVm.managementConnectionId = 'conn_123';
      adminVm.isConnected = true;
      adminVm.isRoot = true;

      // Add some system services in viewModel
      adminVm.services = [
        SystemdService(
          name: 'nginx.service',
          loadState: 'loaded',
          activeState: 'active',
          subState: 'running',
          description: 'Nginx Service',
        ),
      ];

      await tester.pumpWidget(
        buildTestableWidget(adminVm: adminVm, monitorVm: monitorVm),
      );

      await tester.pumpAndSettle();

      // Switch to Tab 3 (systemServices)
      await tester.tap(find.text('系统服务'));
      await tester.pumpAndSettle();

      // Verify segmented button for Manage/Snapshot exists
      expect(find.text('管理模式'), findsOneWidget);
      expect(find.text('快照模式'), findsOneWidget);
      expect(find.byTooltip('刷新全部'), findsNothing);
      expect(
        find.byKey(const ValueKey('system-admin-tab-refresh')),
        findsOneWidget,
      );

      await tester.tap(find.text('管理模式'));
      await tester.pumpAndSettle();

      // Verify nginx.service exists
      expect(find.text('nginx.service'), findsWidgets);

      // Manage mode has trailing actions PopMenuButton
      expect(find.byType(PopupMenuButton<String>), findsWidgets);
    },
  );

  testWidgets('Services manage mode shows services after lazy fetch', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final adminVm = ownedAdminVm()
      ..connections = fakeConnections
      ..populateServicesOnFetch = true;
    final monitorVm = ownedMonitorVm();
    adminVm.selectConnection('conn_123');

    await tester.pumpWidget(
      buildTestableWidget(adminVm: adminVm, monitorVm: monitorVm),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('系统服务'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('管理模式'));
    await tester.pumpAndSettle();

    expect(adminVm.connectIfNeededCalls, 1);
    expect(adminVm.fetchServicesCalls, ['conn_123']);
    expect(find.text('nginx.service'), findsOneWidget);
    expect(find.text('ssh.service'), findsOneWidget);
    expect(find.text('No services found.'), findsNothing);

    await tester.enterText(find.byType(TextField), 'nginx');
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pumpAndSettle();

    expect(find.text('nginx.service'), findsOneWidget);
    expect(find.text('ssh.service'), findsNothing);

    await tester.enterText(find.byType(TextField), 'missing-service');
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pumpAndSettle();

    expect(find.text('nginx.service'), findsNothing);
    expect(find.text('No services found.'), findsOneWidget);
  });

  testWidgets('SystemAdminScreen clears stale selected server safely', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final adminVm = ownedAdminVm();
    final monitorVm = ownedMonitorVm();
    adminVm.connections = fakeConnections;
    adminVm.selectConnection('conn_123');

    await tester.pumpWidget(
      buildTestableWidget(adminVm: adminVm, monitorVm: monitorVm),
    );
    await tester.pumpAndSettle();

    adminVm.connections = [];
    adminVm.notifyListeners();
    await tester.pumpAndSettle();

    expect(adminVm.selectedConnectionId, isNull);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Users tab connects and fetches only accounts on activation', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final adminVm = ownedAdminVm();
    final monitorVm = ownedMonitorVm();
    adminVm.connections = fakeConnections;
    adminVm.populateAccountsOnFetch = true;
    adminVm.selectConnection('conn_123');

    await tester.pumpWidget(
      buildTestableWidget(
        adminVm: adminVm,
        monitorVm: monitorVm,
        outline: Colors.black.withValues(alpha: .11),
      ),
    );
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('用户账号'));
    await tester.tap(find.text('用户账号'));
    await tester.pumpAndSettle();

    expect(adminVm.connectIfNeededCalls, 1);
    expect(adminVm.fetchAccountsCalls, ['conn_123']);
    expect(adminVm.fetchSessionsCalls, isEmpty);
    expect(adminVm.fetchServicesCalls, isEmpty);
    expect(adminVm.fetchPortsCalls, isEmpty);
    expect(find.text('root'), findsWidgets);

    // Exercise both the list outline and the separator with a glass hairline.
    adminVm.accounts = [
      ...adminVm.accounts,
      const LinuxUserAccount(
        username: 'sample',
        uid: 1001,
        gid: 1001,
        homeDir: '/home/sample',
        shell: '/bin/sh',
        status: 'P',
      ),
    ];
    adminVm.notifyListeners();
    await tester.pumpAndSettle();
    final list = find
        .ancestor(of: find.text('sample'), matching: find.byType(ListView))
        .first;
    final surface = tester.widget<Material>(
      find.ancestor(of: list, matching: find.byType(Material)).first,
    );
    final outline = surface.shape! as OutlinedBorder;
    expect(outline.side.color.a, lessThanOrEqualTo(.11));
    final divider = tester.widget<Divider>(
      find.descendant(of: list, matching: find.byType(Divider)).first,
    );
    expect(divider.color!.a, lessThanOrEqualTo(.11));
  });

  testWidgets('Sessions tab rebuilds when session data arrives', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final adminVm = ownedAdminVm()
      ..connections = fakeConnections
      ..populateSessionsOnFetch = true;
    final monitorVm = ownedMonitorVm();
    adminVm.selectConnection('conn_123');

    await tester.pumpWidget(
      buildTestableWidget(adminVm: adminVm, monitorVm: monitorVm),
    );
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('活动会话'));
    await tester.tap(find.text('活动会话'));
    await tester.pumpAndSettle();

    expect(adminVm.fetchSessionsCalls, ['conn_123']);
    expect(find.text('pts/0'), findsOneWidget);
    expect(find.textContaining('192.168.1.10'), findsOneWidget);
  });

  testWidgets('manual root retry loads the active Users tab', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final adminVm = ownedAdminVm()
      ..connections = fakeConnections
      ..connectOnDemand = false
      ..populateAccountsOnFetch = true;
    final monitorVm = ownedMonitorVm();
    adminVm.selectConnection('conn_123');

    await tester.pumpWidget(
      buildTestableWidget(adminVm: adminVm, monitorVm: monitorVm),
    );
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('用户账号'));
    await tester.tap(find.text('用户账号'));
    await tester.pumpAndSettle();

    expect(find.text('以 Root 连接'), findsOneWidget);
    adminVm.connectOnDemand = true;
    await tester.tap(find.text('以 Root 连接'));
    await tester.pumpAndSettle();

    expect(adminVm.fetchAccountsCalls, ['conn_123']);
    expect(find.text('root'), findsWidgets);
  });

  testWidgets('Power tab connects without preloading management lists', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final adminVm = ownedAdminVm();
    final monitorVm = ownedMonitorVm();
    adminVm.connections = fakeConnections;
    adminVm.selectConnection('conn_123');

    await tester.pumpWidget(
      buildTestableWidget(adminVm: adminVm, monitorVm: monitorVm),
    );
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('系统电源'));
    await tester.tap(find.text('系统电源'));
    await tester.pumpAndSettle();

    expect(adminVm.connectIfNeededCalls, 1);
    expect(adminVm.fetchAccountsCalls, isEmpty);
    expect(adminVm.fetchSessionsCalls, isEmpty);
    expect(adminVm.fetchServicesCalls, isEmpty);
    expect(adminVm.fetchPortsCalls, isEmpty);
  });

  testWidgets('Applications snapshot loads only after tab activation', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final adminVm = ownedAdminVm();
    final monitorVm = ownedMonitorVm();
    adminVm.connections = fakeConnections;
    adminVm.selectConnection('conn_123');

    await tester.pumpWidget(
      buildTestableWidget(adminVm: adminVm, monitorVm: monitorVm),
    );
    await tester.pumpAndSettle();

    expect(monitorVm.fetchApplicationsCalls, isEmpty);

    await tester.tap(find.text('应用/进程'));
    await tester.pumpAndSettle();

    expect(monitorVm.fetchApplicationsCalls, ['conn_123']);
  });

  testWidgets(
    'Server selection hint uses left on desktop and above on mobile',
    (WidgetTester tester) async {
      final adminVm = ownedAdminVm();
      final monitorVm = ownedMonitorVm();
      adminVm.connections = fakeConnections;

      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        buildTestableWidget(adminVm: adminVm, monitorVm: monitorVm),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('监听端口'));
      await tester.pumpAndSettle();
      expect(find.textContaining('左侧'), findsOneWidget);

      await appSettings.toggleLanguage();
      tester.view.physicalSize = const Size(390, 844);
      await tester.pumpAndSettle();

      expect(find.textContaining('above'), findsOneWidget);
    },
  );

  testWidgets('System admin workspace stays usable at 320dp with 200% text', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final adminVm = ownedAdminVm();
    final monitorVm = ownedMonitorVm();
    adminVm.connections = fakeConnections;
    adminVm.selectConnection('conn_123');

    await tester.pumpWidget(
      buildTestableWidget(adminVm: adminVm, monitorVm: monitorVm, textScale: 2),
    );
    await tester.pumpAndSettle();

    // The monitor tab begins directly with its live controls, avoiding a
    // duplicate workspace header on compact screens.
    expect(
      find.byKey(const ValueKey('system-admin-workspace-header')),
      findsNothing,
    );
    expect(
      find.byKey(const ValueKey('admin-server-collapse-mobile')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('admin-server-tile-conn_123')),
      findsOneWidget,
    );
    final configScroller = find.byKey(
      const ValueKey('monitor-config-horizontal-scroll'),
    );
    expect(configScroller, findsOneWidget);
    expect(
      tester.widget<SingleChildScrollView>(configScroller).scrollDirection,
      Axis.horizontal,
    );
    final controlsRow = tester.widget<Row>(
      find.byKey(const ValueKey('monitor-config-controls-row')),
    );
    expect(controlsRow.mainAxisAlignment, MainAxisAlignment.center);
    await tester.drag(configScroller, const Offset(-240, 0));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    await tester.tap(
      find.byKey(const ValueKey('admin-server-collapse-mobile')),
    );
    await tester.pumpAndSettle();

    expect(
      find.byKey(const ValueKey('admin-server-expand-mobile')),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('Root connection failures use the localized recovery state', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final adminVm = ownedAdminVm();
    final monitorVm = ownedMonitorVm();
    adminVm.connections = fakeConnections;
    adminVm.selectConnection('conn_123');
    adminVm.managementConnectionId = 'conn_123';
    adminVm.errorMessage = 'Host key verification failed';
    adminVm.connectOnDemand = false;

    await tester.pumpWidget(
      buildTestableWidget(adminVm: adminVm, monitorVm: monitorVm),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('用户账号'));
    await tester.pumpAndSettle();

    expect(find.text('连接失败'), findsWidgets);
    expect(
      find.byKey(const ValueKey('system-admin-connect-root')),
      findsOneWidget,
    );
    expect(find.textContaining('Host key verification failed'), findsOneWidget);
  });

  testWidgets('Snapshot mode controls remain scrollable with 200% text', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final adminVm = ownedAdminVm();
    final monitorVm = ownedMonitorVm();
    adminVm.connections = fakeConnections;
    adminVm.selectConnection('conn_123');

    await tester.pumpWidget(
      buildTestableWidget(adminVm: adminVm, monitorVm: monitorVm, textScale: 2),
    );
    await tester.pumpAndSettle();

    final portsTab = find.text('监听端口');
    await tester.ensureVisible(portsTab);
    await tester.tap(portsTab);
    await tester.pumpAndSettle();
    expect(find.text('快照模式'), findsOneWidget);
    final mobileSelector = find.byKey(const ValueKey('admin-server-expanded'));
    final refreshButton = find.byKey(
      const ValueKey('system-admin-tab-refresh'),
    );
    expect(refreshButton, findsOneWidget);
    expect(
      tester.getCenter(refreshButton).dx,
      greaterThan(tester.getTopRight(mobileSelector).dx),
    );
    final selectorList = find.descendant(
      of: mobileSelector,
      matching: find.byType(ListView),
    );
    expect(selectorList, findsOneWidget);
    expect(
      tester.widget<ListView>(selectorList).scrollDirection,
      Axis.horizontal,
    );
    expect(tester.takeException(), isNull);

    final servicesTab = find.text('系统服务');
    await tester.ensureVisible(servicesTab);
    await tester.tap(servicesTab);
    await tester.pumpAndSettle();
    expect(find.text('快照模式'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  // 界面体系开关在「系统运维管理」上的落点：端口/服务/用户/会话 四个 Tab 共用同一个
  // 列表壳 _AdminListSurface。旧态它只是一个带边框的 Material；新态换成内容面底色 +
  // 一层紧阴影 + 连续曲率，且不改任何 Tab 的调用点。
  testWidgets('the interface switch flips the admin list surfaces', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final adminVm = ownedAdminVm();
    final monitorVm = ownedMonitorVm();
    // Tab 栏只在「已选中一台服务器」后出现，与既有 Tab 测试同一前置。
    adminVm.connections = fakeConnections;
    adminVm.selectConnection('conn_123');
    // 让会话列表停在加载态：骨架与真实列表共用同一个壳（§13 骨架同壳）。
    adminVm.loadingSessions = true;

    // 这张屏的骨架微光是无限动画，IndexedStack 让它在第一帧就挂着：
    // 任何 pumpAndSettle 都不会收敛，只能有界泵帧。
    Future<void> settle(WidgetTester t) async {
      await t.pump();
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 120));
      }
    }

    Widget host(AppUiStyle style) => MultiProvider(
      providers: [
        ListenableProvider<admin.SystemAdminSettingsPort>.value(
          value: settingsAdapter,
        ),
        ChangeNotifierProvider<SystemAdminViewModel>.value(value: adminVm),
        ListenableProvider<admin.SystemAdminMonitoringPort>.value(
          value: monitorVm,
        ),
      ],
      child: MaterialApp(
        themeAnimationDuration: Duration.zero,
        theme: AppTheme.lightThemeFor().copyWith(
          extensions: [AppUiStyleExtension(style)],
        ),
        home: SystemAdminScreen(monitoringConnectionId: null),
      ),
    );

    // _AdminListSurface 的新壳：一层紧阴影 + 连续曲率，全局独此一家。
    final adminShell = find.byWidgetPredicate(
      (widget) =>
          widget is DecoratedBox &&
          widget.decoration is ShapeDecoration &&
          (widget.decoration as ShapeDecoration).shape is AppContinuousBorder &&
          (widget.decoration as ShapeDecoration).shadows?.length == 1,
    );

    await tester.pumpWidget(host(AppUiStyle.legacy));
    await settle(tester);
    expect(
      find.byKey(const ValueKey('app-card-shell')),
      findsNothing,
      reason: '系统管理：开关关闭时不得出现新体系容器',
    );
    await tester.tap(find.text('活动会话'));
    await settle(tester);
    expect(adminShell, findsNothing, reason: '系统管理：旧列表壳不画阴影壳');
    expect(
      find.byType(AppSkeletonizer),
      findsWidgets,
      reason: '骨架屏必须坐在同一个列表壳里',
    );

    await tester.pumpWidget(host(AppUiStyle.redesigned));
    await settle(tester);
    await tester.tap(find.text('活动会话'));
    await settle(tester);
    expect(
      adminShell,
      findsWidgets,
      reason: '系统管理：列表壳应换成内容面 + 一层紧阴影，且不改 Tab 调用点',
    );
    expect(
      find.byKey(const ValueKey('app-card-shell')),
      findsNothing,
      reason: '这张屏的 Tab 列表不走 AppSectionCard，壳由 _AdminListSurface 自己画',
    );
    expect(
      find.byType(AppSkeletonizer),
      findsWidgets,
      reason: '骨架屏必须坐在同一个列表壳里',
    );
    expect(tester.takeException(), isNull);
  });

  // 监控页顶栏：旧态「面 + 1px 底线」，新态换成「明度差 + 一层紧阴影」，
  // 阴影画在表面之外（外层 DecoratedBox），底线消失但不许让顶栏塌陷。
  testWidgets(
    'the interface switch trades the monitor toolbar line for a shadow',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final adminVm = ownedAdminVm();
      final monitorVm = ownedMonitorVm();
      adminVm.connections = fakeConnections;
      adminVm.selectConnection('conn_123');

      // 这张屏挂着无限动画（骨架微光 / 采样脉冲），pumpAndSettle 永不收敛。
      Future<void> settle(WidgetTester t) async {
        await t.pump();
        for (var i = 0; i < 4; i++) {
          await t.pump(const Duration(milliseconds: 120));
        }
      }

      Widget host(AppUiStyle style) => MultiProvider(
        providers: [
          ListenableProvider<admin.SystemAdminSettingsPort>.value(
            value: settingsAdapter,
          ),
          ChangeNotifierProvider<SystemAdminViewModel>.value(value: adminVm),
          ListenableProvider<admin.SystemAdminMonitoringPort>.value(
            value: monitorVm,
          ),
        ],
        child: MaterialApp(
          themeAnimationDuration: Duration.zero,
          theme: AppTheme.lightThemeFor().copyWith(
            extensions: [AppUiStyleExtension(style)],
          ),
          home: SystemAdminScreen(monitoringConnectionId: null),
        ),
      );

      const toolbarKey = ValueKey('monitor-config-toolbar');
      const shadowKey = ValueKey('monitor-config-toolbar-shadow');
      Future<double> openToolbar(AppUiStyle style) async {
        await tester.pumpWidget(host(style));
        await settle(tester);
        await tester.tap(find.text('监控'));
        await settle(tester);
        expect(find.byKey(toolbarKey), findsOneWidget);
        expect(find.byKey(shadowKey), findsOneWidget);
        return tester.getSize(find.byKey(toolbarKey)).height;
      }

      final legacyHeight = await openToolbar(AppUiStyle.legacy);
      final legacyDeco =
          (tester.widget<Container>(find.byKey(toolbarKey)).decoration!)
              as BoxDecoration;
      expect(
        legacyDeco.border?.bottom.width,
        1.0,
        reason: '监控：开关关闭时顶栏底线必须逐像素保留',
      );
      final legacyShadow =
          (tester.widget<DecoratedBox>(find.byKey(shadowKey)).decoration
                  as BoxDecoration)
              .boxShadow;
      expect(legacyShadow, isNull, reason: '监控：开关关闭时不得出现新体系的阴影');

      final redesignedHeight = await openToolbar(AppUiStyle.redesigned);
      final redesignedDeco =
          (tester.widget<Container>(find.byKey(toolbarKey)).decoration!)
              as BoxDecoration;
      expect(redesignedDeco.border, isNull, reason: '监控：新体系顶栏不再画线');
      final shadows =
          (tester.widget<DecoratedBox>(find.byKey(shadowKey)).decoration
                  as BoxDecoration)
              .boxShadow!;
      expect(shadows, hasLength(1), reason: '一层紧阴影，不叠第二层');
      expect(
        shadows.single.offset,
        const Offset(0, 2),
        reason: '阴影向下偏移，画在表面之外',
      );
      expect(
        (redesignedHeight - legacyHeight).abs(),
        lessThanOrEqualTo(1.001),
        reason: '去线只许少掉那 1px，不许让顶栏塌陷或跳动',
      );
      expect(tester.takeException(), isNull);
    },
  );

  // 监控页展开的配置抽屉：旧态在抽屉顶部补一条发丝线；新态不画——抽屉底色
  // 本来就抬高了，靠明度分层。抽屉里的控件一行都不许少。
  testWidgets('the interface switch drops the monitor drawer top line', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final adminVm = ownedAdminVm();
    final monitorVm = ownedMonitorVm();
    adminVm.connections = fakeConnections;
    adminVm.selectConnection('conn_123');

    // 采样脉冲与骨架微光是无限动画，pumpAndSettle 永不收敛。
    Future<void> settle(WidgetTester t) async {
      await t.pump();
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 120));
      }
    }

    Widget host(AppUiStyle style) => MultiProvider(
      providers: [
        ListenableProvider<admin.SystemAdminSettingsPort>.value(
          value: settingsAdapter,
        ),
        ChangeNotifierProvider<SystemAdminViewModel>.value(value: adminVm),
        ListenableProvider<admin.SystemAdminMonitoringPort>.value(
          value: monitorVm,
        ),
      ],
      child: MaterialApp(
        themeAnimationDuration: Duration.zero,
        theme: AppTheme.lightThemeFor().copyWith(
          extensions: [AppUiStyleExtension(style)],
        ),
        home: SystemAdminScreen(monitoringConnectionId: null),
      ),
    );

    const drawerKey = ValueKey('monitor-config-drawer');
    const controlsKey = ValueKey('monitor-config-controls-row');

    Future<BoxDecoration> openDrawer(AppUiStyle style) async {
      await tester.pumpWidget(host(style));
      await settle(tester);
      await tester.tap(find.text('监控'));
      await settle(tester);
      // 配置抽屉的展开按钮只在窄屏（<760）工具栏里，宽屏没有这个入口。
      tester.view.physicalSize = const Size(520, 1600);
      await settle(tester);
      await tester.tap(find.byIcon(Icons.tune_rounded));
      await settle(tester);
      expect(
        find.byKey(controlsKey),
        findsWidgets,
        reason: '抽屉必须真的展开了，否则断言会空转',
      );
      return tester.widget<Container>(find.byKey(drawerKey)).decoration!
          as BoxDecoration;
    }

    final legacy = await openDrawer(AppUiStyle.legacy);
    expect(legacy.border?.top.width, 1.0, reason: '监控：开关关闭时抽屉顶线必须逐像素保留');
    // 底色是明度分层的另一半，旧态也一直在抬。
    expect(legacy.color, isNotNull);

    final redesigned = await openDrawer(AppUiStyle.redesigned);
    expect(redesigned.border, isNull, reason: '监控：新体系抽屉不再补那条顶线');
    expect(redesigned.color, legacy.color, reason: '去线之后靠的就是这层底色，不许顺手改掉');
    expect(tester.takeException(), isNull);
  });
}
