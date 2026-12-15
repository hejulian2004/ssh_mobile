import 'package:material_ui/material_ui.dart';
import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform, kIsWeb;
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:uuid/uuid.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

import 'package:app_ui/app_ui.dart';
import 'package:connection_core/connection_core.dart';

import '../application/connection_ports.dart';
import '../application/connection_view_model.dart';
import 'connection_strings.dart';
import 'connection_credential_protection.dart';
import '../application/connection_credential_editor.dart';
import '../widgets/connection_layout.dart';
import '../widgets/connection_surface.dart';
import '../widgets/connection_ui_tokens.dart';

part 'add_edit_form_fields.dart';
part 'add_edit_advanced_fields.dart';
part 'add_edit_actions.dart';
part 'add_edit_credentials.dart';

final class _EditPageMetrics {
  const _EditPageMetrics({
    required this.isDesktop,
    required this.layoutScale,
    required this.outerPadding,
    required this.isSaving,
  });

  final bool isDesktop;
  final double layoutScale;
  final double outerPadding;
  final bool isSaving;

  EdgeInsets get cardPadding => EdgeInsets.all(20 * layoutScale);

  double get sectionGap => 14 * layoutScale;
}

class AddEditScreen extends StatefulWidget {
  final String? editId;

  const AddEditScreen({super.key, this.editId});

  @override
  State<AddEditScreen> createState() => _AddEditScreenState();
}

