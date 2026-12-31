import 'dart:async';

import 'package:app_core/app_core.dart';

import 'package:feature_lan_share/feature_lan_share.dart' as lan;
import 'package:feature_screen_share/feature_screen_share.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:network_sdk/network_sdk.dart';
import 'package:realtime_media/realtime_media.dart';
import 'package:realtime_media_macos/realtime_media_macos.dart';

import 'app_runtime.dart';
import 'navigation/app_route_contributions.dart';
import 'realtime_media_feature_adapters.dart';
import 'screen_share_peer_arbitration.dart';
import 'screen_share_route_scope.dart';
import 'screen_share_session_lease.dart';
import 'screen_share_codec_mode_picker.dart';

/// App Shell inputs for coordinating an outgoing LAN screen share.
typedef AppScreenShareEntryDependencies = ({
  String Function() localPeerId,
  ({bool trusted, bool online}) Function(String peerId) peerState,
  Future<SdkResult<void>>? Function(String peerId) preparePeer,
  RealtimeClient client,
  AppRealtimeMediaResources resources,
  AppLogger logger,
});

/// App-owned peer action that turns the LAN secondary action into a route.
final class ScreenShareEntryCoordinator implements lan.LanShareScreenSharePort {
  ScreenShareEntryCoordinator.withDependencies({
    required this._dependencies,
    required this.navigatorKey,
    AppScreenSharePeerArbitrationRegistry? arbitration,
    AppScreenShareSessions? sessions,
  }) : _ownsArbitration = arbitration == null,
       _ownsSessions = sessions == null,
       sessions = sessions ?? AppScreenShareSessions(),
       arbitration = arbitration ?? AppScreenSharePeerArbitrationRegistry();

  factory ScreenShareEntryCoordinator({
    required AppRuntime runtime,
    required GlobalKey<NavigatorState> navigatorKey,
    AppScreenSharePeerArbitrationRegistry? arbitration,
    AppScreenShareSessions? sessions,
  }) {
    final coordinator = runtime.lanShareModule.coordinator;
    return ScreenShareEntryCoordinator.withDependencies(
      navigatorKey: navigatorKey,
      arbitration: arbitration,
      sessions: sessions,
      dependencies: (
        localPeerId: () => runtime.lanShareSettingsAdapter.lanDeviceId,
        peerState: (peerId) {
          final state = coordinator.viewModel?.peerStateFor(peerId);
          return (
            trusted: state?.isTrusted == true,
            online: state?.isOnline == true,
          );
        },
        preparePeer: (peerId) =>
            coordinator.nativeTransferCoordinator?.prepareRealtimeConnection(
              peerId: peerId,
              discovery: coordinator.viewModel?.peerStateFor(peerId)?.discovery,
            ),
        client: runtime.realtimeClient,
        resources: runtime.realtimeMediaResources,
        logger: runtime.logger,
      ),
    );
  }

  final AppScreenShareEntryDependencies _dependencies;
  final GlobalKey<NavigatorState> navigatorKey;
  final AppScreenSharePeerArbitrationRegistry arbitration;
  final bool _ownsArbitration;
  final AppScreenShareSessions sessions;
  final bool _ownsSessions;
  Future<void>? _closing;
  bool _disposed = false;
  final Completer<void> _disposedSignal = Completer<void>();
  final Set<String> _startsInFlight = <String>{};
  int _operationSequence = 0;

