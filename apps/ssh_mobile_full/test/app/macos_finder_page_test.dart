// Regression coverage for macOS finder page.
import 'package:connection_core/connection_core.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ssh_mobile/app/macos_finder_page.dart';
import 'package:ssh_mobile/services/app_settings.dart';

/// Exercise macOS finder page behavior and failure cases.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('ssh_mobile/macos_finder');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  /// Construct a connection fixture for the selected case.
  ConnectionConfig config({
    String? jumpHost,
    String? hostKeyFingerprint = 'SHA256:trusted',
  }) =>
      ConnectionConfig(
          id: 'srv-1',
          name: 'Build Box',
          host: '10.0.0.5',
          username: 'ci',
        )
        ..port = 22
        ..authMethod = AuthMethod.password
        ..jumpHost = jumpHost
        ..hostKeyAlgorithm = 'ssh-ed25519'
        ..hostKeyFingerprint = hostKeyFingerprint;

  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  for (final missing in [true, false]) {
    testWidgets(
      'unavailable Finder bridge displays a bounded error (missing=$missing)',
      (tester) async {
        messenger.setMockMethodCallHandler(channel, (call) async {
          if (missing) throw MissingPluginException();
          throw PlatformException(
            code: 'UNAVAILABLE',
            message: 'internal detail',
          );
        });
        const strings = AppStrings(AppLanguage.en);
        expect(MacosFinderPage.menuTitle(strings), 'Show in Finder…');
        await tester.pumpWidget(
          MaterialApp(
            home: MacosFinderPage(
              config: config(),
              strings: strings,
              credentialRepository: _FakeCredentialRepository(),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Finder integration is unavailable.'), findsOneWidget);
        expect(find.textContaining('internal detail'), findsNothing);
      },
    );
  }

  testWidgets('adds, opens, refreshes, and removes a Finder location', (
    tester,
  ) async {
    final active = <String, Map<String, Object?>>{};
    final methods = <String>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      methods.add(call.method);
      switch (call.method) {
        case 'listLocations':
          return active.values.toList();
        case 'addLocation':
          final args = call.arguments as Map<Object?, Object?>;
          final record = <String, Object?>{
            'domainId': 'sftp-srv-1-v1',
            'serverId': args['serverId'],
            'displayName': args['displayName'],
            'rootPath': args['rootPath'],
          };
          active['srv-1'] = record;
          return record;
        case 'openInFinder':
        case 'refreshLocation':
          return true;
        case 'removeLocation':
          active.remove('srv-1');
          return true;
      }
      return null;
    });

    await tester.pumpWidget(
      MaterialApp(
        home: MacosFinderPage(
          config: config(),
          strings: const AppStrings(AppLanguage.en),
          credentialRepository: _FakeCredentialRepository(password: 'secret'),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Build Box'), findsOneWidget);
    await tester.enterText(find.byType(TextFormField), '/srv/releases');
    await tester.tap(find.widgetWithText(FilledButton, 'Show in Finder'));
    await tester.pumpAndSettle();

    expect(find.text('Added to Finder (read-only).'), findsOneWidget);
    expect(find.text('Remote directory: /srv/releases'), findsOneWidget);

    await tester.tap(find.text('Open in Finder'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Refresh directory'));
    await tester.pumpAndSettle();
    expect(find.text('Directory refresh requested.'), findsOneWidget);

    await tester.tap(find.text('Remove from Finder'));
    await tester.pumpAndSettle();
    expect(find.text('Removed from Finder.'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, 'Show in Finder'), findsOneWidget);
    expect(methods, [
      'listLocations',
      'addLocation',
      'openInFinder',
      'refreshLocation',
      'removeLocation',
    ]);
  });

  testWidgets('blocks jump host and missing host key before authorization', (
    tester,
  ) async {
    messenger.setMockMethodCallHandler(channel, (call) async => <Object?>[]);

    await tester.pumpWidget(
      MaterialApp(
        home: MacosFinderPage(
          config: config(jumpHost: 'bastion.internal'),
          strings: const AppStrings(AppLanguage.en),
          credentialRepository: _FakeCredentialRepository(password: 'secret'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      find.text('Jump hosts are not supported in Finder yet.'),
      findsOneWidget,
    );
    expect(find.widgetWithText(FilledButton, 'Show in Finder'), findsNothing);

    await tester.pumpWidget(
      MaterialApp(
        home: MacosFinderPage(
          config: config(hostKeyFingerprint: null),
          strings: const AppStrings(AppLanguage.en),
          credentialRepository: _FakeCredentialRepository(password: 'secret'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      find.text(
        'Connect once to trust the server host key before adding to Finder.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('rejects traversal root path and missing saved credentials', (
    tester,
  ) async {
    messenger.setMockMethodCallHandler(channel, (call) async => <Object?>[]);
    await tester.pumpWidget(
      MaterialApp(
        home: MacosFinderPage(
          config: config(),
          strings: const AppStrings(AppLanguage.en),
          credentialRepository: _FakeCredentialRepository(password: null),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextFormField), '/srv/../etc');
    await tester.tap(find.widgetWithText(FilledButton, 'Show in Finder'));
    await tester.pumpAndSettle();
    expect(find.text('Enter an absolute path without "..".'), findsOneWidget);

    await tester.enterText(find.byType(TextFormField), '/srv/ok');
    await tester.tap(find.widgetWithText(FilledButton, 'Show in Finder'));
    await tester.pumpAndSettle();
    expect(
      find.text('Missing saved credentials for this server.'),
      findsOneWidget,
    );
  });
}

final class _FakeCredentialRepository implements CredentialRepository {
  _FakeCredentialRepository({this.password});

  final String? password;

  /// Return the password fixture for this connection.
  @override
  Future<String?> getPassword(String connectionId) async => password;

  /// Return the key fixture for this connection.
  @override
  Future<String?> getPrivateKey(String connectionId) async => null;

  /// Handle credential writes in the test repository.
  @override
  Future<void> saveCredentials({
    required String connectionId,
    String? password,
    String? privateKey,
  }) async {}

  /// Handle credential removal in the test repository.
  @override
  Future<void> deleteCredentials(String connectionId) async {}
}
