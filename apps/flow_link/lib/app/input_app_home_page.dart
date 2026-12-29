// Minimalist native macOS desktop console shell for Flow Link pairing and
// managing keyboard/mouse sharing computers over LAN and Bluetooth.

import 'dart:async';
import 'dart:io';

import 'package:app_ui/app_ui.dart';
import 'package:desktop_input_sharing/desktop_input_sharing.dart' as dis;
import 'package:feature_device_collaboration/feature_device_collaboration.dart';
import 'package:feature_lan_share/feature_lan_share.dart';
import 'package:material_ui/material_ui.dart';
import 'package:network_sdk/network_sdk.dart';

import 'flow_link_devices_view.dart';
import 'flow_link_sidebar.dart';
import 'flow_link_theme.dart';
import 'flow_link_window_chrome.dart';
import 'input_app_runtime.dart';
import 'input_app_settings_page.dart';
import 'input_app_strings.dart';

/// Home console combining a quiet left status/navigation rail with inset
/// grouped device cards and embedded settings.
final class InputAppHomePage extends StatefulWidget {
  /// Creates the Flow Link home console bound to [runtime].
  const InputAppHomePage({
    super.key,
    required this.runtime,
    this.viewModel,
    this.permissionProbe,
  });

  /// Owning app runtime.
  final InputAppRuntime runtime;

  /// Optional test-injected [LanShareViewModel] skipping live mDNS/UDP init.
  final LanShareViewModel? viewModel;

  /// Optional permission lookup override for deterministic widget tests.
  final Future<FlowLinkPermissionStatus> Function()? permissionProbe;

  /// Creates the home-console state managing discovery and permission checks.
  @override
  State<InputAppHomePage> createState() => _InputAppHomePageState();
}

