import 'package:feature_device_collaboration/feature_device_collaboration.dart';
import 'package:feature_lan_share/feature_lan_share.dart';
import 'package:material_ui/material_ui.dart';

import 'app_runtime.dart';
import 'input_sharing_clipboard_desktop.dart';
import 'input_sharing_clipboard_sync.dart';
import 'input_sharing_coordinator.dart';
import 'input_sharing_desktop.dart';

final class AppInputSharingEntry implements LanShareInputSharingPort {
  AppInputSharingEntry(AppRuntime runtime, this._navigator)
    : _runtime = runtime,
      _clipboardDesktop = AppInputSharingClipboardDesktop(runtime) {
    _controller = AppInputSharingCoordinator(
      backend: AppInputSharingDesktop(runtime),
      clipboardSync: InputSharingClipboardSync(port: _clipboardDesktop),
    );
    _clipboardDesktop.onTrayToggleSharing = () async {
      final result = await _controller.toggleSaved();
      return result == CollaborationResult.ok;
    };
    // Record session disconnects and slot closures in the app log.
    _controller.onDiagnostic = (message) =>
        runtime.lanShareModule.coordinator.logger.warning(message);
  }

  final AppRuntime _runtime;
  final GlobalKey<NavigatorState> _navigator;
  final AppInputSharingClipboardDesktop _clipboardDesktop;
  late final AppInputSharingCoordinator _controller;
  bool _open = false;

  @override
  bool canConfigureInputSharing(String peerId) =>
      AppInputSharingDesktop.supported &&
      _runtime.lanReceiverCoordinator.viewModel
              ?.peerStateFor(peerId)
              ?.isTrusted ==
          true;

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

  Future<void> restore() async {
    await _controller.restore();
    if (_runtime.appSettings.inputSharingAutoConnect) {
      await _controller.autoConnectSaved(
        enabled: () => _runtime.appSettings.inputSharingAutoConnect,
      );
    }
  }

  Future<void> close() => _controller.close();
}
