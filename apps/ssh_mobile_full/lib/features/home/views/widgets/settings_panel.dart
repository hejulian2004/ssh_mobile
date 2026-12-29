// Renders the home settings drawer in full and lightweight modes.
part of '../home_screen.dart';

class _SettingsPanel extends StatelessWidget {
  final VoidCallback onAi;
  final VoidCallback onExport;
  final VoidCallback onImport;

  final double topInset;
  const _SettingsPanel({
    this.topInset = 0,
    required this.onAi,
    required this.onExport,
    required this.onImport,
  });

  /// A failed database open keeps the lightweight screen available for retry.
  Future<void> _switchMode(
    BuildContext context,
    SettingsViewModel settings,
    bool value,
  ) async {
    try {
      await settings.setLightweightMode(value);
    } catch (_) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            settings.isEnglish
                ? 'Could not switch modes. Please retry.'
                : '模式切换失败，请重试。',
          ),
        ),
      );
    }
  }

  /// Shows the selected priority without changing an active connection.
  Future<void> _pickRoute(
    BuildContext context,
    AppStrings strings,
    SettingsViewModel settings,
  ) async {
    final route = await AppDialog.show<InputSharingRoute>(
      context: context,
      title: strings.inputRouteTitle,
      subtitle: strings.inputRouteHint,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final item in InputSharingRoute.values)
            ListTile(
              title: Text(strings.inputRouteLabel(item)),
              trailing: settings.inputSharingRoute == item
                  ? const Icon(Icons.check)
                  : null,
              onTap: () => Navigator.of(context, rootNavigator: true).pop(item),
            ),
        ],
      ),
    );
    if (context.mounted && route != null) {
      await settings.setInputSharingRoute(route);
    }
  }

  @override
  Widget build(BuildContext context) {
    final appSnapshot = context.select<SettingsViewModel, _SettingsAppSnapshot>(
      _SettingsAppSnapshot.from,
    );
    final secretSnapshot = context
        .select<SettingsViewModel, _SettingsSecretSnapshot>(
          _SettingsSecretSnapshot.from,
        );
    final settings = context.read<SettingsViewModel>();
    final strings = AppStrings(appSnapshot.language);
    final colorScheme = Theme.of(context).colorScheme;
    final bottomInset = MediaQuery.viewPaddingOf(context).bottom;

    // 界面体系开关：旧抽屉继续用 Divider 分隔分组；
    // 新体系让每个分组各占一张内容面，分隔交给留白，并让条目高亮与容器同心
    // （AGENTS §9 同心圆角、§15 少线）。
    final redesigned = appUiStyleOf(context) == AppUiStyle.redesigned;
    final lightweightMode = appSnapshot.lightweightMode;
    final sections = <Widget>[
      SwitchListTile(
        key: const ValueKey('settings-lightweight-mode'),
        contentPadding: EdgeInsets.zero,
        secondary: const Icon(Icons.bolt_outlined),
        title: Text(strings.lightweightMode),
        subtitle: Text(strings.lightweightModeHint),
        value: lightweightMode,
        onChanged: (value) => _switchMode(context, settings, value),
      ),
      if (DesktopInputSharingChannel.supported)
        SwitchListTile(
          key: const ValueKey('settings-input-sharing-auto-connect'),
          contentPadding: EdgeInsets.zero,
          secondary: const Icon(Icons.keyboard_outlined),
          title: Text(strings.inputSharingAutoConnect),
          subtitle: Text(strings.inputSharingAutoConnectHint),
          value: appSnapshot.inputSharingAutoConnect,
          onChanged: settings.setInputSharingAutoConnect,
        ),
      if (DesktopInputSharingChannel.supported)
        ListTile(
          key: const ValueKey('settings-input-sharing-route'),
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.bluetooth_connected),
          title: Text(strings.inputRouteTitle),
          subtitle: Text(strings.inputRouteLabel(appSnapshot.route)),
          trailing: const Icon(Icons.chevron_right_rounded),
          // Show the Bluetooth requirements before saving either priority.
          onTap: () => _pickRoute(context, strings, settings),
        ),
      if (!lightweightMode)
        ListTile(
          key: const ValueKey('settings-ai'),
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.auto_awesome_outlined),
          title: Text(strings.aiAndAgent),
          subtitle: Text(strings.aiAndAgentHint),
          trailing: const Icon(Icons.chevron_right_rounded),
          onTap: onAi,
        ),
      if (!lightweightMode)
        _AppearanceSettingsSection(
          appSnapshot: appSnapshot,
          strings: strings,
          settings: settings,
        ),
      if (!lightweightMode)
        _SecuritySettingsSection(
          secretSnapshot: secretSnapshot,
          strings: strings,
          settings: settings,
        ),
      if (!lightweightMode) _FeatureSettingsSection(strings: strings),
      if (!lightweightMode &&
          !kIsWeb &&
          (defaultTargetPlatform == TargetPlatform.iOS ||
              defaultTargetPlatform == TargetPlatform.macOS))
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.folder_outlined),
          title: Text(AppleDocumentsPage.title(strings)),
          onTap: () => Navigator.of(context).push<void>(
            MaterialPageRoute<void>(
              builder: (_) => AppleDocumentsPage(strings: strings),
            ),
          ),
        ),
      if (!lightweightMode && SshOutboundNetworkService.isDesktopSupported)
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.lan_outlined),
          title: Text(SshOutboundNetworkPage.title(strings)),
          subtitle: Text(
            SshOutboundNetworkPage.summary(
              context.watch<AppSettings>(),
              strings,
            ),
          ),
          onTap: () => Navigator.of(context).push<void>(
            MaterialPageRoute<void>(
              builder: (_) => SshOutboundNetworkPage(
                settings: context.read<AppSettings>(),
                strings: strings,
                service: context.read<AppRuntime>().sshOutboundNetworkService,
              ),
            ),
          ),
        ),
      if (!lightweightMode)
        _BackupSettingsSection(
          strings: strings,
          onExport: onExport,
          onImport: onImport,
        ),
      if (!lightweightMode)
        _DeveloperSettingsSection(strings: strings, settings: settings),
      ListTile(
        contentPadding: EdgeInsets.zero,
        trailing: const Icon(Icons.chevron_right_rounded),
        leading: const Icon(Icons.info_outline),
        title: Text(strings.aboutClient),
        onTap: () => showAboutClientDialog(
          context,
          strings: strings,
          lightweightMode: lightweightMode,
        ),
      ),
    ];
    final panelChildren = <Widget>[];
    for (final (index, section) in sections.indexed) {
      if (index > 0) {
        panelChildren.add(
          redesigned
              ? const SizedBox(height: AppSpacing.lg)
              : const Divider(height: 24),
        );
      }
      panelChildren.add(
        redesigned
            ? AppCard(
                variant: AppCardVariant.group,
                padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
                child: section,
              )
            : section,
      );
    }

    return ListTileTheme(
      dense: false,
      minLeadingWidth: 28,
      horizontalTitleGap: 10,
      iconColor: colorScheme.onSurfaceVariant,
      shape: redesigned
          ? const AppContinuousBorder(radius: AppTheme.radiusLarge)
          : RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(AppTheme.radiusSmall),
            ),
      child: DefaultTextStyle.merge(
        style: const TextStyle(fontSize: AppTextSize.body),
        child: ListView(
          padding: EdgeInsets.fromLTRB(18, topInset + 14, 18, 20 + bottomInset),
          children: panelChildren,
        ),
      ),
    );
  }
}

