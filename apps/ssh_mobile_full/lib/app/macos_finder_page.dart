// Client support for macOS finder page.
import 'package:app_ui/app_ui.dart';
import 'package:connection_core/connection_core.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../services/app_settings.dart';
import 'macos_finder_service.dart';

/// macOS「在访达中显示服务器」确认与管理页面。
class MacosFinderPage extends StatefulWidget {
  const MacosFinderPage({
    super.key,
    required this.config,
    required this.strings,
    required this.credentialRepository,
  });

  final ConnectionConfig config;
  final AppStrings strings;
  final CredentialRepository credentialRepository;
  static const service = MacosFinderService();

  /// Localize the server action for Finder integration.
  static String menuTitle(AppStrings strings) =>
      strings.isEnglish ? 'Show in Finder…' : '在访达中显示…';

  /// Keep asynchronous page operations scoped to this route.
  @override
  State<MacosFinderPage> createState() => _MacosFinderPageState();
}

class _MacosFinderPageState extends State<MacosFinderPage> {
  final _formKey = GlobalKey<FormState>();
  final _rootController = TextEditingController(text: '/');

  MacosFinderLocation? _location;
  bool _loading = true;
  bool _busy = false;
  String? _status;

  /// Select page copy using the current application language.
  String _text(String en, String zh) => widget.strings.isEnglish ? en : zh;

  /// Start the initial lookup after attaching the page.
  @override
  void initState() {
    super.initState();
    _loadCurrent();
  }

  /// Release owned resources when the owner is removed.
  @override
  void dispose() {
    _rootController.dispose();
    super.dispose();
  }

