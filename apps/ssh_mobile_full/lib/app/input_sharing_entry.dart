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
  AppInputSharingEntry(AppRuntime runtime, this._navigator)
    : _runtime = runtime,
      _clipboardDesktop = AppInputSharingClipboardDesktop(runtime) {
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
  }

  final _journal = InputSharingJournal(
    sample: () =>
        AppInputSharingDesktop.channel.invokeListMethod<int>('motionStats'),
  );
  final AppRuntime _runtime;
  final GlobalKey<NavigatorState> _navigator;
  final AppInputSharingClipboardDesktop _clipboardDesktop;
  late final AppInputSharingCoordinator _controller;
  bool _open = false;
  bool _warningPending = false;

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

  /// Restores the grant before honoring the launch-time connection preference.
  Future<void> restore() async {
    if (AppInputSharingDesktop.supported) await _journal.prune();
    await _controller.restore();
    if (_runtime.appSettings.inputSharingAutoConnect) {
      await _controller.autoConnectSaved(
        enabled: () => _runtime.appSettings.inputSharingAutoConnect,
      );
    }
  }

  /// Shuts down the coordinator when the app releases its sharing entry.
  Future<void> close() async {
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

/// Completes on timeout or manual dismissal of this specific notice.
Future<void> showInputSharingFailure(
  BuildContext context,
  AppStrings strings,
  InputSharingFailure failure,
) async {
  final message = switch (failure) {
    InputSharingFailure.connection => strings.inputSharingConnectionLost,
    InputSharingFailure.desktop => strings.inputSharingDesktopLost,
    InputSharingFailure.status => strings.inputSharingStatusLost,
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
