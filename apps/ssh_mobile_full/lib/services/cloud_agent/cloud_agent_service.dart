import 'dart:async';

import 'package:feature_ai/feature_ai.dart';

/// App-owned [CloudAgentPort] boundary skeleton for connecting to
/// `agent-gateway` (`/v3/agent/ws`) using platform Secure Storage account
/// tokens and device Ed25519 proofs.
///
/// Lifecycle owner: AppRuntime (routes borrow subscriptions only).
final class AppCloudAgentService implements CloudAgentPort {
  final Uri gatewayBaseUri;
  final Future<String?> Function() readAccessToken;

  AppCloudAgentService({
    required this.gatewayBaseUri,
    required this.readAccessToken,
  });

  @override
  Stream<CloudAgentServerMessage> startRun(CloudAgentRunStartParams params) {
    return Stream<CloudAgentServerMessage>.error(
      StateError(
        'Cloud Agent WSS transport is not connected yet (gateway=$gatewayBaseUri).',
      ),
    );
  }

  @override
  Stream<CloudAgentServerMessage> resumeRun({
    required String runId,
    required String chatId,
    required int lastSeq,
  }) {
    return Stream<CloudAgentServerMessage>.error(
      StateError('Cloud Agent WSS transport is not connected yet.'),
    );
  }

  @override
  Future<void> submitToolCallbackResult(
    CloudAgentToolCallbackResponse response,
  ) async {}

  @override
  Future<void> provideEphemeralKey({
    required String runId,
    required String apiKey,
  }) async {}

  @override
  Future<void> cancelRun(String runId, {String reason = ''}) async {}
}