  /// Resolve the registration for this server before offering actions.
  Future<void> _loadCurrent() async {
    try {
      final location = await MacosFinderPage.service.locationForServer(
        widget.config.id,
      );
      if (!mounted) return;
      setState(() {
        _location = location;
        _loading = false;
      });
    } on PlatformException {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _status = _text('Finder integration is unavailable.', '访达入口当前不可用。');
      });
    } on MissingPluginException {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _status = _text('Finder integration is unavailable.', '访达入口当前不可用。');
      });
    }
  }

  /// Serialize page actions and present failures in the current route.
  Future<void> _run(Future<void> Function() action, String failure) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _status = null;
    });
    try {
      await action();
    } on PlatformException {
      if (mounted) setState(() => _status = failure);
    } on MissingPluginException {
      if (mounted) setState(() => _status = failure);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Request a read-only registration for the approved server.
  Future<void> _enable() async {
    if (_formKey.currentState?.validate() != true) return;
    await _run(() async {
      final config = widget.config;
      final password = config.authMethod == AuthMethod.password
          ? await widget.credentialRepository.getPassword(config.id)
          : null;
      final privateKey = config.authMethod == AuthMethod.privateKey
          ? await widget.credentialRepository.getPrivateKey(config.id)
          : null;
      final hasSecret =
          (password != null && password.isNotEmpty) ||
          (privateKey != null && privateKey.isNotEmpty);
      if (!hasSecret) {
        if (mounted) {
          setState(
            () => _status = _text(
              'Missing saved credentials for this server.',
              '未找到该服务器的已保存凭据。',
            ),
          );
        }
        return;
      }
      final created = await MacosFinderPage.service.enable(
        MacosFinderEnableRequest(
          config: config,
          rootPath: _rootController.text,
          password: password,
          privateKey: privateKey,
        ),
      );
      if (mounted) {
        setState(() {
          _location = created;
          _status = _text('Added to Finder (read-only).', '已添加到访达（只读）。');
        });
      }
    }, _text('Could not add this server to Finder.', '无法将该服务器添加到访达。'));
  }

  /// Reveal the active server location.
  Future<void> _openInFinder() => _run(
    () => MacosFinderPage.service.openInFinder(widget.config.id),
    _text('Could not open Finder for this server.', '无法在访达中打开该位置。'),
  );

  /// Request a fresh directory listing from Finder.
  Future<void> _refresh() => _run(() async {
    await MacosFinderPage.service.refresh(widget.config.id);
    if (mounted) {
      setState(
        () => _status = _text('Directory refresh requested.', '已请求刷新目录。'),
      );
    }
  }, _text('Could not refresh the Finder directory.', '无法刷新访达目录。'));

  /// Revoke the active server registration.
  Future<void> _remove() => _run(() async {
    await MacosFinderPage.service.remove(widget.config.id);
    if (mounted) {
      setState(() {
        _location = null;
        _status = _text('Removed from Finder.', '已从访达移除。');
      });
    }
  }, _text('Could not remove this server from Finder.', '无法从访达移除该位置。'));

  /// Explain why this connection cannot be exposed to Finder.
  String _ineligibilityText(MacosFinderIneligibility reason) {
    return switch (reason) {
      MacosFinderIneligibility.jumpHost => _text(
        'Jump hosts are not supported in Finder yet.',
        '访达入口暂不支持跳板机连接。',
      ),
      MacosFinderIneligibility.unsupportedAuth => _text(
        'Only password or Ed25519 private key connections are supported.',
        '首版仅支持密码或 Ed25519 私钥认证。',
      ),
      MacosFinderIneligibility.missingHostKey => _text(
        'Connect once to trust the server host key before adding to Finder.',
        '请先连接并信任该服务器的主机密钥，再添加到访达。',
      ),
    };
  }

  /// Render current settings and available actions.
  @override
  Widget build(BuildContext context) {
    final location = _location;
    final ineligibility = MacosFinderService.checkEligibility(widget.config);
    return Scaffold(
      appBar: AppPageAppBar(title: Text(_text('Show in Finder', '在访达中显示'))),
      body: AppPageSurface(
        child: _loading
            ? const Center(child: AppLoadingIndicator())
            : ListView(
                padding: const EdgeInsets.all(AppSpacing.lg),
                children: [
                  Text(
                    widget.config.name.isEmpty
                        ? widget.config.host
                        : widget.config.name,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: AppSpacing.xs),
                  Text(
                    '${widget.config.username}@${widget.config.host}:${widget.config.port}',
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  Text(
                    _text(
                      'Permission: Read-only (browse, open, and copy out).',
                      '权限：只读（支持浏览、打开和拖出复制）。',
                    ),
                  ),
                  const SizedBox(height: AppSpacing.lg),
                  if (location != null) ..._activeSection(location),
                  if (location == null) ..._setupSection(ineligibility),
                  if (_busy) ...[
                    const SizedBox(height: AppSpacing.lg),
                    const LinearProgressIndicator(),
                  ],
                  if (_status != null) ...[
                    const SizedBox(height: AppSpacing.sm),
                    Semantics(liveRegion: true, child: Text(_status!)),
                  ],
                ],
              ),
      ),
    );
  }

  /// Show actions for an existing registration.
  List<Widget> _activeSection(MacosFinderLocation location) {
    return [
      Text(
        _text(
          'Remote directory: ${location.rootPath}',
          '远程目录：${location.rootPath}',
        ),
      ),
      const SizedBox(height: AppSpacing.md),
      Wrap(
        spacing: AppSpacing.sm,
        runSpacing: AppSpacing.sm,
        children: [
          FilledButton.icon(
            onPressed: _busy ? null : _openInFinder,
            icon: const Icon(Icons.folder_open_outlined),
            label: Text(_text('Open in Finder', '打开访达')),
          ),
          OutlinedButton.icon(
            onPressed: _busy ? null : _refresh,
            icon: const Icon(Icons.refresh),
            label: Text(_text('Refresh directory', '刷新目录')),
          ),
          OutlinedButton.icon(
            onPressed: _busy ? null : _remove,
            icon: const Icon(Icons.delete_outline),
            label: Text(_text('Remove from Finder', '从访达移除')),
          ),
        ],
      ),
    ];
  }

  /// Show eligibility and consent before registration.
  List<Widget> _setupSection(MacosFinderIneligibility? ineligibility) {
    if (ineligibility != null) {
      return [Text(_ineligibilityText(ineligibility))];
    }
    return [
      Form(
        key: _formKey,
        child: TextFormField(
          controller: _rootController,
          decoration: InputDecoration(
            labelText: _text('Remote root directory', '远程根目录'),
            hintText: '/',
          ),
          validator: (value) {
            if (!MacosFinderService.isValidRootPath(value ?? '')) {
              return _text(
                'Enter an absolute path without "..".',
                '请输入不包含“..”的绝对路径。',
              );
            }
            return null;
          },
        ),
      ),
      const SizedBox(height: AppSpacing.md),
      Align(
        alignment: Alignment.centerLeft,
        child: FilledButton.icon(
          onPressed: _busy ? null : _enable,
          icon: const Icon(Icons.folder_shared_outlined),
          label: Text(_text('Show in Finder', '在访达中显示')),
        ),
      ),
    ];
  }
}
