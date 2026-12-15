import 'package:feature_playbook/feature_playbook.dart';
import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:app_core/app_core.dart' as app_core;
import 'package:feature_playbook/feature_playbook.dart' as feature_playbook;
import 'package:feature_rag/feature_rag.dart' as feature_rag;
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:feature_ai/ai_chat.dart';
import 'package:feature_ai/feature_ai.dart' as ai;
import 'package:ssh_mobile/services/app_log_service.dart';
import 'package:ssh_mobile/services/app_settings.dart';
import 'package:ssh_mobile/services/cloud_agent/cloud_agent_gateway.dart';
import 'package:ssh_mobile/services/network/network_identity_service.dart';
import 'package:feature_monitoring/feature_monitoring.dart' as monitoring;

import 'package:ssh_mobile/app/sftp_backend_adapters.dart';
import 'package:ssh_mobile/services/ssh_service.dart';
import '../../test_utils/test_storage_adapter.dart';

import '../../test_utils/ai_port_adapters.dart';

Future<void> _pumpChatUi(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 500));
}

Future<void> _waitForInitialChat(
  WidgetTester tester,
  AiChatViewModel viewModel,
) async {
  await tester.runAsync(() async {
    for (var attempt = 0; attempt < 100; attempt++) {
      if (!viewModel.loading && viewModel.activeChat != null) return;
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
  });
  await tester.pump();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('LLM settings opening is single-flight and safely retryable', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final originalPlatform = debugDefaultTargetPlatformOverride;
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    addTearDown(() {
      debugDefaultTargetPlatformOverride = originalPlatform;
    });
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});

    final storage = _GuardedSettingsStorage();
    final settings = AppSettings();
    var settingsRequest = 0;
    final active = ValueNotifier<bool>(true);
    addTearDown(active.dispose);
    late final AppLogService logs;

    late final SshService ssh;
    late final SftpService sftp;
    late final monitoring.MonitoringService monitor;
    late final PlaybookService playbooks;
    late final TestRagService rag;
    await tester.runAsync(() async {
      logs = AppLogService.instance;
      logs.clear();
      await storage.init();
      attachTestAiRepository(storage);
      await settings.init();
      await settings.toggleLanguage();
      ssh = createTestSshService(storage);
      sftp = createTestSftpService(storage);
      monitor = createTestPerformanceMonitorService(ssh, storage);
      playbooks = createTestPlaybook(
        repository: storage.playbookRepository,
        sshService: ssh,
      );
      rag = await createTestRagService(storage);
    });
    final gateway = await AppCloudAgentGateway.load(
      NetworkIdentityService(),
      defaultUrl: '',
    );
    addTearDown(gateway.dispose);
    final factory = AiChatRuntimeFactory(
      workspace: (
        storageService: aiStoragePort(storage),
        playbookService: playbooks,
        ragService: aiRagCapability(rag),
        appSettings: aiSettingsPort(settings),
      ),
      host: (
        sshService: aiSshPort(ssh),
        sftpService: aiSftpPort(sftp),
        performanceMonitorService: aiMonitoringPort(monitor),
      ),
      services: (
        cloudGateway: gateway,
        traceRepository: null,
        serverCatalogService: null,
        serverDiagnosticsService: null,
      ),
    );
    installTestAiLogger();
    addTearDown(logs.clear);

    try {
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<TestStorageAdapter>.value(value: storage),
            Provider<ai.AiStoragePort>.value(value: aiStoragePort(storage)),
            ChangeNotifierProvider<SshService>.value(value: ssh),
            Provider<ai.AiSshPort>.value(value: aiSshPort(ssh)),
            ChangeNotifierProvider<SftpService>.value(value: sftp),
            Provider<ai.AiSftpPort>.value(value: aiSftpPort(sftp)),
            ChangeNotifierProvider<monitoring.MonitoringService>.value(
              value: monitor,
            ),
            Provider<ai.AiMonitoringPort>.value(
              value: aiMonitoringPort(monitor),
            ),
            ChangeNotifierProvider<PlaybookService>.value(value: playbooks),
            // 旧测试仍保留具体实现，同时按公开 Contract 注入 Playbook 能力。
            ListenableProvider<feature_playbook.PlaybookAutomationPort>.value(
              value: playbooks,
            ),
            ChangeNotifierProvider<TestRagService>.value(value: rag),
            // 旧测试保留具体实现，同时按 RAG 公共 Contract 注入能力。
            ListenableProvider<feature_rag.RagCapability>.value(value: rag),
            Provider<app_core.RagCapability>.value(value: aiRagCapability(rag)),
            ChangeNotifierProvider<AppSettings>.value(value: settings),
            ListenableProvider<ai.AiSettingsPort>.value(
              value: aiSettingsPort(settings),
            ),
          ],
          child: MaterialApp(
            home: ValueListenableBuilder<bool>(
              valueListenable: active,
              builder: (context, isActive, child) => Offstage(
                offstage: !isActive,
                child: LlmChatScreen(
                  presentation: (
                    active: isActive,
                    settingsRequest: settingsRequest,
                    initialText: null,
                    onHistoryVisibilityChanged: null,
                  ),
                  viewModelFactory: (_) => AiChatViewModel(
                    workspace: (
                      storageService: factory.storageService,
                      playbookService: factory.playbookService,
                      ragService: factory.ragService,
                      appSettings: factory.appSettings,
                    ),
                    host: (
                      sshService: factory.sshService,
                      sftpService: factory.sftpService,
                      performanceMonitorService:
                          factory.performanceMonitorService,
                    ),
                    runtimeFactory: factory,
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await _pumpChatUi(tester);
      final baselineLoads = storage.settingsLoads;
      final openSettings = find.byKey(const ValueKey('chat-open-llm-settings'));
      final openSettingsButton = find.byKey(
        const ValueKey('chat-open-llm-settings-button'),
      );
      expect(openSettings, findsOneWidget);
      expect(tester.getSize(openSettings).height, greaterThanOrEqualTo(48));
      expect(tester.getSize(openSettings).width, greaterThanOrEqualTo(48));
      final viewModel = tester
          .element(openSettingsButton)
          .read<AiChatViewModel>();
      await _waitForInitialChat(tester, viewModel);

      final gate = storage.blockNextLoad();
      await tester.tap(openSettingsButton);
      await tester.tap(openSettingsButton);
      expect(storage.settingsLoads, baselineLoads + 1);
      await tester.pump();
      expect(tester.widget<IconButton>(openSettingsButton).onPressed, isNull);

      gate.complete();
      await _pumpChatUi(tester);
      expect(find.byType(LlmSettingsScreen), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('llm-settings-close')));
      await _pumpChatUi(tester);
      expect(find.byType(LlmSettingsScreen), findsNothing);
      expect(
        tester.widget<IconButton>(openSettingsButton).onPressed,
        isNotNull,
      );

      final inactiveGate = storage.blockNextLoad();
      await tester.tap(openSettingsButton);
      await tester.pump();
      active.value = false;
      await tester.pump();
      active.value = true;
      await tester.pump();
      inactiveGate.complete();
      await _pumpChatUi(tester);
      expect(find.byType(LlmSettingsScreen), findsNothing);
      expect(find.byType(SnackBar), findsNothing);
      expect(storage.settingsLoads, baselineLoads + 2);
      expect(
        tester.widget<IconButton>(openSettingsButton).onPressed,
        isNotNull,
      );

      final inactiveFailureGate = storage.blockNextLoad();
      storage.failNextLoad = true;
      await tester.tap(openSettingsButton);
      await tester.pump();
      active.value = false;
      await tester.pump();
      active.value = true;
      await tester.pump();
      inactiveFailureGate.complete();
      await _pumpChatUi(tester);
      expect(find.byType(LlmSettingsScreen), findsNothing);
      expect(find.byType(SnackBar), findsNothing);
      expect(storage.settingsLoads, baselineLoads + 3);
      expect(
        tester.widget<IconButton>(openSettingsButton).onPressed,
        isNotNull,
      );

      logs.clear();
      storage.failNextLoad = true;
      await tester.tap(openSettingsButton);
      await _pumpChatUi(tester);
      expect(
        find.text('Unable to open LLM settings. Try again.'),
        findsOneWidget,
      );
      expect(
        find.textContaining(r'C:\private\llm-settings.json'),
        findsNothing,
      );
      expect(find.byType(LlmSettingsScreen), findsNothing);
      expect(
        tester.widget<IconButton>(openSettingsButton).onPressed,
        isNotNull,
      );
      final openFailure = logs.entries.singleWhere(
        (entry) => entry.message == 'Failed to open LLM settings',
      );
      expect(openFailure.normalizedLevel, AppLogLevel.error);
      expect(
        logs.entries.map((entry) => entry.text).join('\n'),
        isNot(contains(r'C:\private\llm-settings.json')),
      );

      await tester.tap(openSettingsButton);
      await _pumpChatUi(tester);
      expect(find.byType(LlmSettingsScreen), findsOneWidget);
      expect(storage.settingsLoads, baselineLoads + 5);
      await tester.tap(find.byKey(const ValueKey('llm-settings-close')));
      await _pumpChatUi(tester);

      logs.clear();
      final originalModel = viewModel.activeChat!.model;
      final baselineChatSaves = storage.chatSaveAttempts;
      storage.failNextChatSave = true;
      await tester.tap(openSettingsButton);
      await _pumpChatUi(tester);
      final modelField = find.byWidgetPredicate(
        (widget) =>
            widget is DropdownButtonFormField<String> &&
            widget.decoration.labelText == 'Model',
      );
      expect(modelField, findsOneWidget);
      await tester.tap(modelField);
      await _pumpChatUi(tester);
      await tester.tap(find.text(_GuardedSettingsStorage.alternateModel).last);
      await _pumpChatUi(tester);
      await tester.tap(find.widgetWithText(FilledButton, 'Save'));
      await _pumpChatUi(tester);
      expect(
        find.text(
          'Settings were saved, but the active chat could not update. '
          'Try again or start a new chat.',
        ),
        findsOneWidget,
      );
      expect(
        find.text('Unable to open LLM settings. Try again.'),
        findsNothing,
      );
      expect(find.byType(LlmSettingsScreen), findsNothing);
      final applyFailure = logs.entries.singleWhere(
        (entry) => entry.message == 'Failed to apply saved LLM settings',
      );
      expect(applyFailure.normalizedLevel, AppLogLevel.error);
      expect(
        logs.entries.map((entry) => entry.text).join('\n'),
        isNot(contains(r'C:\private\active-chat.json')),
      );
      expect(storage.chatSaveAttempts, baselineChatSaves + 1);
      expect(viewModel.activeChat!.model, originalModel);

      ScaffoldMessenger.of(
        tester.element(openSettingsButton),
      ).hideCurrentSnackBar();
      await _pumpChatUi(tester);
      await tester.tap(openSettingsButton);
      await _pumpChatUi(tester);
      final baseUrlField = find.byWidgetPredicate(
        (widget) =>
            widget is TextField && widget.decoration?.labelText == 'Base URL',
      );
      expect(baseUrlField, findsOneWidget);
      await tester.enterText(baseUrlField, 'https://api.retry.example/v1');
      await tester.pump();
      await tester.tap(find.widgetWithText(FilledButton, 'Save'));
      await _pumpChatUi(tester);
      expect(find.byType(LlmSettingsScreen), findsNothing);
      expect(storage.chatSaveAttempts, baselineChatSaves + 2);
      expect(
        viewModel.activeChat!.model,
        _GuardedSettingsStorage.alternateModel,
      );

      logs.clear();
      await tester.tap(openSettingsButton);
      await _pumpChatUi(tester);
      await tester.enterText(
        baseUrlField,
        'https://private.example/v1?token=top-secret-value',
      );
      await tester.pump();
      storage.failNextSettingsSave = true;
      await tester.tap(find.widgetWithText(FilledButton, 'Save'));
      await _pumpChatUi(tester);
      final settingsError = find.byKey(const ValueKey('llm-settings-error'));
      expect(settingsError, findsOneWidget);
      expect(
        find.descendant(
          of: settingsError,
          matching: find.text(
            'Unable to save LLM settings. Check the values and try again.',
          ),
        ),
        findsOneWidget,
      );
      final saveFailure = logs.entries.singleWhere(
        (entry) => entry.message == 'LLM settings save failed',
      );
      expect(saveFailure.normalizedLevel, AppLogLevel.error);
      final saveLogText = logs.entries.map((entry) => entry.text).join('\n');
      expect(saveLogText, isNot(contains('top-secret-value')));
      expect(saveLogText, isNot(contains('private.example')));
      expect(saveLogText, isNot(contains(r'C:\private\llm-config.json')));
      expect(
        saveLogText,
        isNot(contains(_GuardedSettingsStorage.alternateModel)),
      );
      await tester.enterText(baseUrlField, 'https://api.retry.example/v1');
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('llm-settings-close')));
      await _pumpChatUi(tester);
      expect(find.byType(LlmSettingsScreen), findsNothing);

      logs.clear();
      final toggle = find.byKey(const Key('agent_execution_target_toggle'));
      expect(toggle, findsNothing);
      active.value = false;
      await tester.pump();
      settingsRequest++;
      active.value = true;
      await _pumpChatUi(tester);
      await _pumpChatUi(tester);
      expect(find.byType(LlmSettingsScreen), findsOneWidget);
      final field = find.byKey(const ValueKey('cloud-agent-gateway'));
      expect(field, findsNothing);
      await tester.ensureVisible(find.text('Cloud Agent'));
      await tester.tap(find.text('Cloud Agent'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(field);
      await tester.enterText(field, 'https://agent.example.test');
      await tester.pump();
      await tester.tap(find.widgetWithText(FilledButton, 'Save'));
      await _pumpChatUi(tester);
      expect(toggle, findsOneWidget);
      expect(viewModel.cloudSession?.host, 'agent.example.test');
      await tester.runAsync(
        () => viewModel.switchExecution(viewModel.activeChatId!, true),
      );
      await _pumpChatUi(tester);
      expect(viewModel.cloudConsent, isTrue);
      expect(find.text('Only text since switching is shared'), findsOneWidget);
      final tools = find.byKey(const ValueKey('chat-composer-tools'));
      expect(tools, findsNothing);
      final input = find.byKey(const ValueKey('chat-composer-input'));
      await tester.enterText(input, '/plan inspect');
      await tester.pump();
      expect(find.text('Switch to Local to use /plan.'), findsOneWidget);
      expect(
        tester
            .widget<IconButton>(
              find.byKey(const ValueKey('chat-composer-send')),
            )
            .onPressed,
        isNull,
      );
      final before = viewModel.activeChat!;
      await tester.runAsync(() => viewModel.sendText(text: '/plan inspect'));
      expect(viewModel.activeChat, same(before));
      await tester.enterText(input, '');
      await tester.pump(const Duration(seconds: 5));
      await _pumpChatUi(tester);
      await tester.tap(find.byTooltip('Cloud account'));
      await _pumpChatUi(tester);
      expect(find.text('agent.example.test'), findsOneWidget);
      expect(find.text('Sign in'), findsOneWidget);
      await tester.tap(find.text('Close'));
      await _pumpChatUi(tester);
      final cloudHistory = before.copyWith(
        messages: [
          ai.AiChatMessageRecord(
            role: 'user',
            text: 'fixture',
            createdAt: DateTime.utc(2026),
          ),
          ai.AiChatMessageRecord(
            role: 'assistant',
            text: 'reply',
            createdAt: DateTime.utc(2026, 1, 2),
          ),
        ],
      );
      await tester.runAsync(() => viewModel.updateActiveChat(cloudHistory));
      await _pumpChatUi(tester);
      expect(find.byTooltip('Cloud account'), findsOneWidget);
      await tester.runAsync(() => viewModel.regenerateAssistant(1));
      await tester.runAsync(() => viewModel.editUserMessage(0, 'new'));
      expect(viewModel.activeChat, same(cloudHistory));
      await gateway.save('https://second.example.test');
      expect(viewModel.cloudConsent, isFalse);
      await tester.tap(toggle);
      await _pumpChatUi(tester);
      await _waitForInitialChat(tester, viewModel);
      expect(viewModel.activeChat!.cloudExecution, isFalse);
      expect(tools, findsOneWidget);
      await gateway.save('');
      await _pumpChatUi(tester);
      expect(toggle, findsNothing);

      const sensitiveSettingsValues = [
        'https://private-save.example/v1?token=endpoint-secret',
        'private-main-model',
        'private-helper-model',
        'private-audit-model',
        'https://private-quark.example/search?token=quark-secret',
      ];
      await tester.runAsync(() async {
        await storage.saveAiConnectionSettings(
          baseUrl: sensitiveSettingsValues[0],
          model: sensitiveSettingsValues[1],
          helperModel: sensitiveSettingsValues[2],
          auditModel: sensitiveSettingsValues[3],
          quarkSearchEndpoint: sensitiveSettingsValues[4],
          apiKey: 'valid-api-key-marker-for-log-test',
        );
      });
      final savedSettingsLog = logs.entries.singleWhere(
        (entry) => entry.message == 'LLM settings saved',
      );
      expect(savedSettingsLog.details, contains('hasBaseUrl=true'));
      expect(savedSettingsLog.details, contains('modelConfigured=true'));
      expect(savedSettingsLog.details, contains('helperModelConfigured=true'));
      expect(savedSettingsLog.details, contains('auditModelConfigured=true'));
      expect(
        savedSettingsLog.details,
        contains('quarkEndpointConfigured=true'),
      );
      final savedSettingsLogText = logs.entries
          .map((entry) => entry.text)
          .join('\n');
      for (final sensitiveFragment in [
        'private-save.example',
        'endpoint-secret',
        'private-main-model',
        'private-helper-model',
        'private-audit-model',
        'private-quark.example',
        'quark-secret',
        'valid-api-key-marker',
      ]) {
        expect(savedSettingsLogText, isNot(contains(sensitiveFragment)));
      }

      logs.clear();
      const rejectedBaseUrl =
          'https://private-rejected.example/v1?token=rejected-secret';
      const rejectedModel = 'private-rejected-model';
      await tester.runAsync(() async {
        await expectLater(
          storage.saveAiConnectionSettings(
            baseUrl: rejectedBaseUrl,
            model: rejectedModel,
            apiKey: 'invalid-key\nsecret',
          ),
          throwsA(isA<FormatException>()),
        );
      });
      final rejectedSettingsLog = logs.entries.singleWhere(
        (entry) => entry.message == 'LLM settings rejected invalid API key',
      );
      expect(rejectedSettingsLog.details, contains('hasBaseUrl=true'));
      expect(rejectedSettingsLog.details, contains('modelConfigured=true'));
      final rejectedSettingsLogText = logs.entries
          .map((entry) => entry.text)
          .join('\n');
      expect(
        rejectedSettingsLogText,
        isNot(contains('private-rejected.example')),
      );
      expect(rejectedSettingsLogText, isNot(contains('rejected-secret')));
      expect(rejectedSettingsLogText, isNot(contains(rejectedModel)));
      expect(rejectedSettingsLogText, isNot(contains('invalid-key')));

      final disposeGate = storage.blockNextLoad();
      await tester.tap(openSettingsButton);
      await tester.pump();
      await tester.pumpWidget(const SizedBox.shrink());
      disposeGate.complete();
      await _pumpChatUi(tester);
      expect(tester.takeException(), isNull);
    } finally {
      storage.releasePendingLoads();
      await _pumpChatUi(tester);
      await tester.pumpWidget(const SizedBox.shrink());
      debugDefaultTargetPlatformOverride = originalPlatform;
      playbooks.dispose();
      monitor.dispose();
      sftp.dispose();
      ssh.dispose();
      settings.dispose();
      await tester.runAsync(() async {
        await storage.shutdown();
      });
      // TestStorageAdapter owns the RAG module. Await the owner's shutdown
      // before synchronously disposing the wrapper; starting its async close
      // in the widget-test fake async zone would deadlock a later runAsync.
      rag.dispose();
      storage.dispose();
    }
  });
}

class _GuardedSettingsStorage extends TestStorageAdapter {
  static const alternateModel = 'settings-apply-test-model';

  _GuardedSettingsStorage() : super();

  int settingsLoads = 0;
  int chatSaveAttempts = 0;
  bool failNextLoad = false;
  bool failNextChatSave = false;
  bool failNextSettingsSave = false;
  Completer<void>? _nextLoadGate;
  final List<Completer<void>> _loadGates = [];

  Completer<void> blockNextLoad() {
    final gate = Completer<void>();
    _loadGates.add(gate);
    return _nextLoadGate = gate;
  }

  void releasePendingLoads() {
    for (final gate in _loadGates) {
      if (!gate.isCompleted) gate.complete();
    }
  }

  @override
  Future<AiConnectionSettings> loadAiConnectionSettings() async {
    settingsLoads += 1;
    final gate = _nextLoadGate;
    if (gate != null) {
      _nextLoadGate = null;
      await gate.future;
    }
    if (failNextLoad) {
      failNextLoad = false;
      throw StateError(r'failed to read C:\private\llm-settings.json');
    }
    return super.loadAiConnectionSettings();
  }

  @override
  Future<List<String>> loadCachedAiModels({String? baseUrl}) async {
    return const ['deepseek-v4-flash', alternateModel];
  }

  @override
  Future<void> applyAiConnectionSettings(
    ai.AiConnectionSettingsUpdate update,
  ) async {
    if (failNextSettingsSave) {
      failNextSettingsSave = false;
      throw StateError(
        r'failed to write C:\private\llm-config.json?token=raw-secret',
      );
    }
    await super.applyAiConnectionSettings(update);
  }

  @override
  Future<void> saveAiChat(AiChatRecord chat) async {
    chatSaveAttempts += 1;
    if (failNextChatSave) {
      failNextChatSave = false;
      throw StateError(r'failed to write C:\private\active-chat.json');
    }
    await super.saveAiChat(chat);
  }
}
