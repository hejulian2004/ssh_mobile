import 'dart:convert';
import 'dart:io';

import '../../domain/rag_models.dart';

typedef RagCacheSource = ({String documentId, String path, int maxBytes});

List<int> encodeRagCache(List<RagChunk> chunks) =>
    utf8.encode(jsonEncode(chunks.map((chunk) => chunk.toJson()).toList()));

Future<List<RagChunk>> readRagCache(RagCacheSource source) async {
  try {
    final file = File(source.path);
    if (!await file.exists() || await file.length() > source.maxBytes) {
      return const [];
    }
    final decoded = jsonDecode(await file.readAsString());
    if (decoded is! List) return const [];
    return [
      for (final item in decoded)
        if (item is Map) RagChunk.fromJson(item.cast<String, dynamic>()),
    ];
  } catch (_) {
    return const [];
  }
}