class _SettingsAppSnapshot {
  final AppLanguage language;
  final bool isDarkMode;
  final bool oledDark;
  final AppColorPalette colorPalette;
  final AppVisualStyle visualStyle;
  final AppUiStyle uiStyle;
  final bool developerMode;
  final bool developerPanelFloating;
  final bool lightweightMode;
  final InputSharingRoute route;
  final bool inputSharingAutoConnect;

  /// Captures the immutable subset of settings observed by [_SettingsPanel].
  _SettingsAppSnapshot.from(SettingsViewModel settings)
    : language = settings.language,
      isDarkMode = settings.isDarkMode,
      oledDark = settings.oledDark,
      colorPalette = settings.colorPalette,
      visualStyle = settings.visualStyle,
      uiStyle = settings.uiStyle,
      developerMode = settings.developerMode,
      developerPanelFloating = settings.developerPanelFloating,
      lightweightMode = settings.lightweightMode,
      route = settings.inputSharingRoute,
      inputSharingAutoConnect = settings.inputSharingAutoConnect;

  @override
  bool operator ==(Object other) {
    return other is _SettingsAppSnapshot &&
        other.language == language &&
        other.isDarkMode == isDarkMode &&
        other.oledDark == oledDark &&
        other.colorPalette == colorPalette &&
        other.visualStyle == visualStyle &&
        other.uiStyle == uiStyle &&
        other.developerMode == developerMode &&
        other.developerPanelFloating == developerPanelFloating &&
        other.lightweightMode == lightweightMode &&
        other.route == route &&
        other.inputSharingAutoConnect == inputSharingAutoConnect;
  }

  @override
  // Keep the value-object hash compact: selectors compare snapshots by value,
  // while all fields remain part of the stable hash contract.
  // dart format off
  int get hashCode => Object.hash(language, isDarkMode, oledDark, colorPalette, visualStyle, uiStyle, developerMode, developerPanelFloating, lightweightMode, route, inputSharingAutoConnect);
  // dart format on
}

