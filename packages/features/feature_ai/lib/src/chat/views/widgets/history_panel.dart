part of '../llm_chat_screen.dart';

final _kPlaceholderChatRecords = List.generate(
  4,
  (i) => AiChatRecord(
    id: 'placeholder-chat-$i',
    title: 'Chat Session Title Placeholder ${i + 1}',
    model: 'gpt-4o',
    messages: const [],
    createdAt: DateTime(2026, 9, 1),
    updatedAt: DateTime(2026, 9, 1),
  ),
);

class HistoryPanel extends StatefulWidget {
  final List<AiChatRecord> chats;
  final String? activeChatId;
  final bool loading;
  final AiStrings strings;
  final String Function(DateTime time) formatTime;
  final VoidCallback onClose;
  final VoidCallback onNewChat;
  final ValueChanged<String> onSelectChat;
  final Future<void> Function(AiChatRecord chat) onDeleteChat;
  final Future<Set<String>> Function(
    String query, {
    required bool Function() isCurrent,
  })
  search;

  const HistoryPanel({
    super.key,
    required this.chats,
    required this.activeChatId,
    required this.loading,
    required this.strings,
    required this.formatTime,
    required this.onClose,
    required this.onNewChat,
    required this.onSelectChat,
    required this.onDeleteChat,
    required this.search,
  });

  @override
  State<HistoryPanel> createState() => _HistoryPanelState();
}

class _HistoryPanelState extends State<HistoryPanel> {
  final TextEditingController _searchController = TextEditingController();
  String _searchQuery = '';
  Set<String> _matchedIds = const {};
  Timer? _searchDebounce;
  bool _searching = false;
  int _searchGeneration = 0;

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  List<AiChatRecord> get _filteredChats {
    if (_searchQuery.isEmpty) return widget.chats;
    final query = _searchQuery.toLowerCase();
    return widget.chats
        .where(
          (chat) =>
              _matchedIds.contains(chat.id) ||
              chat.title.toLowerCase().contains(query),
        )
        .toList();
  }

  void _changeSearch(String value) {
    _searchDebounce?.cancel();
    final generation = ++_searchGeneration;
    setState(() {
      _searchQuery = value;
      _matchedIds = const {};
      _searching = value.isNotEmpty;
    });
    if (value.isEmpty) return;
    _searchDebounce = Timer(const Duration(milliseconds: 180), () async {
      bool isCurrent() => mounted && generation == _searchGeneration;
      Set<String> matches = const {};
      try {
        matches = await widget.search(value, isCurrent: isCurrent);
      } catch (error, stackTrace) {
        AppLogService.instance.error(
          'Failed to search AI chat history',
          error: error,
          stackTrace: stackTrace,
        );
      }
      if (!isCurrent()) return;
      setState(() {
        _matchedIds = matches;
        _searching = false;
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final filtered = _filteredChats;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 8, 8),
          child: Row(
            children: [
              IconButton(
                tooltip: widget.strings.close,
                icon: const Icon(Icons.close_rounded),
                onPressed: widget.onClose,
              ),
              Expanded(
                child: Text(
                  widget.strings.history,
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              IconButton(
                tooltip: widget.strings.newChat,
                icon: const Icon(Icons.add_rounded),
                onPressed: widget.onNewChat,
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: TextField(
            controller: _searchController,
            onChanged: _changeSearch,
            decoration: InputDecoration(
              hintText: widget.strings.language == AppLanguage.en
                  ? 'Search history'
                  : '搜索历史记录',
              prefixIcon: const Icon(Icons.search_rounded, size: 20),
              suffixIcon: _searchQuery.isNotEmpty
                  ? IconButton(
                      icon: const Icon(Icons.clear_rounded, size: 18),
                      onPressed: () {
                        _searchController.clear();
                        _changeSearch('');
                      },
                    )
                  : null,
              isDense: true,
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 12,
                vertical: 8,
              ),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(8),
              ),
            ),
          ),
        ),
        Expanded(
          child: widget.loading || _searching
              ? AppSkeletonizer(
                  enabled: true,
                  semanticsLabel: widget.strings.loading,
                  child: ListView.separated(
                    physics: const NeverScrollableScrollPhysics(),
                    itemCount: _kPlaceholderChatRecords.length,
                    separatorBuilder: (_, _) => const Divider(height: 1),
                    itemBuilder: (context, index) {
                      final chat = _kPlaceholderChatRecords[index];
                      return ListTile(
                        leading: const Icon(Icons.chat_bubble_outline_rounded),
                        title: OverflowScrollText(
                          chat.title,
                          selectable: false,
                          maxLines: 1,
                        ),
                        subtitle: OverflowScrollText(
                          widget.formatTime(chat.updatedAt),
                          selectable: false,
                          maxLines: 1,
                          style: TextStyle(
                            fontSize: 12,
                            color: colorScheme.onSurface.withValues(
                              alpha: 0.58,
                            ),
                          ),
                        ),
                        trailing: const Icon(Icons.delete_outline),
                      );
                    },
                  ),
                )
              : filtered.isEmpty
              ? Center(
                  child: Text(
                    _searchQuery.isNotEmpty
                        ? (widget.strings.language == AppLanguage.en
                              ? 'No results'
                              : '无搜索结果')
                        : (widget.strings.language == AppLanguage.en
                              ? 'No history'
                              : '暂无历史记录'),
                    style: TextStyle(color: colorScheme.onSurfaceVariant),
                  ),
                )
              : ListView.separated(
                  itemCount: filtered.length,
                  separatorBuilder: (_, _) => const Divider(height: 1),
                  itemBuilder: (context, index) {
                    final chat = filtered[index];
                    final selected = chat.id == widget.activeChatId;
                    return ListTile(
                      key: ValueKey<String>('history-chat-${chat.id}'),
                      selected: selected,
                      leading: Icon(
                        selected
                            ? Icons.chat_bubble_rounded
                            : Icons.chat_bubble_outline_rounded,
                        color: selected ? colorScheme.primary : null,
                      ),
                      title: OverflowScrollText(
                        chat.title,
                        selectable: false,
                        maxLines: 1,
                      ),
                      subtitle: OverflowScrollText(
                        widget.formatTime(chat.updatedAt),
                        selectable: false,
                        maxLines: 1,
                        style: TextStyle(
                          fontSize: 12,
                          color: colorScheme.onSurface.withValues(alpha: 0.58),
                        ),
                      ),
                      trailing: IconButton(
                        tooltip: widget.strings.delete,
                        icon: const Icon(Icons.delete_outline),
                        onPressed: () => widget.onDeleteChat(chat),
                      ),
                      onTap: () => widget.onSelectChat(chat.id),
                    );
                  },
                ),
        ),
      ],
    );
  }
}
