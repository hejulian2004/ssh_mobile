part of '../sftp_file_viewer_screen.dart';

_PreviewPayload _decodeTextPreview(({Uint8List bytes, bool markdown}) input) {
  final text = _SftpFileViewerScreenState._parseUtf8(input.bytes);
  const chunkSize = 4096;
  if (text.length <= chunkSize) return _PreviewPayload.text(text);
  final markdownBlocks = <String>[];
  if (input.markdown) {
    var start = 0;
    for (final end in markdownBlockEnds(text, minimumLength: chunkSize)) {
      markdownBlocks.add(text.substring(start, end));
      start = end;
    }
    if (start < text.length) markdownBlocks.add(text.substring(start));
  }
  final textBlocks = <String>[];
  var start = 0;
  while (start < text.length) {
    var end = math.min(start + chunkSize, text.length);
    if (end == text.length) {
      textBlocks.add(text.substring(start));
      break;
    }
    final newline = text.substring(start, end).lastIndexOf('\n');
    if (newline >= 0) {
      end = start + newline + 1;
      final endWithCarriageReturn =
          newline > 0 && text.codeUnitAt(end - 2) == 13;
      final last = end - (endWithCarriageReturn ? 2 : 1);
      textBlocks.add(text.substring(start, last));
    } else {
      final unit = text.codeUnitAt(end);
      if (unit >= 0xdc00 && unit <= 0xdfff) end--;
      textBlocks.add(text.substring(start, end));
    }
    start = end;
  }
  return _PreviewPayload.text(
    text,
    textBlocks: textBlocks,
    markdownBlocks: input.markdown ? markdownBlocks : null,
  );
}

class _TextPreview extends StatefulWidget {
  const _TextPreview({super.key, required this.text, this.blocks});

  final String text;
  final List<String>? blocks;

  @override
  State<_TextPreview> createState() => _TextPreviewState();
}

class _TextPreviewState extends State<_TextPreview> {
  final ScrollController _scrollController = ScrollController();

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme.bodyMedium?.copyWith(
      fontFamily: 'monospace',
      fontFamilyFallback: AppTheme.monospaceFallback,
      fontSize: 13,
      height: 1.45,
    );
    final blocks = widget.blocks;
    return Scrollbar(
      controller: _scrollController,
      interactive: true,
      child: blocks == null
          ? SingleChildScrollView(
              controller: _scrollController,
              padding: const EdgeInsets.all(18),
              child: SelectableText(widget.text, style: style),
            )
          : SelectionArea(
              child: ListView.builder(
                controller: _scrollController,
                padding: const EdgeInsets.all(18),
                itemCount: blocks.length,
                itemBuilder: (_, index) {
                  final block = blocks[index];
                  return Text(block.isEmpty ? ' ' : block, style: style);
                },
              ),
            ),
    );
  }
}

class _MarkdownPreview extends StatefulWidget {
  const _MarkdownPreview({required this.payload, required this.strings});

  final _PreviewPayload payload;
  final SftpStrings strings;

  @override
  State<_MarkdownPreview> createState() => _MarkdownPreviewState();
}

class _MarkdownPreviewState extends State<_MarkdownPreview> {
  final ScrollController _scrollController = ScrollController();

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  Widget _markdown(BuildContext context, String text) => GptMarkdown(
    text,
    style: Theme.of(context).textTheme.bodyMedium?.copyWith(height: 1.5),
    textDirection: Directionality.of(context),
    inlineComponents: _safeMarkdownInlineComponents,
    imageBuilder: (context, imageUrl, width, height) {
      return Semantics(
        label: widget.strings.externalPreviewContentBlocked,
        child: Tooltip(
          message: widget.strings.externalPreviewContentBlocked,
          child: const Padding(
            padding: EdgeInsets.all(12),
            child: Icon(Icons.image_not_supported_outlined),
          ),
        ),
      );
    },
  );

  @override
  Widget build(BuildContext context) {
    final blocks = widget.payload.markdownBlocks;
    return Scrollbar(
      key: const ValueKey('sftp-viewer-markdown'),
      controller: _scrollController,
      interactive: true,
      child: SelectionArea(
        child: blocks == null
            ? SingleChildScrollView(
                controller: _scrollController,
                padding: const EdgeInsets.all(18),
                child: _markdown(context, widget.payload.text!),
              )
            : ListView.separated(
                controller: _scrollController,
                padding: const EdgeInsets.all(18),
                itemCount: blocks.length,
                separatorBuilder: (_, _) => const SizedBox(height: 8),
                itemBuilder: (context, index) =>
                    _markdown(context, blocks[index]),
              ),
      ),
    );
  }
}

final List<MarkdownComponent> _safeMarkdownInlineComponents =
    List<MarkdownComponent>.unmodifiable(
      MarkdownComponent.inlineComponents.where(
        (component) => component is! ATagMd,
      ),
    );
