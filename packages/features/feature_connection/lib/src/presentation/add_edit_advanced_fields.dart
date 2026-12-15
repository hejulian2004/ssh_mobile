part of 'add_edit_screen.dart';

extension _AddEditAdvancedFields on _AddEditScreenState {
  /// 按启动模式和平台展示当前可配置的高级字段。
  Widget _advancedOptionsBody(ConnectionStrings strings) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildServerPlatformSelector(strings),
        const SizedBox(height: 16),
        _buildLaunchModeSelector(strings),
        if (_launchMode == TerminalLaunchMode.tmux) ...[
          const SizedBox(height: 12),
          _buildTmuxAutoDeleteField(strings),
        ],
        const SizedBox(height: 12),
        _buildKeepAliveSwitch(strings),
        if (!kIsWeb &&
            (defaultTargetPlatform == TargetPlatform.macOS ||
                defaultTargetPlatform == TargetPlatform.windows ||
                defaultTargetPlatform == TargetPlatform.linux)) ...[
          const SizedBox(height: AppSpacing.md),
          _buildOutboundNetworkSelector(strings),
        ],
      ],
    );
  }

  Widget _buildLaunchModeSelector(ConnectionStrings strings) {
    final supportsTmux = _serverPlatform == ServerPlatform.linux;
    final selectedLaunchMode = supportsTmux
        ? _launchMode
        : TerminalLaunchMode.ssh;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: SegmentedButton<TerminalLaunchMode>(
            showSelectedIcon: false,
            segments: [
              const ButtonSegment(
                value: TerminalLaunchMode.ssh,
                // ui-consistency: allow raw-ui-copy: Canonical protocol name.
                label: Text('SSH', maxLines: 1),
                icon: Icon(Icons.terminal, size: 18),
              ),
              if (supportsTmux)
                const ButtonSegment(
                  value: TerminalLaunchMode.tmux,
                  // ui-consistency: allow raw-ui-copy: Canonical protocol and executable names.
                  label: Text('SSH + tmux', maxLines: 1),
                  icon: Icon(Icons.tab_rounded, size: 18),
                ),
            ],
            selected: {selectedLaunchMode},
            onSelectionChanged: (set) =>
                _updateState(() => _launchMode = set.first),
          ),
        ),
        const SizedBox(height: 6),
        Text(
          !supportsTmux
              ? strings.windowsTmuxUnavailable
              : _launchMode == TerminalLaunchMode.tmux
              ? strings.tmuxModeDescription
              : strings.sshModeDescription,
          style: context.typography.metadata.copyWith(
            color: Theme.of(
              context,
            ).colorScheme.onSurface.withValues(alpha: 0.62),
          ),
        ),
      ],
    );
  }

  Widget _buildServerPlatformSelector(ConnectionStrings strings) {
    final isWindows = _serverPlatform == ServerPlatform.windows;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          strings.serverSystem,
          style: context.typography.bodyMedium.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 8),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: SegmentedButton<ServerPlatform>(
            showSelectedIcon: false,
            segments: const [
              ButtonSegment(
                value: ServerPlatform.linux,
                // ui-consistency: allow raw-ui-copy: Canonical operating-system name.
                label: Text('Linux', maxLines: 1),
                icon: Icon(Icons.dns_outlined, size: 18),
              ),
              ButtonSegment(
                value: ServerPlatform.windows,
                // ui-consistency: allow raw-ui-copy: Canonical operating-system name.
                label: Text('Windows', maxLines: 1),
                icon: Icon(Icons.desktop_windows_outlined, size: 18),
              ),
            ],
            selected: {_serverPlatform},
            onSelectionChanged: (set) {
              _updateState(() {
                _serverPlatform = set.first;
                if (_serverPlatform == ServerPlatform.windows) {
                  _launchMode = TerminalLaunchMode.ssh;
                }
              });
            },
          ),
        ),
        const SizedBox(height: 6),
        Text(
          isWindows
              ? strings.windowsMonitoringDescription
              : strings.linuxMonitoringDescription,
          style: context.typography.metadata.copyWith(
            color: Theme.of(
              context,
            ).colorScheme.onSurface.withValues(alpha: 0.62),
          ),
        ),
      ],
    );
  }

  Widget _buildTmuxAutoDeleteField(ConnectionStrings strings) {
    return ShadInputFormField(
      id: 'tmuxAutoDelete',
      controller: _tmuxAutoDeleteController,
      label: Text(strings.tmuxAutoDeleteMinutes),
      placeholder: const Text(ConnectionUiTokens.defaultTmuxDeleteMinutesText),
      description: Text(strings.tmuxAutoDeleteHelp),
      leading: const Padding(
        padding: EdgeInsets.symmetric(horizontal: 8),
        child: Icon(Icons.timer_outlined, size: 18),
      ),
      keyboardType: TextInputType.number,
      validator: (value) {
        if (_launchMode != TerminalLaunchMode.tmux) return null;
        final minutes = int.tryParse(value.trim());
        if (minutes == null ||
            minutes < ConnectionUiTokens.minTmuxDeleteMinutes) {
          return strings.minOneMinute;
        }
        if (minutes > ConnectionUiTokens.maxTmuxDeleteMinutes) {
          return strings.max1440Minutes;
        }
        return null;
      },
    );
  }

  Widget _buildKeepAliveSwitch(ConnectionStrings strings) {
    return Material(
      color: Colors.transparent,
      child: SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: Text(strings.keepAliveTitle),
        subtitle: Text(
          strings.keepAliveSubtitle,
          style: context.typography.metadata,
        ),
        value: _keepAlive,
        onChanged: (value) => _updateState(() => _keepAlive = value),
      ),
    );
  }

  /// Show interface choices only for routes that need them.
  Widget _buildOutboundNetworkSelector(ConnectionStrings strings) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          strings.outboundNetwork,
          style: AppTypography.of(context).sectionTitle,
        ),
        const SizedBox(height: AppSpacing.sm),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: SegmentedButton<SshOutboundNetworkMode>(
            key: const ValueKey('connection-outbound-network-mode'),
            showSelectedIcon: false,
            segments: [
              ButtonSegment(
                value: SshOutboundNetworkMode.followGlobal,
                label: Text(strings.outboundFollowGlobal, maxLines: 1),
              ),
              ButtonSegment(
                value: SshOutboundNetworkMode.system,
                label: Text(strings.outboundSystem, maxLines: 1),
              ),
              ButtonSegment(
                value: SshOutboundNetworkMode.directPhysical,
                label: Text(strings.outboundDirectPhysical, maxLines: 1),
              ),
              ButtonSegment(
                value: SshOutboundNetworkMode.specificInterface,
                label: Text(strings.outboundSpecificInterface, maxLines: 1),
              ),
            ],
            selected: {_outboundNetworkMode},
            onSelectionChanged: (set) =>
                _updateState(() => _outboundNetworkMode = set.first),
          ),
        ),
        const SizedBox(height: AppSpacing.xs),
        Text(
          strings.outboundNetworkHint,
          style: AppTypography.of(context).metadata,
        ),
        if (_outboundNetworkMode ==
            SshOutboundNetworkMode.specificInterface) ...[
          const SizedBox(height: AppSpacing.sm),
          if (_availableInterfaces.isNotEmpty)
            Wrap(
              spacing: AppSpacing.xs,
              runSpacing: AppSpacing.xs,
              children: [
                for (final iface in _availableInterfaces)
                  ChoiceChip(
                    label: Text(iface.label),
                    selected:
                        _outboundInterfaceController.text.trim() == iface.name,
                    onSelected: (_) => _updateState(
                      () => _outboundInterfaceController.text = iface.name,
                    ),
                  ),
              ],
            ),
          const SizedBox(height: AppSpacing.xs),
          ShadInputFormField(
            id: 'outboundInterfaceName',
            controller: _outboundInterfaceController,
            label: Text(strings.outboundInterfaceName),
            placeholder: Text(strings.outboundInterfacePlaceholder),
            validator: (value) {
              if (_outboundNetworkMode !=
                  SshOutboundNetworkMode.specificInterface) {
                return null;
              }
              return value.trim().isEmpty
                  ? strings.outboundInterfaceRequired
                  : null;
            },
          ),
        ],
      ],
    );
  }
}
