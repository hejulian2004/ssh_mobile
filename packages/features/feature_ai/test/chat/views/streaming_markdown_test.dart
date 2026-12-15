import 'package:app_core/app_core.dart';
import 'package:feature_ai/ai_chat.dart' show MessageBubble;
import 'package:feature_ai/feature_ai.dart';
import 'package:feature_playbook/feature_playbook.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gpt_markdown/gpt_markdown.dart';
import 'package:provider/provider.dart';

void main() {
  testWidgets('streaming reuses completed Markdown when the tail changes', (
    tester,
  ) async {
    final ports = _UnusedPorts();
    final settings = _Settings();
    final viewModel = AiChatViewModel(
      workspace: (
        storageService: ports,
        playbookService: ports,
        ragService: ports,
        appSettings: settings,
      ),
      host: (
        sshService: ports,
        sftpService: ports,
        performanceMonitorService: ports,
      ),
    );
    final completed = List.filled(
      55,
      'Completed paragraph. ',
    ).join().trimRight();
    final text = ValueNotifier('$completed\n\nTail begins\n');
    final status = ValueNotifier('Working');
    addTearDown(text.dispose);
    addTearDown(status.dispose);
    addTearDown(settings.dispose);
    addTearDown(viewModel.dispose);

    /// 按指定内容重建流式消息，复用同一测试视图。
    Future<void> render(List<AiMessageTrace> traces) => tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<AiChatViewModel>.value(value: viewModel),
          ListenableProvider<AiSettingsPort>.value(value: settings),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: MessageBubble(
                message: AiChatMessageRecord(
                  role: 'assistant',
                  text: '',
                  createdAt: DateTime.utc(2026),
                  traces: traces,
                ),
                chatId: 'fixture',
                index: 0,
                streamingTextListenable: text,
                streamingStatusListenable: status,
              ),
            ),
          ),
        ),
      ),
    );
    await render([]);
    await tester.pump(const Duration(milliseconds: 350));
    final markdown = find.byType(GptMarkdown);
    expect(tester.widgetList<GptMarkdown>(markdown), hasLength(2));
    final prefix = tester.widget<GptMarkdown>(markdown.first);
    final tail = tester.widget<GptMarkdown>(markdown.last);

    expect(find.text('Working'), findsNothing);
    status.value = 'Running internal_tool...';
    await tester.pump();
    expect(find.textContaining('internal_tool'), findsNothing);
    expect(tester.widget<GptMarkdown>(markdown.last), same(tail));
    text.value += 'Published tail';
    await tester.pump();
    expect(tester.widget<GptMarkdown>(markdown.first), same(prefix));
    expect(
      tester.widget<GptMarkdown>(markdown.last).data,
      contains('Published tail'),
    );
    text.value = '';
    await tester.pump();
    expect(find.text('Working on your request…'), findsOneWidget);
    final request = AiMessageTrace.create(
      kind: 'tool_request',
      title: 'internal_tool',
      content: '{}',
    );
    await render([request]);
    expect(find.text('Running tools…'), findsOneWidget);
    expect(find.textContaining('internal_tool'), findsNothing);
    final result = AiMessageTrace.create(
      kind: 'tool_result',
      title: 'internal_tool',
      content: '{}',
    );
    await render([request, result]);
    expect(find.text('Reviewing results…'), findsOneWidget);
    await render([
      request,
      result,
      AiMessageTrace.create(
        kind: 'agent_run_summary',
        title: 'internal_summary',
        content: '{"finalOutcome":"approvalRejected"}',
      ),
    ]);
    expect(find.textContaining('Execution stopped.'), findsOneWidget);
    expect(find.textContaining('internal_summary'), findsNothing);
    settings.enableDiagnostics();
    await tester.pump();
    expect(find.text('Running internal_tool...'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });
}

final class _Settings extends ChangeNotifier implements AiSettingsPort {
  @override
  AppLanguage get language => AppLanguage.en;
  @override
  bool developerMode = false;

  /// 触发诊断开关变更，验证现有消息同步刷新。
  void enableDiagnostics() {
    developerMode = true;
    notifyListeners();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final class _UnusedPorts
    implements
        AiStoragePort,
        AiSshPort,
        AiSftpPort,
        AiMonitoringPort,
        PlaybookAutomationPort,
        RagCapability {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
