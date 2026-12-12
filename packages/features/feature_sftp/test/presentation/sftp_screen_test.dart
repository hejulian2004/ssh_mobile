import 'package:app_core/app_core.dart';
import 'package:app_ui/app_ui.dart';
import 'package:drift/native.dart';
import 'package:feature_sftp/feature_sftp.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:ssh_core/ssh_core.dart';

import '../fakes/sftp_test_fakes.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('renders the connected directory through Feature ports', (
    tester,
  ) async {
    final fixture = await _SftpScreenFixture.create();
    addTearDown(fixture.dispose);

    await tester.pumpWidget(fixture.host());
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('sftp-file-toolbar')), findsOneWidget);
    expect(find.text('/srv'), findsOneWidget);
    expect(find.text('notes.md'), findsOneWidget);
    expect(find.text('logs'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('opens previews and editors from a route-scoped directory', (
    tester,
  ) async {
    final fixture = await _SftpScreenFixture.create();
    addTearDown(fixture.dispose);
    await tester.pumpWidget(fixture.host(routeScoped: true));
    await tester.pumpAndSettle();

    final file = find.byKey(
      const ValueKey('sftp-entry-server-1:/srv/notes.md'),
    );
    await tester.tap(file);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(tester.takeException(), isNull);
    final preview = find.byKey(const ValueKey('sftp-viewer-content'));
    final loading = find.byKey(const ValueKey('sftp-viewer-loading'));
    for (
      var attempt = 0;
      attempt < 80 && loading.evaluate().isNotEmpty;
      attempt++
    ) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump(const Duration(milliseconds: 25));
    }
    expect(loading, findsNothing);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(preview, findsOneWidget);
    expect(find.byKey(const ValueKey('sftp-viewer-load-error')), findsNothing);

    await tester.tap(find.byKey(const ValueKey('sftp-viewer-back')));
    await tester.pumpAndSettle();
    await tester.longPress(file);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Edit'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.byKey(const ValueKey('sftp-editor-save')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('sftp-editor-back')));
    await tester.pumpAndSettle();
    expect(file, findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('the interface switch puts the SFTP list on one content face', (
    tester,
  ) async {
    final fixture = await _SftpScreenFixture.create();
    addTearDown(fixture.dispose);

    // 旧界面：满幅列表，不许因为新体系而多出内容面。
    // 两段都必须传真实主题，`ThemeData()` 与 app_ui 主题之间的 TextStyle.lerp 会抛。
    await tester.pumpWidget(fixture.host(theme: AppTheme.lightThemeFor()));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('app-card-shell')),
      findsNothing,
      reason: '开关关闭时 SFTP 必须还是原来的满幅列表',
    );
    expect(find.text('notes.md'), findsOneWidget);

    await tester.pumpWidget(
      fixture.host(
        theme: AppTheme.lightThemeFor().copyWith(
          extensions: const [AppUiStyleExtension(AppUiStyle.redesigned)],
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('app-card-shell')),
      findsOneWidget,
      reason: '新界面：文件列表是一张内容面（行内发丝线保留）',
    );
    expect(find.text('notes.md'), findsOneWidget, reason: '换面不许丢内容');
    expect(find.byKey(const ValueKey('sftp-file-toolbar')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('server selector uses the injected connection catalog', (
    tester,
  ) async {
    final fixture = await _SftpScreenFixture.create();
    addTearDown(fixture.dispose);

    await tester.pumpWidget(fixture.host());
    await tester.pumpAndSettle();

    expect(
      find.byKey(const ValueKey('sftp-server-tile-server-1')),
      findsOneWidget,
    );
    expect(find.text('Production'), findsOneWidget);
    expect(find.text('deployment-user@prod.example.com:2222'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'renders skeleton loading state when directory is busy and entries are empty',
    (tester) async {
      final fixture = await _SftpScreenFixture.create();
      addTearDown(fixture.dispose);
      fixture.backend.state = SftpConnectionState.loading;
      fixture.backend.entries = const [];
      fixture.backend.isBusy = true;
      fixture.backend.notifyListeners();

      await tester.pumpWidget(fixture.host());
      await tester.pump(const Duration(milliseconds: 100));

      expect(
        find.byKey(const ValueKey('sftp-directory-loading')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'renders catalog skeleton loading state when storage is not ready',
    (tester) async {
      final fixture = await _SftpScreenFixture.create();
      addTearDown(fixture.dispose);
      fixture.catalog.isLoading = true;
      fixture.catalog.notifyListeners();

      await tester.pumpWidget(fixture.host());
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.byType(AppSkeletonizer), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'retains real entries and displays progress indicator when directory refreshes with existing items',
    (tester) async {
      final fixture = await _SftpScreenFixture.create();
      addTearDown(fixture.dispose);
      fixture.backend.state = SftpConnectionState.loading;
      fixture.backend.isBusy = true;
      fixture.backend.notifyListeners();

      await tester.pumpWidget(fixture.host());
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text('notes.md'), findsOneWidget);
      expect(find.text('logs'), findsOneWidget);
      expect(find.byType(LinearProgressIndicator), findsOneWidget);
      expect(
        find.byKey(const ValueKey('sftp-directory-loading')),
        findsNothing,
      );
      expect(tester.takeException(), isNull);
    },
  );

  group('SFTP Adaptive Workspace', () {
    tearDown(() {
      debugDefaultTargetPlatformOverride = null;
    });

    testWidgets('Windows narrow uses desktop two-column shell', (tester) async {
      tester.view.physicalSize = const Size(600, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;

      final fixture = await _SftpScreenFixture.create();
      try {
        await tester.pumpWidget(fixture.host());
        await tester.pumpAndSettle();

        // Narrow desktop uses collapsed/compact desktop rail in two columns, NOT mobile server strip
        expect(
          find.byKey(const ValueKey('sftp-server-expanded')),
          findsNothing,
        );
        expect(find.byType(Row), findsWidgets);
        expect(find.text('notes.md'), findsOneWidget);
      } finally {
        await fixture.dispose();
        debugDefaultTargetPlatformOverride = null;
      }
    });

    testWidgets('Windows expanded uses two-column master detail workspace', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1024, 768);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;

      final fixture = await _SftpScreenFixture.create();
      try {
        await tester.pumpWidget(fixture.host());
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey('sftp-server-expanded')),
          findsNothing,
        );
        expect(
          find.byKey(const ValueKey('sftp-server-tile-server-1')),
          findsOneWidget,
        );
        expect(find.text('notes.md'), findsOneWidget);
      } finally {
        await fixture.dispose();
        debugDefaultTargetPlatformOverride = null;
      }
    });

    testWidgets(
      'Android compact uses mobile server strip and vertical layout',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        debugDefaultTargetPlatformOverride = TargetPlatform.android;

        final fixture = await _SftpScreenFixture.create();
        try {
          await tester.pumpWidget(fixture.host());
          await tester.pumpAndSettle();

          expect(
            find.byKey(const ValueKey('sftp-server-expanded')),
            findsOneWidget,
          );
          expect(find.text('notes.md'), findsOneWidget);
        } finally {
          await fixture.dispose();
          debugDefaultTargetPlatformOverride = null;
        }
      },
    );

    testWidgets('Android tablet expanded uses two-column workspace', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1000, 700);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      debugDefaultTargetPlatformOverride = TargetPlatform.android;

      final fixture = await _SftpScreenFixture.create();
      try {
        await tester.pumpWidget(fixture.host());
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey('sftp-server-expanded')),
          findsNothing,
        );
        expect(
          find.byKey(const ValueKey('sftp-server-tile-server-1')),
          findsOneWidget,
        );
        expect(find.text('notes.md'), findsOneWidget);
      } finally {
        await fixture.dispose();
        debugDefaultTargetPlatformOverride = null;
      }
    });
  });
}

final class _SftpScreenFixture {
  _SftpScreenFixture._({
    required this.module,
    required this.viewModel,
    required this.backend,
    required this.settings,
    required this.catalog,
  });

  final SftpModule module;
  final SftpViewModel viewModel;
  final FakeSftpBackend backend;
  final _FakeSftpSettings settings;
  final _FakeSftpCatalog catalog;

  static Future<_SftpScreenFixture> create() async {
    final backend = FakeSftpBackend()
      ..connectionId = 'server-1'
      ..connectionName = 'Production'
      ..currentPath = '/srv'
      ..state = SftpConnectionState.connected
      ..isConnected = true
      ..entries = [
        const SftpEntry(
          connectionId: 'server-1',
          targetFingerprint: 'target-1',
          name: 'logs',
          path: '/srv/logs',
          lowerName: 'logs',
          isDirectory: true,
          isLink: false,
          sizeLabel: '-',
        ),
        const SftpEntry(
          connectionId: 'server-1',
          targetFingerprint: 'target-1',
          name: 'notes.md',
          path: '/srv/notes.md',
          lowerName: 'notes.md',
          isDirectory: false,
          isLink: false,
          size: 2048,
          sizeLabel: '2 KB',
        ),
      ];
    final module = SftpModule(
      databaseFactory: () => SftpDatabase.forTesting(NativeDatabase.memory()),
    );
    await module.register(
      ModuleContext.fromMap(<Type, Object>{
        SshSessionManager: FakeSshSessionManager(),
        SftpBackend: backend,
      }),
    );
    await module.initialize();
    await module.activate();

    return _SftpScreenFixture._(
      module: module,
      viewModel: SftpViewModel(module.service),
      backend: backend,
      settings: _FakeSftpSettings(),
      catalog: _FakeSftpCatalog(),
    );
  }

  Widget host({ThemeData? theme, bool routeScoped = false}) {
    const screen = Scaffold(body: SftpScreen());
    final app = MaterialApp(
      theme: theme,
      // 切换界面体系必须在同一帧生效，否则断言会读到动画中间态的主题。
      themeAnimationDuration: Duration.zero,
      home: routeScoped ? _scope(screen) : screen,
    );
    return routeScoped ? app : _scope(app);
  }

  Widget _scope(Widget child) => MultiProvider(
    providers: [
      ChangeNotifierProvider<SftpViewModel>.value(value: viewModel),
      ListenableProvider<SftpSettingsPort>.value(value: settings),
      ChangeNotifierProvider<_FakeSftpCatalog>.value(value: catalog),
      ListenableProvider<SftpConnectionCatalogPort>.value(value: catalog),
      Provider<SftpHostKeyConfirmationPort>.value(
        value: const _FakeSftpHostKeyConfirmation(),
      ),
    ],
    child: child,
  );

  Future<void> dispose() async {
    viewModel.dispose();
    settings.dispose();
    catalog.dispose();
    await module.dispose();
  }
}

final class _FakeSftpCatalog extends ChangeNotifier
    implements SftpConnectionCatalogPort {
  @override
  bool isLoading = false;

  @override
  List<SftpConnectionInfo> connections = const [
    SftpConnectionInfo(
      id: 'server-1',
      name: 'Production',
      host: 'prod.example.com',
      port: 2222,
      username: 'deployment-user',
    ),
  ];

  @override
  Future<void> reorderConnections(int oldIndex, int newIndex) async {}
}

final class _FakeSftpSettings extends ChangeNotifier
    implements SftpSettingsPort {
  @override
  SftpLanguage language = SftpLanguage.english;

  @override
  int sftpDownloadLimitBytes = 64 * 1024 * 1024;

  @override
  int sftpTextPreviewLimitBytes = 4 * 1024 * 1024;

  @override
  int sftpRichPreviewLimitBytes = 16 * 1024 * 1024;

  @override
  int sftpTextEditLimitBytes = 4 * 1024 * 1024;

  @override
  Future<void> setSftpDownloadLimitBytes(int bytes) async {
    sftpDownloadLimitBytes = bytes;
  }

  @override
  Future<void> setSftpTextPreviewLimitBytes(int bytes) async {
    sftpTextPreviewLimitBytes = bytes;
  }

  @override
  Future<void> setSftpRichPreviewLimitBytes(int bytes) async {
    sftpRichPreviewLimitBytes = bytes;
  }

  @override
  Future<void> setSftpTextEditLimitBytes(int bytes) async {
    sftpTextEditLimitBytes = bytes;
  }
}

final class _FakeSftpHostKeyConfirmation
    implements SftpHostKeyConfirmationPort {
  const _FakeSftpHostKeyConfirmation();

  @override
  Future<bool> confirm(SshHostKeyPromptRequest request) async => true;
}
