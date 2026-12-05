import 'dart:convert';

import 'package:ai_agent_core/ai_agent_core.dart';
import 'package:feature_ai/src/domain/cloud_agent_port.dart';
import 'package:feature_ai/src/tools/ai_tool_service.dart';

/// Executes cloud-requested client-owned tools through the exact same local
/// [AiToolService] visibility, immutable-snapshot approval, and
/// [ToolSecretPolicy] redaction pipeline.
///
/// SSH credentials and private keys never leave the client; all outputs are
/// redacted before being sent back to the cloud Sandbox.
final class ClientToolBridge {
  final AiToolService _toolService;
  final Future<AiToolApprovalDecision> Function(AiToolApprovalRequest request)
  _requestToolApproval;
  final ToolSecretPolicy _secretPolicy;

  const ClientToolBridge({
    required AiToolService toolService,
    required Future<AiToolApprovalDecision> Function(
      AiToolApprovalRequest request,
    )
    requestToolApproval,
    ToolSecretPolicy secretPolicy = const ToolSecretPolicy(),
  }) : _toolService = toolService,
       _requestToolApproval = requestToolApproval,
       _secretPolicy = secretPolicy;

  Future<CloudAgentToolCallbackResponse> handleCallback(
    CloudAgentToolCallbackRequest request,
  ) async {
    Map<String, dynamic> args;
    try {
      final decoded = jsonDecode(request.argumentsJson);
      if (decoded is! Map<String, dynamic>) {
        return CloudAgentToolCallbackResponse(
          runId: request.runId,
          callId: request.callId,
          ok: false,
          redactedOutput: '',
          errorCode: 'INVALID_ARGUMENTS',
          errorMessage: 'Tool arguments must be a JSON object.',
        );
      }
      args = decoded;
    } catch (_) {
      return CloudAgentToolCallbackResponse(
        runId: request.runId,
        callId: request.callId,
        ok: false,
        redactedOutput: '',
        errorCode: 'INVALID_ARGUMENTS',
        errorMessage: 'Malformed JSON arguments.',
      );
    }

    try {
      final approvalRequest = await _toolService.approvalRequestFor(
        request.toolName,
        args,
      );
      if (approvalRequest != null) {
        final isCurrent = await _toolService.isApprovalTargetCurrent(
          approvalRequest,
        );
        if (!isCurrent) {
          return CloudAgentToolCallbackResponse(
            runId: request.runId,
            callId: request.callId,
            ok: false,
            redactedOutput: '',
            errorCode: 'STALE_TARGET_SNAPSHOT',
            errorMessage:
                'Target snapshot changed; tool call rejected (fail closed).',
          );
        }
        final decision = await _requestToolApproval(approvalRequest);
        if (!decision.approved) {
          return CloudAgentToolCallbackResponse(
            runId: request.runId,
            callId: request.callId,
            ok: false,
            redactedOutput: '',
            errorCode: 'APPROVAL_DENIED',
            errorMessage: decision.feedback ?? 'User denied tool execution.',
          );
        }
        final rawOutput = await _toolService.executeApproved(
          approvalRequest,
          args,
        );
        return CloudAgentToolCallbackResponse(
          runId: request.runId,
          callId: request.callId,
          ok: true,
          redactedOutput: _secretPolicy.redactText(rawOutput),
        );
      }

      final rawOutput = await _toolService.execute(request.toolName, args);
      return CloudAgentToolCallbackResponse(
        runId: request.runId,
        callId: request.callId,
        ok: true,
        redactedOutput: _secretPolicy.redactText(rawOutput),
      );
    } catch (error) {
      return CloudAgentToolCallbackResponse(
        runId: request.runId,
        callId: request.callId,
        ok: false,
        redactedOutput: '',
        errorCode: 'TOOL_EXECUTION_ERROR',
        errorMessage: _secretPolicy.redactText(error.toString()),
      );
    }
  }
}