class _SettingsSecretSnapshot {
  final bool cacheEnabled;
  final int cacheTimeoutMinutes;
  final List<int> cacheOptions;
  final bool showServerNamesInNotifications;

  const _SettingsSecretSnapshot({
    required this.cacheEnabled,
    required this.cacheTimeoutMinutes,
    required this.cacheOptions,
    required this.showServerNamesInNotifications,
  });

  factory _SettingsSecretSnapshot.from(SettingsViewModel settings) {
    return _SettingsSecretSnapshot(
      cacheEnabled: settings.secretCacheEnabled,
      cacheTimeoutMinutes: settings.secretCacheTtlMinutes,
      cacheOptions: settings.secretCacheTtlOptionsMinutes,
      showServerNamesInNotifications: settings.showServerNamesInNotifications,
    );
  }

  @override
  bool operator ==(Object other) {
    return other is _SettingsSecretSnapshot &&
        other.cacheEnabled == cacheEnabled &&
        other.cacheTimeoutMinutes == cacheTimeoutMinutes &&
        listEquals(other.cacheOptions, cacheOptions) &&
        other.showServerNamesInNotifications == showServerNamesInNotifications;
  }

  @override
  // Keep the value-object hash compact: selectors compare snapshots by value,
  // while all fields remain part of the stable hash contract.
  // dart format off
  int get hashCode => Object.hash(cacheEnabled, cacheTimeoutMinutes, Object.hashAll(cacheOptions), showServerNamesInNotifications);
  // dart format on
}

class _SettingsPage extends StatelessWidget {
  final VoidCallback onAi;
  final VoidCallback onExport;
  final VoidCallback onImport;

  const _SettingsPage({
    required this.onAi,
    required this.onExport,
    required this.onImport,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final strings = AppStrings(context.read<AppSettings>().language);
    return AppScrollScaffold(
      appBar: AppPageAppBar(
        title: Text(strings.settings),
        leading: IconButton(
          tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
          icon: const Icon(Icons.close_rounded),
          onPressed: () => Navigator.of(context).maybePop(),
        ),
        backgroundColor: colorScheme.surface.withValues(alpha: 0.92),
      ),
      bodyBuilder: (_, top) => _SettingsPanel(
        topInset: top,
        onAi: onAi,
        onExport: onExport,
        onImport: onImport,
      ),
    );
  }
}

/// Backup actions available from the full settings drawer.
extension _HomeBackups on _HomeScreenState {
  /// Export only after an explicit request from the full settings drawer.
  Future<void> _exportAppData(BuildContext context, AppStrings strings) async {
    final messenger = ScaffoldMessenger.of(context);
    final settingsVm = context.read<SettingsViewModel>();
    try {
      final success = await settingsVm.exportAppData((fileName, bytes) async {
        // file_picker 13.x 的 saveFile 返回 `Uri?`（取消为 null）；导出回调仍按
        // 本地路径字符串约定判定成功。
        final saved = await FilePicker.saveFile(
          dialogTitle: strings.exportAppData,
          fileName: fileName,
          bytes: Uint8List.fromList(bytes),
        );
        return saved == null ? null : pickedFileUriToPath(saved);
      });
      if (!context.mounted) return;
      if (success) {
        messenger.showSnackBar(SnackBar(content: Text(strings.exportComplete)));
      }
    } catch (e) {
      if (!context.mounted) return;
      messenger.showSnackBar(SnackBar(content: Text(strings.exportFailed(e))));
    }
  }

  /// Confirm destructive imports and return to the refreshed server list.
  Future<void> _importAppData(BuildContext context, AppStrings strings) async {
    final messenger = ScaffoldMessenger.of(context);
    final confirmed = await AppConfirmDialog.show(
      context,
      title: strings.importAppData,
      content: strings.importAppDataWarning,
      cancelLabel: strings.cancel,
      confirmLabel: strings.importAction,
      isDestructive: false,
    );
    if (!confirmed || !context.mounted) return;
    final settingsVm = context.read<SettingsViewModel>();
    try {
      final success = await settingsVm.importAppData(() async {
        final file = await FilePicker.pickFile(
          type: FileType.custom,
          allowedExtensions: const ['json'],
        );
        return file?.readAsBytes();
      });
      if (!context.mounted) return;
      if (success) {
        messenger.showSnackBar(SnackBar(content: Text(strings.importComplete)));
        _switchPage(_HomeScreenState._serverPage);
      }
    } catch (e) {
      if (!context.mounted) return;
      messenger.showSnackBar(SnackBar(content: Text(strings.importFailed(e))));
    }
  }
}
