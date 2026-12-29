// Shared fake command gateway, protobuf frame builders, and event waiters
// used by NativeNetworkService unit tests.

import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:network_sdk/network_sdk.dart';
import 'package:network_transport/network_transport.dart';
import 'package:network_native_service/network_native_service.dart';

extension TransferNetworkResultErrorCode on NetworkResult<Object?> {
  /// Extracts the failure error code or fails the test on unexpected success.
  NetworkErrorCode get errorCode => switch (this) {
    NetworkFailure<Object?> failure => failure.error.code,
    _ => fail('Expected a network failure, got $runtimeType'),
  };
}

final class TransferFakeCommandGateway implements NetworkCommandGateway {
  TransferFakeCommandGateway({this.status = TransportOperationStatus.success});

  final TransportOperationStatus status;
  final StreamController<Uint8List> _events =
      StreamController<Uint8List>.broadcast();
  final NetworkProtocolV2Codec _codec = const NetworkProtocolV2Codec();
  final List<Uint8List> commands = <Uint8List>[];

  /// Broadcasts synthetic command results and injected frames.
  @override
  Stream<Uint8List> get events => _events.stream;

  /// Records [command] and emits an accepted result unless configured to fail.
  @override
  TransportOperationStatus sendCommand(Uint8List command) {
    if (status != TransportOperationStatus.success) return status;
    commands.add(command);
    final commandId = _codec.commandId(command);
    scheduleMicrotask(() {
      if (!_events.isClosed) _events.add(transferCommandResultFrame(commandId));
    });
    return status;
  }

  /// Injects a raw native frame into the fake event stream.
  void emit(Uint8List frame) => _events.add(frame);

  /// Closes the underlying broadcast stream controller.
  Future<void> close() => _events.close();
}

/// Builds an accepted legacy command-result frame for [commandId].
Uint8List transferCommandResultFrame(String commandId) => Uint8List.fromList(
  transferEventFrame(13, <int>[
    ...transferBytesField(1, utf8.encode(commandId)),
    ...transferVarintField(2, 1),
  ]),
);

/// Wraps [payload] under [eventField] in a V2 event envelope fixture.
Uint8List transferEventFrame(int eventField, List<int> payload) =>
    Uint8List.fromList(<int>[
      ...transferBytesField(1, utf8.encode('event-a')),
      ...transferVarintField(2, 1),
      ...transferVarintField(3, 2),
      ...transferBytesField(eventField, payload),
    ]);

/// Encodes a protobuf varint field with [fieldNumber].
List<int> transferVarintField(int fieldNumber, int value) => <int>[
  ...transferVarint(fieldNumber << 3),
  ...transferVarint(value),
];

/// Encodes a length-delimited protobuf bytes field with [fieldNumber].
List<int> transferBytesField(int fieldNumber, List<int> value) => <int>[
  ...transferVarint((fieldNumber << 3) | 2),
  ...transferVarint(value.length),
  ...value,
];

/// Encodes a non-negative integer as base-128 protobuf varint bytes.
List<int> transferVarint(int value) {
  final bytes = <int>[];
  var remaining = value;
  do {
    final next = remaining & 0x7f;
    remaining >>= 7;
    bytes.add(remaining == 0 ? next : next | 0x80);
  } while (remaining != 0);
  return bytes;
}

/// Resolves the first [PeerStateChanged] event matching [predicate].
Future<PeerStateChanged> firstPeerEvent(
  NetworkService service,
  bool Function(PeerStateChanged event) predicate,
) => service.events
    .where((event) => event is PeerStateChanged)
    .cast<PeerStateChanged>()
    .firstWhere(predicate);

/// Resolves the first [IncomingTransferOffer] emitted by [service].
Future<IncomingTransferOffer> firstOffer(NetworkService service) => service
    .events
    .where((event) => event is IncomingTransferOffer)
    .cast<IncomingTransferOffer>()
    .first;

/// Resolves the first [TransferCompleted] emitted by [service].
Future<TransferCompleted> firstCompleted(NetworkService service) => service
    .events
    .where((event) => event is TransferCompleted)
    .cast<TransferCompleted>()
    .first;

/// Resolves the first [TransferFailed] emitted by [service].
Future<TransferFailed> firstFailed(NetworkService service) => service.events
    .where((event) => event is TransferFailed)
    .cast<TransferFailed>()
    .first;

/// Fails with diagnostic context when [result] is not a [NetworkSuccess].
void expectNetworkSuccess<T>(NetworkResult<T> result, String operation) {
  if (result is NetworkFailure<T>) {
    final error = result.error;
    fail(
      '$operation failed: '
      'code=${error.code.name}; '
      'message=${error.message}; '
      'operation=${error.operation?.wireName ?? '<none>'}; '
      'peerId=${error.peerId ?? '<none>'}',
    );
  }
  expect(
    result,
    isA<NetworkSuccess<T>>(),
    reason: '$operation returned ${result.runtimeType}',
  );
}
