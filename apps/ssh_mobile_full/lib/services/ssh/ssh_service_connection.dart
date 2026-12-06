part of '../ssh_service.dart';

final class _SessionConnectPlan {
  const _SessionConnectPlan({
    required this.config,
    required this.resolvedPeerId,
    required this.usesBackgroundService,
    required this.credentials,
  });

  final ConnectionConfig config;
  final String? resolvedPeerId;
  final bool usesBackgroundService;
  final SshCredentials credentials;
}

final class _ArmedConnect {
  const _ArmedConnect({
    required this.traceId,
    required this.launchMode,
    required this.completer,
  });

  final String? traceId;
  final TerminalLaunchMode launchMode;
  final Completer<void> completer;
}

final class _ArmedConnectContext {
  const _ArmedConnectContext({
    required this.session,
    required this.runtimeTarget,
    required this.plan,
    required this.onUnknownHostKey,
  });

  final SshSession session;
  final ConnectionRuntimeTarget runtimeTarget;
  final _SessionConnectPlan plan;
  final SshHostKeyConfirmation? onUnknownHostKey;
}

final class _ConnectFailure {
  const _ConnectFailure({
    required this.error,
    required this.stackTrace,
    required this.config,
    required this.connectionId,
  });

  final Object error;
  final StackTrace stackTrace;
  final ConnectionConfig config;
  final String connectionId;
}

/// Owns target resolution and the per-session connect operation.
extension _SshServiceConnection on SshService {
  Future<void> _connectSession(
    String connectionId, {
    String? sessionId,
    String? displayName,
    SshHostKeyConfirmation? onUnknownHostKey,
  }) {
    if (_shutdownRequested) {
      return Future<void>.error(
        StateError('SshService is shutting down or already closed.'),
      );
    }
    final id = sessionId ?? _createSessionId(connectionId);
    final existing = _connectOperations[id];
    if (existing != null) {
      if (_connectOperationTargets[id] != connectionId) {
        return Future<void>.error(
          StateError(
            'SSH session $id is already connecting to a different target.',
          ),
        );
      }
      return existing;
    }

    late final Future<void> operation;
    operation =
        _connectOnce(
          connectionId,
          sessionId: id,
          displayName: displayName,
          onUnknownHostKey: onUnknownHostKey,
        ).whenComplete(() {
          if (identical(_connectOperations[id], operation)) {
            _connectOperations.remove(id);
            _connectOperationTargets.remove(id);
          }
        });
    _connectOperations[id] = operation;
    _connectOperationTargets[id] = connectionId;
    return operation;
  }

  Future<void> _connectOnce(
    String connectionId, {
    required String sessionId,
    String? displayName,
    SshHostKeyConfirmation? onUnknownHostKey,
  }) async {
    final runtimeTarget = await _resolveRuntimeTarget(connectionId, sessionId);
    if (runtimeTarget == null || _shutdownRequested) return;
    final plan = _sessionConnectPlan(runtimeTarget);
    final resolvedName = await _acceptedDisplayName(
      sessionId: sessionId,
      connectionId: connectionId,
      config: plan.config,
      requestedName: displayName,
    );
    if (resolvedName == null) return;
    final session = _ensureSessionRecord(
      sessionId,
      connectionId,
      plan.config,
      resolvedName,
    );
    if (await _rejectWebSession(session, connectionId, plan.config)) return;
    if (await _awaitInFlightConnect(session)) return;
    final armed = await _armConnectingSession(session, runtimeTarget, plan);
    try {
      await _runArmedConnect(
        _ArmedConnectContext(
          session: session,
          runtimeTarget: runtimeTarget,
          plan: plan,
          onUnknownHostKey: onUnknownHostKey,
        ),
        armed,
      );
    } on _SshServiceClosing {
      _completePendingConnect(sessionId);
    } on TimeoutException {
      await _failConnectTimedOut(session, connectionId, plan.config);
    } catch (e, stackTrace) {
      await _failConnectAttempt(
        session,
        _ConnectFailure(
          error: e,
          stackTrace: stackTrace,
          config: plan.config,
          connectionId: connectionId,
        ),
      );
    }
  }

  Future<ConnectionRuntimeTarget?> _resolveRuntimeTarget(
    String connectionId,
    String sessionId,
  ) async {
    try {
      await Future<void>.delayed(Duration.zero);
      if (_shutdownRequested) return null;
      return await RemoteTargetScope.resolveIfBound(
        connectionRepository: _connectionRepository,
        credentialRepository: _credentialRepository,
        connectionId: connectionId,
        allowCredentialUnlock: true,
      );
    } on RemoteTargetScopeException catch (e) {
      if (_shutdownRequested) return null;
      AppLogService.instance.error(
        'SSH connection target unavailable',
        error: e,
        details:
            'connectionId=$connectionId sessionId=$sessionId code=${e.code}',
      );
      await _setSessionError(sessionId, connectionId, 'Unknown', e.message);
      return null;
    }
  }

