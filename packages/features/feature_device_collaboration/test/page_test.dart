import 'package:feature_device_collaboration/feature_device_collaboration.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('authorization stores the selected shortcut mode', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final port = _Port();
    await tester.pumpWidget(
      MaterialApp(
        home: CollaborationPage(
          port: port,
          peerId: 'peer',
          peerName: 'Windows Desktop',
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Drag the other display into position'), findsOneWidget);
    expect(find.text('Controller'), findsWidgets);
    expect(find.text('Controlled'), findsWidgets);
    expect(find.text('This computer'), findsWidgets);
    expect(find.text('Windows Desktop'), findsWidgets);
    expect(find.text('Match shortcuts'), findsOneWidget);
    await tester.tap(find.text('Physical keys'));
    await tester.pump();
    await tester.tap(find.text('Allow'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Allow this device'));
    await tester.pumpAndSettle();

    expect(port.layout?.shortcuts, CollaborationShortcuts.physical);
    expect(find.text('Start'), findsOneWidget);
  });

  testWidgets('each missing input permission opens its own settings page', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final port = _Port()
      ..permitted = false
      ..missing = ['listen', 'post'];
    await tester.pumpWidget(
      MaterialApp(
        home: CollaborationPage(
          port: port,
          peerId: 'peer',
          peerName: 'Windows Desktop',
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Input Monitoring'), findsOneWidget);
    expect(find.text('Accessibility'), findsOneWidget);
    await tester.tap(find.text('Input Monitoring'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Accessibility'));
    await tester.pumpAndSettle();
    expect(port.permissionRequests, ['listen', 'post']);
  });
}

final class _Port extends ChangeNotifier implements CollaborationPort {
  CollaborationLayout? layout;
  bool permitted = true;
  List<String> missing = const [];
  final permissionRequests = <String>[];

  @override
  CollaborationPhase phaseFor(String peerId) => CollaborationPhase.off;

  @override
  Future<CollaborationSettings> settings(String peerId) async => (
    displays: [
      (id: 'display', label: 'Desk', x: 0, y: 0, width: 1920, height: 1080),
    ],
    layout: layout,
    authorized: layout != null,
    permitted: permitted,
    missing: missing,
  );

  @override
  Future<bool> requestPermission(String kind) async {
    permissionRequests.add(kind);
    return permitted;
  }

  @override
  Future<CollaborationResult> authorize(
    String peerId,
    CollaborationLayout layout,
  ) async {
    this.layout = layout;
    notifyListeners();
    return CollaborationResult.ok;
  }

  @override
  Future<CollaborationResult> start(
    String peerId,
    CollaborationLayout layout,
  ) async => CollaborationResult.ok;

  @override
  Future<void> stop(String peerId) async {}

  @override
  Future<void> revoke(String peerId) async {}
}
