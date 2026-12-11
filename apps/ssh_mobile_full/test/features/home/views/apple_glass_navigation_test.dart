import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ssh_mobile/features/home/views/widgets/apple_glass_navigation.dart';

const _capability = MethodChannel('ssh_mobile/apple_glass_navigation');
const _codec = StandardMethodCodec();

void main() {
  for (final platform in [TargetPlatform.iOS, TargetPlatform.macOS]) {
    testWidgets('native navigation stays in sync and reports actions', (
      tester,
    ) async {
      final messenger = tester.binding.defaultBinaryMessenger;
      final created = <Map<Object?, Object?>>[];
      final updates = <Map<Object?, Object?>>[];
      final selections = <int>[];
      var failUpdate = false;
      var settings = 0;
      messenger.setMockMethodCallHandler(_capability, (_) async => true);
      messenger.setMockMethodCallHandler(SystemChannels.platform_views, (
        call,
      ) async {
        if (call.method == 'create') {
          final args = call.arguments as Map<Object?, Object?>;
          created.add(args);
          messenger.setMockMethodCallHandler(
            MethodChannel('${_capability.name}/${args['id']}'),
            (call) async {
              if (failUpdate) throw PlatformException(code: 'unavailable');
              updates.add(call.arguments as Map<Object?, Object?>);
              return null;
            },
          );
        }
        return null;
      });

      Future<void> pump(int selected, {bool dark = false}) async {
        await tester.pumpWidget(
          MaterialApp(
            theme: dark ? ThemeData.dark() : ThemeData.light(),
            home: Center(
              child: AppleGlassNavigation(
                labels: const ['Servers', 'SFTP', 'AI', 'Admin', 'LAN'],
                selectedIndex: selected,
                vertical: platform == TargetPlatform.macOS,
                settingsLabel: 'Settings',
                onSelected: selections.add,
                onSettings: () => settings++,
                fallback: const Text('Flutter navigation'),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
      }

      await pump(0);
      expect(find.text('Flutter navigation'), findsNothing);
      expect(created.single['viewType'], _capability.name);
      expect(
        const StandardMessageCodec().decodeMessage(
          ByteData.sublistView(created.single['params']! as Uint8List),
        ),
        containsPair('selected', 0),
      );

      final events = '${_capability.name}/${created.single['id']}';
      Future<ByteData?> send(String method, Object? args) async {
        ByteData? reply;
        await messenger.handlePlatformMessage(
          events,
          _codec.encodeMethodCall(MethodCall(method, args)),
          (data) => reply = data,
        );
        return reply;
      }

      await send('select', 3);
      await send('select', 5);
      await send('settings', null);
      expect(selections, [3]);
      expect(settings, platform == TargetPlatform.macOS ? 1 : 0);

      await pump(3, dark: true);
      expect(created, hasLength(1));
      expect(updates.last, containsPair('selected', 3));
      expect(updates.last, containsPair('dark', true));

      if (platform == TargetPlatform.iOS) {
        failUpdate = true;
        await pump(4, dark: true);
        expect(find.text('Flutter navigation'), findsOneWidget);
      }
      await tester.pumpWidget(const SizedBox.shrink());
      await send('select', 1);
      expect(selections, [3]);
    }, variant: TargetPlatformVariant({platform}));
  }

  for (final (platform, supported) in [
    (TargetPlatform.iOS, false),
    (TargetPlatform.macOS, null),
    (TargetPlatform.android, true),
  ]) {
    testWidgets(
      'uses the Flutter navigation when native glass is unavailable',
      (tester) async {
        var queries = 0;
        if (supported != null) {
          tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
            _capability,
            (_) async {
              queries++;
              return supported;
            },
          );
        }

        await tester.pumpWidget(
          const MaterialApp(
            home: AppleGlassNavigation(
              labels: ['Servers'],
              selectedIndex: 0,
              vertical: false,
              fallback: Text('Flutter navigation'),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Flutter navigation'), findsOneWidget);
        expect(queries, platform == TargetPlatform.iOS ? 1 : 0);
      },
      variant: TargetPlatformVariant({platform}),
    );
  }

  testWidgets('a platform error during availability keeps the fallback', (
    tester,
  ) async {
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      _capability,
      (_) async => throw PlatformException(code: 'unavailable'),
    );
    await tester.pumpWidget(
      const MaterialApp(
        home: AppleGlassNavigation(
          labels: ['Servers'],
          selectedIndex: 0,
          vertical: false,
          fallback: Text('Flutter navigation'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Flutter navigation'), findsOneWidget);
  }, variant: const TargetPlatformVariant({TargetPlatform.iOS}));
}
