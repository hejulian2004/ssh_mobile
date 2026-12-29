// Settings view and standalone route for Flow Link styled as native macOS
// System Settings inset grouped rows with inline validation and save feedback.

import 'dart:async';

import 'package:desktop_input_sharing/desktop_input_sharing.dart' as dis;
import 'package:feature_lan_share/feature_lan_share.dart';
import 'package:material_ui/material_ui.dart';

import 'flow_link_theme.dart';
import 'flow_link_window_chrome.dart';
import 'input_app_settings.dart';
import 'input_app_strings.dart';

/// Descriptor for a grouped dropdown row.
typedef _DropdownRowSpec<T> = ({
  String label,
  T value,
  List<DropdownMenuItem<T>> items,
  ValueChanged<T?> onChanged,
});

/// Descriptor for a grouped text input row.
typedef _FieldRowSpec = ({
  String label,
  TextEditingController controller,
  String? helper,
  bool monospace,
});

/// Inline validation and save-state feedback for a grouped text input row.
typedef _FieldRowFeedback = ({
  String? error,
  bool saved,
  String saveLabel,
  String savedLabel,
});

/// Standalone route wrapper hosting [InputAppSettingsView].
final class InputAppSettingsPage extends StatelessWidget {
  /// Creates a settings route editing [settings].
  const InputAppSettingsPage({super.key, required this.settings});

  /// Settings owner mutated by user actions.
  final InputAppSettings settings;

  /// Builds the standalone scaffold wrapping [InputAppSettingsView].
  @override
  Widget build(BuildContext context) {
    final s = settings.strings;
    return Scaffold(
      appBar: AppBar(title: Text(s.lanShareSettings)),
      body: InputAppSettingsView(settings: settings),
    );
  }
}

/// Embedded grouped settings content usable inside the desktop split canvas or
/// standalone [InputAppSettingsPage].
final class InputAppSettingsView extends StatefulWidget {
  /// Creates an inset grouped settings view editing [settings].
  const InputAppSettingsView({super.key, required this.settings});

  /// Settings owner mutated by user actions.
  final InputAppSettings settings;

  /// Creates the state managing field controllers and transient save badges.
  @override
  State<InputAppSettingsView> createState() => _InputAppSettingsViewState();
}

class _InputAppSettingsViewState extends State<InputAppSettingsView> {
  late final TextEditingController _aliasController;
  late final TextEditingController _subnetsController;
  String? _subnetError;
  bool _aliasSaved = false;
  bool _subnetsSaved = false;
  Timer? _aliasSavedTimer;
  Timer? _subnetsSavedTimer;

  /// Seeds text controllers from the current alias and CIDR allowlist.
  @override
  void initState() {
    super.initState();
    _aliasController = TextEditingController(
      text: widget.settings.lanDeviceAlias,
    );
    _subnetsController = TextEditingController(
      text: widget.settings.allowedNetworks.map((n) => n.cidr).join(', '),
    );
  }

  /// Cancels transient feedback timers and releases field controllers.
  @override
  void dispose() {
    _aliasSavedTimer?.cancel();
    _subnetsSavedTimer?.cancel();
    _aliasController.dispose();
    _subnetsController.dispose();
    super.dispose();
  }

  /// Validates and persists the edited device alias.
  Future<void> _saveAlias() async {
    await widget.settings.setLanDeviceAlias(_aliasController.text);
    if (!mounted) return;
    _aliasSavedTimer?.cancel();
    setState(() => _aliasSaved = true);
    _aliasSavedTimer = Timer(const Duration(seconds: 2), () {
      if (mounted) setState(() => _aliasSaved = false);
    });
  }

  /// Parses, validates, and saves the comma-separated IPv4 CIDR allowlist.
  Future<void> _saveSubnets(InputAppStrings s) async {
    final tokens = _subnetsController.text
        .split(',')
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList(growable: false);
    final parsed = <LanAllowedNetwork>[];
    for (final token in tokens) {
      final network = LanAllowedNetwork.tryParse(token);
      if (network == null) {
        setState(() {
          _subnetError = s.invalidSubnets;
          _subnetsSaved = false;
        });
        return;
      }
      parsed.add(network);
    }
    final saved = await widget.settings.setAllowedNetworks(parsed);
    if (!mounted) return;
    setState(() {
      _subnetError = saved ? null : s.invalidSubnets;
      _subnetsSaved = saved;
    });
    if (saved) {
      _subnetsSavedTimer?.cancel();
      _subnetsSavedTimer = Timer(const Duration(seconds: 2), () {
        if (mounted) setState(() => _subnetsSaved = false);
      });
    }
  }

