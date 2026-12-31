// Identity constant, enum/layout mappers, and failure SnackBar helper for
// Flow Link's desktop input sharing adapter.

import 'package:desktop_input_sharing/desktop_input_sharing.dart' as dis;
import 'package:feature_device_collaboration/feature_device_collaboration.dart';
import 'package:material_ui/material_ui.dart';

import 'input_app_keys.dart';
import 'input_app_strings.dart';

/// Host identity configuring Flow Link's isolated tray labels and grant store.
const flowLinkAppIdentity = dis.InputSharingAppIdentity(
  names: (en: 'Flow Link', zh: 'Flow Link'),
  grantKeys: (
    storageKey: InputAppKeys.inputGrant,
    presencePrefKey: InputAppKeys.inputGrantPresent,
  ),
  journalSubdirectory: 'flow-link-input',
);

/// Converts a UI [CollaborationLayout] into the plugin layout model.
dis.InputSharingLayout toPluginLayout(CollaborationLayout layout) =>
    dis.InputSharingLayout.aligned(
      displayId: layout.displayId,
      edge: switch (layout.edge) {
        CollaborationEdge.left => dis.InputSharingEdge.left,
        CollaborationEdge.right => dis.InputSharingEdge.right,
        CollaborationEdge.top => dis.InputSharingEdge.top,
        CollaborationEdge.bottom => dis.InputSharingEdge.bottom,
      },
      alignment: (span: layout.span, offsetMm: layout.offsetMm),
      options: (
        shortcuts: switch (layout.shortcuts) {
          CollaborationShortcuts.physical => dis.InputSharingShortcuts.physical,
          CollaborationShortcuts.semantic => dis.InputSharingShortcuts.semantic,
        },
        syncClipboard: layout.syncClipboard,
        pollingRateHz: layout.pollingRateHz,
        edgeMapping: switch (layout.edgeMapping) {
          CollaborationEdgeMapping.proportional =>
            dis.InputSharingEdgeMapping.proportional,
          CollaborationEdgeMapping.aligned =>
            dis.InputSharingEdgeMapping.aligned,
        },
      ),
    );

/// Converts a plugin [dis.InputSharingLayout] into the UI layout model.
CollaborationLayout toUiLayout(dis.InputSharingLayout layout) =>
    CollaborationLayout.aligned(
      displayId: layout.displayId,
      edge: switch (layout.edge) {
        dis.InputSharingEdge.left => CollaborationEdge.left,
        dis.InputSharingEdge.right => CollaborationEdge.right,
        dis.InputSharingEdge.top => CollaborationEdge.top,
        dis.InputSharingEdge.bottom => CollaborationEdge.bottom,
      },
      alignment: (span: layout.span, offsetMm: layout.offsetMm),
      options: (
        shortcuts: switch (layout.shortcuts) {
          dis.InputSharingShortcuts.physical => CollaborationShortcuts.physical,
          dis.InputSharingShortcuts.semantic => CollaborationShortcuts.semantic,
        },
        syncClipboard: layout.syncClipboard,
        pollingRateHz: layout.pollingRateHz,
        edgeMapping: switch (layout.edgeMapping) {
          dis.InputSharingEdgeMapping.proportional =>
            CollaborationEdgeMapping.proportional,
          dis.InputSharingEdgeMapping.aligned =>
            CollaborationEdgeMapping.aligned,
        },
      ),
    );

/// Converts a plugin [dis.DisplayArrangementOutcome] into the UI enum.
CollaborationDisplayWriteOutcome toUiWriteOutcome(
  dis.DisplayArrangementOutcome outcome,
) => switch (outcome) {
  dis.DisplayArrangementOutcome.ok => CollaborationDisplayWriteOutcome.ok,
  dis.DisplayArrangementOutcome.stale => CollaborationDisplayWriteOutcome.stale,
  dis.DisplayArrangementOutcome.invalid =>
    CollaborationDisplayWriteOutcome.invalid,
  dis.DisplayArrangementOutcome.unsupported =>
    CollaborationDisplayWriteOutcome.unsupported,
  dis.DisplayArrangementOutcome.failed =>
    CollaborationDisplayWriteOutcome.failed,
  dis.DisplayArrangementOutcome.none => CollaborationDisplayWriteOutcome.none,
};

/// Maps plugin phase values explicitly onto [CollaborationPhase].
CollaborationPhase toUiPhase(dis.InputSharingPhase phase) => switch (phase) {
  dis.InputSharingPhase.off => CollaborationPhase.off,
  dis.InputSharingPhase.ready => CollaborationPhase.ready,
  dis.InputSharingPhase.connecting => CollaborationPhase.connecting,
  dis.InputSharingPhase.local => CollaborationPhase.local,
  dis.InputSharingPhase.crossing => CollaborationPhase.crossing,
  dis.InputSharingPhase.controlling => CollaborationPhase.controlling,
  dis.InputSharingPhase.receiving => CollaborationPhase.receiving,
  dis.InputSharingPhase.standby => CollaborationPhase.standby,
  dis.InputSharingPhase.disconnected => CollaborationPhase.disconnected,
};

/// Maps plugin action results explicitly onto [CollaborationResult].
CollaborationResult toUiResult(dis.InputSharingResult result) =>
    switch (result) {
      dis.InputSharingResult.ok => CollaborationResult.ok,
      dis.InputSharingResult.unavailable => CollaborationResult.unavailable,
      dis.InputSharingResult.permission => CollaborationResult.permission,
      dis.InputSharingResult.layout => CollaborationResult.layout,
      dis.InputSharingResult.trust => CollaborationResult.trust,
      dis.InputSharingResult.route => CollaborationResult.route,
      dis.InputSharingResult.cancelled => CollaborationResult.cancelled,
      dis.InputSharingResult.pairing => CollaborationResult.pairing,
      dis.InputSharingResult.busy => CollaborationResult.busy,
    };

/// Shows a coalesced SnackBar for an unexpected sharing failure category.
Future<void> showFlowLinkFailure(
  BuildContext context,
  InputAppStrings strings,
  dis.InputSharingFailure failure,
) async {
  final message = switch (failure) {
    dis.InputSharingFailure.connection => strings.inputSharingConnectionLost,
    dis.InputSharingFailure.desktop => strings.inputSharingDesktopLost,
    dis.InputSharingFailure.status => strings.inputSharingStatusLost,
  };
  await ScaffoldMessenger.maybeOf(context)
      ?.showSnackBar(
        SnackBar(
          content: Text(message),
          showCloseIcon: true,
          persist: false,
          duration: const Duration(seconds: 3),
        ),
      )
      .closed;
}
