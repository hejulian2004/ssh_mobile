// Narrow LAN Share logger, network facade borrower, and fail-closed screen
// share stub owned by the standalone input-sharing app.

import 'package:app_core/app_core.dart';
import 'package:feature_lan_share/feature_lan_share.dart';
import 'package:network_sdk/network_sdk.dart';

/// Writes redacted LAN Share diagnostics into the App-owned [AppLogger].
final class InputLanLogger implements LanShareLoggerPort {
  /// Creates a logger adapter borrowing [_logger].
  const InputLanLogger(this._logger);

  final AppLogger _logger;

  /// Records an informational LAN event after secret redaction.
  @override
  void info(String message, {String? details}) {
    _write(
      LogRecord(
        timestamp: DateTime.now(),
        level: LogLevel.info,
        source: 'input_lan',
        message: message,
        details: details,
      ),
    );
  }

  /// Records a warning LAN event after secret redaction.
  @override
  void warning(String message, {String? details}) {
    _write(
      LogRecord(
        timestamp: DateTime.now(),
        level: LogLevel.warning,
        source: 'input_lan',
        message: message,
        details: details,
      ),
    );
  }

  /// Records an error LAN event with optional error/stack after redaction.
  @override
  void error(
    String message, {
    Object? error,
    StackTrace? stackTrace,
    String? details,
  }) {
    _write(
      LogRecord(
        timestamp: DateTime.now(),
        level: LogLevel.error,
        source: 'input_lan',
        message: message,
        details: details,
        error: error,
        stackTrace: stackTrace,
      ),
    );
  }

  /// Redacts likely secret material before forwarding [record] to [_logger].
  void _write(LogRecord record) {
    final secret = _containsSecret(
      '${record.message} ${record.details ?? ''} ${record.error ?? ''}',
    );
    _logger.log(
      secret
          ? LogRecord(
              timestamp: record.timestamp,
              level: record.level,
              source: record.source,
              message: 'redacted',
            )
          : record,
    );
  }

  /// Matches common credential tokens that must never appear in diagnostic logs.
  static bool _containsSecret(String value) {
    final lower = value.toLowerCase();
    return lower.contains('password') ||
        lower.contains('passphrase') ||
        lower.contains('private key') ||
        lower.contains('privatekey') ||
        lower.contains('bearer ') ||
        lower.contains('authorization') ||
        RegExp(r'token\s*=').hasMatch(lower);
  }
}

/// Exposes the App-owned [NetworkFacade] so LAN Share registers paired peers,
/// verifies desktop-input capabilities, and prepares direct QUIC/TCP leases.
final class InputLanNetworkAccess implements LanShareNetworkAccessPort {
  /// Creates a borrower adapter returning [_facade].
  const InputLanNetworkAccess(this._facade);

  final NetworkFacade _facade;

  /// Returns the borrowed App-scope [NetworkFacade].
  @override
  Future<NetworkFacade?> borrowFacade() async => _facade;
}

/// Fail-closed screen-share port because this app never includes screen sharing.
final class InputLanScreenShare implements LanShareScreenSharePort {
  /// Creates a port rejecting every screen-share request.
  const InputLanScreenShare();

  /// Always false because screen sharing is excluded from Flow Link.
  @override
  bool canShareWith(String peerId) => false;

  /// Always false because receiving screen shares is excluded from Flow Link.
  @override
  bool canReceiveScreenShareFrom(String peerId) => false;

  /// Always fails closed with [StateError] because screen sharing is disabled.
  @override
  Future<void> startScreenShare(String peerId) => Future<void>.error(
    StateError('Screen share is not available in this app.'),
  );
}
