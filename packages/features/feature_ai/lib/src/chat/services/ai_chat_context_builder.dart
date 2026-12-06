import 'package:feature_ai/src/domain/ai_compat.dart';
import 'package:feature_ai/src/chat/text_chunker.dart';
import 'package:feature_ai/src/chat/chat_context_assembler.dart';
import 'package:feature_ai/src/chat/services/approved_plan_context.dart'
    as approved_plan;

class AiChatSelectedConnectionContext {
  final String id;
  final String name;
  final String username;
  final String host;
  final int port;

  const AiChatSelectedConnectionContext({
    required this.id,
    required this.name,
    required this.username,
    required this.host,
    required this.port,
  });
}

final class AiChatUserContextEvidence {
  const AiChatUserContextEvidence({
    this.selectedConnections = const [],
    this.ragChunks = const [],
    this.approvedPlanMessage,
  });

  final List<AiChatSelectedConnectionContext> selectedConnections;
  final List<RagChunk> ragChunks;
  final AiChatMessageRecord? approvedPlanMessage;
}

final class AiChatUserContextRequest {
  const AiChatUserContextRequest({
    required this.text,
    required this.language,
    required this.isEnglish,
    this.evidence = const AiChatUserContextEvidence(),
  });

  final String text;
  final AppLanguage language;
  final bool isEnglish;
  final AiChatUserContextEvidence evidence;
}

class AiChatContextBuilder {
  const AiChatContextBuilder();

  String buildApprovedPlanExecutionContext({
    required String userText,
    required AiChatMessageRecord planMessage,
    required AppLanguage language,
  }) => approved_plan.buildApprovedPlanExecutionContext(
    userText: userText,
    planMessage: planMessage,
    language: language,
  );

  String buildUserContextText(AiChatUserContextRequest request) {
    final text = request.text;
    final language = request.language;
    final isEnglish = request.isEnglish;
    final selectedConnections = request.evidence.selectedConnections;
    final ragChunks = request.evidence.ragChunks;
    final approvedPlanMessage = request.evidence.approvedPlanMessage;
    final serverInfos = selectedConnections
        .map(
          (connection) =>
              '- ${connection.name} (id: ${connection.id}, host: ${connection.username}@${connection.host}:${connection.port})',
        )
        .toList(growable: false);
    return ChatContextAssembler.buildUserContextText(
      ChatUserContextTextRequest(
        userText: text,
        isEnglish: isEnglish,
        language: language,
        supplements: ChatUserContextSupplements(
          serverInfos: serverInfos,
          ragChunks: ragChunks,
          approvedPlanMessage: approvedPlanMessage,
        ),
      ),
    );
  }

  String buildAssistantContextText(
    String text, {
    List<AiMessageTrace> traces = const [],
  }) => ChatContextAssembler.buildAssistantContextText(text, traces: traces);
}
