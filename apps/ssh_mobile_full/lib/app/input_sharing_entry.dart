// Connects LAN chat, desktop tray actions and the app-owned sharing session.
import 'package:feature_device_collaboration/feature_device_collaboration.dart';
import 'package:feature_lan_share/feature_lan_share.dart';
import 'package:material_ui/material_ui.dart';

import '../services/app_settings.dart';
import 'app_runtime.dart';
import 'input_sharing_clipboard_desktop.dart';
import 'input_sharing_clipboard_sync.dart';
import 'input_sharing_coordinator.dart';
import 'input_sharing_desktop.dart';
import 'input_sharing_journal.dart';

final class AppInputSharingEntry implements LanShareInputSharingPort {
  /// Creates the app-owned sharing entry bound to [runtime] and [_navigator].
  AppInputSharingEntry(AppRuntime runtime, this._navigator)
    : _runtime = runtime,
      _clipboardDesktop = AppInputSharingClipboardDesktop(runtime),
      _lastAutoConnect = runtime.appSettings.inputSharingAutoConnect,
      _lastRoute = runtime.appSettings.inputSharingRoute {
    _controller = AppInputSharingCoordinator(
      backend: AppInputSharingDesktop(runtime),
      clipboardSync: InputSharingClipboardSync(port: _clipboardDesktop),
    );
    final receiver = runtime.lanReceiverCoordinator;
    _controller.sendLayout = receiver.sendInputLayout;
    receiver.onInputLayout = _controller.receiveLayout;
    _clipboardDesktop.onTrayToggleSharing = (choose) async {
      final result = await _controller.toggleSaved(chooseBluetooth: choose);
      return result == CollaborationResult.ok;
    };
    _clipboardDesktop.onTrayStopSharing = _controller.stopSaved;
    _clipboardDesktop.onTrayRetrySharing = _controller.retrySaved;
    // Coalesce bursts without dismissing notices owned by another feature.
    _controller.onFailure = (failure) async {
      final context = _navigator.currentContext;
      if (_warningPending || context == null || !context.mounted) return;
      final strings = AppStrings(runtime.appSettings.language);
      _warningPending = true;
      try {
        final banner = showInputSharingFailure(context, strings, failure);
        _failureBanner = banner;
        await banner?.closed;
      } finally {
        _failureBanner = null;
        _warningPending = false;
      }
    };
    _controller.onDiagnostic = _journal.record;
    _controller.addListener(_onControllerChanged);
    _runtime.appSettings.addListener(_onSettingsChanged);
  }

  final _journal = InputSharingJournal(
    sample: () =>
        AppInputSharingDesktop.channel.invokeListMethod<int>('motionStats'),
  );
  final AppRuntime _runtime;
  final GlobalKey<NavigatorState> _navigator;
  final AppInputSharingClipboardDesktop _clipboardDesktop;
  late final AppInputSharingCoordinator _controller;
  ScaffoldFeatureController<SnackBar, SnackBarClosedReason>? _failureBanner;
  bool _lastAutoConnect;
  InputSharingRoute _lastRoute;
  bool _open = false;
  bool _warningPending = false;

  /// Dismisses any stale disconnect banner once a session recovers.
  void _onControllerChanged() {
    if (_failureBanner == null) return;
    final context = _navigator.currentContext;
    if (context == null || !context.mounted) return;
    if (_controller.hasConnectedSession) {
      _failureBanner?.close();
      _failureBanner = null;
    }
  }

  /// Propagates dynamic auto-connect and route priority changes immediately.
  void _onSettingsChanged() {
    final autoConnect = _runtime.appSettings.inputSharingAutoConnect;
    final route = _runtime.appSettings.inputSharingRoute;
    if (autoConnect == _lastAutoConnect && route == _lastRoute) return;
    _lastAutoConnect = autoConnect;
    _lastRoute = route;
    _controller.onSettingsChanged();
  }

  /// Requires a supported desktop and a trusted LAN peer.
  @override
  bool canConfigureInputSharing(String peerId) =>
      AppInputSharingDesktop.supported &&
      _runtime.lanReceiverCoordinator.viewModel
              ?.peerStateFor(peerId)
              ?.isTrusted ==
          true;

  /// Opens at most one settings route while the app retains the session.
  @override
  Future<void> openInputSharing(String peerId, String displayName) async {
    final navigator = _navigator.currentState;
    if (navigator == null || _open || !canConfigureInputSharing(peerId)) return;
    _open = true;
    try {
      await navigator.push<void>(
        MaterialPageRoute(
          builder: (_) => CollaborationPage(
            port: _controller,
            peerId: peerId,
            peerName: displayName,
          ),
        ),
      );
    } finally {
      _open = false;
    }
  }

  /// Restores the saved grant and lets keep-alive manage background retries.
  Future<void> restore() async {
    if (AppInputSharingDesktop.supported) await _journal.prune();
    await _controller.restore();
  }

  /// Shuts down the coordinator when the app releases its sharing entry.
  Future<void> close() async {
    _runtime.appSettings.removeListener(_onSettingsChanged);
    _controller.removeListener(_onControllerChanged);
    _failureBanner = null;
    final receiver = _runtime.lanReceiverCoordinator;
    if (receiver.onInputLayout == _controller.receiveLayout) {
      receiver.onInputLayout = null;
    }
    try {
      await _controller.close();
    } finally {
      await Future.wait([_clipboardDesktop.close(), _journal.close()]);
    }
  }
}

/// Shows a redacted, auto-dismissing warning and returns its controller so
/// recovery can dismiss it early.
ScaffoldFeatureController<SnackBar, SnackBarClosedReason>?
showInputSharingFailure(
  BuildContext context,
  AppStrings strings,
  InputSharingFailure failure,
) {
  final message = switch (failure) {
    InputSharingFailure.connection => strings.inputSharingConnectionLost,
    InputSharingFailure.desktop => strings.inputSharingDesktopLost,
    InputSharingFailure.status => strings.inputSharingStatusLost,
  };
  return ScaffoldMessenger.maybeOf(context)?.showSnackBar(
    SnackBar(
      content: Text(message),
      showCloseIcon: true,
      persist: false,
      duration: const Duration(seconds: 3),
    ),
  );
}
