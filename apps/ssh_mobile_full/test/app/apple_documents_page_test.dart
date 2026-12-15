// Regression coverage for apple documents page.
import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ssh_mobile/app/apple_documents_page.dart';
import 'package:ssh_mobile/services/app_settings.dart';

/// Exercise apple documents page behavior and failure cases.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('ssh_mobile/apple_documents');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  /// Build a platform document fixture.
  Map<String, Object> document(String id) => {
    'id': id,
    'name': '$id.pdf',
    'size': 12,
    'canPreview': true,
  };

  /// Mount the document picker route for interaction.
  Future<void> openPage(WidgetTester tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: AppleDocumentsPage(strings: AppStrings(AppLanguage.en)),
      ),
    );
    await tester.pumpAndSettle();
  }

  setUp(() => SharedPreferences.setMockInitialValues({}));
  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  testWidgets('cancelled picker keeps the current document and its grant', (
    tester,
  ) async {
    var opens = 0;
    final released = <String>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'openDocument') {
        return opens++ == 0 ? document('first') : null;
      }
      if (call.method == 'releaseDocument') {
        released.add(call.arguments as String);
      }
      return null;
    });

    await openPage(tester);
    await tester.tap(find.text('Open file…'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Open file…'));
    await tester.pumpAndSettle();

    expect(find.text('first.pdf'), findsOneWidget);
    expect(released, isEmpty);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
    expect(released, ['first']);
  });

  testWidgets('save serializes requests and a failed save can be retried', (
    tester,
  ) async {
    final firstSave = Completer<bool>();
    var saves = 0;
    messenger.setMockMethodCallHandler(channel, (call) async {
      switch (call.method) {
        case 'openDocument':
          return document('first');
        case 'saveCopy':
          return saves++ == 0 ? firstSave.future : true;
      }
      return null;
    });

    await openPage(tester);
    await tester.tap(find.text('Open file…'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save a copy…'));
    await tester.pump();
    expect(
      tester
          .widget<OutlinedButton>(
            find.widgetWithText(OutlinedButton, 'Save a copy…'),
          )
          .onPressed,
      isNull,
    );
    expect(saves, 1);

    firstSave.completeError(PlatformException(code: 'SAVE_FAILED'));
    await tester.pumpAndSettle();
    expect(find.text('Could not save the copy. Try again.'), findsOneWidget);
    expect(find.text('first.pdf'), findsOneWidget);

    await tester.tap(find.text('Save a copy…'));
    await tester.pumpAndSettle();
    expect(find.text('Copy saved'), findsOneWidget);
    expect(saves, 2);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('closing the page releases a late document result', (
    tester,
  ) async {
    final pending = Completer<Map<String, Object>>();
    final released = <String>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'openDocument') return pending.future;
      if (call.method == 'releaseDocument') {
        released.add(call.arguments as String);
      }
      return null;
    });

    await openPage(tester);
    await tester.tap(find.text('Open file…'));
    await tester.pump();
    await tester.pumpWidget(const SizedBox());
    pending.complete(document('late'));
    await tester.pumpAndSettle();
    expect(released, ['late']);
  });
  testWidgets(
    'oversized files can be retried and preview uses the document ID',
    (tester) async {
      var opens = 0;
      final previewed = <String>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        switch (call.method) {
          case 'openDocument':
            if (opens++ == 0) throw PlatformException(code: 'TOO_LARGE');
            if (opens == 2) return document('previewable');
            return <String, Object>{...document('other'), 'canPreview': false};
          case 'previewDocument':
            previewed.add(call.arguments as String);
            return null;
          case 'releaseDocument':
            return null;
        }
        return null;
      });

      await openPage(tester);
      await tester.tap(find.text('Open file…'));
      await tester.pumpAndSettle();
      expect(find.text('The file exceeds the size limit.'), findsOneWidget);
      await tester.tap(find.text('Open file…'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Preview'));
      await tester.pumpAndSettle();
      expect(previewed, ['previewable']);
      await tester.tap(find.text('Open file…'));
      await tester.pumpAndSettle();
      expect(find.text('Preview'), findsNothing);
      expect(find.text('Save a copy…'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    },
  );

  testWidgets('an unavailable native bridge shows a retryable error', (
    tester,
  ) async {
    messenger.setMockMethodCallHandler(channel, (_) async {
      throw MissingPluginException();
    });
    await openPage(tester);
    await tester.tap(find.text('Open file…'));
    await tester.pumpAndSettle();
    expect(find.text('Could not open the file. Try again.'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });
  testWidgets('malformed platform payload shows a retryable error', (
    tester,
  ) async {
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'openDocument') {
        return <String, Object?>{'id': 123, 'name': 'bad.pdf'};
      }
      return null;
    });
    await openPage(tester);
    await tester.tap(find.text('Open file…'));
    await tester.pumpAndSettle();
    expect(find.text('Could not open the file. Try again.'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('limit defaults to unlimited and a manual limit persists', (
    tester,
  ) async {
    final limits = <Object?>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'openDocument') limits.add(call.arguments);
      return null;
    });
    await openPage(tester);
    await tester.pumpAndSettle();
    expect(find.text('Unlimited'), findsOneWidget);
    await tester.tap(find.text('Open file…'));
    await tester.pumpAndSettle();
    expect(limits, [0]);

    await tester.tap(find.text('File size limit'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField), '250');
    await tester.tap(find.text('Apply'));
    await tester.pumpAndSettle();

    await tester.pumpWidget(const SizedBox());
    await openPage(tester);
    await tester.pumpAndSettle();
    expect(find.text('250 MiB'), findsOneWidget);
    await tester.tap(find.text('Open file…'));
    await tester.pumpAndSettle();
    expect(limits.last, 250 * 1024 * 1024);

    await tester.tap(find.text('File size limit'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField), '-1');
    await tester.tap(find.text('Apply'));
    await tester.pumpAndSettle();
    expect(find.text('Enter a valid whole number.'), findsOneWidget);
    await tester.enterText(find.byType(TextFormField), '0');
    await tester.tap(find.text('Apply'));
    await tester.pumpAndSettle();
    expect(find.text('Unlimited'), findsOneWidget);
    await tester.tap(find.text('Open file…'));
    await tester.pumpAndSettle();
    expect(limits.last, 0);
    await tester.pumpWidget(const SizedBox());
  });
}
