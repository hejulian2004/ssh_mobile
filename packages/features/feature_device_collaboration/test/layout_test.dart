import 'package:feature_device_collaboration/feature_device_collaboration.dart';
import 'package:flutter_test/flutter_test.dart';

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

  test('shortcut mode stays with the layout and defaults when omitted', () {
    final layout = CollaborationLayout(
      displayId: 'display',
      edge: CollaborationEdge.right,
      options: (
        shortcuts: CollaborationShortcuts.physical,
        syncClipboard: true,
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
      CollaborationShortcuts.semantic,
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
}
