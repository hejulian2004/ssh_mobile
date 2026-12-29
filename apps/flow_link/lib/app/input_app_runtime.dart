// App-scope composition root and lifecycle owner for Flow Link.
//
// Owns logger, NetworkRuntime, NetworkFacade, isolated identity/protection,
// LanShareModule, and FlowLinkCollaborationController.

import 'dart:async';
import 'dart:io';

import 'package:app_core/app_core.dart';
import 'package:app_diagnostics/app_diagnostics.dart';
import 'package:desktop_input_sharing/desktop_input_sharing.dart' as dis;
import 'package:feature_lan_share/feature_lan_share.dart';
import 'package:network_native_service/network_native_service.dart';
import 'package:network_sdk/network_sdk.dart';
import 'package:network_transport/network_transport.dart';
import 'package:path_provider/path_provider.dart';

import 'input_app_collaboration_adapter.dart';
import 'input_app_control_executor.dart';
import 'input_app_identity.dart';
import 'input_app_lan_ports.dart';
import 'input_app_protection.dart';
import 'input_app_secret_store.dart';
import 'input_app_settings.dart';

/// Maps LAN runtime requests onto Flow Link's App-owned [NetworkRuntime].
final class _FlowLinkLanRuntimeAdapter implements LanShareNetworkRuntimePort {
  /// Creates a runtime adapter borrowing [_runtime].
  const _FlowLinkLanRuntimeAdapter(this._runtime);

  final NetworkRuntime _runtime;

  /// Ensures the native network runtime capability is initialized.
  @override
  Future<void> ensureRuntime() =>
      _runtime.ensureCapability(NetworkCapability.runtime);

  /// Fails closed: Flow Link permits only direct LAN and Bluetooth transports.
  @override
  Future<void> ensureWebSocketRelay() =>
      Future<void>.error(UnsupportedError('Relay is disabled in Flow Link.'));

  /// Returns the currently bound local listener port, if available.
  @override
  int? get boundLocalPort => _runtime.diagnostics.boundLocalPort;
}

/// Core runtime owners passed to [InputAppRuntime.open].
final class InputAppCoreDeps {
  /// Creates a core dependency bundle.
  const InputAppCoreDeps({
    required this.logger,
    required this.networkRuntime,
    required this.module,
  });

  /// App-scope diagnostic logger.
  final AppLoggerImpl logger;

  /// App-scope native network runtime.
  final NetworkRuntime networkRuntime;

  /// LAN Share module owning discovery, pairing, and trust database.
  final LanShareModule module;
}

/// Storage and identity owners passed to [InputAppRuntime.open].
final class InputAppStorageDeps {
  /// Creates a storage dependency bundle.
  const InputAppStorageDeps({
    required this.secrets,
    required this.identity,
    required this.receiveDirectory,
    this.grantStore,
  });

  /// Secret store backing settings and data protection.
  final InputSecretStore secrets;

  /// Isolated Ed25519/X25519 identity bundle owner.
  final InputAppIdentity identity;

  /// Directory where incoming direct transfers are stored.
  final String receiveDirectory;

  /// Optional test override for persisted desktop input grants.
  final dis.DesktopInputSharingGrantStore? grantStore;
}

/// Execution options passed to [InputAppRuntime.open].
final class InputAppOpenOptions {
  /// Creates runtime open options.
  const InputAppOpenOptions({
    required this.executor,
    this.language = LanShareLanguage.zh,
    this.configureFacade = true,
  });

  /// HTTP bootstrap request executor.
  final SdkRequestExecutor executor;

  /// Initial UI language when no user preference is saved.
  final LanShareLanguage language;

  /// Whether to configure the native network facade immediately.
  final bool configureFacade;
}

/// App-owned runtime subsystems wired into [InputAppRuntime._].
typedef _RuntimeOwners = ({
  AppLoggerImpl logger,
  NetworkRuntime networkRuntime,
  NetworkFacade networkFacade,
  LanShareModule module,
  BootstrapClient bootstrap,
  FlowLinkCollaborationController collaboration,
});

