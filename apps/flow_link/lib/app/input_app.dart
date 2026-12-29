// Root Material shell and lifecycle owner for Flow Link.

import 'dart:async';
import 'dart:ui' show AppExitResponse;

import 'package:app_ui/app_ui.dart';
import 'package:desktop_input_sharing/desktop_input_sharing.dart' as dis;
import 'package:feature_device_collaboration/feature_device_collaboration.dart';
import 'package:feature_lan_share/feature_lan_share.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import 'flow_link_theme.dart';
import 'input_app_collaboration_adapter.dart';
import 'input_app_home_page.dart';
import 'input_app_runtime.dart';

/// Root widget hosting Flow Link's minimal desktop console and pairing host.
final class InputSharingApp extends StatefulWidget {
  /// Creates the Flow Link root shell bound to [runtime].
  const InputSharingApp({super.key, required this.runtime});

  /// App Scope runtime owned for the process lifetime.
  final InputAppRuntime runtime;

  /// Creates the root shell state coordinating locales and shutdown.
  @override
  State<InputSharingApp> createState() => InputSharingAppState();
}

/// Awaitable, idempotent shutdown owner for Flow Link.
final class InputSharingAppState extends State<InputSharingApp>
    with WidgetsBindingObserver {
  final GlobalKey<NavigatorState> _navigatorKey = GlobalKey<NavigatorState>();
  Future<void>? _shutdownFuture;
  bool _shuttingDown = false;
  bool _warningPending = false;
  bool _collaborationOpen = false;
  late Locale _locale;

  /// Exposes the App-scope runtime bound to this widget.
  InputAppRuntime get _runtime => widget.runtime;

  /// Registers locale/failure listeners and triggers saved-grant restore.
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _locale = resolveAppLocale(
      WidgetsBinding.instance.platformDispatcher.locales,
    );
    _runtime.settings.applySystemLanguage(
      _locale.languageCode == 'en' ? LanShareLanguage.en : LanShareLanguage.zh,
    );
    _runtime.settings.addListener(_onSettingsChanged);
    _runtime.onFailure = _handleFailure;
    unawaited(_runtime.collaboration.restore());
  }

  /// Opens at most one [CollaborationPage] for a trusted paired computer.
  Future<void> _openCollaboration(String peerId, String displayName) async {
    final navigator = _navigatorKey.currentState;
    if (navigator == null || _collaborationOpen) return;
    _collaborationOpen = true;
    try {
      await navigator.push<void>(
        MaterialPageRoute(
          builder: (_) => CollaborationPage(
            port: _runtime.collaboration,
            peerId: peerId,
            peerName: displayName,
          ),
        ),
      );
    } finally {
      _collaborationOpen = false;
    }
  }

  /// Reflects user language overrides in [MaterialApp.locale].
  void _onSettingsChanged() {
    if (!mounted || _shuttingDown) return;
    final next = Locale(
      _runtime.settings.language == LanShareLanguage.en ? 'en' : 'zh',
    );
    if (next != _locale) setState(() => _locale = next);
  }

  /// Coalesces unexpected failure notices so rapid events never flood the screen.
  Future<void> _handleFailure(dis.InputSharingFailure failure) async {
    final context = _navigatorKey.currentContext;
    if (_warningPending || context == null || !context.mounted) return;
    _warningPending = true;
    try {
      await showFlowLinkFailure(context, _runtime.settings.strings, failure);
    } finally {
      _warningPending = false;
    }
  }

  /// Follows OS locale changes unless the user saved an explicit override.
  @override
  void didChangeLocales(List<Locale>? locales) {
    if (_shuttingDown || _runtime.settings.hasLanguageOverride) return;
    final next = resolveAppLocale(locales);
    if (next == _locale) return;
    setState(() => _locale = next);
    _runtime.settings.applySystemLanguage(
      next.languageCode == 'en' ? LanShareLanguage.en : LanShareLanguage.zh,
    );
  }

  /// Unmounts routes first, then releases the owned [InputAppRuntime].
  Future<void> shutdown() => _shutdownFuture ??= _shutdownRuntime();

  /// Performs ordered UI-then-runtime shutdown.
  Future<void> _shutdownRuntime() async {
    _runtime.settings.removeListener(_onSettingsChanged);
    if (mounted && !_shuttingDown) {
      setState(() => _shuttingDown = true);
      await WidgetsBinding.instance.endOfFrame;
    }
    await _runtime.dispose();
  }

  /// Runs ordered UI-then-runtime shutdown before allowing process exit.
  @override
  Future<AppExitResponse> didRequestAppExit() async {
    await shutdown();
    return AppExitResponse.exit;
  }

  /// Triggers runtime teardown when the host moves the app to detached.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.detached) {
      _releaseAfterWidgetTeardown();
    }
  }

  /// Unregisters observers and starts idempotent runtime disposal.
  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _runtime.settings.removeListener(_onSettingsChanged);
    _releaseAfterWidgetTeardown();
    super.dispose();
  }

  /// Starts idempotent teardown from synchronous widget disposal paths.
  void _releaseAfterWidgetTeardown() {
    final future = _shutdownFuture ??= _runtime.dispose();
    unawaited(
      future.onError((_, _) {
        // Explicit shutdown callers observe teardown errors.
      }),
    );
  }

  /// Builds providers, localized [MaterialApp], and pairing navigation host.
  @override
  Widget build(BuildContext context) {
    if (_shuttingDown) return const SizedBox.shrink();
    final runtime = _runtime;
    return MultiProvider(
      providers: [
        ListenableProvider<LanShareSettingsPort>.value(value: runtime.settings),
        Provider<LanShareLoggerPort>.value(value: runtime.loggerPort),
        Provider<LanShareModule>.value(value: runtime.module),
        Provider<LanShareScreenSharePort>.value(value: runtime.screenShare),
        Provider<LanShareInputSharingPort>.value(
          value: _FlowLinkPairingInputPort(
            runtime: runtime,
            openRoute: _openCollaboration,
          ),
        ),
        ChangeNotifierProvider<LanReceiverCoordinator>.value(
          value: runtime.module.coordinator,
        ),
      ],
      child: MaterialApp(
        navigatorKey: _navigatorKey,
        title: runtime.settings.strings.appTitle,
        locale: _locale,
        supportedLocales: appSupportedLocales,
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        debugShowCheckedModeBanner: false,
        theme: FlowLinkTheme.light(),
        darkTheme: FlowLinkTheme.dark(),
        builder: (context, child) => LanPairingNavigationHost(
          navigatorKey: _navigatorKey,
          child: child ?? const SizedBox.shrink(),
        ),
        home: InputAppHomePage(runtime: runtime),
      ),
    );
  }
}

/// Exposes Flow Link's collaboration settings entry to shared LAN screens.
final class _FlowLinkPairingInputPort implements LanShareInputSharingPort {
  /// Creates a port backed by [runtime] and [openRoute].
  const _FlowLinkPairingInputPort({
    required this.runtime,
    required this.openRoute,
  });

  /// Owning app runtime.
  final InputAppRuntime runtime;

  /// Callback pushing at most one [CollaborationPage].
  final Future<void> Function(String peerId, String displayName) openRoute;

  /// Returns true only on supported desktop hosts for trusted paired peers.
  @override
  bool canConfigureInputSharing(String peerId) =>
      dis.DesktopInputSharingChannel.supported &&
      runtime.module.coordinator.viewModel?.peerStateFor(peerId)?.isTrusted ==
          true;

  /// Opens collaboration settings for [peerId] when eligible.
  @override
  Future<void> openInputSharing(String peerId, String displayName) async {
    if (!canConfigureInputSharing(peerId)) return;
    await openRoute(peerId, displayName);
  }
}
