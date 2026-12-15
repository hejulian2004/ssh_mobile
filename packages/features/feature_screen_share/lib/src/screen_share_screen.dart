import 'package:material_ui/material_ui.dart';

import 'screen_share_controller.dart';
import 'screen_share_models.dart';

/// Small, dependency-free consent surface. Product navigation and theming are
/// owned by the App Shell; this widget only invokes Feature operations.
final class ScreenShareConsentView extends StatelessWidget {
  const ScreenShareConsentView({
    required this.controller,
    this.showIncomingActions = true,
    super.key,
  });

  final ScreenShareController controller;
  final bool showIncomingActions;

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: controller,
    builder: (context, _) {
      final strings = _ScreenShareStrings.of(context);
      final snapshot = controller.snapshot;
      if (snapshot.state == ScreenShareOperationState.incomingPending &&
          showIncomingActions) {
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Text(screenShareMarkConsent(context, drawing: true)),
            const SizedBox(height: 8),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                FilledButton(
                  onPressed: controller.acceptIncoming,
                  child: Text(strings.accept),
                ),
                const SizedBox(width: 8),
                OutlinedButton(
                  onPressed: controller.rejectIncoming,
                  child: Text(strings.reject),
                ),
              ],
            ),
          ],
        );
      }
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(strings.status(snapshot.state)),
          if (snapshot.role == ScreenShareRole.sender) ...[
            const SizedBox(height: 8),
            Text(screenShareMarkConsent(context, drawing: false)),
          ],
        ],
      );
    },
  );
}

/// Pure source-selection surface for the App-owned source catalog.
///
/// The Feature owns the selection interaction and presentation of bounded
/// metadata. The App remains responsible for enumerating native sources and
/// resolving the selected route-scoped token back to its native descriptor.
final class ScreenShareSourcePicker extends StatelessWidget {
  const ScreenShareSourcePicker({
    required this.options,
    required this.onSelected,
    super.key,
  });

  final List<ScreenShareSourceOption> options;
  final ValueChanged<ScreenShareSourceOption> onSelected;

  @override
  Widget build(BuildContext context) {
    final strings = _ScreenShareStrings.of(context);
    return SafeArea(
      child: ListView(
        shrinkWrap: true,
        children: <Widget>[
          ListTile(
            title: Text(strings.chooseSource),
            subtitle: Text(strings.sourceScope),
          ),
          for (final option in options)
            ListTile(
              leading: Icon(
                option.kind == ScreenShareSourceKind.display
                    ? Icons.desktop_windows_outlined
                    : Icons.web_asset_outlined,
              ),
              title: Text(option.label),
              subtitle: Text(strings.sourceDimensions(option)),
              onTap: () => onSelected(option),
            ),
        ],
      ),
    );
  }
}

/// Consent copy for marks.
String screenShareMarkConsent(BuildContext context, {required bool drawing}) =>
    _ScreenShareStrings.of(context).markConsent(drawing: drawing);

final class _ScreenShareStrings {
  const _ScreenShareStrings(this.english);

  factory _ScreenShareStrings.of(BuildContext context) =>
      _ScreenShareStrings(Localizations.localeOf(context).languageCode != 'zh');

  final bool english;

  /// Localized accept label.
  String get accept => english ? 'Accept screen share' : '接受屏幕共享';

  /// Localized reject label.
  String get reject => english ? 'Reject' : '拒绝';

  /// Localized choose source label.
  String get chooseSource => english ? 'Choose what to share' : '选择要共享的内容';

  /// Localized source scope label.
  String get sourceScope => english
      ? 'Only the selected display or window is shared.'
      : '仅共享所选的屏幕或窗口。';

  /// Localized source dimensions message.
  String sourceDimensions(ScreenShareSourceOption option) {
    if (option.width == 0 || option.height == 0) {
      return english ? 'Screen source' : '共享来源';
    }
    return '${option.width} × ${option.height}';
  }

  /// Localized mark consent message.
  String markConsent({required bool drawing}) {
    if (drawing) {
      return english
          ? 'You can draw marks on their screen. You cannot tap for them.'
          : '你可以在对方屏幕上画标记，不能代替对方点击。';
    }
    return english
        ? 'The other person can draw marks on your screen. They cannot tap for you.'
        : '对方可以在屏幕上画标记，不能代替你点击。';
  }

  /// Localized status message.
  String status(ScreenShareOperationState state) => switch (state) {
    ScreenShareOperationState.idle =>
      english ? 'Screen sharing idle' : '屏幕共享未开始',
    ScreenShareOperationState.outgoingPending =>
      english ? 'Waiting for acceptance' : '等待对方接受',
    ScreenShareOperationState.incomingPending =>
      english ? 'Incoming screen-share request' : '收到屏幕共享请求',
    ScreenShareOperationState.accepted =>
      english ? 'Screen share accepted' : '已接受屏幕共享',
    ScreenShareOperationState.active =>
      english ? 'Screen sharing active' : '正在共享屏幕',
    ScreenShareOperationState.rejected =>
      english ? 'Screen-share request rejected' : '屏幕共享请求已拒绝',
    ScreenShareOperationState.cancelled =>
      english ? 'Screen sharing cancelled' : '屏幕共享已取消',
    ScreenShareOperationState.expired =>
      english ? 'Screen-share request expired' : '屏幕共享请求已过期',
    ScreenShareOperationState.failed =>
      english ? 'Screen sharing failed' : '屏幕共享失败',
  };
}
