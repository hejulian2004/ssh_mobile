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
  final Set<String>? allowedTools;
  final String? connectionId;
  final bool Function()? isCurrent;

  const ClientToolBridge({
    this.allowedTools,
    this.connectionId,
    this.isCurrent,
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
      if (allowedTools != null) {
        final keys = switch (request.toolName) {
          'sftp_read_text' => const {'path'},
          'sftp_write_text' => const {'path', 'content'},
          'run_command' => const {'command'},
          _ => const <String>{},
        };
        if (keys.isEmpty ||
            !allowedTools!.contains(request.toolName) ||
            connectionId == null ||
            isCurrent?.call() != true ||
            args.length != keys.length ||
            keys.any((k) => args[k] is! String)) {
          throw const FormatException();
        }
        args = Map.unmodifiable({...args, 'connectionId': connectionId});
      }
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
        if (!isCurrent || this.isCurrent?.call() == false) {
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
        if (!decision.approved || this.isCurrent?.call() == false) {
          return CloudAgentToolCallbackResponse(
            runId: request.runId,
            callId: request.callId,
            ok: false,
            redactedOutput: '',
            errorCode: 'APPROVAL_DENIED',
            errorMessage: 'User denied tool execution.',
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

      if (allowedTools != null) {
        if (request.toolName != 'run_command' || isCurrent?.call() != true)
          throw StateError('Missing approval');
        final config = _toolService.storageService.getConnection(connectionId!);
        final command = args['command'] as String;
        final review = _toolService.reviewCommand(
          command,
          platform: config?.serverPlatform,
        );
        if (config == null || review.blocked || review.requiresApproval)
          throw StateError('Command blocked');
        final decision = await _requestToolApproval(
          AiToolApprovalRequest(
            toolName: request.toolName,
            connectionId: connectionId!,
            connectionName: config.name,
            command: _secretPolicy.redactText(command),
            approvalType: 'remote_read',
            reason: 'Cloud Agent',
          ),
        );
        if (!decision.approved || isCurrent?.call() != true)
          throw StateError('Approval denied');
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
        errorMessage: 'Tool execution failed.',
      );
    }
  }
}
