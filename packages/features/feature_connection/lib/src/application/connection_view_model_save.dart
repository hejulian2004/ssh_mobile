part of 'connection_view_model.dart';

/// 页面提交的一次连接保存请求。
///
/// 凭据和确认回调仅供本次保存使用，不能持久化或记录。
final class ConnectionSaveRequest {
  const ConnectionSaveRequest({
    required this.config,
    required this.isEditing,
    required this.credentials,
    required this.confirmation,
  });

  final ConnectionConfig config;
  final bool isEditing;
  final ConnectionSaveCredentials credentials;
  final ConnectionSaveConfirmation confirmation;
}

/// 本次保存的待写凭据及页面持有的短期访问权限。
final class ConnectionSaveCredentials {
  const ConnectionSaveCredentials({
    required this.password,
    required this.privateKey,
    this.expectedRevision,
    this.isAccessCurrent,
  });

  final String? password;
  final String? privateKey;
  final String? expectedRevision;
  final bool Function()? isAccessCurrent;
}

/// 保存过程中需要由页面确认的活动窗口及未知主机密钥。
final class ConnectionSaveConfirmation {
  const ConnectionSaveConfirmation({
    required this.disconnect,
    this.onUnknownHostKey,
  });

  final Future<bool> Function(int activeWindows) disconnect;
  final ConnectionHostKeyConfirmation? onUnknownHostKey;
}

typedef _ConnectionSaveAccess = ({
  int generation,
  String originalTarget,
  String? originalRevision,
  CredentialProtectionRepository? protection,
  void Function() requireOriginalAccess,
});

/// 保存事务与认证快照归属；与删除/排序共用 ViewModel mutation queue。
extension _ConnectionSaveActions on ConnectionViewModel {
  /// 验证登录、处理 Host Key、确认活动窗口后保存连接和凭据。
  Future<bool> _verifyAndSaveConnection(ConnectionSaveRequest request) async {
    final config = request.config;
    // Route 已核验其冻结目标；在任何 await/通知前接管该次 original → staged 审批。
    final originalTarget = jsonEncode(
      _connectionRepository.getConnection(config.id)?.toJson(),
    );

    final generation = _beginOperation();
    if (generation == null) return false;
    _isSaving = true;
    _isVerifying = true;
    _errorMessage = null;
    _notifyIfCurrent(generation);
    if (!_isCurrent(generation)) return false;

    try {
      final access = await _readSaveAccess(request, generation, originalTarget);
      if (!_isCurrent(generation)) return false;
      final stagedConfig = _copyForVerification(
        config,
        password: null,
        privateKey: null,
      );
      if (!kIsWeb) {
        await _verifyHostKey(request, stagedConfig, generation);
      }

      if (!_isCurrent(generation)) return false;
      _isVerifying = false;
      _notifyIfCurrent(generation);
      if (!_isCurrent(generation)) return false;

      final activeWindowCount = request.isEditing
          ? await _runtimePort.activeWindowCount(config.id)
          : 0;
      if (!_isCurrent(generation)) return false;
      if (activeWindowCount > 0 &&
          !await _confirmDisconnect(
            request.confirmation,
            activeWindowCount,
            generation,
          )) {
        return false;
      }

      return await _runMutationExclusive(
        () => _saveVerifiedConnection(
          request,
          stagedConfig,
          activeWindowCount,
          access,
        ),
      );
    } catch (error, stackTrace) {
      if (_isCurrent(generation)) {
        _errorMessage = error.toString();
      }
      Error.throwWithStackTrace(error, stackTrace);
    } finally {
      if (_isCurrent(generation)) {
        _isVerifying = false;
        _isSaving = false;
        _notifyIfCurrent(generation);
      }
    }
  }

  Future<_ConnectionSaveAccess> _readSaveAccess(
    ConnectionSaveRequest request,
    int generation,
    String originalTarget,
  ) async {
    final config = request.config;
    final credentials = request.credentials;
    void requireOriginalAccess() {
      if (!(credentials.isAccessCurrent?.call() ?? true) ||
          jsonEncode(
                _connectionRepository.getConnection(config.id)?.toJson(),
              ) !=
              originalTarget) {
        throw const CredentialProtectionException(
          CredentialProtectionError.stale,
        );
      }
    }

    final protection = _credentialRepository is CredentialProtectionRepository
        ? _credentialRepository as CredentialProtectionRepository
        : null;
    final wasProtected =
        protection != null && await protection.isProtected(config.id);
    final originalRevision = wasProtected
        ? await protection.protectionRevision(config.id)
        : null;
    requireOriginalAccess();
    if ((wasProtected && originalRevision == null) ||
        (credentials.expectedRevision != null &&
            originalRevision != credentials.expectedRevision)) {
      throw const CredentialProtectionException(
        CredentialProtectionError.stale,
      );
    }
    return (
      generation: generation,
      originalTarget: originalTarget,
      originalRevision: originalRevision,
      protection: wasProtected ? protection : null,
      requireOriginalAccess: requireOriginalAccess,
    );
  }