class _InputAppHomePageState extends State<InputAppHomePage>
    with WidgetsBindingObserver {
  LanShareViewModel? _model;
  FlowLinkSection _section = FlowLinkSection.devices;
  bool _openingCollaboration = false;
  bool _initFailed = false;
  String? _localIp;
  FlowLinkPermissionStatus _permissions = const FlowLinkPermissionStatus(
    supported: false,
    missing: [],
  );

  /// Registers lifecycle listening and attaches or probes LAN discovery.
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final injected = widget.viewModel;
    if (injected != null) {
      _model = injected;
    } else {
      unawaited(_attachViewModel());
      unawaited(_loadLocalIp());
    }
    unawaited(_refreshPermissions());
  }

  /// Unregisters the lifecycle observer when the home console unmounts.
  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// Re-checks OS input permissions whenever the window regains focus.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(_refreshPermissions());
    }
  }

  /// Queries the host OS for Input Monitoring and Accessibility status.
  Future<void> _refreshPermissions() async {
    try {
      final probe = widget.permissionProbe;
      final status = probe != null
          ? await probe()
          : !dis.DesktopInputSharingChannel.supported || !Platform.isMacOS
          ? const FlowLinkPermissionStatus(supported: false, missing: [])
          : FlowLinkPermissionStatus(
              supported: true,
              missing:
                  await dis.DesktopInputSharingChannel.missingPermissions(),
            );
      if (mounted) setState(() => _permissions = status);
    } on Object {
      // Leave permission badge quiet when the platform channel is unavailable.
    }
  }

  /// Opens macOS System Settings for the requested permission kind.
  Future<void> _requestPermission(String kind) async {
    try {
      await dis.DesktopInputSharingChannel.requestPermission(kind);
    } on Object {
      // Ignore unavailable platform channel calls.
    }
    await _refreshPermissions();
  }

  /// Reads a private non-loopback IPv4 address for the sidebar readout.
  Future<void> _loadLocalIp() async {
    try {
      final interfaces = await NetworkInterface.list(
        type: InternetAddressType.IPv4,
      );
      for (final interface in interfaces) {
        for (final address in interface.addresses) {
          if (!address.isLoopback && !address.isLinkLocal) {
            if (mounted) setState(() => _localIp = address.address);
            return;
          }
        }
      }
    } on Object {
      // Keep port-only summary when interface enumeration fails.
    }
  }

  /// Obtains the coordinator's shared [LanShareViewModel] and starts discovery.
  Future<void> _attachViewModel() async {
    try {
      final coordinator = widget.runtime.module.coordinator;
      await coordinator.activateReceiver();
      final model = await coordinator.ensureViewModel();
      await model.initialize();
      if (mounted) setState(() => _model = model);
    } on Object catch (error, stackTrace) {
      widget.runtime.loggerPort.error(
        'Flow Link LAN view model initialization failed',
        error: error,
        stackTrace: stackTrace,
      );
      if (mounted) setState(() => _initFailed = true);
    }
  }

  /// Opens [CollaborationPage] for a trusted paired computer.
  Future<void> _openCollaboration(LanPeerViewState peer) async {
    if (_openingCollaboration || !peer.isTrusted) return;
    _openingCollaboration = true;
    try {
      await Navigator.of(context).push<void>(
        MaterialPageRoute(
          builder: (_) => CollaborationPage(
            port: widget.runtime.collaboration,
            peerId: peer.deviceId,
            peerName: peer.displayAlias,
          ),
        ),
      );
      if (mounted) unawaited(_refreshPermissions());
    } finally {
      _openingCollaboration = false;
    }
  }

  /// Starts bidirectional PIN pairing through root [LanPairingNavigationHost].
  Future<void> _openPairing(LanPeerViewState peer) async {
    final model = _model;
    final discovery = peer.discovery;
    if (model == null || discovery == null) return;
    await _requestPairingWithFeedback(model, discovery);
  }

  /// Opens the manual IP:port pairing dialog and sends a V2 pairing invite.
  Future<void> _openManualAdd() async {
    final model = _model;
    if (model == null) return;
    final s = widget.runtime.settings.strings;
    final raw = await LanManualAddDialog.show(
      context,
      copy: LanManualAddCopy(
        title: s.manualAdd,
        description: s.emptyDevicesHint,
        hint: '192.168.1.10:${LanTransferService.defaultHttpPort}',
      ),
      actions: LanManualAddActions(
        cancelLabel: s.cancel,
        confirmLabel: s.pairDevice,
      ),
    );
    if (raw == null || raw.trim().isEmpty || !mounted) return;
    final trimmed = raw.trim();
    final parsed = Uri.tryParse(
      trimmed.contains('://') ? trimmed : 'https://$trimmed',
    );
    final host = parsed?.host ?? '';
    final port = parsed?.hasPort == true
        ? parsed!.port
        : LanTransferService.defaultHttpPort;
    if (host.isEmpty || port < 1 || port > 65535) {
      ScaffoldMessenger.maybeOf(
        context,
      )?.showSnackBar(SnackBar(content: Text(s.lanShareInvalidAddress)));
      return;
    }
    final peer = LanDiscoveredPeer(
      deviceId: 'manual_${host}_$port',
      alias: host,
      ip: host,
      controlPort: port,
      deviceType: LanDeviceType.desktop,
      os: 'Unknown OS',
      lastSeen: DateTime.now(),
    );
    await _requestPairingWithFeedback(model, peer);
  }

  /// Sends a pairing invite and displays bounded failure feedback on error.
  Future<void> _requestPairingWithFeedback(
    LanShareViewModel model,
    LanDiscoveredPeer peer,
  ) async {
    final result = await model.requestPairing(peer);
    if (!mounted || result is NetworkSuccess<void>) return;
    final failure = result as NetworkFailure<void>;
    if (failure.error.code == NetworkErrorCode.cancelled) return;
    final message = failure.error.message.trim();
    final s = widget.runtime.settings.strings;
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      SnackBar(content: Text(message.isEmpty ? s.lanShareFailed : message)),
    );
  }

  /// Prompts before unpairing and revoking a trusted computer.
  Future<void> _confirmUnpair(LanPeerViewState peer, InputAppStrings s) async {
    final confirmed = await AppConfirmDialog.show(
      context,
      title: s.lanShareForgetConfirm,
      content: s.lanShareForgetConfirmMessage,
      cancelLabel: s.cancel,
      confirmLabel: s.lanShareForgetConfirm,
    );
    if (!confirmed) return;
    await widget.runtime.collaboration.revoke(peer.deviceId);
    await _model?.forgetDevice(peer.deviceId);
  }

  /// Returns whether the current Linux session appears to be pure Wayland.
  bool get _isUnsupportedWayland =>
      Platform.isLinux &&
      Platform.environment['XDG_SESSION_TYPE']?.toLowerCase() == 'wayland';

  /// Formats the local listening endpoint displayed in the sidebar card.
  String _localEndpoint(InputAppStrings s) {
    final service = widget.viewModel == null
        ? widget.runtime.module.coordinator.transferService
        : null;
    final port = service != null && service.isListening
        ? service.activePort
        : LanTransferService.defaultHttpPort;
    final ip = _localIp;
    return ip == null ? '${s.listeningLabel} · $port' : '$ip · $port';
  }

  /// Builds the responsive desktop split view or compact single-pane layout.
  @override
  Widget build(BuildContext context) {
    final settings = widget.runtime.settings;
    return ListenableBuilder(
      listenable: Listenable.merge([
        settings,
        widget.runtime.collaboration,
        ?_model,
      ]),
      builder: (context, _) {
        final s = settings.strings;
        final palette = FlowLinkPalette.of(context);
        final model = _model;
        final peers = model?.peerStates ?? const <LanPeerViewState>[];
        final paired = peers.where((p) => p.isTrusted).toList(growable: false);
        final nearby = peers.where((p) => !p.isTrusted).toList(growable: false);

        return LayoutBuilder(
          builder: (context, constraints) {
            final compact = constraints.maxWidth < 680;
            return Scaffold(
              backgroundColor: palette.windowBackground,
              body: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (!compact)
                    FlowLinkSidebar(
                      strings: s,
                      state: (
                        deviceAlias: settings.lanDeviceAlias,
                        localEndpoint: _localEndpoint(s),
                        section: _section,
                        pairedCount: paired.length,
                        permissions: _permissions,
                      ),
                      callbacks: (
                        onSelectSection: (next) =>
                            setState(() => _section = next),
                        onRequestPermission: (kind) =>
                            unawaited(_requestPermission(kind)),
                      ),
                    ),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _buildHeader(palette, s, model, compact),
                        Expanded(
                          child: _section == FlowLinkSection.settings
                              ? InputAppSettingsView(settings: settings)
                              : FlowLinkDevicesView(
                                  strings: s,
                                  state: (
                                    loading: model == null,
                                    initFailed: _initFailed,
                                    unsupportedWayland: _isUnsupportedWayland,
                                    permissions: _permissions,
                                    paired: paired,
                                    nearby: nearby,
                                    phaseFor:
                                        widget.runtime.collaboration.phaseFor,
                                    reconnectingFor: widget
                                        .runtime
                                        .collaboration
                                        .reconnectingFor,
                                  ),
                                  actions: (
                                    onRequestPermission: (kind) =>
                                        unawaited(_requestPermission(kind)),
                                    onOpenCollaboration: (peer) =>
                                        unawaited(_openCollaboration(peer)),
                                    onPair: (peer) =>
                                        unawaited(_openPairing(peer)),
                                    onUnpair: (peer) =>
                                        unawaited(_confirmUnpair(peer, s)),
                                    onManualAdd: () =>
                                        unawaited(_openManualAdd()),
                                    onScan: () {
                                      if (model != null) {
                                        unawaited(model.startScanning());
                                      }
                                    },
                                  ),
                                ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  /// Renders the flat hairline-bordered desktop title/toolbar header.
  Widget _buildHeader(
    FlowLinkPalette palette,
    InputAppStrings s,
    LanShareViewModel? model,
    bool compact,
  ) => Container(
    height: 52,
    padding: EdgeInsets.only(
      left: compact && Platform.isMacOS ? 78 : 24,
      right: 16,
    ),
    decoration: BoxDecoration(
      color: palette.windowBackground,
      border: Border(bottom: BorderSide(color: palette.hairline)),
    ),
    child: Row(
      children: [
        Text(
          _section == FlowLinkSection.settings
              ? s.lanShareSettings
              : s.devicesNavLabel,
          style: const TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w600,
            letterSpacing: -0.2,
          ),
        ),
        const Spacer(),
        if (_section == FlowLinkSection.devices) ...[
          MacToolbarIconButton(
            icon: Icons.add_link,
            tooltip: s.manualAdd,
            onPressed: model == null ? null : _openManualAdd,
          ),
          const SizedBox(width: 2),
          MacToolbarIconButton(
            icon: Icons.refresh_rounded,
            tooltip: s.refreshDiscovery,
            onPressed: model == null
                ? null
                : () => unawaited(model.startScanning()),
          ),
        ],
        if (compact) ...[
          const SizedBox(width: 2),
          MacToolbarIconButton(
            icon: _section == FlowLinkSection.settings
                ? Icons.devices_rounded
                : Icons.tune_rounded,
            tooltip: _section == FlowLinkSection.settings
                ? s.devicesNavLabel
                : s.lanShareSettings,
            onPressed: () => setState(
              () => _section = _section == FlowLinkSection.settings
                  ? FlowLinkSection.devices
                  : FlowLinkSection.settings,
            ),
          ),
        ],
      ],
    ),
  );
}
