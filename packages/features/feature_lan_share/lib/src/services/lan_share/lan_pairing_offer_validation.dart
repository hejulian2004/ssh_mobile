part of 'lan_transfer_service.dart';

/// 保存服务端返回且已通过绑定校验的配对凭据。
class _ValidatedPairingCredential {
  final String accessToken;
  final String certFingerprint;
  final String status;
  final Uint8List x25519PublicKey;
  final Uint8List networkIdentityPublicKey;

  const _ValidatedPairingCredential({
    required this.accessToken,
    required this.certFingerprint,
    required this.status,
    required this.x25519PublicKey,
    required this.networkIdentityPublicKey,
  });
}

/// 保存通过 SRP/TLS 校验且绑定 V2 静态身份的配对 offer。
class _AcceptedPairingOffer {
  final String handshakeId;
  final LanPairingSessionSecrets sessionSecrets;
  final String certFingerprint;
  final Uint8List serverX25519PublicKey;
  final Uint8List serverNetworkIdentityPublicKey;

  const _AcceptedPairingOffer({
    required this.handshakeId,
    required this.sessionSecrets,
    required this.certFingerprint,
    required this.serverX25519PublicKey,
    required this.serverNetworkIdentityPublicKey,
  });
}

final class _HandshakeConfirmStarted implements Exception {
  const _HandshakeConfirmStarted(this.cause);

  final Object cause;
}

class _LanPairingCredentialBinding {
  final String nonce;
  final String handshakeId;
  final String requestHash;
  final Duration elapsed;

  const _LanPairingCredentialBinding({
    required this.nonce,
    required this.handshakeId,
    required this.requestHash,
    required this.elapsed,
  });
}

class _LanPairingCredentialParties {
  final String issuerDeviceId;
  final String recipientDeviceId;

  const _LanPairingCredentialParties({
    required this.issuerDeviceId,
    required this.recipientDeviceId,
  });
}

class _LanPairingCredentialExpectation {
  final _LanPairingCredentialBinding binding;
  final _LanPairingCredentialParties parties;

  const _LanPairingCredentialExpectation({
    required this.binding,
    required this.parties,
  });
}

class _LanPairingOfferLocal {
  final List<LanPairingEphemeralKeyPair> clientKeys;
  final String clientContext;

  const _LanPairingOfferLocal({
    required this.clientKeys,
    required this.clientContext,
  });
}

class _LanPairingOfferServer {
  final String certificateFingerprint;
  final Uint8List x25519PublicKey;
  final Uint8List networkIdentityPublicKey;

  const _LanPairingOfferServer({
    required this.certificateFingerprint,
    required this.x25519PublicKey,
    required this.networkIdentityPublicKey,
  });
}

class _LanPairingOfferContext {
  final _LanPairingOfferLocal local;
  final _LanPairingOfferServer server;

  const _LanPairingOfferContext({required this.local, required this.server});
}

class _PairingChallengeRequest {
  final LanDiscoveredPeer device;
  final int epoch;
  final String nonce;
  final String clientContext;

  const _PairingChallengeRequest({
    required this.device,
    required this.epoch,
    required this.nonce,
    required this.clientContext,
  });
}

class _PairingChallengeMaterial {
  final Uri url;
  final String localAlias;
  final bool isInitiator;
  final List<LanPairingEphemeralKeyPair> clientKeys;

  const _PairingChallengeMaterial({
    required this.url,
    required this.localAlias,
    required this.isInitiator,
    required this.clientKeys,
  });
}

class _PairingLocalIdentity {
  final String fingerprint;
  final Uint8List x25519PublicKey;
  final Uint8List networkIdentityPublicKey;
  final String inboundAccessToken;

  const _PairingLocalIdentity({
    required this.fingerprint,
    required this.x25519PublicKey,
    required this.networkIdentityPublicKey,
    required this.inboundAccessToken,
  });
}

class _PairingChallengeWire {
  final Object? serverFingerprint;
  final Object? encodedServerX25519Key;
  final Object? encodedServerNetworkIdentityKey;
  final Object? validForMs;

