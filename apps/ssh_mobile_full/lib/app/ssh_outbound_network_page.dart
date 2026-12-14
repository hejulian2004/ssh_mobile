// Client support for SSH outbound network page.
import 'package:app_ui/app_ui.dart';
import 'package:connection_core/connection_core.dart';
import 'package:material_ui/material_ui.dart';

import '../services/app_settings.dart';
import 'ssh_outbound_network.dart';

/// 全局 SSH 出站网络策略设置页（支持强制直连绕过 TUN 代理或指定物理网卡）。
class SshOutboundNetworkPage extends StatefulWidget {
  const SshOutboundNetworkPage({
    super.key,
    required this.settings,
    required this.strings,
    required this.service,
  });

  final AppSettings settings;
  final AppStrings strings;
  final SshOutboundNetworkService service;

  /// Localize the navigation entry.
  static String title(AppStrings strings) =>
      strings.isEnglish ? 'SSH outbound network' : 'SSH 出站网络';

  /// Describe the active route on the settings page.
  static String summary(AppSettings settings, AppStrings strings) {
    final en = strings.isEnglish;
    return switch (settings.sshOutboundNetworkMode) {
      SshOutboundNetworkMode.directPhysical =>
        en ? 'Force direct (bypass TUN/VPN)' : '强制直连（绕过代理网卡）',
      SshOutboundNetworkMode.specificInterface =>
        settings.sshOutboundInterfaceName?.isNotEmpty == true
            ? (en
                  ? 'Interface: ${settings.sshOutboundInterfaceName}'
                  : '指定网卡：${settings.sshOutboundInterfaceName}')
            : (en ? 'Specific interface' : '指定网卡'),
      _ => en ? 'System default' : '跟随系统',
    };
  }

  /// Keep asynchronous page operations scoped to this route.
  @override
  State<SshOutboundNetworkPage> createState() => _SshOutboundNetworkPageState();
}

class _SshOutboundNetworkPageState extends State<SshOutboundNetworkPage> {
  late SshOutboundNetworkMode _mode;
  late final TextEditingController _interfaceController;
  List<OutboundNetworkInterface> _interfaces = const [];
  bool _loading = true;
  String? _status;

  /// Select page copy using the current application language.
  String _text(String en, String zh) => widget.strings.isEnglish ? en : zh;

  /// Start the initial lookup after attaching the page.
  @override
  void initState() {
    super.initState();
    _mode =
        widget.settings.sshOutboundNetworkMode ==
            SshOutboundNetworkMode.followGlobal
        ? SshOutboundNetworkMode.system
        : widget.settings.sshOutboundNetworkMode;
    _interfaceController = TextEditingController(
      text: widget.settings.sshOutboundInterfaceName ?? '',
    );
    _refreshInterfaces();
  }

  /// Release owned resources when the owner is removed.
  @override
  void dispose() {
    _interfaceController.dispose();
    super.dispose();
  }

  /// Reload available physical network interfaces.
  Future<void> _refreshInterfaces() async {
    setState(() => _loading = true);
    final list = await widget.service.listPhysicalInterfaces();
    if (!mounted) return;
    setState(() {
      _interfaces = list;
      _loading = false;
    });
  }

  /// Persist the validated route selection.
  Future<void> _save() async {
    final iface = _mode == SshOutboundNetworkMode.specificInterface
        ? _interfaceController.text.trim()
        : null;
    if (_mode == SshOutboundNetworkMode.specificInterface &&
        (iface == null || iface.isEmpty)) {
      setState(
        () => _status = _text(
          'Select or enter a physical interface name (e.g. en0).',
          '请选择或输入物理网卡名称（如 en0）。',
        ),
      );
      return;
    }
    await widget.settings.setSshOutboundNetwork(
      mode: _mode,
      interfaceName: iface,
    );
    if (!mounted) return;
    setState(() => _status = _text('Saved.', '已保存。'));
  }