  Future<void> _verifyHostKey(
    ConnectionSaveRequest request,
    ConnectionConfig stagedConfig,
    int generation,
  ) async {
    final config = request.config;
    final credentials = request.credentials;
    final clientConfig = _copyForVerification(
      config,
      password: credentials.password,
      privateKey: credentials.privateKey,
    );
    final attempt = _verification = OperationCancellation();
    final confirm = request.confirmation.onUnknownHostKey;
    final result = await attempt.run(
      () => _verificationPort.verify(
        clientConfig,
        password: credentials.password,
        privateKey: credentials.privateKey,
        onUnknownHostKey: confirm == null
            ? null
            : (prompt) async {
                if (!_isCurrent(generation)) return false;
                final accepted = await confirm(prompt);
                return _isCurrent(generation) && accepted;
              },
      ),
    );
    if (!_isCurrent(generation) || result == null) return;
    _verification = null;
    stagedConfig.hostKeyAlgorithm =
        result.algorithm ?? stagedConfig.hostKeyAlgorithm;
    stagedConfig.hostKeyFingerprint =
        result.fingerprint ?? stagedConfig.hostKeyFingerprint;
    stagedConfig.hostKeyTrustedAt =
        result.trustedAt ?? stagedConfig.hostKeyTrustedAt;
  }

  Future<bool> _confirmDisconnect(
    ConnectionSaveConfirmation confirmation,
    int activeWindowCount,
    int generation,
  ) async {
    _isSaving = false;
    _notifyIfCurrent(generation);
    if (!_isCurrent(generation)) return false;
    final confirmed = await confirmation.disconnect(activeWindowCount);
    if (!_isCurrent(generation) || !confirmed) return false;
    _isSaving = true;
    _notifyIfCurrent(generation);
    return _isCurrent(generation);
  }

  Future<bool> _saveVerifiedConnection(
    ConnectionSaveRequest request,
    ConnectionConfig stagedConfig,
    int activeWindowCount,
    _ConnectionSaveAccess access,
  ) async {
    final config = request.config;
    final credentials = request.credentials;
    final generation = access.generation;
    final protection = access.protection;
    final requireOriginalAccess = access.requireOriginalAccess;
    if (!_isCurrent(generation)) return false;
    final previousConfig = _previousConnectionForSave(request);
    requireOriginalAccess();
    final protectedSnapshot = protection == null
        ? null
        : await protection.captureProtectedSnapshot(config.id);
    try {
      if (!_isCurrent(generation)) return false;
      requireOriginalAccess();
      CredentialPair? previousCredentials;
      if (protection != null) {
        _requireCurrentSnapshot(
          protectedSnapshot!,
          previousConfig,
          access,
          credentials,
        );
      } else {
        previousCredentials = await _readPlainRollbackCredentials(
          config.id,
          generation,
        );
        if (previousCredentials == null || !_isCurrent(generation)) {
          return false;
        }
      }

      // 先停止仍绑定旧端点的 Session；持久化阶段开始后不再因 Route 状态变化
      // 中途退出，避免只写入配置、Host Key 或凭据中的一部分。
      if (request.isEditing && activeWindowCount > 0) {
        await _runtimePort.disconnectSessionsForConnection(config.id);
        if (!_isCurrent(generation)) return false;
      }

      requireOriginalAccess();

      await _persistenceCoordinator.commit(
        stagedConfig: stagedConfig,
        credentials: CredentialPair(
          password: credentials.password,
          privateKey: credentials.privateKey,
        ),
        rollback: (
          config: previousConfig,
          credentials: previousCredentials,
          protectedSnapshot: protectedSnapshot,
        ),
        isCredentialAccessCurrent: () =>
            _isCurrent(generation) &&
            (credentials.isAccessCurrent?.call() ?? true) &&
            jsonEncode(
                  _connectionRepository.getConnection(config.id)?.toJson(),
                ) ==
                jsonEncode(stagedConfig.toJson()),
      );

      // 只有三类持久化都成功后才把 Host Key 候选发布给调用方对象。
      config.hostKeyAlgorithm = stagedConfig.hostKeyAlgorithm;
      config.hostKeyFingerprint = stagedConfig.hostKeyFingerprint;
      config.hostKeyTrustedAt = stagedConfig.hostKeyTrustedAt;
      if (!_isCurrent(generation)) return false;
      _connections = List.unmodifiable(_connectionRepository.connections);
      return true;
    } finally {
      if (protectedSnapshot != null) {
        await protection!.discardProtectedSnapshot(protectedSnapshot);
      }
    }
  }

  void _requireCurrentSnapshot(
    CredentialProtectionSnapshot snapshot,
    ConnectionConfig? previousConfig,
    _ConnectionSaveAccess access,
    ConnectionSaveCredentials credentials,
  ) {
    if (snapshot.revision != access.originalRevision ||
        jsonEncode(previousConfig?.toJson()) != access.originalTarget ||
        !(credentials.isAccessCurrent?.call() ?? true)) {
      throw const CredentialProtectionException(
        CredentialProtectionError.stale,
      );
    }
  }

  ConnectionConfig? _previousConnectionForSave(ConnectionSaveRequest request) {
    final config = request.config;
    final previous = _connectionRepository.getConnection(config.id);
    if (request.isEditing && previous == null) {
      throw StateError('Connection does not exist: ${config.id}');
    }
    if (!request.isEditing && previous != null) {
      throw StateError('Connection id already exists: ${config.id}');
    }
    return previous == null
        ? null
        : ConnectionConfig.fromJson(previous.toJson());
  }

  Future<CredentialPair?> _readPlainRollbackCredentials(
    String connectionId,
    int generation,
  ) async {
    final previousPassword = await _credentialRepository.getPassword(
      connectionId,
    );
    if (!_isCurrent(generation)) return null;
    final previousPrivateKey = await _credentialRepository.getPrivateKey(
      connectionId,
    );
    if (!_isCurrent(generation)) return null;
    return CredentialPair(
      password: previousPassword,
      privateKey: previousPrivateKey,
    );
  }
}