  const _PairingChallengeWire({
    required this.serverFingerprint,
    required this.encodedServerX25519Key,
    required this.encodedServerNetworkIdentityKey,
    required this.validForMs,
  });
}

class _PairingChallengeResult {
  final _AcceptedPairingOffer? offer;
  final NetworkResult<LanPairingHandshakeProgress>? stopped;
  final Stopwatch stopwatch;

  const _PairingChallengeResult({
    this.offer,
    this.stopped,
    required this.stopwatch,
  });
}

void _rejectInvalidPairingChallenge(
  _PairingChallengeWire wire,
  Object? offers,
  int elapsedMilliseconds,
) {
  final serverFingerprint = wire.serverFingerprint;
  final encodedServerX25519Key = wire.encodedServerX25519Key;
  final encodedServerNetworkIdentityKey = wire.encodedServerNetworkIdentityKey;
  final validForMs = wire.validForMs;
  if (serverFingerprint is! String ||
      !RegExp(r'^[0-9a-fA-F]{64}$').hasMatch(serverFingerprint) ||
      encodedServerX25519Key is! String ||
      encodedServerNetworkIdentityKey is! String ||
      validForMs is! int ||
      validForMs <= 0 ||
      validForMs > LanPairingCrypto.credentialTtlMillis ||
      elapsedMilliseconds > validForMs ||
      offers is! List<dynamic> ||
      offers.isEmpty ||
      offers.length > LanPairingCrypto.maxServerOffers) {
    throw const FormatException('Invalid LAN pairing challenge');
  }
}

bool _constantTimeBytesEqual(List<int> left, List<int> right) {
  if (left.length != right.length) return false;
  var difference = 0;
  for (var index = 0; index < left.length; index++) {
    difference |= left[index] ^ right[index];
  }
  return difference == 0;
}

extension LanPairingOfferValidation on LanTransferService {
  /// 校验配对凭据的会话、设备、请求摘要和有效期绑定。
  _ValidatedPairingCredential _validatePairingCredential(
    Map<String, dynamic> credential,
    _LanPairingCredentialExpectation expectation,
  ) {
    final binding = expectation.binding;
    final parties = expectation.parties;
    final expectedNonce = binding.nonce;
    final expectedHandshakeId = binding.handshakeId;
    final expectedRequestHash = binding.requestHash;
    final expectedIssuerDeviceId = parties.issuerDeviceId;
    final expectedRecipientDeviceId = parties.recipientDeviceId;
    final elapsed = binding.elapsed;
    final protocolVersion = credential['protocolVersion'];
    final accessToken = credential['accessToken'];
    final fingerprint = credential['certFingerprint'];
    final status = credential['status'];
    final requestNonce = credential['requestNonce'];
    final handshakeId = credential['handshakeId'];
    final requestHash = credential['requestHash'];
    final issuerDeviceId = credential['issuerDeviceId'];
    final recipientDeviceId = credential['recipientDeviceId'];
    final encodedX25519PublicKey = credential['x25519PubKey'];
    final encodedNetworkIdentityPublicKey = credential['networkIdentityPubKey'];
    final validForMs = credential['validForMs'];

    if (protocolVersion != LanPairingCrypto.protocolVersion ||
        accessToken is! String ||
        accessToken.isEmpty ||
        accessToken.length > 256 ||
        fingerprint is! String ||
        !RegExp(r'^[0-9a-fA-F]{64}$').hasMatch(fingerprint) ||
        status != 'paired' ||
        requestNonce != expectedNonce ||
        handshakeId != expectedHandshakeId ||
        requestHash != expectedRequestHash ||
        issuerDeviceId != expectedIssuerDeviceId ||
        recipientDeviceId != expectedRecipientDeviceId ||
        encodedX25519PublicKey is! String ||
        encodedNetworkIdentityPublicKey is! String ||
        validForMs is! int ||
        validForMs <= 0 ||
        validForMs > LanPairingCrypto.credentialTtlMillis ||
        elapsed.inMilliseconds > validForMs) {
      throw const FormatException(
        'Pairing response credential binding is invalid or expired',
      );
    }

    final x25519PublicKey = LanPairingCrypto.decodePublicKey(
      encodedX25519PublicKey,
      'peer X25519 public key',
    );
    final networkIdentityPublicKey = LanPairingCrypto.decodePublicKey(
      encodedNetworkIdentityPublicKey,
      'peer network identity public key',
    );
    return _ValidatedPairingCredential(
      accessToken: accessToken,
      certFingerprint: fingerprint,
      status: status as String,
      x25519PublicKey: x25519PublicKey,
      networkIdentityPublicKey: networkIdentityPublicKey,
    );
  }