/// Supporting settings, identity, protection, and port adapters for [InputAppRuntime._].
typedef _RuntimePorts = ({
  InputAppSettings settings,
  InputLanLogger loggerPort,
  InputAppProtection protection,
  InputAppIdentity identity,
  InputLanNetworkAccess networkAccess,
  InputLanScreenShare screenShare,
});

/// App Scope owner for Flow Link with awaitable, idempotent reverse-order teardown.
final class InputAppRuntime implements Disposable {
  InputAppRuntime._({
    required _RuntimeOwners owners,
    required _RuntimePorts ports,
  }) : logger = owners.logger,
       networkRuntime = owners.networkRuntime,
       networkFacade = owners.networkFacade,
       module = owners.module,
       bootstrap = owners.bootstrap,
       collaboration = owners.collaboration,
       settings = ports.settings,
       loggerPort = ports.loggerPort,
       protection = ports.protection,
       identity = ports.identity,
       networkAccess = ports.networkAccess,
       screenShare = ports.screenShare;

  /// App Scope diagnostic logger.
  final AppLoggerImpl logger;

  /// App Scope native network runtime.
  final NetworkRuntime networkRuntime;

  /// Shared Network V2 facade enabling Direct peer registration and input leases.
  final NetworkFacade networkFacade;

  /// Isolated Flow Link settings owner.
  final InputAppSettings settings;

  /// Redacted LAN logger port.
  final InputLanLogger loggerPort;

  /// AES-256-GCM field protector using Flow Link's own key.
  final InputAppProtection protection;

  /// Isolated Ed25519/X25519 identity bundle owner.
  final InputAppIdentity identity;

  /// Borrower exposing [networkFacade] to LAN Share.
  final InputLanNetworkAccess networkAccess;

  /// Fail-closed screen-share port.
  final InputLanScreenShare screenShare;

  /// LAN Share module owning discovery, pairing, trust, and `lan_share.db`.
  final LanShareModule module;

  /// Bounded HTTP bootstrap client.
  final BootstrapClient bootstrap;

  /// Desktop keyboard/mouse/clipboard/drag collaboration controller.
  final FlowLinkCollaborationController collaboration;

  /// Optional UI callback invoked for unexpected sharing failures.
  void Function(dis.InputSharingFailure failure)? onFailure;

  Future<void>? _disposeFuture;
  bool _disposed = false;

  /// Whether [dispose] has started.
  bool get isDisposed => _disposed;

  /// Creates the production Flow Link runtime bound to platform storage and DB.
  // coverage:ignore-start
  static Future<InputAppRuntime> create() async {
    final supportDir = await getApplicationSupportDirectory();
    final receiveDir = Directory(
      '${supportDir.path}${Platform.pathSeparator}flow_link_receive',
    );
    await receiveDir.create(recursive: true);
    return open(
      core: InputAppCoreDeps(
        logger: AppLoggerImpl(
          sinks: [?DiagnosticFileSink.fromEnvironment('flutter')],
        ),
        networkRuntime: NetworkRuntimeImpl(
          nativeAdapter: SshMobileNativeNetworkAdapter(
            diagnosticDirectory: DiagnosticConfig.fromEnvironment().enabled
                ? DiagnosticConfig.fromEnvironment().directory.path
                : null,
            diagnosticRunId: DiagnosticConfig.fromEnvironment().enabled
                ? DiagnosticConfig.fromEnvironment().runId
                : null,
          ),
        ),
        module: LanShareModule(receiverEnabled: true),
      ),
      storage: InputAppStorageDeps(
        secrets: const FlutterInputSecretStore(),
        identity: InputAppIdentity(),
        receiveDirectory: receiveDir.path,
      ),
      options: const InputAppOpenOptions(executor: InputControlExecutor()),
    );
  }
  // coverage:ignore-end

