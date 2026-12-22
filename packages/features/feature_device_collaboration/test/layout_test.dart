// Covers placement geometry and persistence of collaboration layouts.
import 'package:feature_device_collaboration/feature_device_collaboration.dart';
import 'package:flutter_test/flutter_test.dart';

/// Verifies display placement and validation of saved layout options.
void main() {
  test('relative placement snaps to a shared edge and limits its span', () {
    final layout = CollaborationLayout(
      displayId: 'display',
      edge: CollaborationEdge.right,
    );
    expect(layout.place(-1, 0).edge, CollaborationEdge.left);
    expect(layout.place(.1, -.8).edge, CollaborationEdge.top);
    expect(layout.place(.1, .8).edge, CollaborationEdge.bottom);
    expect(layout.place(.8, .1).edge, CollaborationEdge.right);
    final offset = layout.place(1, .6);
    expect(offset.low, greaterThan(0));
    expect(offset.high, 65535);
    expect(layout.place(1, 0), layout);
    expect(layout.place(double.nan, 0), layout);
  });

  test('layout stores display identity and a bounded edge span', () {
    final layout = CollaborationLayout(
      displayId: 'display',
      edge: CollaborationEdge.bottom,
      span: (low: 100, high: 50000),
    );
    expect(CollaborationLayout.fromJson(layout.toJson()), layout);
    expect(
      CollaborationLayout.fromJson({...layout.toJson(), 'edge': 5}),
      isNull,
    );
    expect(
      CollaborationLayout.fromJson({...layout.toJson(), 'low': 60000}),
      isNull,
    );
    expect(
      CollaborationLayout.fromJson({...layout.toJson(), 'display': ''}),
      isNull,
    );
  });

  test('shortcut mode defaults to physical and migrates legacy semantic', () {
    final layout = CollaborationLayout(
      displayId: 'display',
      edge: CollaborationEdge.right,
      options: (
        shortcuts: CollaborationShortcuts.physical,
        syncClipboard: true,
        pollingRateHz: 500,
        edgeMapping: CollaborationEdgeMapping.proportional,
      ),
    );
    expect(layout.place(1, .2).shortcuts, CollaborationShortcuts.physical);
    expect(
      CollaborationLayout.fromJson(layout.toJson())?.shortcuts,
      CollaborationShortcuts.physical,
    );
    final legacy = Map<String, Object>.from(layout.toJson())
      ..remove('shortcuts');
    expect(
      CollaborationLayout.fromJson(legacy)?.shortcuts,
      CollaborationShortcuts.physical,
    );
    expect(
      CollaborationLayout.fromJson({
        ...layout.toJson(),
        'shortcuts': CollaborationShortcuts.semantic.index,
      })?.shortcuts,
      CollaborationShortcuts.physical,
    );
    expect(
      CollaborationLayout.fromJson({...layout.toJson(), 'shortcuts': 4}),
      isNull,
    );
  });

  test('clipboard sync persists in layout and defaults to true', () {
    final disabled = CollaborationLayout(
      displayId: 'display',
      edge: CollaborationEdge.right,
      options: (
        shortcuts: CollaborationShortcuts.semantic,
        syncClipboard: false,
        pollingRateHz: 500,
        edgeMapping: CollaborationEdgeMapping.proportional,
      ),
    );
    expect(disabled.place(-1, 0).syncClipboard, isFalse);
    expect(
      CollaborationLayout.fromJson(disabled.toJson())?.syncClipboard,
      isFalse,
    );
    final legacy = Map<String, Object>.from(disabled.toJson())
      ..remove('clipboard');
    expect(CollaborationLayout.fromJson(legacy)?.syncClipboard, isTrue);
    expect(
      CollaborationLayout.fromJson({...disabled.toJson(), 'clipboard': 'yes'}),
      isNull,
    );
  });

  test('new and legacy layouts default to 1000 Hz and keep saved rates', () {
    final fast = CollaborationLayout(
      displayId: 'display',
      edge: CollaborationEdge.right,
    );
    expect(fast.pollingRateHz, 1000);
    expect(fast.place(-1, 0).pollingRateHz, 1000);
    expect(CollaborationLayout.fromJson(fast.toJson())?.pollingRateHz, 1000);
    final legacy = Map<String, Object>.from(fast.toJson())
      ..remove('pollingRateHz');
    expect(CollaborationLayout.fromJson(legacy)?.pollingRateHz, 1000);
    for (final hz in [125, 250, 500, 1000]) {
      final saved = fast.withOptions(pollingRateHz: hz).toJson();
      expect(CollaborationLayout.fromJson(saved)?.pollingRateHz, hz);
    }
    expect(
      CollaborationLayout.fromJson({...fast.toJson(), 'pollingRateHz': 999}),
      isNull,
    );
  });

  test('edgeMapping persists and defaults to proportional', () {
    final offset = const CollaborationLayout(
      displayId: 'display',
      edge: CollaborationEdge.right,
      span: (low: 10000, high: 50000),
    );
    expect(offset.edgeMapping, CollaborationEdgeMapping.proportional);
    expect(CollaborationLayout.fromJson(offset.toJson()), offset);

    final aligned = offset.withOptions(
      edgeMapping: CollaborationEdgeMapping.aligned,
    );
    expect(aligned.edgeMapping, CollaborationEdgeMapping.aligned);
    expect(CollaborationLayout.fromJson(aligned.toJson()), aligned);
    final legacy = Map<String, Object>.from(aligned.toJson())
      ..remove('edgeMapping');
    expect(
      CollaborationLayout.fromJson(legacy)?.edgeMapping,
      CollaborationEdgeMapping.proportional,
    );
  });
}
