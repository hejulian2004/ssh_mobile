part of '../home_screen.dart';

class _SettingsPanel extends StatelessWidget {
  final VoidCallback onExport;
  final VoidCallback onImport;

  const _SettingsPanel({required this.onExport, required this.onImport});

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

    // 界面体系开关：旧抽屉继续用 Divider 分隔分组（逐像素不变）；
    // 新体系让每个分组各占一张内容面，分隔交给留白，并让条目高亮与容器同心
    // （AGENTS §9 同心圆角、§15 少线）。
    final redesigned = appUiStyleOf(context) == AppUiStyle.redesigned;
    final sections = <Widget>[
      _AppearanceSettingsSection(
        appSnapshot: appSnapshot,
        strings: strings,
        settings: settings,
      ),
      _SecuritySettingsSection(
        secretSnapshot: secretSnapshot,
        strings: strings,
        settings: settings,
      ),
      _FeatureSettingsSection(strings: strings),
      if (!kIsWeb &&
          (defaultTargetPlatform == TargetPlatform.iOS ||
              defaultTargetPlatform == TargetPlatform.macOS))
        ListTile(
          leading: const Icon(Icons.folder_outlined),
          title: Text(AppleDocumentsPage.title(strings)),
          onTap: () => Navigator.of(context).push<void>(
            MaterialPageRoute<void>(
              builder: (_) => AppleDocumentsPage(strings: strings),
            ),
          ),
        ),
      if (SshOutboundNetworkService.isDesktopSupported)
        ListTile(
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
      _BackupSettingsSection(
        strings: strings,
        onExport: onExport,
        onImport: onImport,
      ),
      _DeveloperSettingsSection(strings: strings, settings: settings),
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
        style: const TextStyle(fontSize: 14),
        child: ListView(
          padding: EdgeInsets.fromLTRB(18, 14, 18, 20 + bottomInset),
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

  const _SettingsAppSnapshot({
    required this.language,
    required this.isDarkMode,
    required this.oledDark,
    required this.colorPalette,
    required this.visualStyle,
    required this.uiStyle,
    required this.developerMode,
    required this.developerPanelFloating,
  });

  factory _SettingsAppSnapshot.from(SettingsViewModel settings) {
    return _SettingsAppSnapshot(
      language: settings.language,
      isDarkMode: settings.isDarkMode,
      oledDark: settings.oledDark,
      colorPalette: settings.colorPalette,
      visualStyle: settings.visualStyle,
      uiStyle: settings.uiStyle,
      developerMode: settings.developerMode,
      developerPanelFloating: settings.developerPanelFloating,
    );
  }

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
        other.developerPanelFloating == developerPanelFloating;
  }

  @override
  // Keep the value-object hash compact: selectors compare snapshots by value,
  // while all fields remain part of the stable hash contract.
  // dart format off
  int get hashCode => Object.hash(language, isDarkMode, oledDark, colorPalette, visualStyle, uiStyle, developerMode, developerPanelFloating);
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
  final VoidCallback onExport;
  final VoidCallback onImport;

  const _SettingsPage({required this.onExport, required this.onImport});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final strings = AppStrings(context.read<AppSettings>().language);
    final hasGlassBar =
        appSurfaceStyleOf(context)?.appBarBackground(context) != null;
    return Scaffold(
      backgroundColor: hasGlassBar ? Colors.transparent : null,
      appBar: AppPageAppBar(
        title: Text(strings.settings),
        leading: IconButton(
          tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
          icon: const Icon(Icons.close_rounded),
          onPressed: () => Navigator.of(context).maybePop(),
        ),
        backgroundColor: hasGlassBar
            ? Colors.transparent
            : colorScheme.surface.withValues(alpha: 0.92),
      ),
      body: hasGlassBar
          ? _SettingsPanel(onExport: onExport, onImport: onImport)
          : AppPageSurface(
              child: _SettingsPanel(onExport: onExport, onImport: onImport),
            ),
    );
  }
}
