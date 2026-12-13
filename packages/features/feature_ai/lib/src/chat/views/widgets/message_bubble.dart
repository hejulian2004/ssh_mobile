import 'dart:convert';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:gpt_markdown/gpt_markdown.dart';

import 'package:feature_ai/src/chat/viewmodels/ai_chat_viewmodel.dart';
import 'package:feature_playbook/feature_playbook.dart';
import 'package:feature_ai/src/domain/ai_compat.dart';
import 'ai_strings.dart';
import 'package:feature_ai/src/agent/plan_execution_controller.dart';
import 'package:app_ui/app_ui.dart';
import 'package:feature_ai/src/chat/pages/agent_trace_debug_page.dart';
import 'trace_panel.dart';
import 'message_attachments_wrap.dart';

import '../llm_chat_screen.dart'; // For AiStrings/AiStrings extensions

part 'message_run_summary.dart';
part 'message_trace_link.dart';
part 'message_edit_dialog.dart';
part 'message_markdown_body.dart';
part 'message_actions.dart';
part 'message_todo_panel.dart';

class MessageBubble extends StatelessWidget {
  final String chatId;
  final int index;
  final AiChatMessageRecord message;
  final ValueListenable<String>? streamingTextListenable;
  final ValueListenable<String>? streamingStatusListenable;
  final bool canAct;
  final VoidCallback? onEditUser;
  final VoidCallback? onRegenerate;
  final VoidCallback? onBranch;
  final VoidCallback? onContinueTimeout;
  final VoidCallback? onRevisePlan;

  const MessageBubble({
    super.key,
    required this.chatId,
    required this.index,
    required this.message,
    this.streamingTextListenable,
    this.streamingStatusListenable,
    this.canAct = false,
    this.onEditUser,
    this.onRegenerate,
    this.onBranch,
    this.onContinueTimeout,
    this.onRevisePlan,
  });