  _SessionConnectPlan _sessionConnectPlan(ConnectionRuntimeTarget target) {
    final config = target.config;
    final resolvedPeerId = _resolvePeerId(config);
    return _SessionConnectPlan(
      config: config,
      resolvedPeerId: resolvedPeerId,
      usesBackgroundService: _isMobilePlatform && resolvedPeerId == null,
      credentials: SshCredentials(
        password: target.password,
        privateKey: target.privateKey,
      ),
    );
  }

  Future<String?> _acceptedDisplayName({
    required String sessionId,
    required String connectionId,
    required ConnectionConfig config,
    required String? requestedName,
  }) async {
    final requestedDisplayName = requestedName?.trim();
    if (requestedDisplayName?.isNotEmpty == true &&
        _isSessionNameTaken(
          requestedDisplayName!,
          exceptSessionId: sessionId,
        )) {
      AppLogService.instance.warning(
        'Window name already exists',
        details: 'name=$requestedDisplayName sessionId=$sessionId',
      );
      await _setSessionError(
        sessionId,
        connectionId,
        config.name,
        'Window name already exists',
      );
      return null;
    }
    return requestedDisplayName?.isNotEmpty == true
        ? requestedDisplayName!
        : _defaultDisplayName(config.host, connectionId);
  }

  SshSession _ensureSessionRecord(
    String sessionId,
    String connectionId,
    ConnectionConfig config,
    String displayName,
  ) {
    final session = _sessions.putIfAbsent(
      sessionId,
      () => SshSession(
        id: sessionId,
        connectionId: connectionId,
        connectionName: config.name,
        displayName: displayName,
        outputController: StreamController<String>.broadcast(),
      ),
    );
    _refreshSessionsView();
    return session;
  }

  Future<bool> _rejectWebSession(
    SshSession session,
    String connectionId,
    ConnectionConfig config,
  ) async {
    if (!kIsWeb) return false;
    await _setSessionError(
      session.id,
      connectionId,
      config.name,
      'Web 浏览器由于沙盒安全限制，不支持直接建立原始 TCP 连接。如果您需要使用 SSH 功能，请下载并使用 Android 客户端或桌面端（Windows/macOS/Linux）应用。\n\nWeb browsers do not support direct TCP connections due to sandbox constraints. To use SSH, please download and run the Android or Desktop client.',
    );
    return true;
  }

  Future<bool> _awaitInFlightConnect(SshSession session) async {
    if (session.state == SshConnectionState.connecting &&
        _connectCompleters.containsKey(session.id)) {
      await _connectCompleters[session.id]!.future;
      return true;
    }
    return false;
  }

  Future<_ArmedConnect> _armConnectingSession(
    SshSession session,
    ConnectionRuntimeTarget runtimeTarget,
    _SessionConnectPlan plan,
  ) async {
    final id = session.id;
    final config = plan.config;
    _sessionTargetBindings[id] = runtimeTarget.binding;
    _sessionUsesBackgroundService[id] = plan.usesBackgroundService;
    session.state = SshConnectionState.connecting;
    session.errorMessage = null;
    session.tmuxAutoDeleteSeconds = config.tmuxAutoDeleteSeconds;
    session.updatedAt = DateTime.now();
    _lastErrorMessage = null;
    _lastSessionId = id;
    await _startSessionTelemetry(session, config);
    final launchMode = _effectiveLaunchMode(config);
    final connectCompleter = Completer<void>();
    _connectCompleters[id] = connectCompleter;
    _schedulePersistence(
      () => _saveTerminalHistoryRecord(session),
      description: 'Failed to save terminal history record',
    );
    AppLogService.instance.info(
      'Session connecting',
      details:
          'sessionId=$id connection=${config.name} '
          'mode=${launchMode.name} platform=${config.serverPlatform.name}',
    );
    _notifySessionMetadataChanged();
    return _ArmedConnect(
      traceId: _telemetryTraceIds[id],
      launchMode: launchMode,
      completer: connectCompleter,
    );
  }

  Future<void> _runArmedConnect(
    _ArmedConnectContext context,
    _ArmedConnect armed,
  ) async {
    // Allow UI to render the connecting state and connection dialog entrance
    await Future<void>.delayed(const Duration(milliseconds: 16));
    if (_shutdownRequested) throw const _SshServiceClosing();
    _assignTmuxSessionName(context.session, armed.launchMode);
    if (context.plan.usesBackgroundService) {
      await _connectWithBackgroundService(context, armed);
    } else {
      await _connectWithLocalRuntime(context, armed);
    }
    await armed.completer.future.timeout(const Duration(seconds: 30));
    if (_shutdownRequested) throw const _SshServiceClosing();
  }

  void _assignTmuxSessionName(
    SshSession session,
    TerminalLaunchMode launchMode,
  ) {
    if (launchMode == TerminalLaunchMode.tmux) {
      session.tmuxSessionName ??= _uniqueTmuxSessionName(
        _tmuxSessionNameForSession(session),
        exceptSessionId: session.id,
      );
    } else {
      session.tmuxSessionName = null;
    }
    if (session.tmuxSessionName != null) {
      AppLogService.instance.info(
        'Using tmux session',
        details: 'sessionId=${session.id} tmux=${session.tmuxSessionName}',
      );
    }
  }

