import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:feature_lan_share/feature_lan_share.dart';

void main() {
  test('pairing protocol is V2 and binds both static peer identities', () {
    expect(LanPairingCrypto.protocolVersion, 2);

    final senderX25519 = Uint8List.fromList(List<int>.filled(32, 1));
    final senderNetworkIdentity = Uint8List.fromList(List<int>.filled(32, 2));
    final serverX25519 = Uint8List.fromList(List<int>.filled(32, 3));
    final serverNetworkIdentity = Uint8List.fromList(List<int>.filled(32, 4));
    final tokenHash = LanPairingCrypto.accessTokenHash('one-shot-token');
    final context = LanPairingCrypto.clientContext(
      _contextRequest(
        x25519: senderX25519,
        networkIdentity: senderNetworkIdentity,
        hash: tokenHash,
      ),
    );
    final session = LanPairingCrypto.sessionAssociatedData(
      _sessionRequest(
        context,
        serverX25519: serverX25519,
        serverNetworkIdentity: serverNetworkIdentity,
      ),
    );

    expect(context, _clientContextTranscript);
    expect(session, _sessionTranscript);
    expect(context, contains('sender'));
    expect(context, contains(tokenHash));
    expect(session, contains('handshake-0123456789'));
    expect(session, contains(_fingerprint));

    final changedSenderKey = LanPairingCrypto.clientContext(
      _contextRequest(
        x25519: Uint8List.fromList(List<int>.filled(32, 9)),
        networkIdentity: senderNetworkIdentity,
        hash: tokenHash,
      ),
    );
    expect(changedSenderKey, isNot(context));

    final changedServerKey = LanPairingCrypto.sessionAssociatedData(
      _sessionRequest(
        context,
        serverX25519: Uint8List.fromList(List<int>.filled(32, 8)),
        serverNetworkIdentity: serverNetworkIdentity,
      ),
    );
    expect(changedServerKey, isNot(session));
  });

  test('access token hash is bound and compared without persistence', () {
    final hash = LanPairingCrypto.accessTokenHash('one-shot-token');
    expect(
      LanPairingCrypto.verifyAccessTokenHash('one-shot-token', hash),
      isTrue,
    );
    expect(
      LanPairingCrypto.verifyAccessTokenHash('wrong-token', hash),
      isFalse,
    );
    expect(
      LanPairingCrypto.verifyAccessTokenHash(
        'one-shot-token',
        hash.toUpperCase(),
      ),
      isFalse,
    );
  });

  test('client context rejects a malformed token hash or short key', () {
    expect(
      () => LanPairingCrypto.clientContext(_contextRequest(hash: 'not-a-hash')),
      throwsFormatException,
    );
    expect(
      () => LanPairingCrypto.clientContext(
        _contextRequest(x25519: Uint8List(31), hash: _tokenHash),
      ),
      throwsFormatException,
    );
    expect(
      () => LanPairingCrypto.sessionAssociatedData(
        _sessionRequest('unused', serverX25519: Uint8List(31)),
      ),
      throwsFormatException,
    );
  });

  test('static key decoding rejects malformed or non-32-byte values', () {
    final encoded = base64UrlEncode(Uint8List(32));
    expect(
      LanPairingCrypto.decodePublicKey(encoded, 'test key'),
      hasLength(32),
    );
    expect(
      () => LanPairingCrypto.decodePublicKey('', 'test key'),
      throwsFormatException,
    );
    expect(
      () => LanPairingCrypto.decodePublicKey(
        base64UrlEncode(Uint8List(31)),
        'test key',
      ),
      throwsFormatException,
    );
  });
}

LanPairingClientContextRequest _contextRequest({
  Uint8List? x25519,
  Uint8List? networkIdentity,
  required String hash,
}) {
  return LanPairingClientContextRequest(
    identity: const LanPairingClientIdentity(
      senderDeviceId: 'sender',
      targetDeviceId: 'target',
      nonce: 'nonce-0123456789',
      isInitiator: true,
    ),
    profile: const LanPairingClientProfile(
      alias: 'Sender',
      os: 'test',
      port: 53317,
      senderCertFingerprint: _fingerprint,
    ),
    senderKeys: LanPairingSenderKeys(
      x25519PublicKey: x25519 ?? Uint8List.fromList(List<int>.filled(32, 1)),
      networkIdentityPublicKey:
          networkIdentity ?? Uint8List.fromList(List<int>.filled(32, 2)),
      inboundAccessTokenHash: hash,
    ),
  );
}

LanPairingSessionRequest _sessionRequest(
  String clientContext, {
  Uint8List? serverX25519,
  Uint8List? serverNetworkIdentity,
}) {
  return LanPairingSessionRequest(
    handshake: LanPairingSessionHandshake(
      clientContext: clientContext,
      handshakeId: 'handshake-0123456789',
      slot: 0,
      salt: Uint8List(32),
    ),
    publicValues: LanPairingSessionPublicValues(
      clientPublicValue: Uint8List(384),
      serverPublicValue: Uint8List(384),
    ),
    server: LanPairingServerStaticIdentity(
      certificateFingerprint: _fingerprint,
      x25519PublicKey:
          serverX25519 ?? Uint8List.fromList(List<int>.filled(32, 3)),
      networkIdentityPublicKey:
          serverNetworkIdentity ?? Uint8List.fromList(List<int>.filled(32, 4)),
    ),
  );
}

const String _fingerprint =
    '0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef';
const String _tokenHash =
    '70bfb18bb18e9745b3ffde0e9a00f594ecefce21af4425a25b436d18c6bede10';
const String _clientContextTranscript =
    '["ssh-mobile-lan-pair",2,"srp6a-rfc5054-3072-sha256-hkdf-hmac","client-context","sender","target","nonce-0123456789","Sender","test",53317,true,"0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef","AQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQE=","AgICAgICAgICAgICAgICAgICAgICAgICAgICAgICAgI=","70bfb18bb18e9745b3ffde0e9a00f594ecefce21af4425a25b436d18c6bede10"]';
const String _sessionTranscript =
    '["ssh-mobile-lan-pair",2,"srp6a-rfc5054-3072-sha256-hkdf-hmac","session","[\\"ssh-mobile-lan-pair\\",2,\\"srp6a-rfc5054-3072-sha256-hkdf-hmac\\",\\"client-context\\",\\"sender\\",\\"target\\",\\"nonce-0123456789\\",\\"Sender\\",\\"test\\",53317,true,\\"0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef\\",\\"AQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQE=\\",\\"AgICAgICAgICAgICAgICAgICAgICAgICAgICAgICAgI=\\",\\"70bfb18bb18e9745b3ffde0e9a00f594ecefce21af4425a25b436d18c6bede10\\"]","handshake-0123456789",0,"AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=","AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA","AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA","0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef","AwMDAwMDAwMDAwMDAwMDAwMDAwMDAwMDAwMDAwMDAwM=","BAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQ="]';
