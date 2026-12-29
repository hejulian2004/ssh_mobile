// Shared protobuf fixture helpers for Network Protocol V2 codec tests.

import 'dart:convert';

/// Returns whether [needle] appears as a contiguous byte slice in [bytes].
bool containsSubsequence(List<int> bytes, List<int> needle) {
  if (needle.isEmpty) return true;
  for (var start = 0; start <= bytes.length - needle.length; start++) {
    var matches = true;
    for (var offset = 0; offset < needle.length; offset++) {
      if (bytes[start + offset] != needle[offset]) {
        matches = false;
        break;
      }
    }
    if (matches) return true;
  }
  return false;
}

/// Wraps [payload] under [eventField] inside a V2 event envelope fixture.
List<int> codecFrame(int eventField, List<int> payload) => <int>[
  ...bytesField(1, utf8.encode('event-a')),
  ...varintField(2, 123),
  ...varintField(3, 2),
  ...bytesField(eventField, payload),
];

/// Encodes a protobuf varint field with the given [fieldNumber].
List<int> varintField(int fieldNumber, int value) => <int>[
  ...varint(fieldNumber << 3),
  ...varint(value),
];

/// Encodes a length-delimited protobuf bytes field with [fieldNumber].
List<int> bytesField(int fieldNumber, List<int> value) => <int>[
  ...varint((fieldNumber << 3) | 2),
  ...varint(value.length),
  ...value,
];

/// Encodes a non-negative integer as base-128 protobuf varint bytes.
List<int> varint(int value) {
  final bytes = <int>[];
  var remaining = value;
  do {
    final next = remaining & 0x7f;
    remaining >>= 7;
    bytes.add(remaining == 0 ? next : next | 0x80);
  } while (remaining != 0);
  return bytes;
}

/// Emits unknown fields across wire types 0, 1, 2, and 5 to test skipping.
List<int> unknownFields() => <int>[
  ...varintField(50, 1),
  ...varint((51 << 3) | 1),
  ...List<int>.filled(8, 0xab),
  ...bytesField(52, <int>[0xcd, 0xef]),
  ...varint((53 << 3) | 5),
  ...List<int>.filled(4, 0x12),
];
