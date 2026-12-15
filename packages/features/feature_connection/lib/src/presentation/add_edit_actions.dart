part of 'add_edit_screen.dart';

extension _AddEditActions on _AddEditScreenState {
  /// 回车和保存按钮共用凭据解锁及编辑权限检查。
  bool get _canSubmitCredentials =>
      !_credentialsLocked && _credentialEditor?.canSubmit != false;

  Widget _stickyActionBar(ConnectionStrings strings, _EditPageMetrics metrics) {
    final colorScheme = Theme.of(context).colorScheme;
    final labelTypography = context.typography.sectionTitle;
    final isSaving = metrics.isSaving;
    final isVerifying = context.select<ConnectionViewModel, bool>(
      (vm) => vm.isVerifying,
    );
    final canSave = !isSaving && !_isLoadingSecrets && _canSubmitCredentials;
    final label = isSaving
        ? (isVerifying && !kIsWeb ? strings.verifyingSsh : strings.saving)
        : strings.verifyAndSave;
    return Container(
      decoration: BoxDecoration(
        color: colorScheme.surface,
        border: Border(
          top: BorderSide(
            color: colorScheme.outlineVariant.withValues(alpha: 0.8),
            width: 1,
          ),
        ),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            metrics.outerPadding,
            10 * metrics.layoutScale,
            metrics.outerPadding,
            12 * metrics.layoutScale,
          ),
          child: Center(
            heightFactor: 1,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 760),
              child: Row(
                children: [
                  Expanded(
                    child: SizedBox(
                      width: double.infinity,
                      height: 48,
                      child: FilledButton.icon(
                        key: const ValueKey('connection-save-button'),
                        style: FilledButton.styleFrom(
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(
                              ConnectionUiTokens.radiusSmall,
                            ),
                          ),
                          elevation: 0,
                        ),
                        onPressed: canSave ? _save : null,
                        icon: isSaving
                            ? AppLoadingIndicator(
                                size: 18,
                                strokeWidth: 2,
                                color: colorScheme.onPrimary,
                              )
                            : const Icon(Icons.verified_outlined, size: 20),
                        label: Text(
                          label,
                          style: TextStyle(
                            fontSize: labelTypography.fontSize,
                            fontWeight: labelTypography.fontWeight,
                          ),
                        ),
                      ),
                    ),
                  ),
                  if (isVerifying && !kIsWeb)
                    TextButton(
                      key: const ValueKey('connection-cancel-verification'),
                      onPressed: context
                          .read<ConnectionViewModel>()
                          .cancelVerification,
                      child: Text(strings.cancel),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// 动态切换认证方式会改变字段注册次序，按页面顺序定位首个错误。
  bool _validateForm() {
    final invalid = _formKey.currentState!.validateGranularly();
    if (invalid.isEmpty) return true;
    final fields = {
      for (final field in invalid.whereType<ShadFormBuilderInputState>())
        field.effectiveId: field,
    };
    const order = [
      'name',
      'host',
      'port',
      'username',
      'password',
      'privateKey',
      'jumpPort',
      'tmuxAutoDelete',
      'outboundInterfaceName',
    ];
    final first = order.map((id) => fields[id]).nonNulls.firstOrNull;
    _updateState(() {
      _showValidation = true;
      if (first?.effectiveId == 'jumpPort') _jumpHostExpanded = true;
      if (first?.effectiveId == 'tmuxAutoDelete' ||
          first?.effectiveId == 'outboundInterfaceName') {
        _advancedOptionsExpanded = true;
      }
    });
    // 展开分组和绘制错误文案后，再按完整字段高度滚动。
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || first == null || !first.mounted || !first.hasError) {
        return;
      }
      first.focus();
      Scrollable.ensureVisible(first.context, alignment: 0.5);
    });
    return false;
  }

  Future<void> _save() async {
    final editor = _credentialEditor;
    final connectionViewModel = context.read<ConnectionViewModel>();
    // 提交中的结构可能已写入，重复回车不能用旧目标复核并锁定本次凭据。
    if (connectionViewModel.isSaving || _isLoadingSecrets) return;
    if (!_canSubmitCredentials) {
      if (editor?.isAccessCurrent == false) editor?.lock();
      return;
    }
    if (!_validateForm()) return;
    final accessLease = editor?.captureSubmissionAccess();

    final uiAdapter = context.read<ConnectionUiAdapter?>();

    ConnectionConfig? config;
    try {
      config = _configFromForm(connectionViewModel);

      final success = await connectionViewModel.verifyAndSaveConnection(
        ConnectionSaveRequest(
          config: config,
          isEditing: isEditing,
          credentials: ConnectionSaveCredentials(
            password: _passwordController.text,
            privateKey: _privateKeyController.text,
            expectedRevision: _credentialEditor?.revision,
            isAccessCurrent: () => mounted && (accessLease?.call() ?? true),
          ),
          confirmation: ConnectionSaveConfirmation(
            disconnect: _confirmDisconnectActiveWindows,
            onUnknownHostKey: uiAdapter == null
                ? null
                : (request) => uiAdapter.confirmHostKey(context, request),
          ),
        ),
      );

      if (success && mounted) {
        _finishSave(config.id);
      }
    } catch (e, stackTrace) {
      uiAdapter?.logSaveFailure(
        error: e,
        stackTrace: stackTrace,
        config: config,
      );
      if (mounted) {
        await _showSaveError(e);
      }
    }
  }

  /// 先保留当前消息宿主，再关闭编辑页并显示对应平台的保存结果。
  void _finishSave(String connectionId) {
    final strings = context.read<ConnectionStrings?>() ?? ConnectionStrings();
    final messenger = ScaffoldMessenger.maybeOf(context);
    Navigator.pop(context, connectionId);
    messenger?.showSnackBar(
      SnackBar(
        content: Text(
          kIsWeb ? strings.connectionSaved : strings.verifiedAndSaved,
        ),
      ),
    );
  }

  /// 表单生成的待验证配置只继承同一主机和端口的 Host Key。
  ConnectionConfig _configFromForm(ConnectionViewModel viewModel) {
    final existing = isEditing ? viewModel.getConnection(widget.editId!) : null;
    final host = _hostController.text.trim();
    final port = int.parse(_portController.text.trim());
    final trustedEndpoint = existing?.host == host && existing?.port == port
        ? existing
        : null;
    return ConnectionConfig(
        id: isEditing ? widget.editId! : const Uuid().v4(),
        name: _nameController.text.trim(),
        host: host,
        username: _usernameController.text.trim(),
      )
      ..port = port
      ..password = _passwordController.text
      ..privateKey = _privateKeyController.text
      ..authMethod = _authMethod
      ..launchMode = _serverPlatform == ServerPlatform.windows
          ? TerminalLaunchMode.ssh
          : _launchMode
      ..serverPlatform = _serverPlatform
      ..tmuxAutoDeleteSeconds = _tmuxAutoDeleteSecondsFromInput()
      ..keepAlive = _keepAlive
      ..hostKeyFingerprint = trustedEndpoint?.hostKeyFingerprint
      ..hostKeyAlgorithm = trustedEndpoint?.hostKeyAlgorithm
      ..hostKeyTrustedAt = trustedEndpoint?.hostKeyTrustedAt
      ..jumpHost = _optionalFormText(_jumpHostController.text)
      ..jumpPort = int.tryParse(_jumpPortController.text.trim())
      ..jumpUsername = _optionalFormText(_jumpUsernameController.text)
      ..outboundNetworkMode = _outboundNetworkMode
      ..outboundInterfaceName =
          _outboundNetworkMode == SshOutboundNetworkMode.specificInterface
          ? _optionalFormText(_outboundInterfaceController.text)
          : null;
  }

  String? _optionalFormText(String value) =>
      value.isEmpty ? null : value.trim();

  Future<void> _showSaveError(Object error) async {
    final strings = context.read<ConnectionStrings?>() ?? ConnectionStrings();
    final authenticationRejected = error is ConnectionAuthenticationRejected;
    final title = authenticationRejected
        ? strings.sshAuthenticationFailed
        : strings.save;
    final message = authenticationRejected
        ? strings.sshAuthenticationFailedGuidance
        : strings.saveFailed(error);
    await showDialog<void>(
      context: context,
      builder: (ctx) => AppDialog.alert(
        layout: const AppAlertLayout(scrollable: true),
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(strings.cancel),
          ),
        ],
      ),
    );
  }

  Future<bool> _confirmDisconnectActiveWindows(int windowCount) async {
    final strings = context.read<ConnectionStrings?>() ?? ConnectionStrings();
    final result = await showDialog<bool>(
      context: context,
      builder: (ctx) => AppDialog.alert(
        title: Text(strings.saveWillCloseWindowsTitle),
        content: Text(strings.saveWillCloseWindowsContent(windowCount)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(strings.cancel),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: TextButton.styleFrom(
              foregroundColor: Theme.of(context).colorScheme.error,
            ),
            child: Text(strings.saveAndDisconnect),
          ),
        ],
      ),
    );
    return result ?? false;
  }
}
