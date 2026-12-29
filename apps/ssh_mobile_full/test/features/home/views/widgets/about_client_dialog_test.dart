// Verifies About SSH Mobile dialog metadata, localization, and clipboard copy.
@Timeout(Duration(seconds: 30))
library;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ssh_mobile/features/home/views/widgets/about_client_dialog.dart';
import 'package:ssh_mobile/services/app_settings.dart';

/// Pumps a host scaffold with a button that opens [showAboutClientDialog].
Future<void> _pumpLauncher(
  WidgetTester tester, {
  required AppLanguage language,
  required bool lightweightMode,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => showAboutClientDialog(
              context,
              strings: AppStrings(language),
              lightweightMode: lightweightMode,
            ),
            child: const Text('Open About'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('Open About'));
  await tester.pumpAndSettle();
}

/// Registers widget tests covering About dialog copy and localization.
void main() {
  testWidgets('renders Chinese metadata and copies version summary', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    final copied = <String>[];
    // Intercept clipboard writes to assert exact copied payloads.
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
          if (call.method == 'Clipboard.setData') {
            final args = call.arguments as Map<dynamic, dynamic>;
            copied.add(args['text'] as String);
          }
          return null;
        });
    addTearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null);
    });

    await _pumpLauncher(
      tester,
      language: AppLanguage.zh,
      lightweightMode: true,
    );

    expect(find.byType(AboutDialog), findsOneWidget);
    expect(find.byType(SvgPicture), findsOneWidget);
    expect(find.text('SSH Mobile'), findsOneWidget);
    expect(find.text('版本 1.0.0（构建 1）'), findsOneWidget);
    expect(find.textContaining('macOS · 轻量模式'), findsOneWidget);
    expect(find.text(aboutClientLegalese), findsOneWidget);
    expect(find.text(aboutClientRepositoryUrl), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('about-copy-repository')));
    await tester.pumpAndSettle();
    expect(copied.last, aboutClientRepositoryUrl);

    await tester.tap(find.byKey(const ValueKey('about-copy-info')));
    await tester.pumpAndSettle();
    expect(copied.last, contains('SSH Mobile'));
    expect(copied.last, contains('1.0.0'));
    expect(copied.last, contains('macOS · 轻量模式'));
    expect(copied.last, contains(aboutClientRepositoryUrl));
  });

  testWidgets('renders English full-mode metadata and closes cleanly', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);

    await _pumpLauncher(
      tester,
      language: AppLanguage.en,
      lightweightMode: false,
    );

    expect(find.text('Version 1.0.0 (Build 1)'), findsOneWidget);
    expect(find.textContaining('Windows · Full mode'), findsOneWidget);
    expect(
      find.text(
        'Cross-platform SSH/SFTP, monitoring, and device collaboration client.',
      ),
      findsOneWidget,
    );
    expect(find.textContaining('Select "View licenses"'), findsOneWidget);
  });
}