  /// Render current settings and available actions.
  @override
  Widget build(BuildContext context) {
    final typography = AppTypography.of(context);
    return Scaffold(
      appBar: AppPageAppBar(
        title: Text(SshOutboundNetworkPage.title(widget.strings)),
      ),
      body: AppPageSurface(
        child: ListView(
          padding: const EdgeInsets.all(AppSpacing.lg),
          children: [
            Text(
              _text(
                'Choose how new SSH connections route outbound TCP traffic. Individual connections can override this setting.',
                '选择新建 SSH 连接的默认出站方式，单个连接可在编辑页单独覆盖。',
              ),
              style: typography.metadata,
            ),
            const SizedBox(height: AppSpacing.md),
            SegmentedButton<SshOutboundNetworkMode>(
              showSelectedIcon: false,
              segments: [
                ButtonSegment(
                  value: SshOutboundNetworkMode.system,
                  label: Text(_text('System', '跟随系统')),
                ),
                ButtonSegment(
                  value: SshOutboundNetworkMode.directPhysical,
                  label: Text(_text('Force direct', '强制直连')),
                ),
                ButtonSegment(
                  value: SshOutboundNetworkMode.specificInterface,
                  label: Text(_text('Interface', '指定网卡')),
                ),
              ],
              selected: {_mode},
              onSelectionChanged: (selected) => setState(() {
                _mode = selected.first;
                _status = null;
              }),
            ),
            const SizedBox(height: AppSpacing.sm),
            Text(
              _text(
                'Force direct uses physical Wi-Fi/Ethernet interfaces and bypasses macOS utun/VPN proxies. When using Fake-IP proxies, connect by server IP address.',
                '强制直连会跳过 macOS 的 utun/VPN 虚拟网卡，直接经物理 Wi-Fi 或有线网卡出站。若代理开启了 Fake-IP，请直接填写服务器 IP。',
              ),
              style: typography.metadata,
            ),
            if (_mode == SshOutboundNetworkMode.specificInterface) ...[
              const SizedBox(height: AppSpacing.lg),
              Row(
                children: [
                  Text(
                    _text('Available physical interfaces', '可用物理网卡'),
                    style: typography.sectionTitle,
                  ),
                  const Spacer(),
                  IconButton(
                    tooltip: _text('Refresh', '刷新'),
                    onPressed: _loading ? null : _refreshInterfaces,
                    icon: const Icon(Icons.refresh),
                  ),
                ],
              ),
              if (_loading)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: AppSpacing.sm),
                  child: AppLoadingIndicator(),
                )
              else if (_interfaces.isNotEmpty)
                Wrap(
                  spacing: AppSpacing.xs,
                  runSpacing: AppSpacing.xs,
                  children: [
                    for (final iface in _interfaces)
                      ChoiceChip(
                        label: Text(
                          iface.displayLabel(
                            isEnglish: widget.strings.isEnglish,
                          ),
                        ),
                        selected:
                            _interfaceController.text.trim() == iface.name,
                        onSelected: (_) => setState(() {
                          _interfaceController.text = iface.name;
                          _status = null;
                        }),
                      ),
                  ],
                ),
              const SizedBox(height: AppSpacing.sm),
              TextField(
                controller: _interfaceController,
                decoration: InputDecoration(
                  labelText: _text('Interface name', '网卡名称'),
                  // ui-consistency: allow raw-ui-copy: Example interface identifier preserved literally.
                  hintText: 'en0',
                ),
              ),
            ],
            const SizedBox(height: AppSpacing.lg),
            Align(
              alignment: Alignment.centerLeft,
              child: FilledButton(
                onPressed: _save,
                child: Text(_text('Save', '保存')),
              ),
            ),
            if (_status != null) ...[
              const SizedBox(height: AppSpacing.sm),
              Semantics(liveRegion: true, child: Text(_status!)),
            ],
          ],
        ),
      ),
    );
  }
}
