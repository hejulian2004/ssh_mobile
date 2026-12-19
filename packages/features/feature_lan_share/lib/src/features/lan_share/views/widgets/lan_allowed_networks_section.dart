// Editable IPv4 allowlist for the whole LAN share feature.
import 'package:app_ui/app_ui.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../domain/lan_share_ports.dart';

/// Settings card that edits the prefixes LAN share is allowed to use.
class LanAllowedNetworksSection extends StatefulWidget {
  const LanAllowedNetworksSection({super.key, required this.settings});

  /// App-owned share settings. This widget does not persist by itself.
  final LanShareSettingsPort settings;

  /// Creates the editor state that owns the text field.
  @override
  State<LanAllowedNetworksSection> createState() =>
      _LanAllowedNetworksSectionState();
}

class _LanAllowedNetworksSectionState extends State<LanAllowedNetworksSection> {
  final TextEditingController _input = TextEditingController();
  String? _error;

  /// Releases the prefix field.
  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  /// Adds one prefix when it is valid, aligned, and still under the cap.
  Future<void> _add() async {
    final parsed = LanAllowedNetwork.tryParse(_input.text);
    if (parsed == null) {
      setState(() => _error = _invalidLabel);
      return;
    }
    final saved = await widget.settings.setAllowedNetworks([
      ...widget.settings.allowedNetworks,
      parsed,
    ]);
    if (!mounted) return;
    setState(() => _error = saved ? null : _invalidLabel);
    if (saved) _input.clear();
  }

  /// Removes one saved prefix. The last remaining prefix stays in place.
  Future<void> _remove(LanAllowedNetwork network) async {
    final next = [
      for (final current in widget.settings.allowedNetworks)
        if (current != network) current,
    ];
    final saved = await widget.settings.setAllowedNetworks(next);
    if (!mounted || !saved) return;
    setState(() => _error = null);
  }

  /// Restores the three private ranges share uses before any edit.
  Future<void> _reset() async {
    final saved = await widget.settings.setAllowedNetworks(
      List<LanAllowedNetwork>.of(LanAllowedNetwork.defaults),
    );
    if (!mounted || !saved) return;
    _input.clear();
    setState(() => _error = null);
  }

  /// True when the share settings are showing English.
  bool get _english => widget.settings.isEnglish;

  /// Message shown when the typed prefix cannot be saved.
  String get _invalidLabel => _english
      ? 'Enter an IPv4 network such as 172.16.0.0/12'
      : '请输入 IPv4 网段，例如 172.16.0.0/12';

  /// Shows the saved prefixes and the controls that edit them.
  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.settings,
      builder: (context, _) {
        final networks = widget.settings.allowedNetworks;
        final full = networks.length >= LanAllowedNetwork.maximumCount;
        return AppSectionCard(
          title: _english ? 'Allowed networks' : '放行网段',
          subtitle: _english
              ? 'Only add networks you trust. Public IPv4 ranges are allowed.'
              : '可添加公网 IPv4 网段，请只添加你信任的网络。',
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final network in networks)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(network.cidr),
                  trailing: IconButton(
                    key: ValueKey('lan-allowed-delete-${network.cidr}'),
                    tooltip: _english ? 'Delete' : '删除',
                    onPressed: networks.length == LanAllowedNetwork.minimumCount
                        ? null
                        : () {
                            _remove(network);
                          },
                    icon: const Icon(Icons.delete_outline),
                  ),
                ),
              TextField(
                key: const ValueKey('lan-allowed-input'),
                controller: _input,
                enabled: !full,
                inputFormatters: [LengthLimitingTextInputFormatter(18)],
                decoration: InputDecoration(
                  hintText: '172.16.0.0/12',
                  errorText: _error,
                ),
                onSubmitted: full
                    ? null
                    : (_) {
                        _add();
                      },
              ),
              Align(
                alignment: Alignment.centerRight,
                child: Wrap(
                  spacing: 8,
                  children: [
                    TextButton(
                      key: const ValueKey('lan-allowed-reset'),
                      onPressed: () {
                        _reset();
                      },
                      child: Text(_english ? 'Reset' : '恢复默认'),
                    ),
                    FilledButton(
                      key: const ValueKey('lan-allowed-add'),
                      onPressed: full
                          ? null
                          : () {
                              _add();
                            },
                      child: Text(_english ? 'Add' : '添加'),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
