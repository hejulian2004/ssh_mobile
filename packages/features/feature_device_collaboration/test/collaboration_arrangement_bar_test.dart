// Verifies mode switching, Apply/Discard state, and 15s confirmation banner.
@Timeout(Duration(seconds: 30))
library;

import 'package:feature_device_collaboration/feature_device_collaboration.dart';
import 'package:feature_device_collaboration/src/collaboration_arrangement_bar.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// Covers CollaborationArrangementModeBar and CollaborationArrangementActionBar.
void main() {
  testWidgets('switches editing modes via segmented toggle', (tester) async {
    CollaborationArrangementMode? selected;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CollaborationArrangementModeBar(
            mode: CollaborationArrangementMode.peerEdge,
            onChanged: (next) => selected = next,
          ),
        ),
      ),
    );
    await tester.tap(find.text('Local display layout'));
    await tester.pump();
    expect(selected, CollaborationArrangementMode.localDisplays);
  });

  testWidgets(
    'renders Apply/Discard when dirty and countdown banner when pending',
    (tester) async {
      var applyCount = 0;
      var discardCount = 0;
      var confirmCount = 0;
      var revertCount = 0;
      final callbacks = (
        onModeChanged: (CollaborationArrangementMode _) {},
        onApply: () => applyCount++,
        onDiscard: () => discardCount++,
        onConfirm: () => confirmCount++,
        onRevert: () => revertCount++,
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: CollaborationArrangementActionBar(
              data: (
                mode: CollaborationArrangementMode.localDisplays,
                busy: false,
                dirty: true,
                pending: null,
                remainingSeconds: 0,
              ),
              callbacks: callbacks,
            ),
          ),
        ),
      );
      await tester.tap(find.text('Apply display layout'));
      await tester.tap(find.text('Discard'));
      expect(applyCount, 1);
      expect(discardCount, 1);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: CollaborationArrangementActionBar(
              data: (
                mode: CollaborationArrangementMode.localDisplays,
                busy: false,
                dirty: false,
                pending: (
                  peerId: 'peer',
                  expiresAt: DateTime.now().add(const Duration(seconds: 12)),
                  layoutChanged: true,
                ),
                remainingSeconds: 12,
              ),
              callbacks: callbacks,
            ),
          ),
        ),
      );
      expect(
        find.widgetWithText(FilledButton, 'Keep changes (12s)'),
        findsOneWidget,
      );
      expect(find.textContaining('updates cross-screen edge'), findsOneWidget);
      await tester.tap(find.text('Revert'));
      await tester.tap(find.widgetWithText(FilledButton, 'Keep changes (12s)'));
      expect(revertCount, 1);
      expect(confirmCount, 1);
    },
  );
}
