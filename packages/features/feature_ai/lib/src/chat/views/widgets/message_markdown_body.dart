part of 'message_bubble.dart';

final RegExp _playbookFencePattern = RegExp(
  r'```playbook\s*\{[\s\S]*?\}\s*```',
);

class _AssistantMarkdownBody extends StatefulWidget {
  final String text;
  final String? progress;
  final ValueListenable<String>? streamingTextListenable;
  final ValueListenable<String>? streamingStatusListenable;

  const _AssistantMarkdownBody({
    required this.text,
    this.progress,
    this.streamingTextListenable,
    this.streamingStatusListenable,
  });

  @override
  State<_AssistantMarkdownBody> createState() => _AssistantMarkdownBodyState();
}

class _AssistantMarkdownBodyState extends State<_AssistantMarkdownBody> {
  static const _minimumBlockLength = 512;
  final List<Widget> _completedBlocks = [];
  String _previous = '';
  int _parsedThrough = 0;
  TextStyle? _style;
  AppLanguage? _language;

  Widget _markdown(String value, AppLanguage language, TextStyle style) {
    final display = value.replaceAll(
      _playbookFencePattern,
      language == AppLanguage.en
          ? '\n\n*📋 Operational plan steps generated below. Please select a target server first, then execute step-by-step:*'
          : '\n\n*📋 规划的运维步骤已在下方可视化生成，请先选择目标服务器后点击运行：*',
    );
    return GptMarkdown(
      display.isEmpty ? '...' : display,
      style: style,
      html: false,
    );
  }

  Widget _body(BuildContext context, String value, {required bool streaming}) {
    final style = context.typography.body.copyWith(
      fontFamily: Theme.of(context).textTheme.bodyMedium?.fontFamily,
      height: 1.55,
    );
    final language = context.read<AppSettings>().language;
    if (_style != style ||
        _language != language ||
        !value.startsWith(_previous)) {
      _completedBlocks.clear();
      _parsedThrough = 0;
      _style = style;
      _language = language;
    }
    _previous = value;
    for (final end in markdownBlockEnds(
      value,
      start: _parsedThrough,
      minimumLength: _minimumBlockLength,
    )) {
      // A subsequent line can continue a list or indented block.
      if (streaming && value.indexOf('\n', end) < 0) break;
      _completedBlocks.add(
        _markdown(value.substring(_parsedThrough, end), language, style),
      );
      _parsedThrough = end;
    }
    final tail = value.substring(_parsedThrough);
    if (_completedBlocks.isEmpty) return _markdown(tail, language, style);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final block in _completedBlocks)
          Padding(padding: const EdgeInsets.only(bottom: 8), child: block),
        if (tail.trim().isNotEmpty) _markdown(tail, language, style),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final diagnostics = context.select<AppSettings, bool>(
      (s) => s.developerMode,
    );
    final strings = AiStrings(
      context.select<AppSettings, AppLanguage>((s) => s.language),
    );
    final listenable = widget.streamingTextListenable;
    if (listenable == null) {
      if (widget.text.trim().isEmpty) return Text(strings.interruptedReply);
      return _body(context, widget.text, streaming: false);
    }
    return ValueListenableBuilder<String>(
      valueListenable: listenable,
      builder: (context, value, _) {
        final display = value.isEmpty ? widget.text : value;
        final hasText = display.trim().isNotEmpty;
        return ValueListenableBuilder<String>(
          valueListenable:
              widget.streamingStatusListenable ?? emptyStringListenable,
          child: hasText ? _body(context, display, streaming: true) : null,
          builder: (context, status, body) {
            final label = diagnostics
                ? status.trim()
                : !hasText
                ? widget.progress ?? ''
                : '';
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (label.isNotEmpty || !hasText)
                  AssistantRunIndicator(
                    label: label.isEmpty ? strings.workingOnRequest : label,
                    compact: hasText,
                  ),
                if (body != null)
                  Padding(
                    padding: EdgeInsets.only(top: label.isNotEmpty ? 8 : 0),
                    child: body,
                  ),
              ],
            );
          },
        );
      },
    );
  }
}