class _AddEditScreenState extends State<AddEditScreen>
    with WidgetsBindingObserver {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _hostController = TextEditingController();
  final _portController = TextEditingController(
    text: ConnectionUiTokens.defaultPortText,
  );
  final _usernameController = TextEditingController();
  final _passwordController = TextEditingController();
  final _privateKeyController = TextEditingController();
  final _jumpHostController = TextEditingController();
  final _jumpPortController = TextEditingController(
    text: ConnectionUiTokens.defaultPortText,
  );
  final _jumpUsernameController = TextEditingController();
  final _tmuxAutoDeleteController = TextEditingController(
    text: ConnectionUiTokens.defaultTmuxDeleteMinutesText,
  );
  final _outboundInterfaceController = TextEditingController();

  AuthMethod _authMethod = AuthMethod.password;
  TerminalLaunchMode _launchMode = TerminalLaunchMode.ssh;
  ServerPlatform _serverPlatform = ServerPlatform.linux;
  SshOutboundNetworkMode _outboundNetworkMode =
      SshOutboundNetworkMode.followGlobal;
  List<ConnectionOutboundInterface> _availableInterfaces = const [];
  bool _keepAlive = true;
  bool _obscurePassword = true;
  bool _isLoadingSecrets = false;
  bool _showValidation = false;
  bool _jumpHostExpanded = false;
  bool _advancedOptionsExpanded = false;
  ConnectionCredentialEditor? _credentialEditor;
  CredentialPair? _appliedCredentials;

  bool get isEditing => widget.editId != null;

  /// 让 library part 中的表单扩展安全地更新 State，避免直接暴露
  /// Flutter State 的 protected setState 成员。
  void _updateState(VoidCallback callback) => setState(callback);

  int _secondsToDisplayMinutes(int seconds) {
    return ((seconds + 59) ~/ 60).clamp(
      ConnectionUiTokens.minTmuxDeleteMinutes,
      ConnectionUiTokens.maxTmuxDeleteMinutes,
    );
  }

  int _tmuxAutoDeleteSecondsFromInput() {
    final minutes = int.tryParse(_tmuxAutoDeleteController.text.trim()) ?? 10;
    return minutes.clamp(
          ConnectionUiTokens.minTmuxDeleteMinutes,
          ConnectionUiTokens.maxTmuxDeleteMinutes,
        ) *
        60;
  }

  ConnectionStrings _strings(BuildContext context) {
    return context.watch<ConnectionStrings?>() ?? ConnectionStrings();
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (isEditing) _loadExistingConfig();
    _loadOutboundInterfaces();
  }

  /// Populate physical interface choices without changing the saved selection.
  Future<void> _loadOutboundInterfaces() async {
    final port = context.read<ConnectionOutboundNetworkPort?>();
    if (port == null) return;
    try {
      final list = await port.listPhysicalInterfaces();
      if (mounted) _updateState(() => _availableInterfaces = list);
    } catch (_) {
      // 网卡探测失败不影响正常编辑。
    }
  }

  void _loadExistingConfig() {
    final connectionViewModel = context.read<ConnectionViewModel>();
    final config = connectionViewModel.getConnection(widget.editId!);
    if (config == null) return;

    _nameController.text = config.name;
    _hostController.text = config.host;
    _portController.text = config.port.toString();
    _usernameController.text = config.username;
    _authMethod = config.authMethod;
    _launchMode = config.launchMode;
    _serverPlatform = config.serverPlatform;
    if (_serverPlatform == ServerPlatform.windows &&
        _launchMode == TerminalLaunchMode.tmux) {
      _launchMode = TerminalLaunchMode.ssh;
    }
    _keepAlive = config.keepAlive;
    _tmuxAutoDeleteController.text = _secondsToDisplayMinutes(
      config.tmuxAutoDeleteSeconds,
    ).toString();
    _jumpHostController.text = config.jumpHost ?? '';
    _jumpPortController.text = config.jumpPort?.toString() ?? '22';
    _jumpUsernameController.text = config.jumpUsername ?? '';
    _outboundNetworkMode = config.outboundNetworkMode;
    _outboundInterfaceController.text = config.outboundInterfaceName ?? '';

    _jumpHostExpanded = config.jumpHost != null && config.jumpHost!.isNotEmpty;
    final minutes = _secondsToDisplayMinutes(config.tmuxAutoDeleteSeconds);
    _advancedOptionsExpanded =
        config.serverPlatform != ServerPlatform.linux ||
        config.launchMode != TerminalLaunchMode.tmux ||
        !config.keepAlive ||
        minutes != 10 ||
        config.outboundNetworkMode != SshOutboundNetworkMode.followGlobal;

    _loadSecrets(config.id);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _credentialEditor?.removeListener(_credentialStateChanged);
    _credentialEditor?.dispose();
    _appliedCredentials = null;
    _nameController.dispose();
    _hostController.dispose();
    _portController.dispose();
    _usernameController.dispose();
    _passwordController.dispose();
    _privateKeyController.dispose();
    _jumpHostController.dispose();
    _jumpPortController.dispose();
    _jumpUsernameController.dispose();
    _tmuxAutoDeleteController.dispose();
    _outboundInterfaceController.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if ((_credentialEditor?.isProtected == true ||
            _credentialEditor?.isBusy == true) &&
        (state == AppLifecycleState.paused ||
            state == AppLifecycleState.hidden ||
            state == AppLifecycleState.detached)) {
      _credentialEditor?.lock();
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = _strings(context);
    final isSaving = context.select<ConnectionViewModel, bool>(
      (vm) => vm.isSaving,
    );
    final metrics = _editPageMetrics(context, isSaving: isSaving);

    return AppScrollScaffold(
      appBar: AppPageAppBar(
        title: Text(isEditing ? strings.editConnection : strings.addConnection),
      ),
      bottomNavigationBar: Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: _stickyActionBar(strings, metrics),
      ),
      bodyBuilder: (_, top) => AppDesktopSubmit(
        onSubmit: _save,
        child: Form(
          key: _formKey,
          autovalidateMode: _showValidation
              ? AutovalidateMode.always
              : AutovalidateMode.disabled,
          child: AppSkeletonizer(
            enabled: _isLoadingSecrets,
            semanticsLabel: isEditing
                ? strings.editConnection
                : strings.addConnection,
            child: Align(
              alignment: Alignment.topCenter,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 800),
                child: _editFormList(strings, metrics, top),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