  Future<void> _connectWithBackgroundService(
    _ArmedConnectContext context,
    _ArmedConnect armed,
  ) async {
    final config = context.plan.config;
    if (config.hostKeyFingerprint?.isNotEmpty != true) {
      await _verifyHostKeyBeforeBackground(
        _BackgroundHostKeyCheck(
          config: config,
          credentials: context.plan.credentials,
          onUnknownHostKey: context.onUnknownHostKey,
          route: _HostKeyTransport(
            peerId: context.plan.resolvedPeerId,
            traceId: armed.traceId,
            validateTarget: context.runtimeTarget.validateCurrent,
          ),
        ),
      );
    }
    await BackgroundServiceManager.start(
      connectionName: _notificationSummary(),
      showConnectionName: _appSettings?.showServerNamesInNotifications ?? false,
    );
    // Let the UI render while foreground service is starting up
    await Future<void>.delayed(const Duration(milliseconds: 16));
    if (_shutdownRequested) throw const _SshServiceClosing();
    await context.runtimeTarget.validateCurrent(config);
    _backgroundService.invoke(
      'sshConnect',
      _backgroundConnectPayload(context, armed),
    );
  }

  Map<String, dynamic> _backgroundConnectPayload(
    _ArmedConnectContext context,
    _ArmedConnect armed,
  ) {
    final config = context.plan.config;
    final credentials = context.plan.credentials;
    final session = context.session;
    return <String, dynamic>{
      'sessionId': session.id,
      'id': config.id,
      'name': config.name,
      'host': config.host,
      'port': config.port,
      'username': config.username,
      'password': credentials.password,
      'privateKey': credentials.privateKey,
      'authMethod': config.authMethod.name,
      'hostKeyFingerprint': config.hostKeyFingerprint,
      'hostKeyAlgorithm': config.hostKeyAlgorithm,
      'hostKeyTrustedAt': config.hostKeyTrustedAt?.toIso8601String(),
      'peerId': context.plan.resolvedPeerId,
      'showServerNameInNotification':
          _appSettings?.showServerNamesInNotifications ?? false,
      'terminalWidth': config.terminalWidth,
      'terminalHeight': config.terminalHeight,
      'keepAliveInterval': 3,
      'launchMode': armed.launchMode.name,
      'tmuxSessionName': session.tmuxSessionName,
      'tmuxAutoDeleteSeconds': config.tmuxAutoDeleteSeconds,
    };
  }

  Future<void> _connectWithLocalRuntime(
    _ArmedConnectContext context,
    _ArmedConnect armed,
  ) async {
    // Allow UI rendering before initiating local cryptographic handshake
    await Future<void>.delayed(const Duration(milliseconds: 16));
    if (_shutdownRequested) throw const _SshServiceClosing();
    final config = context.plan.config;
    await _connectLocalSession(
      _LocalSessionConnectRequest(
        identity: _LocalSessionIdentity(
          session: context.session,
          config: config,
          launchMode: armed.launchMode,
        ),
        secrets: _LocalSessionSecrets(
          credentials: context.plan.credentials,
          onUnknownHostKey: context.onUnknownHostKey,
        ),
        route: _LocalSessionRoute(
          peerId: context.plan.resolvedPeerId,
          traceId: armed.traceId,
          validateTarget: context.runtimeTarget.validateCurrent,
        ),
      ),
    );
  }

  void _completePendingConnect(String sessionId) {
    final pending = _connectCompleters.remove(sessionId);
    if (pending != null && !pending.isCompleted) pending.complete();
  }

  Future<void> _failConnectTimedOut(
    SshSession session,
    String connectionId,
    ConnectionConfig config,
  ) async {
    if (_shutdownRequested) return;
    _completePendingConnect(session.id);
    AppLogService.instance.error(
      'Session connect timed out',
      details: 'sessionId=${session.id} connection=${config.name}',
    );
    await _failSessionTelemetry(
      _sessions[session.id] ?? session,
      const _SessionTelemetryFailure(
        stage: 'connect',
        errorCode: TelemetryErrorCodes.sshTimeout,
        errorMessage: 'Connection timed out',
      ),
    );
    await _setSessionError(
      session.id,
      connectionId,
      config.name,
      'Connection timed out',
    );
  }

  Future<void> _failConnectAttempt(
    SshSession session,
    _ConnectFailure failure,
  ) async {
    if (_shutdownRequested) return;
    _completePendingConnect(session.id);
    AppLogService.instance.error(
      'Session connect failed',
      error: failure.error,
      stackTrace: failure.stackTrace,
      details: 'sessionId=${session.id} connection=${failure.config.name}',
    );
    final errorCode = _mapSshErrorCode(failure.error, failure.config);
    await _failSessionTelemetry(
      _sessions[session.id] ?? session,
      _SessionTelemetryFailure(
        stage: 'connect',
        errorCode: errorCode,
        errorMessage: '${failure.error}',
      ),
    );
    await _setSessionError(
      session.id,
      failure.connectionId,
      failure.config.name,
      'Connection failed: ${failure.error}',
    );
  }
}
