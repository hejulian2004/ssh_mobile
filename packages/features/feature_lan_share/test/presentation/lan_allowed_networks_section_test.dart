// Settings card for the share allowlist: add, reject, and keep one prefix.
import 'package:feature_lan_share/src/features/lan_share/views/widgets/lan_allowed_networks_section.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../fakes/lan_share_test_fakes.dart';

/// Checks that the share settings card edits only valid private prefixes.
void main() {
  testWidgets('adds a private prefix and rejects a public one', (tester) async {
    final settings = FakeLanShareSettings(english: true);
    addTearDown(settings.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: LanAllowedNetworksSection(settings: settings),
          ),
        ),
      ),
    );

    expect(find.widgetWithText(ListTile, '10.0.0.0/8'), findsOneWidget);
    expect(find.widgetWithText(ListTile, '172.16.0.0/12'), findsOneWidget);
    expect(find.widgetWithText(ListTile, '192.168.0.0/16'), findsOneWidget);

    await tester.enterText(
      find.byKey(const ValueKey('lan-allowed-input')),
      '1.1.1.0/24',
    );
    await tester.ensureVisible(find.byKey(const ValueKey('lan-allowed-add')));
    await tester.tap(find.byKey(const ValueKey('lan-allowed-add')));
    await tester.pump();
    expect(
      find.text('Enter a private network such as 172.16.0.0/12'),
      findsOneWidget,
    );
    expect(settings.allowedNetworks.map((network) => network.cidr), [
      '10.0.0.0/8',
      '172.16.0.0/12',
      '192.168.0.0/16',
    ]);

    await tester.enterText(
      find.byKey(const ValueKey('lan-allowed-input')),
      '10.1.0.0/16',
    );
    await tester.ensureVisible(find.byKey(const ValueKey('lan-allowed-add')));
    await tester.tap(find.byKey(const ValueKey('lan-allowed-add')));
    await tester.pump();
    expect(find.text('10.1.0.0/16'), findsOneWidget);

    final delete = find.byKey(const ValueKey('lan-allowed-delete-10.0.0.0/8'));
    await tester.ensureVisible(delete);
    await tester.tap(delete);
    await tester.pump();
    expect(find.text('10.0.0.0/8'), findsNothing);
    expect(find.text('10.1.0.0/16'), findsOneWidget);
  });
}
