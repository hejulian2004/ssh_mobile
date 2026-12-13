part of 'message_bubble.dart';

class MessageActions extends StatelessWidget {
  final bool groupSecondaryActions;

  final ({bool isUser, bool isError, String? assistantText}) message;
  final ({
    VoidCallback? onEditUser,
    VoidCallback? onRegenerate,
    VoidCallback? onBranch,
    VoidCallback? onContinueTimeout,
  })
  commands;
  const MessageActions({
    required this.message,
    this.commands = const (
      onEditUser: null,
      onRegenerate: null,
      onBranch: null,
      onContinueTimeout: null,
    ),
    super.key,
    this.groupSecondaryActions = false,
  });

  @override
  Widget build(BuildContext context) {
    final strings = AiStrings(context.read<AppSettings>().language);
    final copyText = message.assistantText?.trim().isNotEmpty == true
        ? message.assistantText!.trim()
        : null;
    final group =
        groupSecondaryActions && copyText != null && commands.onBranch != null;
    final buttonSize = groupSecondaryActions ? 40.0 : 32.0;
    final children = <Widget>[
      if (copyText != null)
        _actionButton(
          context,
          tooltip: strings.copyReply,
          icon: Icons.content_copy_rounded,
          onPressed: () => _copyAssistantText(context, copyText, strings),
        ),
      if (copyText != null && !group)
        _actionButton(
          context,
          tooltip: strings.selectAndCopy,
          icon: Icons.select_all_rounded,
          onPressed: () => _showSelectableCopySheet(context, copyText, strings),
        ),
      if (commands.onEditUser != null)
        _actionButton(
          context,
          tooltip: strings.editAndResend,
          icon: Icons.edit_outlined,
          onPressed: commands.onEditUser,
        ),
      if (!group && commands.onRegenerate != null)
        _actionButton(
          context,
          tooltip: strings.regenerate,
          icon: Icons.refresh_rounded,
          onPressed: commands.onRegenerate,
        ),
      if (group)
        SizedBox.square(
          dimension: buttonSize,
          child: PopupMenuButton<String>(
            tooltip: strings.moreReplyActions,
            icon: const Icon(Icons.more_horiz_rounded, size: 18),
            position: PopupMenuPosition.under,
            onSelected: (action) {
              if (action == 'select') {
                _showSelectableCopySheet(context, copyText, strings);
              } else if (action == 'regenerate') {
                commands.onRegenerate?.call();
              } else if (action == 'branch') {
                commands.onBranch?.call();
              }
            },
            itemBuilder: (_) => [
              PopupMenuItem(
                value: 'select',
                child: Text(strings.selectAndCopy),
              ),
              if (commands.onRegenerate != null)
                PopupMenuItem(
                  value: 'regenerate',
                  child: Text(strings.regenerate),
                ),
              PopupMenuItem(value: 'branch', child: Text(strings.createBranch)),
            ],
          ),
        )
      else if (commands.onBranch != null)
        _actionButton(
          context,
          tooltip: strings.createBranch,
          icon: Icons.call_split_rounded,
          onPressed: commands.onBranch,
        ),
      if (commands.onContinueTimeout != null)
        _actionButton(
          context,
          tooltip: strings.continue_,
          icon: Icons.play_arrow_rounded,
          onPressed: commands.onContinueTimeout,
        ),
    ];
    return LayoutBuilder(
      builder: (context, constraints) {
        final desiredWidth = children.length * buttonSize;
        final availableWidth = constraints.maxWidth.isFinite
            ? constraints.maxWidth
            : desiredWidth;
        final maxActionsWidth = availableWidth < buttonSize
            ? availableWidth
            : desiredWidth.clamp(buttonSize, availableWidth);
        return Padding(
          padding: const EdgeInsets.only(left: 2, right: 2, bottom: 2),
          child: Align(
            alignment: message.isUser && !message.isError
                ? Alignment.centerRight
                : Alignment.centerLeft,
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: maxActionsWidth),
              child: Wrap(children: children),
            ),
          ),
        );
      },
    );
  }

  Future<void> _copyAssistantText(
    BuildContext context,
    String text,
    AiStrings strings,
  ) async {
    await Clipboard.setData(ClipboardData(text: text));
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(strings.replyCopied),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  Future<void> _showSelectableCopySheet(
    BuildContext context,
    String text,
    AiStrings strings,
  ) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetContext) {
        final colorScheme = Theme.of(sheetContext).colorScheme;
        final maxHeight = MediaQuery.sizeOf(sheetContext).height * 0.78;
        return SafeArea(
          child: SizedBox(
            height: maxHeight,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          strings.selectAndCopy,
                          style: Theme.of(sheetContext).textTheme.titleMedium
                              ?.copyWith(fontWeight: FontWeight.w800),
                        ),
                      ),
                      IconButton(
                        tooltip: strings.copyAll,
                        icon: const Icon(Icons.content_copy_rounded),
                        onPressed: () =>
                            _copyAssistantText(sheetContext, text, strings),
                      ),
                      IconButton(
                        tooltip: strings.close,
                        icon: const Icon(Icons.close_rounded),
                        onPressed: () => Navigator.pop(sheetContext),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Expanded(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: colorScheme.surfaceContainerHighest.withValues(
                          alpha: 0.36,
                        ),
                        borderRadius: BorderRadius.circular(
                          AppTheme.radiusSmall,
                        ),
                        border: Border.all(
                          color: colorScheme.outlineVariant.withValues(
                            alpha: 0.72,
                          ),
                        ),
                      ),
                      child: Scrollbar(
                        child: SingleChildScrollView(
                          padding: const EdgeInsets.all(12),
                          child: SelectableText(
                            text,
                            style: TextStyle(
                              color: colorScheme.onSurface,
                              height: 1.38,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _actionButton(
    BuildContext context, {
    required String tooltip,
    required IconData icon,
    required VoidCallback? onPressed,
  }) {
    final colorScheme = Theme.of(context).colorScheme;
    return SizedBox(
      width: groupSecondaryActions ? 40 : 32,
      height: groupSecondaryActions ? 40 : 32,
      child: IconButton(
        tooltip: tooltip,
        padding: EdgeInsets.zero,
        iconSize: groupSecondaryActions ? 17 : 15,
        color: colorScheme.onSurfaceVariant,
        icon: Icon(icon),
        onPressed: onPressed,
      ),
    );
  }
}

class _HoverEdit extends StatefulWidget {
  final Widget child;
  final String label;
  final VoidCallback? onEdit;
  const _HoverEdit({
    required this.child,
    required this.label,
    required this.onEdit,
  });

  /// 每个气泡独立保存悬停状态。
  @override
  State<_HoverEdit> createState() => _HoverEditState();
}

class _HoverEditState extends State<_HoverEdit> {
  bool _hovered = false;

  /// 按悬停和焦点状态展示编辑入口，保持内容区域稳定。
  @override
  Widget build(BuildContext context) {
    if (widget.onEdit == null) return widget.child;
    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox.square(
            dimension: 40,
            child: _hovered
                ? IconButton(
                    icon: const Icon(Icons.edit_outlined, size: 18),
                    tooltip: widget.label,
                    onPressed: widget.onEdit,
                  )
                : null,
          ),
          Flexible(child: widget.child),
        ],
      ),
    );
  }
}
