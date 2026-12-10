// 文档块模型位于 domain，分块器只负责切分，不重复定义数据类型。
import '../domain/rag_models.dart';

typedef RagChunkSource = ({String id, String name});
typedef RagChunkingWindow = ({int size, int overlap});
typedef RagChunkPage = ({int number, Map<String, dynamic> metadata});

class TextChunker {
  static const _sentenceEndings = {'.', '。', '?', '？', '!', '！', ';'};

  /// 将长文本按滑动窗口算法切分为 RagChunk。
  static List<RagChunk> split({
    required String text,
    required RagChunkSource source,
    RagChunkingWindow window = (size: 600, overlap: 120),
    RagChunkPage page = const (number: 1, metadata: {}),
  }) {
    if (window.size <= 0) {
      throw ArgumentError.value(window.size, 'size', 'must be positive');
    }
    if (window.overlap < 0) {
      throw ArgumentError.value(
        window.overlap,
        'overlap',
        'must not be negative',
      );
    }
    final chunks = <RagChunk>[];
    if (text.trim().isEmpty) return chunks;

    var start = 0;
    while (start < text.length) {
      final end = _chunkEnd(text, start, window.size);
      final chunkText = text.substring(start, end).trim();
      if (chunkText.isNotEmpty) {
        final index = chunks.length;
        chunks.add(
          RagChunk(
            id: '${source.id}_c$index',
            documentId: source.id,
            documentName: source.name,
            text: chunkText,
            pageNumber: page.number,
            charStartIndex: start,
            charEndIndex: end,
            metadata: {...page.metadata, 'chunkIndex': index},
          ),
        );
      }
      final step = (end - start) - window.overlap;
      start = step > 0 ? start + step : end;
    }
    return chunks;
  }

  static int _chunkEnd(String text, int start, int size) {
    if (size >= text.length - start) return text.length;
    final end = start + size;
    final scanLength = (size * 0.20).toInt().clamp(20, 150);
    int? nearestSentenceEnd;
    for (var index = end; index > end - scanLength && index > start; index--) {
      final character = text[index - 1];
      if (character == '\n') return index;
      if (nearestSentenceEnd == null && _sentenceEndings.contains(character)) {
        nearestSentenceEnd = index;
      }
    }
    return nearestSentenceEnd ?? end;
  }
}
