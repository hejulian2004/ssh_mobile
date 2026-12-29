// Short-lived bounded HTTP executor for LAN control-plane bootstrap calls.

import 'dart:io';
import 'dart:typed_data';

import 'package:network_sdk/network_sdk.dart';

/// Executes one bootstrap request on a temporary [HttpClient] without keeping
/// long-lived connections or following unbounded responses.
final class InputControlExecutor implements SdkRequestExecutor {
  /// Creates an executor rejecting responses larger than [maxResponseBytes].
  const InputControlExecutor({this.maxResponseBytes = 64 * 1024});

  /// Maximum response body size permitted for control-plane bootstrap replies.
  final int maxResponseBytes;

  /// Sends [request] on a disposable [HttpClient] and enforces [maxResponseBytes].
  @override
  Future<SdkResponse> execute(SdkRequest request) async {
    final client = HttpClient();
    try {
      final ioRequest = await client.openUrl(request.method, request.uri);
      request.headers.forEach((name, value) {
        if (name.toLowerCase() == 'content-length') return;
        ioRequest.headers.set(name, value);
      });
      final body = request.body;
      if (body != null && body.isNotEmpty) ioRequest.add(body);
      final response = await ioRequest.close();
      final responseBody = await _readBounded(response);
      final headers = <String, String>{};
      response.headers.forEach((name, values) {
        headers[name] = values.join(',');
      });
      return SdkResponse(
        statusCode: response.statusCode,
        headers: headers,
        body: responseBody,
      );
    } finally {
      client.close(force: true);
    }
  }

  /// Accumulates chunks from [source] up to [maxResponseBytes].
  Future<Uint8List> _readBounded(Stream<List<int>> source) async {
    final bytes = BytesBuilder(copy: false);
    var total = 0;
    await for (final chunk in source) {
      total += chunk.length;
      if (total > maxResponseBytes) {
        throw const FormatException('SDK response is too large.');
      }
      bytes.add(chunk);
    }
    return bytes.takeBytes();
  }
}
