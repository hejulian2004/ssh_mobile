import 'package:app_core/app_core.dart';
import 'package:app_ui/app_ui.dart';
import 'package:feature_ai/feature_ai.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

final class _FakeAiStorage implements AiStoragePort {
  List<AiSkillRecord> skills = const [];

  @override
  Future<List<AiSkillRecord>> loadAiSkills() async => skills;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final class _FakeAiSettings extends ChangeNotifier implements AiSettingsPort {
  /// 技能页夹具采用普通用户的显示偏好。
  @override
  bool get developerMode => false;

  @override
  AppLanguage language = AppLanguage.en;

  @override
  bool get isEnglish => true;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  testWidgets(
    'AiSkillsScreen renders AppSkeletonizer when loading with empty skills',
    (tester) async {
      final storage = _FakeAiStorage();
      final settings = _FakeAiSettings();
      final viewModel = AiSkillsViewModel(
        storageService: storage,
        appSettings: settings,
      );
      addTearDown(viewModel.dispose);
      addTearDown(settings.dispose);

      await tester.pumpWidget(
        ChangeNotifierProvider.value(
          value: viewModel,
          child: const MaterialApp(home: AiSkillsScreen()),
        ),
      );

      expect(find.byType(AppSkeletonizer), findsOneWidget);
    },
  );

  testWidgets(
    'AiSkillsScreen renders empty state when skills are loaded and empty',
    (tester) async {
      final storage = _FakeAiStorage();
      final settings = _FakeAiSettings();
      final viewModel = AiSkillsViewModel(
        storageService: storage,
        appSettings: settings,
      );
      addTearDown(viewModel.dispose);
      addTearDown(settings.dispose);
      await viewModel.loadSkills();

      await tester.pumpWidget(
        ChangeNotifierProvider.value(
          value: viewModel,
          child: const MaterialApp(home: AiSkillsScreen()),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(AppSkeletonizer), findsNothing);
      expect(find.text('No custom skills yet'), findsOneWidget);
    },
  );

  testWidgets(
    'AiSkillsScreen renders real skill items when skills are loaded and present',
    (tester) async {
      final storage = _FakeAiStorage()
        ..skills = [
          AiSkillRecord(
            id: 'skill-1',
            name: 'Deployment Helper',
            description: 'Helps with deployments',
            content: 'Instructions',
            createdAt: DateTime.now(),
            updatedAt: DateTime.now(),
          ),
        ];
      final settings = _FakeAiSettings();
      final viewModel = AiSkillsViewModel(
        storageService: storage,
        appSettings: settings,
      );
      addTearDown(viewModel.dispose);
      addTearDown(settings.dispose);
      await viewModel.loadSkills();

      await tester.pumpWidget(
        ChangeNotifierProvider.value(
          value: viewModel,
          child: const MaterialApp(home: AiSkillsScreen()),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(AppSkeletonizer), findsNothing);
      expect(find.text('Deployment Helper'), findsOneWidget);
    },
  );

  // 界面体系开关在 AI Skills 屏上的落点：列表是否落进统一内容面（SFTP 同一配方）。
  testWidgets(
    'the interface switch moves the skills list onto the content face',
    (tester) async {
      final storage = _FakeAiStorage()
        ..skills = [
          AiSkillRecord(
            id: 'skill-1',
            name: 'Deployment Helper',
            description: 'Helps with deployments',
            content: 'Instructions',
            createdAt: DateTime(2026, 7, 13),
            updatedAt: DateTime(2026, 7, 13),
          ),
        ];
      final settings = _FakeAiSettings();
      final viewModel = AiSkillsViewModel(
        storageService: storage,
        appSettings: settings,
      );
      addTearDown(viewModel.dispose);
      addTearDown(settings.dispose);
      await viewModel.loadSkills();

      Widget host(AppUiStyle style) => ChangeNotifierProvider.value(
        value: viewModel,
        child: MaterialApp(
          themeAnimationDuration: Duration.zero,
          theme: AppTheme.lightThemeFor().copyWith(
            extensions: [AppUiStyleExtension(style)],
          ),
          home: const AiSkillsScreen(),
        ),
      );

      await tester.pumpWidget(host(AppUiStyle.legacy));
      await tester.pumpAndSettle();
      expect(find.text('Deployment Helper'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('ai-skills-face')),
        findsNothing,
        reason: '开关关闭时不得出现新体系内容面',
      );

      await tester.pumpWidget(host(AppUiStyle.redesigned));
      await tester.pumpAndSettle();

      final faceFinder = find.byKey(const ValueKey('ai-skills-face'));
      final face = tester.widget<Material>(faceFinder);
      expect(
        face.shape,
        isA<AppContinuousBorder>(),
        reason: '内容面用全站那一档连续曲率，不许混普通圆角',
      );
      expect(face.color, isNotNull, reason: '内容面必须显式给底色');
      expect(face.clipBehavior, Clip.antiAlias);

      // 阴影必须画在表面之外：承载面的祖先里有一层「只画阴影」的 DecoratedBox。
      final outsideShadow = tester
          .widgetList<DecoratedBox>(
            find.ancestor(of: faceFinder, matching: find.byType(DecoratedBox)),
          )
          .map((shell) => shell.decoration)
          .whereType<BoxDecoration>()
          .where(
            (decoration) =>
                decoration.boxShadow?.length == 1 &&
                decoration.boxShadow!.single.offset == const Offset(0, 2),
          );
      expect(outsideShadow, isNotEmpty, reason: '一层紧阴影，画在表面之外');

      expect(find.text('Deployment Helper'), findsOneWidget, reason: '翻面不许丢内容');
      expect(tester.takeException(), isNull);
    },
  );
}