  /// macOS v1 supports outgoing single-window sharing only (watch-only on Windows).
  bool get _canSendOnPlatform =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.windows ||
          defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.macOS);

  /// Receive-side screen-share viewing remains disabled on macOS in v1.
  bool get _canReceiveOnPlatform =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.windows ||
          defaultTargetPlatform == TargetPlatform.android);

  @override
  bool canShareWith(String peerId) {
    if (_disposed ||
        !_canSendOnPlatform ||
        peerId == _dependencies.localPeerId()) {
      return false;
    }
    final state = _dependencies.peerState(peerId);
    return state.trusted && state.online;
  }

  @override
  bool canReceiveScreenShareFrom(String peerId) {
    if (_disposed ||
        !_canReceiveOnPlatform ||
        peerId == _dependencies.localPeerId()) {
      return false;
    }
    return _dependencies.peerState(peerId).trusted;
  }

  @override
  Future<void> startScreenShare(String peerId) async {
    if (!canShareWith(peerId)) {
      throw StateError('Screen sharing is unavailable for this peer.');
    }
    if (!_startsInFlight.add(peerId)) return;
    final attempt = _ScreenShareStartAttempt(
      peerId: peerId,
      operationId: _newOperationId(),
    );
    try {
      attempt.acquired = arbitration.acquire(
        remotePeerId: peerId,
        initiatorPeerId: _dependencies.localPeerId(),
        operationId: attempt.operationId,
        onReplaced: () => _onScreenShareReplaced(attempt),
      );
      if (!attempt.acquired) {
        throw StateError('Another screen-share operation is already active.');
      }
      final selectedSource = await _selectSource();
      if (selectedSource == null) return;
      _abandonIfSuperseded(attempt);
      await _preparePeerRealtimeLink(peerId);
      _abandonIfSuperseded(attempt);
      await _startRealtimeSession(attempt);
      _abandonIfSuperseded(attempt);
      await waitForScreenShareSessionIdentity(
        attempt.session!,
        cancelled: _disposedSignal.future,
      );
      _abandonIfSuperseded(attempt);
      await _openConsentRoute(attempt, selectedSource);
    } finally {
      await _releaseAbandonedStart(attempt);
      _startsInFlight.remove(peerId);
    }
  }

  Future<void> _onScreenShareReplaced(_ScreenShareStartAttempt attempt) async {
    attempt.superseded = true;
    if (attempt.handedOff) {
      final replaced = sessions.current;
      if (replaced?.arguments.operationId == attempt.operationId) {
        await replaced!.stop();
      }
      if (attempt.routeActive) {
        unawaited(navigatorKey.currentState?.maybePop());
      }
      return;
    }
    if (attempt.routeActive) {
      unawaited(navigatorKey.currentState?.maybePop());
    }
    final replacedSession = attempt.session;
    if (replacedSession != null) {
      try {
        await replacedSession.stop();
      } catch (_) {}
      try {
        await _dependencies.client.releaseSession(replacedSession);
      } catch (_) {}
    }
  }

  void _abandonIfSuperseded(_ScreenShareStartAttempt attempt) {
    if (attempt.superseded || _disposed) {
      throw StateError('Screen-share intent was superseded.');
    }
  }

  Future<void> _preparePeerRealtimeLink(String peerId) async {
    _logPreparation('connecting authenticated peer');
    final preparation = _dependencies.preparePeer(peerId);
    if (preparation == null) throw StateError('Network receiver is not ready.');
    final prepared = await preparation;
    if (prepared is SdkFailure<void>) {
      throw StateError(prepared.error.message);
    }
  }

  Future<void> _startRealtimeSession(_ScreenShareStartAttempt attempt) async {
    _logPreparation('starting native session');
    final realtimeId = _newHexIdentity();
    final session = _dependencies.client.createSession(
      realtimeId: realtimeId,
      peerId: attempt.peerId,
    );
    attempt.session = session;
    final startResult = await session.start();
    if (startResult is SdkFailure<void>) {
      throw StateError(startResult.error.message);
    }
  }

  Future<void> _openConsentRoute(
    _ScreenShareStartAttempt attempt,
    _SelectedScreenShareSource selectedSource,
  ) async {
    _logPreparation('opening consent route');
    final session = attempt.session!;
    attempt.lease = AppScreenShareSessionLease(
      client: _dependencies.client,
      session: session,
    );
    final arguments = AppScreenShareRouteArguments(
      session: session,
      sessionLease: attempt.lease!,
      localPeerId: _dependencies.localPeerId(),
      source: selectedSource.nativeSource,
      sourceOption: selectedSource.option,
      codecMode: selectedSource.codecMode,
      operationId: attempt.operationId,
      mode: AppScreenShareRouteMode.send,
      startOutgoing: true,
      arbitration: arbitration,
    );
    final operation = sessions.open(arguments, _dependencies.resources);
    attempt.handedOff = true;
    attempt.lease = null;
    try {
      attempt.routeActive = true;
      final navigation = navigatorKey.currentState!.pushNamed(
        AppShellRouteNames.screenShare,
        arguments: arguments,
      );
      await navigation;
    } catch (_) {
      await operation.stop();
      rethrow;
    }
    // The App session owner keeps sharing when its presentation route pops.
    attempt.lease = null;
  }

  Future<void> _releaseAbandonedStart(_ScreenShareStartAttempt attempt) async {
    final session = attempt.session;
    if (session != null && !attempt.handedOff && attempt.acquired) {
      // Only failures before App-owner adoption are cleaned by the entry.
      final lease = attempt.lease;
      if (lease != null) {
        try {
          await lease.stopAndRelease();
        } catch (_) {}
      } else {
        if (session.state != RealtimeSessionState.stopped &&
            session.state != RealtimeSessionState.failed) {
          try {
            await session.stop();
          } catch (_) {}
        }
        try {
          await _dependencies.client.releaseSession(session);
        } catch (_) {}
      }
    }
    if (attempt.acquired && !attempt.handedOff) {
      arbitration.release(
        remotePeerId: attempt.peerId,
        initiatorPeerId: _dependencies.localPeerId(),
        operationId: attempt.operationId,
      );
    }
  }

  Future<_SelectedScreenShareSource?> _selectSource() async {
    final context = navigatorKey.currentState?.context;
    if (context == null) throw StateError('Navigator is not ready.');
    final capabilities = appScreenSharePlatformCapabilitiesFor(
      _dependencies.resources.backend,
    );
    final List<ScreenCaptureSource> sources;
    try {
      sources = await capabilities.listCaptureSources();
    } on RealtimeMediaException catch (error) {
      if (error.code == RealtimeMediaErrorCode.permissionDenied &&
          _dependencies.resources.backend is MacosRealtimeMediaBackend &&
          context.mounted) {
        await _showMacosPermissionGuidance(
          context,
          _dependencies.resources.backend as MacosRealtimeMediaBackend,
        );
        return null;
      }
      rethrow;
    }
    if (sources.isEmpty) throw StateError('No screen source is available.');
    if (!context.mounted) return null;
    final options = <_SelectedScreenShareSource>[
      for (var index = 0; index < sources.length; index++)
        _SelectedScreenShareSource(
          nativeSource: sources[index],
          option: ScreenShareSourceOption(
            opaqueId: _newSourceToken(index),
            kind: sources[index].kind == ScreenCaptureSourceKind.display
                ? ScreenShareSourceKind.display
                : ScreenShareSourceKind.window,
            label: _boundedSourceLabel(
              sources[index].label,
              sources[index].kind,
            ),
            width: _boundedDimension(sources[index].width),
            height: _boundedDimension(sources[index].height),
          ),
        ),
    ];
    return showModalBottomSheet<_SelectedScreenShareSource>(
      context: context,
      builder: (context) => AppScreenShareSourcePicker(
        options: [for (final selected in options) selected.option],
        onSelected: (option, codecMode) {
          final selected = options.firstWhere(
            (candidate) => candidate.option.opaqueId == option.opaqueId,
          );
          Navigator.pop(
            context,
            _SelectedScreenShareSource(
              nativeSource: selected.nativeSource,
              option: selected.option,
              codecMode: codecMode,
            ),
          );
        },
      ),
    );
  }

  /// Guides the user to grant macOS Screen Recording permission and restart.
  Future<void> _showMacosPermissionGuidance(
    BuildContext context,
    MacosRealtimeMediaBackend backend,
  ) async {
    final chinese = Localizations.localeOf(context).languageCode == 'zh';
    final openSettings = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(
          chinese ? '需要屏幕录制权限' : 'Screen Recording Permission Required',
        ),
        content: Text(
          chinese
              ? '请在「系统设置 → 隐私与安全性 → 录屏与系统录音」中开启 SSH Mobile 权限，然后退出并重新打开应用。'
              : 'Enable SSH Mobile in System Settings > Privacy & Security > Screen & System Audio Recording, then quit and reopen the app.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(chinese ? '取消' : 'Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(chinese ? '打开系统设置' : 'Open System Settings'),
          ),
        ],
      ),
    );
    if (openSettings == true) {
      try {
        await backend.openScreenRecordingSettings();
      } catch (_) {}
    }
  }

  void dispose() => unawaited(close());

  Future<void> close() => _closing ??= _close();
  Future<void> _close() async {
    if (_disposed) return;
    _disposed = true;
    _disposedSignal.complete();
    if (_ownsSessions) {
      await sessions.close();
      sessions.dispose();
    }
    if (_ownsArbitration) arbitration.dispose();
  }

  void _logPreparation(String phase) => _dependencies.logger.log(
    LogRecord(
      timestamp: DateTime.now(),
      level: LogLevel.info,
      source: 'ScreenShareEntryCoordinator',
      message: 'Screen-share preparation: $phase',
    ),
  );

  String _newOperationId() {
    _operationSequence = (_operationSequence + 1) & 0xffff;
    return '${DateTime.now().microsecondsSinceEpoch.toRadixString(16)}'
        '${_operationSequence.toRadixString(16).padLeft(8, '0')}';
  }

  String _newHexIdentity() =>
      '${DateTime.now().microsecondsSinceEpoch.toRadixString(16).padLeft(16, '0')}'
      '${(_operationSequence++).toRadixString(16).padLeft(16, '0')}';

  String _newSourceToken(int index) =>
      '${DateTime.now().microsecondsSinceEpoch.toRadixString(16).padLeft(16, '0')}'
      '${(index ^ _operationSequence).toRadixString(16).padLeft(16, '0')}';
}

String _boundedSourceLabel(String? label, ScreenCaptureSourceKind kind) {
  final value = label?.trim();
  final fallback = kind == ScreenCaptureSourceKind.display
      ? 'Display'
      : 'Window';
  if (value == null || value.isEmpty) return fallback;
  if (value.length <= 120) return value;
  return '${value.substring(0, 117)}...';
}

int _boundedDimension(int? value) {
  if (value == null || value < 0) return 0;
  return value > 16_384 ? 16_384 : value;
}

final class _ScreenShareStartAttempt {
  _ScreenShareStartAttempt({required this.peerId, required this.operationId});

  final String peerId;
  final String operationId;
  bool acquired = false;
  bool superseded = false;
  bool routeActive = false;
  RealtimeSession? session;
  AppScreenShareSessionLease? lease;
  bool handedOff = false;
}

final class _SelectedScreenShareSource {
  const _SelectedScreenShareSource({
    required this.nativeSource,
    required this.option,
    this.codecMode = RealtimeMediaCodecMode.automatic,
  });

  final ScreenCaptureSource nativeSource;
  final ScreenShareSourceOption option;
  final RealtimeMediaCodecMode codecMode;
}
