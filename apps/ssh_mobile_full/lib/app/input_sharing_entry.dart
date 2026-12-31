// Connects Full App LAN chat, desktop tray actions, and the shared
// desktop_input_sharing coordinator.

import 'dart:async';
import 'dart:typed_data';

import 'package:desktop_input_sharing/desktop_input_sharing.dart' as dis;
import 'package:feature_device_collaboration/feature_device_collaboration.dart';
import 'package:feature_lan_share/feature_lan_share.dart';
import 'package:material_ui/material_ui.dart';

import '../services/app_settings.dart';
import 'app_runtime.dart';
import 'input_sharing_desktop_adapter.dart';

/// Full App composition entry bridging LAN Share and the shared desktop plugin.
final class AppInputSharingEntry implements LanShareInputSharingPort {
  /// Creates the app-owned sharing entry bound to [runtime] and [_navigator].
  AppInputSharingEntry(AppRuntime runtime, this._navigator)
    : _runtime = runtime,
      _clipboardDesktop = dis.DesktopInputSharingClipboard(
        transport: AppInputSharingClipboardLanAdapter(runtime),
      ),
      _lastAutoConnect = runtime.appSettings.inputSharingAutoConnect,
      _lastRoute = runtime.appSettings.inputSharingRoute {
    unawaited(
      dis.DesktopInputSharingChannel.configureIdentity(
        dis.InputSharingAppIdentity.sshMobileDefault,
      ),
    );
    _controller = dis.InputSharingCoordinator(
      backend: AppInputSharingBackendAdapter(runtime),
      clipboardSync: dis.InputSharingClipboardSync(port: _clipboardDesktop),
    );
    _portAdapter = CollaborationPortAdapter(_controller);
    final receiver = runtime.lanReceiverCoordinator;
    _controller.localDeviceIdProvider = () =>
        receiver.discoveryService?.currentDeviceId ??
        receiver.transferService?.currentDeviceId;
    _controller.sendLayout = receiver.sendInputLayout;
    _onInputLayout = _controller.receiveLayout;
    receiver.onInputLayout = _onInputLayout;
    receiver.onReadLocalInputDisplay = _controller.readLocalDisplaySize;
    receiver.onInputPeerDisplay = _controller.receivePeerDisplay;
    _controller.sendWallpaper = receiver.sendInputWallpaper;
    _onInputWallpaper = _controller.receiveWallpaper;
    receiver.onInputWallpaper = _onInputWallpaper;
    receiver.onReadLocalInputWallpaper = _controller.readLocalWallpaper;
    _controller.isPeerOnlineProvider = receiver.isPeerOnline;
    _controller.sendEdgePreview = receiver.sendInputEdgePreview;
    receiver.onInputEdgePreview = _controller.receiveEdgePreview;
    _clipboardDesktop.onTrayToggleSharing = (choose) async {
      final result = await _controller.toggleSaved(chooseBluetooth: choose);
      return result == dis.InputSharingResult.ok;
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
        await showInputSharingFailure(context, strings, failure);
      } finally {
        _warningPending = false;
      }
    };
    _controller.onDiagnostic = _journal.record;
    _runtime.appSettings.addListener(_onSettingsChanged);
  }

  final _journal = dis.InputSharingJournal(
    sample: dis.DesktopInputSharingChannel.readMotionStats,
  );
  final AppRuntime _runtime;
  final GlobalKey<NavigatorState> _navigator;
  final dis.DesktopInputSharingClipboard _clipboardDesktop;
  late final dis.InputSharingCoordinator _controller;
  late final Future<bool> Function(String, Map<String, int>) _onInputLayout;
  late final Future<bool> Function(String, Uint8List) _onInputWallpaper;
  late final CollaborationPortAdapter _portAdapter;
  bool _lastAutoConnect;
  InputSharingRoute _lastRoute;
  bool _open = false;
  bool _warningPending = false;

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
      dis.DesktopInputSharingChannel.supported &&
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
            port: _portAdapter,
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
    if (dis.DesktopInputSharingChannel.supported) await _journal.prune();
    await _controller.restore();
  }

  /// Shuts down the coordinator when the app releases its sharing entry.
  Future<void> close() async {
    _runtime.appSettings.removeListener(_onSettingsChanged);
    final receiver = _runtime.lanReceiverCoordinator;
    if (identical(receiver.onInputLayout, _onInputLayout)) {
      receiver.onInputLayout = null;
      receiver.onReadLocalInputDisplay = null;
      receiver.onInputPeerDisplay = null;
    }
    if (identical(receiver.onInputWallpaper, _onInputWallpaper)) {
      receiver.onInputWallpaper = null;
      receiver.onReadLocalInputWallpaper = null;
      receiver.onInputEdgePreview = null;
    }
    try {
      await _controller.close();
    } finally {
      _portAdapter.dispose();
      await Future.wait([_clipboardDesktop.close(), _journal.close()]);
    }
  }
}

/// Completes on timeout or manual dismissal of this specific notice.
Future<void> showInputSharingFailure(
  BuildContext context,
  AppStrings strings,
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
