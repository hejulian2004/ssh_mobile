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
      storageService: ports,
      sshService: ports,
      sftpService: ports,
      performanceMonitorService: ports,
      playbookService: ports,
      ragService: ports,
      appSettings: settings,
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

    await tester.pumpWidget(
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
    await tester.pump(const Duration(milliseconds: 350));
    final markdown = find.byType(GptMarkdown);
    expect(tester.widgetList<GptMarkdown>(markdown), hasLength(2));
    final prefix = tester.widget<GptMarkdown>(markdown.first);
    final tail = tester.widget<GptMarkdown>(markdown.last);

    status.value = 'Still working';
    await tester.pump();
    expect(tester.widget<GptMarkdown>(markdown.last), same(tail));
    text.value += 'Published tail';
    await tester.pump();
    expect(tester.widget<GptMarkdown>(markdown.first), same(prefix));
    expect(
      tester.widget<GptMarkdown>(markdown.last).data,
      contains('Published tail'),
    );
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });
}

final class _Settings extends ChangeNotifier implements AiSettingsPort {
  @override
  AppLanguage get language => AppLanguage.en;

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