  /// 从最近的运行记录判断是否需要展示中止提示。
  bool get _executionStopped {
    for (final trace in message.traces.reversed) {
      if (trace.kind == 'agent_run_summary') {
        final data = _AgentRunInlineData._decodeSummaryMap(trace.content);
        if (data == null) continue;
        return const {
          'approvalRejected',
          'approvalUnavailable',
          'budgetAuditRejected',
          'loopGuardBlocked',
          'planModeBlocked',
          'planExecutionBlocked',
        }.contains(data['finalOutcome'] ?? data['outcome']);
      }
      if (const {
        'approval_rejected',
        'tool_blocked',
        'budget_rejected',
      }.contains(trace.kind))
        return true;
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final viewModel = context.watch<AiChatViewModel>();
    final language = context.select<AppSettings, AppLanguage>(
      (settings) => settings.language,
    );
    final strings = AiStrings(language);

    final colorScheme = Theme.of(context).colorScheme;
    final diagnostics = context.select<AppSettings, bool>(
      (settings) => settings.developerMode,
    );
    final isUser = message.role == 'user';
    final isError = message.role == 'error';
    final isAssistant = !isUser && !isError;
    final canCopyAssistant = isAssistant && message.text.trim().isNotEmpty;
    final (runId, statsText, showLedger) = _ledgerDetails(
      diagnostics,
      isAssistant,
    );
    final hasRun = runId.isNotEmpty;
    final bubble = Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 760),
        child: SizedBox(
          width: double.infinity,
          child: Column(
            crossAxisAlignment: isUser
                ? CrossAxisAlignment.end
                : CrossAxisAlignment.start,
            children: [
              if (isUser || isError)
                _userOrError(context, strings, diagnostics)
              else if (streamingTextListenable != null ||
                  message.text.trim().isNotEmpty ||
                  message.todoSteps.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.xs,
                  ),
                  child: _AssistantMarkdownBody(
                    text: message.text,
                    progress: switch (message.traces.lastOrNull?.kind) {
                      'tool_request' => strings.runningTools,
                      'tool_result' => strings.reviewingResults,
                      _ => null,
                    },
                    streamingTextListenable: streamingTextListenable,
                    streamingStatusListenable: streamingStatusListenable,
                  ),
                ),
              if (showLedger)
                Padding(
                  padding: const EdgeInsets.only(top: AppSpacing.sm),
                  child: _buildRunLedger(
                    context,
                    strings,
                    viewModel,
                    statsText,
                  ),
                ),
              if (!diagnostics && isAssistant && message.todoSteps.isNotEmpty)
                _taskSteps(strings, viewModel),
              if (!diagnostics && isAssistant && _executionStopped)
                Padding(
                  padding: AppSpacing.insetsSm,
                  child: Text(
                    strings.safetyStop,
                    style: context.typography.bodyMedium.copyWith(
                      color: colorScheme.error,
                    ),
                  ),
                ),
              if (diagnostics && isError && hasRun) ...[
                AgentRunInlineSummary(message: message),
                _AgentTraceLink(chatId: chatId, runId: runId, message: message),
              ],
              if (_showActions(canCopyAssistant))
                MessageActions(
                  message: (
                    isUser: isUser,
                    isError: isError,
                    assistantText: isAssistant ? message.text : null,
                  ),
                  commands: (
                    onEditUser: onEditUser,
                    onRegenerate: onRegenerate,
                    onBranch: onBranch,
                    onContinueTimeout: onContinueTimeout,
                  ),
                  groupSecondaryActions: true,
                ),
              const SizedBox(height: AppSpacing.md),
            ],
          ),
        ),
      ),
    );
    if (MediaQuery.disableAnimationsOf(context)) return bubble;
    return bubble
        .animate(
          key: ValueKey(
            'msg-animate-${message.createdAt.microsecondsSinceEpoch}',
          ),
        )
        .fade(duration: 150.ms);
  }

  /// Only diagnostic mode exposes run identifiers and accounting details.
  (String, String?, bool) _ledgerDetails(bool diagnostics, bool isAssistant) {
    final runId = message.agentRunId?.trim() ?? '';
    final hasRun = runId.isNotEmpty;
    final statsText = diagnostics && isAssistant && message.totalTokens != null
        ? _messageStats(message)
        : null;
    final showLedger =
        diagnostics &&
        isAssistant &&
        (hasRun ||
            message.traces.isNotEmpty ||
            message.todoSteps.isNotEmpty ||
            statsText != null);

    return (runId, statsText, showLedger);
  }

  /// Hide empty action bars and prevent edits while sending.
  bool _showActions(bool canCopyAssistant) =>
      canAct &&
      ((onEditUser != null && message.text.isEmpty) ||
          onRegenerate != null ||
          onBranch != null ||
          onContinueTimeout != null ||
          canCopyAssistant);

  /// Provider details remain private outside diagnostic mode.
  Widget _userOrError(
    BuildContext context,
    AiStrings strings,
    bool diagnostics,
  ) {
    final isUser = message.role == 'user';
    final isError = message.role == 'error';
    final colorScheme = Theme.of(context).colorScheme;
    return _HoverEdit(
      onEdit: canAct && isUser && message.text.isNotEmpty ? onEditUser : null,
      label: strings.editAndResend,
      child: Container(
        margin: const EdgeInsets.only(bottom: AppSpacing.xs),
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.lg,
          vertical: AppSpacing.md,
        ),
        decoration: BoxDecoration(
          color: isError
              ? colorScheme.error.withValues(alpha: 0.07)
              : colorScheme.surfaceContainerHigh,
          borderRadius: isError
              ? BorderRadius.circular(AppTheme.radiusMedium)
              : BorderRadiusDirectional.only(
                  topStart: const Radius.circular(AppTheme.radiusLarge),
                  topEnd: const Radius.circular(AppTheme.radiusLarge),
                  bottomStart: const Radius.circular(AppTheme.radiusLarge),
                  bottomEnd: const Radius.circular(AppTheme.radiusSmall),
                ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (isUser && message.attachments.isNotEmpty)
              MessageAttachmentsWrap(
                attachments: message.attachments,
                isEnglish: strings.language == AppLanguage.en,
              ),
            if (isError)
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.error_outline, color: colorScheme.error, size: 20),
                  const SizedBox(width: AppSpacing.sm),
                  Flexible(
                    child: SelectableText(
                      diagnostics
                          ? message.text
                          : strings.requestFailure(message.text),
                      style: TextStyle(
                        color: colorScheme.onSurface,
                        height: 1.4,
                      ),
                    ),
                  ),
                ],
              )
            else if (message.text.isNotEmpty)
              SelectableText(
                message.text,
                contextMenuBuilder: (context, state) =>
                    AdaptiveTextSelectionToolbar.buttonItems(
                      anchors: state.contextMenuAnchors,
                      buttonItems: [
                        if (canAct && onEditUser != null)
                          ContextMenuButtonItem(
                            label: strings.editAndResend,
                            onPressed: () {
                              state.hideToolbar();
                              onEditUser!();
                            },
                          ),
                        ...state.contextMenuButtonItems,
                      ],
                    ),
                style: TextStyle(color: colorScheme.onSurface, height: 1.4),
              ),
          ],
        ),
      ),
    );
  }

  /// Resolve server display names without exposing connection details.
  Widget _taskSteps(AiStrings strings, AiChatViewModel viewModel) =>
      ChatTodoPanel(
        message: message,
        strings: strings,
        serverDisplayNameFor: (connectionId) =>
            viewModel.getConnection(connectionId)?.name,
        onRetryStep: viewModel.retryTodoStep,
        onSkipStep: viewModel.skipTodoStep,
        onRevisePlan: onRevisePlan,
      );

  /// Agent 运行台账：一次运行只有一个带描边的表面，内部段落以发丝线分隔。
  Widget _buildRunLedger(
    BuildContext context,
    AiStrings strings,
    AiChatViewModel viewModel,
    String? statsText,
  ) {
    final runId = message.agentRunId?.trim() ?? '';
    final hasRun = runId.isNotEmpty;
    final colorScheme = Theme.of(context).colorScheme;
    final sections = <Widget>[];

    void addSection(Widget section) {
      if (sections.isNotEmpty) {
        sections.add(
          Container(
            height: 1,
            color: colorScheme.outlineVariant.withValues(alpha: 0.4),
          ),
        );
      }
      sections.add(section);
    }

    if (hasRun) {
      addSection(AgentRunInlineSummary(message: message));
    }
    if (message.todoSteps.isNotEmpty) {
      addSection(_taskSteps(strings, viewModel));
    }
    if (message.traces.isNotEmpty) {
      addSection(
        TracePanel(
          traces: message.traces,
          storageKey: 'trace-panel-${message.createdAt.microsecondsSinceEpoch}',
        ),
      );
    }
    final footer = _buildLedgerFooter(context, hasRun, runId, statsText);
    if (footer != null) {
      addSection(footer);
    }

    return Material(
      color: colorScheme.surfaceContainerHighest.withValues(alpha: 0.26),
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppTheme.radiusMedium),
        side: BorderSide(
          color: colorScheme.outlineVariant.withValues(alpha: 0.5),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: sections,
      ),
    );
  }

  /// 台账页脚：轨迹入口与 token 统计合并为一行元信息。
  Widget? _buildLedgerFooter(
    BuildContext context,
    bool hasRun,
    String runId,
    String? statsText,
  ) {
    if (!hasRun && statsText == null) return null;
    final colorScheme = Theme.of(context).colorScheme;
    final typography = context.typography;
    final link = hasRun
        ? _AgentTraceLink(chatId: chatId, runId: runId, message: message)
        : null;
    final stats = statsText == null
        ? null
        : Expanded(
            child: Padding(
              padding: const EdgeInsets.only(right: AppSpacing.md),
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Text(
                  statsText,
                  maxLines: 1,
                  style: typography.caption.copyWith(
                    color: colorScheme.onSurfaceVariant.withValues(alpha: 0.72),
                  ),
                ),
              ),
            ),
          );
    return Padding(
      padding: const EdgeInsets.only(top: 2, bottom: 2),
      child: Row(
        children: [
          if (link != null) Flexible(child: link),
          if (link != null && stats != null)
            const SizedBox(width: AppSpacing.sm),
          if (stats != null) stats,
        ],
      ),
    );
  }

  String _messageStats(AiChatMessageRecord message) {
    final parts = <String>[];
    if (message.totalTokens != null) {
      parts.add(
        '${message.tokenUsageEstimated == true ? 'est.' : 'API'} tokens ${message.totalTokens}',
      );
    }
    if (message.promptTokens != null || message.completionTokens != null) {
      parts.add(
        'in ${message.promptTokens ?? '-'} / out ${message.completionTokens ?? '-'}',
      );
    }
    if (message.elapsedMs != null &&
        message.agentRunId?.trim().isNotEmpty != true) {
      parts.add('time ${_formatElapsed(message.elapsedMs!)}');
    }
    if (message.promptCacheHitTokens != null ||
        message.promptCacheMissTokens != null) {
      parts.add(
        'cache ${message.promptCacheHitTokens ?? 0}/${message.promptCacheMissTokens ?? 0}',
      );
    }
    if (message.reasoningTokens != null && message.reasoningTokens! > 0) {
      parts.add('reasoning ${message.reasoningTokens}');
    }
    return parts.join(' · ');
  }

  String _formatElapsed(int ms) {
    if (ms < 1000) return '${ms}ms';
    return '${(ms / 1000).toStringAsFixed(1)}s';
  }
}