  /// 完成本地校验后接受远端配对邀请。
  /// 尝试解密并验证一个服务端配对 offer。
  Future<_AcceptedPairingOffer?> _acceptPairingOffer(
    Map<String, dynamic> offer,
    _LanPairingOfferContext context,
  ) async {
    final clientKeys = context.local.clientKeys;
    final clientContext = context.local.clientContext;
    final serverFingerprint = context.server.certificateFingerprint;
    final serverX25519PublicKey = context.server.x25519PublicKey;
    final serverNetworkIdentityPublicKey =
        context.server.networkIdentityPublicKey;
    final handshakeId = offer['handshakeId'];
    final slot = offer['slot'];
    final saltB64 = offer['salt'];
    final serverPublicValueB64 = offer['serverPublicValue'];
    final serverProof = offer['serverProof'];
    if (handshakeId is! String ||
        handshakeId.length < 16 ||
        handshakeId.length > 128 ||
        slot is! int ||
        slot < 0 ||
        slot >= clientKeys.length ||
        saltB64 is! String ||
        saltB64.length > 128 ||
        serverPublicValueB64 is! String ||
        serverPublicValueB64.length > 1024 ||
        serverProof is! String ||
        serverProof.isEmpty ||
        serverProof.length > 256) {
      return null;
    }
    try {
      final keys = clientKeys[slot];
      final salt = base64.decode(saltB64);
      if (salt.length != 32 || !listEquals(salt, keys.salt)) {
        return null;
      }
      final serverPublicValue = base64.decode(serverPublicValueB64);
      if (serverPublicValue.length != LanPairingCrypto.publicValueBytes ||
          !LanPairingCrypto.isValidPublicValueForTesting(serverPublicValue)) {
        return null;
      }
      final associatedData = LanPairingCrypto.sessionAssociatedData(
        LanPairingSessionRequest(
          handshake: LanPairingSessionHandshake(
            clientContext: clientContext,
            handshakeId: handshakeId,
            slot: slot,
            salt: salt,
          ),
          publicValues: LanPairingSessionPublicValues(
            clientPublicValue: keys.publicValue,
            serverPublicValue: serverPublicValue,
          ),
          server: LanPairingServerStaticIdentity(
            certificateFingerprint: serverFingerprint,
            x25519PublicKey: serverX25519PublicKey,
            networkIdentityPublicKey: serverNetworkIdentityPublicKey,
          ),
        ),
      );
      final sessionSecrets = LanPairingCrypto.deriveSessionSecrets(
        localKeyPair: keys,
        remotePublicValue: serverPublicValue,
        associatedData: associatedData,
      );
      if (!LanPairingCrypto.verifyServerProof(sessionSecrets, serverProof)) {
        return null;
      }
      return _AcceptedPairingOffer(
        handshakeId: handshakeId,
        sessionSecrets: sessionSecrets,
        certFingerprint: serverFingerprint,
        serverX25519PublicKey: Uint8List.fromList(serverX25519PublicKey),
        serverNetworkIdentityPublicKey: Uint8List.fromList(
          serverNetworkIdentityPublicKey,
        ),
      );
    } catch (_) {
      return null;
    }
  }
}