  /// Opens Flow Link using caller-supplied fakes/stores for deterministic tests.
  static Future<InputAppRuntime> open({
    required InputAppCoreDeps core,
    required InputAppStorageDeps storage,
    required InputAppOpenOptions options,
  }) async {
    final logger = core.logger;
    final networkRuntime = core.networkRuntime;
    final module = core.module;
    final secrets = storage.secrets;
    final identity = storage.identity;
    final receiveDirectory = storage.receiveDirectory;
    final grantStore = storage.grantStore;
    final executor = options.executor;
    final configureFacade = options.configureFacade;
    final settings = InputAppSettings(
      secrets: secrets,
      language: options.language,
    );
    final loggerPort = InputLanLogger(logger);
    final protection = InputAppProtection(secrets);
    final bootstrap = JsonBootstrapClient(executor: executor);
    await settings.ensureLanIdentity();
    final bundle = await identity.loadBundle();
    await networkRuntime.ensureCapability(NetworkCapability.runtime);
    final sessions = NativeNetworkService.fromGateway(
      await networkRuntime.openCommandGateway(),
    );
    final facade = NetworkFacadeImpl(sessions: sessions);
    if (configureFacade) {
      final configured = await facade.start(
        NetworkRuntimeConfig(
          deviceId: settings.lanDeviceId,
          identityPrivateKey: bundle.ed25519PrivateSeed,
          e2ePrivateKey: bundle.x25519PrivateSeed,
          listenAddress: '0.0.0.0:0',
          receiveDirectory: receiveDirectory,
        ),
      );
      if (configured is NetworkFailure<void>) {
        await facade.dispose();
        await networkRuntime.dispose();
        throw StateError(
          'Flow Link network configuration failed: '
          '${configured.error.code.name}',
        );
      }
    }
    late final InputAppRuntime runtime;
    await module.register(
      ModuleContext.fromMap({
        LanShareSettingsPort: settings,
        LanShareLoggerPort: loggerPort,
        LanShareDataProtectionPort: protection,
        LanShareNetworkIdentityPort: identity,
        LanShareNetworkAccessPort: InputLanNetworkAccess(facade),
        LanShareLocalAddressSelectionPort:
            const LanShareSingleCandidateLocalAddressSelection(),
        BootstrapClient: bootstrap,
        LanShareNetworkRuntimePort: _FlowLinkLanRuntimeAdapter(networkRuntime),
      }),
    );
    try {
      await module.initialize();
      await module.activate();
    } catch (error, stackTrace) {
      try {
        await module.dispose();
      } catch (_) {}
      try {
        await facade.dispose();
      } catch (_) {}
      try {
        settings.dispose();
      } catch (_) {}
      try {
        await networkRuntime.dispose();
      } catch (_) {}
      try {
        await logger.dispose();
      } catch (_) {}
      Error.throwWithStackTrace(error, stackTrace);
    }
    final collaboration = FlowLinkCollaborationController(
      settings: settings,
      lanCoordinator: module.coordinator,
      networkRuntime: networkRuntime,
      grantStore: grantStore,
    )..onFailure = (failure) => runtime.onFailure?.call(failure);
    runtime = InputAppRuntime._(
      owners: (
        logger: logger,
        networkRuntime: networkRuntime,
        networkFacade: facade,
        module: module,
        bootstrap: bootstrap,
        collaboration: collaboration,
      ),
      ports: (
        settings: settings,
        loggerPort: loggerPort,
        protection: protection,
        identity: identity,
        networkAccess: InputLanNetworkAccess(facade),
        screenShare: const InputLanScreenShare(),
      ),
    );
    return runtime;
  }

  /// Releases every owned resource in reverse order without skipping later steps.
  @override
  Future<void> dispose() {
    final existing = _disposeFuture;
    if (existing != null) return existing;
    _disposed = true;
    final future = _disposeResources();
    _disposeFuture = future;
    return future;
  }

  /// Performs sequential guarded teardown so the first failure is rethrown after
  /// all remaining owners have closed.
  Future<void> _disposeResources() async {
    Object? firstError;
    StackTrace? firstStackTrace;

    /// Runs one teardown action while capturing only the first error.
    Future<void> attempt(Future<void> Function() action) async {
      try {
        await action();
      } catch (error, stackTrace) {
        firstError ??= error;
        firstStackTrace ??= stackTrace;
      }
    }

    onFailure = null;
    await attempt(collaboration.close);
    await attempt(module.dispose);
    await attempt(networkFacade.dispose);
    await attempt(() async => settings.dispose());
    await attempt(networkRuntime.dispose);
    await attempt(logger.dispose);

    if (firstError != null) {
      Error.throwWithStackTrace(firstError!, firstStackTrace!);
    }
  }
}
