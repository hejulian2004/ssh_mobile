// Presents the populated About SSH Mobile dialog with version, environment,
// copyright, repository link, and clipboard copy helpers.
library;

import 'package:app_ui/app_ui.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:material_ui/material_ui.dart';

import 'package:ssh_mobile/services/app_settings.dart';

/// Product name shown in the About dialog header and copied summary.
const String _appName = 'SSH Mobile';

/// Semantic version synced with `pubspec.yaml` and overridable at build time.
const String _appVersion = String.fromEnvironment(
  'APP_VERSION',
  defaultValue: '1.0.0',
);

/// Build number synced with `pubspec.yaml` and overridable at build time.
const String _appBuildNumber = String.fromEnvironment(
  'APP_BUILD_NUMBER',
  defaultValue: '1',
);

/// Canonical repository URL copied from the About dialog.
const String aboutClientRepositoryUrl =
    'https://github.com/hejulian2004/ssh_mobile';

/// Copyright and license notice matching `AppInfo.xcconfig` and `Runner.rc`.
const String aboutClientLegalese =
    'Copyright © 2026 Julian He and SSH Mobile contributors. '
    'Licensed under the Apache License, Version 2.0.';

/// Resolves a user-readable runtime platform label without platform channels.
String _platformLabel() {
  if (kIsWeb) return 'Web';
  return switch (defaultTargetPlatform) {
    TargetPlatform.macOS => 'macOS',
    TargetPlatform.windows => 'Windows',
    TargetPlatform.linux => 'Linux',
    TargetPlatform.android => 'Android',
    TargetPlatform.iOS => 'iOS',
    TargetPlatform.fuchsia => 'Fuchsia',
  };
}

/// Formats the active platform and shell mode for display and clipboard copy.
String _environmentLabel(AppStrings strings, {required bool lightweightMode}) {
  final mode = lightweightMode
      ? strings.aboutClientModeLightweight
      : strings.aboutClientModeFull;
  return '${_platformLabel()} · $mode';
}

/// Builds the plain-text version and environment summary copied to clipboard.
String buildAboutClientInfo(
  AppStrings strings, {
  required bool lightweightMode,
}) {
  final version = strings.aboutClientVersion(_appVersion, _appBuildNumber);
  final environment = _environmentLabel(
    strings,
    lightweightMode: lightweightMode,
  );
  return [
    _appName,
    version,
    '${strings.aboutClientEnvironment}: $environment',
    '${strings.aboutClientRepository}: $aboutClientRepositoryUrl',
  ].join('\n');
}

/// Writes [text] to the clipboard and shows a floating confirmation when a
/// [ScaffoldMessenger] is available above [context].
Future<void> _copyToClipboard(
  BuildContext context,
  AppStrings strings,
  String text,
) async {
  await Clipboard.setData(ClipboardData(text: text));
  if (!context.mounted) return;
  ScaffoldMessenger.maybeOf(context)?.showSnackBar(
    SnackBar(
      behavior: SnackBarBehavior.floating,
      content: Text(strings.aboutClientCopied),
    ),
  );
}

/// Builds the rounded vector application icon used inside the About dialog.
Widget _buildAppIcon() {
  return ClipRRect(
    borderRadius: BorderRadius.circular(12),
    child: SvgPicture.asset(
      'assets/app_icon.svg',
      width: 48,
      height: 48,
      fit: BoxFit.contain,
      excludeFromSemantics: true,
    ),
  );
}

/// Opens the standard [AboutDialog] populated with SSH Mobile metadata,
/// environment status, Apache-2.0 notice, and copyable repository info.
Future<void> showAboutClientDialog(
  BuildContext context, {
  required AppStrings strings,
  required bool lightweightMode,
}) {
  return showDialog<void>(
    context: context,
    useRootNavigator: true,
    builder: (dialogContext) => AboutDialog(
      applicationName: _appName,
      applicationVersion: strings.aboutClientVersion(
        _appVersion,
        _appBuildNumber,
      ),
      applicationIcon: _buildAppIcon(),
      applicationLegalese: aboutClientLegalese,
      children: [
        _AboutClientDetails(
          strings: strings,
          lightweightMode: lightweightMode,
          // Keep feedback attached to the caller's ScaffoldMessenger.
          onCopy: (text) => _copyToClipboard(context, strings, text),
        ),
      ],
    ),
  );
}

/// Body details displayed beneath the standard [AboutDialog] header.
class _AboutClientDetails extends StatelessWidget {
  /// Creates the localized detail block for the About dialog.
  const _AboutClientDetails({
    required this.strings,
    required this.lightweightMode,
    required this.onCopy,
  });

  final AppStrings strings;
  final bool lightweightMode;
  final ValueChanged<String> onCopy;

  /// Renders summary copy, runtime environment, repository URL, license note,
  /// and a button to copy the version summary.
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final environment = _environmentLabel(
      strings,
      lightweightMode: lightweightMode,
    );
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 420),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          const SizedBox(height: AppSpacing.lg),
          Text(strings.aboutClientSummary, style: theme.textTheme.bodyMedium),
          const SizedBox(height: AppSpacing.md),
          Text(
            '${strings.aboutClientEnvironment}: $environment',
            style: theme.textTheme.bodySmall?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          Text(
            strings.aboutClientRepository,
            style: theme.textTheme.labelMedium?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: AppSpacing.xs),
          Container(
            padding: const EdgeInsets.only(left: 12, right: 4),
            decoration: BoxDecoration(
              color: colors.surfaceContainerHighest.withValues(alpha: 0.45),
              borderRadius: BorderRadius.circular(AppTheme.radiusSmall),
            ),
            child: Row(
              children: [
                Expanded(
                  child: SelectableText(
                    aboutClientRepositoryUrl,
                    style: theme.textTheme.bodySmall,
                  ),
                ),
                IconButton(
                  key: const ValueKey('about-copy-repository'),
                  tooltip: strings.aboutClientCopyRepository,
                  icon: const Icon(Icons.copy_rounded, size: 18),
                  onPressed: () => onCopy(aboutClientRepositoryUrl),
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          Text(
            strings.aboutClientLicenseHint,
            style: theme.textTheme.bodySmall?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          OutlinedButton.icon(
            key: const ValueKey('about-copy-info'),
            icon: const Icon(Icons.copy_all_rounded, size: 18),
            label: Text(strings.aboutClientCopyInfo),
            onPressed: () => onCopy(
              buildAboutClientInfo(strings, lightweightMode: lightweightMode),
            ),
          ),
        ],
      ),
    );
  }
}
