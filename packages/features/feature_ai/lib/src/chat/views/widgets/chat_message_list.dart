part of '../llm_chat_screen.dart';

class _ChatMessageList extends StatelessWidget {
  final ({
    ScrollController scrollController,
    ValueChanged<ScrollMetrics> onUserScroll,
  })
  scroll;
  final ({
    TextEditingController inputController,
    ValueChanged<String> onSuggestionSelected,
  })
  starter;
  final ({
    void Function(int index) onEditUser,
    void Function(int index) onRegenerate,
    void Function(int index) onBranch,
  })
  edits;
  final ({
    VoidCallback onContinueTimeout,
    void Function(AiChatRecord chat) onRevisePlan,
  })
  recovery;
  const _ChatMessageList({
    required this.scroll,
    required this.starter,
    required this.edits,
    required this.recovery,
  });

  bool _isTimeoutError(String text) {
    final lower = text.toLowerCase();
    return lower.contains('timeout') || text.contains('超时');
  }

  @override
  Widget build(BuildContext context) {
    final language = context.select<AppSettings, AppLanguage>(
      (settings) => settings.language,
    );
    final strings = AiStrings(language);

    final (cloud, start) = context.select<AiChatViewModel, (bool, int)>(
      (vm) => (
        vm.activeChat?.cloudExecution ?? false,
        vm.activeChat?.contextStart ?? 0,
      ),
    );
    return Selector<AiChatViewModel, _ChatMessagesSnapshot>(
      selector: (context, vm) {
        final activeChat = vm.activeChat!;
        return _ChatMessagesSnapshot(
          chatId: activeChat.id,
          messages: activeChat.messages,
          sending: vm.sending,
        );
      },
      builder: (context, snapshot, child) {
        final viewModel = context.read<AiChatViewModel>();

        return TweenAnimationBuilder<double>(
          key: ValueKey('chat-body-${snapshot.chatId}'),
          tween: Tween(begin: 0, end: 1),
          duration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : const Duration(milliseconds: 150),
          curve: Curves.easeOutCubic,
          builder: (context, value, child) {
            return Opacity(opacity: value, child: child);
          },
          child: NotificationListener<ScrollNotification>(
            onNotification: (notification) {
              if (notification.metrics.axis == Axis.vertical &&
                  (notification is UserScrollNotification ||
                      notification is ScrollEndNotification)) {
                scroll.onUserScroll(notification.metrics);
              }
              return false;
            },
            child: snapshot.messages.isEmpty
                ? LayoutBuilder(
                    builder: (context, constraints) =>
                        _buildEmptyList(context, constraints, strings),
                  )
                : ListView.builder(
                    controller: scroll.scrollController,
                    scrollCacheExtent: const ScrollCacheExtent.pixels(900.0),
                    padding: const EdgeInsets.fromLTRB(12, 12, 12, 18),
                    itemCount: snapshot.messages.length + (start > 0 ? 1 : 0),
                    itemBuilder: (context, position) {
                      final boundary = start.clamp(0, snapshot.messages.length);
                      if (boundary > 0 && position == boundary) {
                        return Center(
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 760),
                            child: Padding(
                              padding: AppSpacing.insetsSm,
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  const Expanded(child: Divider()),
                                  Flexible(
                                    flex: 4,
                                    child: Padding(
                                      padding: AppSpacing.insetsSm,
                                      child: Text(
                                        cloud
                                            ? strings.cloudDivider
                                            : strings.localBoundary,
                                        textAlign: TextAlign.center,
                                        style: Theme.of(
                                          context,
                                        ).textTheme.bodySmall,
                                      ),
                                    ),
                                  ),
                                  const Expanded(child: Divider()),
                                ],
                              ),
                            ),
                          ),
                        );
                      }
                      final index = boundary > 0 && position > boundary
                          ? position - 1
                          : position;
                      final canRewrite = !cloud && index >= boundary;
                      return _messageRow(
                        viewModel,
                        snapshot,
                        index,
                        canRewrite,
                      );
                    },
                  ),
          ),
        );
      },
    );
  }

  /// Streaming updates stay keyed to the message, never to a boundary divider.
  Widget _messageRow(
    AiChatViewModel viewModel,
    _ChatMessagesSnapshot snapshot,
    int index,
    bool canRewrite,
  ) {
    final message = snapshot.messages[index];
    final streamingTextListenable = viewModel.streamingTextFor(
      snapshot.chatId,
      message,
    );
    final streamingStatusListenable = viewModel.streamingStatusFor(
      snapshot.chatId,
      message,
    );

    return RepaintBoundary(
      key: ValueKey(
        '${message.role}-${message.createdAt.microsecondsSinceEpoch}',
      ),
      child: MessageBubble(
        chatId: snapshot.chatId,
        index: index,
        message: message,
        streamingTextListenable: streamingTextListenable,
        streamingStatusListenable: streamingStatusListenable,
        canAct: !snapshot.sending,
        onEditUser: canRewrite && message.role == 'user'
            ? () => edits.onEditUser(index)
            : null,
        onRegenerate: canRewrite && message.role == 'assistant'
            ? () => edits.onRegenerate(index)
            : null,
        onBranch: message.role == 'assistant'
            ? () => edits.onBranch(index)
            : null,
        onContinueTimeout:
            canRewrite &&
                message.role == 'error' &&
                index == snapshot.messages.length - 1 &&
                _isTimeoutError(message.text)
            ? recovery.onContinueTimeout
            : null,
        onRevisePlan: () => recovery.onRevisePlan(viewModel.activeChat!),
      ),
    );
  }

  Widget _buildEmptyList(
    BuildContext context,
    BoxConstraints constraints,
    AiStrings strings,
  ) {
    final minimumHeight = (constraints.maxHeight - 30).clamp(
      0.0,
      double.infinity,
    );
    return ListView(
      controller: scroll.scrollController,
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 18),
      children: [
        ConstrainedBox(
          constraints: BoxConstraints(minHeight: minimumHeight),
          child: Align(
            alignment: const Alignment(0, -0.15),
            child: ValueListenableBuilder<TextEditingValue>(
              valueListenable: starter.inputController,
              builder: (_, value, child) =>
                  value.text.trim().isEmpty ? child! : const SizedBox.shrink(),
              child: _ChatStarterSuggestions(
                strings: strings,
                onSelected: starter.onSuggestionSelected,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _ChatStarterSuggestions extends StatelessWidget {
  const _ChatStarterSuggestions({
    required this.strings,
    required this.onSelected,
  });

  final AiStrings strings;
  final ValueChanged<String> onSelected;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final starters = [
      (
        Icons.monitor_heart_outlined,
        strings.checkServersSuggestion,
        strings.checkServersPrompt,
      ),
      (
        Icons.article_outlined,
        strings.reviewLogsSuggestion,
        strings.reviewLogsPrompt,
      ),
      (
        Icons.description_outlined,
        strings.remoteFileSuggestion,
        strings.remoteFilePrompt,
      ),
    ];
    return ConstrainedBox(
      key: const ValueKey('chat-task-starters'),
      constraints: const BoxConstraints(maxWidth: 480),
      child: Padding(
        padding: AppSpacing.insetsLg,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.terminal_rounded, color: colors.primary, size: 32),
            const SizedBox(height: AppSpacing.md),
            Text(
              strings.welcomeTitle,
              style: theme.textTheme.headlineSmall?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
            Text(
              strings.welcome,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: AppSpacing.xl),
            Material(
              color: colors.surface,
              clipBehavior: Clip.antiAlias,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(AppTheme.radiusLarge),
                side: BorderSide(color: colors.outlineVariant),
              ),
              child: Column(
                children: [
                  for (final (icon, label, prompt) in starters) ...[
                    if (icon != starters.first.$1)
                      Divider(
                        height: 1,
                        indent: AppSpacing.xxl + AppSpacing.lg,
                        color: colors.outlineVariant,
                      ),
                    InkWell(
                      onTap: () => onSelected(prompt),
                      child: Padding(
                        padding: AppSpacing.insetsLg,
                        child: Row(
                          children: [
                            Icon(icon, size: 20, color: colors.primary),
                            const SizedBox(width: AppSpacing.md),
                            Expanded(
                              child: Text(
                                label,
                                style: theme.textTheme.titleSmall,
                              ),
                            ),
                            const SizedBox(width: AppSpacing.sm),
                            Icon(
                              Icons.south_east_rounded,
                              size: 18,
                              color: colors.onSurfaceVariant,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