  /// Builds the grouped identity, connection, and preference sections.
  @override
  Widget build(BuildContext context) {
    final settings = widget.settings;
    return ListenableBuilder(
      listenable: settings,
      builder: (context, _) {
        final s = settings.strings;
        return Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(24, 16, 24, 32),
              children: [
                MacGroupedSection(
                  title: s.identitySettingsSection,
                  children: [
                    _textFieldRow(
                      context,
                      (
                        label: s.lanDeviceAlias,
                        controller: _aliasController,
                        helper: null,
                        monospace: false,
                      ),
                      (
                        error: null,
                        saved: _aliasSaved,
                        saveLabel: s.applyLabel,
                        savedLabel: s.savedLabel,
                      ),
                      onSubmit: () => unawaited(_saveAlias()),
                    ),
                  ],
                ),
                const SizedBox(height: 20),
                MacGroupedSection(
                  title: s.connectionSettingsSection,
                  children: [
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 4,
                      ),
                      child: SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        dense: true,
                        title: Text(
                          s.autoConnectTitle,
                          style: Theme.of(context).textTheme.labelLarge,
                        ),
                        subtitle: Text(
                          s.autoConnectSubtitle,
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                        value: settings.autoConnect,
                        onChanged: (value) =>
                            unawaited(settings.setAutoConnect(value)),
                      ),
                    ),
                    _dropdownRow<dis.InputSharingRoute>(context, (
                      label: s.routePriorityTitle,
                      value: settings.routePriority,
                      items: [
                        DropdownMenuItem(
                          value: dis.InputSharingRoute.lanFirst,
                          child: Text(s.routeLanFirst),
                        ),
                        DropdownMenuItem(
                          value: dis.InputSharingRoute.lanOnly,
                          child: Text(s.routeLanOnly),
                        ),
                        DropdownMenuItem(
                          value: dis.InputSharingRoute.bluetoothFirst,
                          child: Text(s.routeBluetoothFirst),
                        ),
                      ],
                      onChanged: (route) {
                        if (route != null) {
                          unawaited(settings.setRoutePriority(route));
                        }
                      },
                    )),
                  ],
                ),
                const SizedBox(height: 20),
                MacGroupedSection(
                  title: s.advancedSettingsSection,
                  children: [
                    _dropdownRow<LanShareLanguage>(context, (
                      label: s.languageTitle,
                      value: settings.language,
                      items: [
                        DropdownMenuItem(
                          value: LanShareLanguage.zh,
                          child: Text(s.languageNameZh),
                        ),
                        DropdownMenuItem(
                          value: LanShareLanguage.en,
                          child: Text(s.languageNameEn),
                        ),
                      ],
                      onChanged: (lang) {
                        if (lang != null) {
                          unawaited(settings.setLanguage(lang));
                        }
                      },
                    )),
                    _textFieldRow(
                      context,
                      (
                        label: s.allowedNetworksTitle,
                        controller: _subnetsController,
                        helper: s.allowedNetworksHint,
                        monospace: true,
                      ),
                      (
                        error: _subnetError,
                        saved: _subnetsSaved,
                        saveLabel: s.applyLabel,
                        savedLabel: s.savedLabel,
                      ),
                      onSubmit: () => unawaited(_saveSubnets(s)),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  /// Renders a grouped row with left label and inline dropdown selector.
  Widget _dropdownRow<T>(BuildContext context, _DropdownRowSpec<T> spec) =>
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        child: Row(
          children: [
            Expanded(
              child: Text(
                spec.label,
                style: Theme.of(context).textTheme.labelLarge,
              ),
            ),
            const SizedBox(width: 16),
            Flexible(
              child: DropdownButtonFormField<T>(
                initialValue: spec.value,
                isExpanded: true,
                style: Theme.of(context).textTheme.bodyMedium,
                decoration: const InputDecoration(
                  contentPadding: EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 7,
                  ),
                ),
                items: spec.items,
                onChanged: spec.onChanged,
              ),
            ),
          ],
        ),
      );

  /// Renders a grouped text-editing row with inline Save action and feedback.
  Widget _textFieldRow(
    BuildContext context,
    _FieldRowSpec spec,
    _FieldRowFeedback feedback, {
    required VoidCallback onSubmit,
  }) {
    final palette = FlowLinkPalette.of(context);
    return Padding(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(spec.label, style: Theme.of(context).textTheme.labelLarge),
              const Spacer(),
              if (feedback.saved)
                Text(
                  feedback.savedLabel,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    fontWeight: FontWeight.w500,
                    color: palette.positive,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: TextField(
                  controller: spec.controller,
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    fontFeatures: spec.monospace
                        ? const [FontFeature.tabularFigures()]
                        : null,
                  ),
                  decoration: InputDecoration(
                    helperText: spec.helper,
                    errorText: feedback.error,
                  ),
                  onSubmitted: (_) => onSubmit(),
                ),
              ),
              const SizedBox(width: 8),
              OutlinedButton(
                onPressed: onSubmit,
                child: Text(feedback.saveLabel),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
