import 'dart:convert';
import 'package:archive/archive.dart';

/// 纯 Dart 实现的轻量级 PDF 文本提取器。
/// 无任何外部 Native 依赖，完全离线运行。
class PdfTextExtractor {
  const PdfTextExtractor._();

  static const int maxSourceBytes = 16 * 1024 * 1024;
  static const int maxPageCount = 2000;
  static const int maxStreamCount = 2048;
  static const int maxCompressedStreamBytes = 4 * 1024 * 1024;
  static const int maxExpandedStreamBytes = 8 * 1024 * 1024;
  static const int maxExtractedTextChars = 2 * 1024 * 1024;

  /// 从 PDF 二进制数据中提取纯文本。
  static String extractText(List<int> bytes) {
    _validateSource(bytes);

    final textBuffer = StringBuffer();
    // 寻找 PDF 中的数据流
    final streamPattern = [115, 116, 114, 101, 97, 109]; // "stream"
    final endStreamPattern = [
      101,
      110,
      100,
      115,
      116,
      114,
      101,
      97,
      109,
    ]; // "endstream"

    int start = 0;
    var streamCount = 0;
    var extractedChars = 0;
    while (true) {
      final streamIdx = _indexOf(bytes, streamPattern, start);
      if (streamIdx == -1) break;

      final endStreamIdx = _indexOf(bytes, endStreamPattern, streamIdx + 6);
      if (endStreamIdx == -1) break;
      streamCount += 1;
      if (streamCount > maxStreamCount) {
        throw const PdfTextLimitExceededException('stream_count');
      }

      // 确定流数据的真实起始位置（跳过 stream 之后的换行符 \r\n 或 \n）
      int streamStart = streamIdx + 6;
      if (streamStart < bytes.length && bytes[streamStart] == 13) {
        streamStart++; // \r
      }
      if (streamStart < bytes.length && bytes[streamStart] == 10) {
        streamStart++; // \n
      }

      int streamEnd = endStreamIdx;
      // 剔除 endstream 前面的换行符
      if (streamEnd > streamStart && bytes[streamEnd - 1] == 10) streamEnd--;
      if (streamEnd > streamStart && bytes[streamEnd - 1] == 13) streamEnd--;

      if (streamEnd > streamStart) {
        final extractedText = _decodeStreamText(bytes, streamStart, streamEnd);
        if (extractedText.isNotEmpty) {
          extractedChars += extractedText.length + 1;
          if (extractedChars > maxExtractedTextChars) {
            throw const PdfTextLimitExceededException('extracted_text_chars');
          }
          textBuffer.writeln(extractedText);
        }
      }

      start = endStreamIdx + 9;
    }

    // 格式化输出：去除多余的空白和多重换行
    final rawResult = textBuffer.toString();
    final lines = rawResult.split('\n');
    final cleanedLines = <String>[];
    for (var line in lines) {
      final trimmed = line.trim();
      // 过滤掉 PDF 操作符指令残留，通常真正的文本行不会全由少于3个字母的特殊指令组成
      if (trimmed.isNotEmpty && !_isPdfOperatorOnly(trimmed)) {
        cleanedLines.add(trimmed);
      }
    }

    return cleanedLines.join('\n');
  }

  static void _validateSource(List<int> bytes) {
    if (bytes.length > maxSourceBytes) {
      throw const PdfTextLimitExceededException('source_bytes');
    }
    if (bytes.length < 4 ||
        bytes[0] != 0x25 ||
        bytes[1] != 0x50 ||
        bytes[2] != 0x44 ||
        bytes[3] != 0x46) {
      throw ArgumentError('Invalid PDF file header.');
    }

    final sourceText = latin1.decode(bytes, allowInvalid: true);
    final pageCount = RegExp(r'/Type\s*/Page\b').allMatches(sourceText).length;
    if (pageCount > maxPageCount) {
      throw const PdfTextLimitExceededException('page_count');
    }
  }

  static String _decodeStreamText(List<int> bytes, int start, int end) {
    if (end - start > maxCompressedStreamBytes) {
      throw const PdfTextLimitExceededException('compressed_stream_bytes');
    }
    final streamBytes = bytes.sublist(start, end);
    try {
      final output = _BoundedPdfOutputStream(maxExpandedStreamBytes);
      ZLibDecoder().decodeStream(InputMemoryStream(streamBytes), output);
      return _parsePdfStreamText(latin1.decode(output.getBytes()));
    } on PdfTextLimitExceededException {
      rethrow;
    } catch (_) {
      // 流可能采用其他压缩方式或不包含文本。
      return '';
    }
  }

  /// 在字节数组中定位子数组索引
  static int _indexOf(List<int> bytes, List<int> pattern, int start) {
    if (pattern.isEmpty) return -1;
    final limit = bytes.length - pattern.length;
    for (int i = start; i <= limit; i++) {
      var match = true;
      for (int j = 0; j < pattern.length; j++) {
        if (bytes[i + j] != pattern[j]) {
          match = false;
          break;
        }
      }
      if (match) return i;
    }
    return -1;
  }

  /// 判断一行是否仅仅是 PDF 内部控制指令
  static bool _isPdfOperatorOnly(String text) {
    if (text.length <= 2) {
      // 大部分纯控制指令如 BT, ET, Td, Tj, TJ, g, RG 很短
      final lower = text.toLowerCase();
      return const {'bt', 'et', 'q', 'cm'}.contains(lower);
    }
    return false;
  }

  /// 提取 PDF Stream 字符串中的文本信息。
  /// 精确扫描圆括号 `(...)` 提取文本，并支持处理嵌套括号和转义符号。
  static String _parsePdfStreamText(String streamStr) {
    final buffer = StringBuffer();
    int i = 0;
    final len = streamStr.length;

    // 我们只在 Text Block 内部提取文本（BT = Begin Text, ET = End Text）
    // 很多 PDF 即使不在 BT/ET 之间也可能有 Tj，这里做一个轻量且包容的扫描
    while (i < len) {
      if (streamStr[i] == '(') {
        i++;
        final start = i;
        var parens = 1;
        while (i < len && parens > 0) {
          if (streamStr[i] == '\\') {
            i += 2; // 跳过转义字符
            continue;
          }
          if (streamStr[i] == '(') {
            parens++;
          } else if (streamStr[i] == ')') {
            parens--;
          }
          if (parens > 0) {
            i++;
          }
        }
        if (i < len) {
          final content = streamStr.substring(start, i);
          buffer.write(_cleanPdfString(content));
          buffer.write(' '); // 加空格防止单词粘连
          i++; // 跳过结束圆括号 ')'
        }
      } else {
        i++;
      }
    }

    return buffer.toString();
  }

  /// 清理并转换 PDF 中的转义符及十六进制/八进制编码
  static String _cleanPdfString(String pdfStr) {
    if (pdfStr.isEmpty) return '';
    final buffer = StringBuffer();
    int i = 0;
    final len = pdfStr.length;

    while (i < len) {
      if (pdfStr[i] == '\\' && i + 1 < len) {
        final next = pdfStr[i + 1];
        if (next == 'n') {
          buffer.write('\n');
          i += 2;
        } else if (next == 'r') {
          buffer.write('\r');
          i += 2;
        } else if (next == 't') {
          buffer.write('\t');
          i += 2;
        } else if (next == 'b') {
          buffer.write('\b');
          i += 2;
        } else if (next == 'f') {
          buffer.write('\f');
          i += 2;
        } else if (next == '(' || next == ')' || next == '\\') {
          buffer.write(next);
          i += 2;
        } else if (RegExp(r'[0-7]').hasMatch(next)) {
          // 八进制字符转义，如 \344
          var octStart = i + 1;
          var octEnd = octStart;
          while (octEnd < len &&
              octEnd < octStart + 3 &&
              RegExp(r'[0-7]').hasMatch(pdfStr[octEnd])) {
            octEnd++;
          }
          final octStr = pdfStr.substring(octStart, octEnd);
          final octVal = int.tryParse(octStr, radix: 8);
          if (octVal != null) {
            buffer.write(String.fromCharCode(octVal));
          }
          i = octEnd;
        } else {
          buffer.write(next);
          i += 2;
        }
      } else {
        buffer.write(pdfStr[i]);
        i++;
      }
    }

    final decodedStr = buffer.toString();

    // 检查是否为 UTF-16 Big Endian 编码（以 FE FF 为特征标记，以支持中文等特殊字符）
    if (decodedStr.startsWith('\u00FE\u00FF')) {
      final utfBuffer = StringBuffer();
      for (var idx = 2; idx + 1 < decodedStr.length; idx += 2) {
        final high = decodedStr.codeUnitAt(idx) & 0xFF;
        final low = decodedStr.codeUnitAt(idx + 1) & 0xFF;
        utfBuffer.writeCharCode((high << 8) | low);
      }
      return utfBuffer.toString();
    }

    return decodedStr;
  }
}

final class PdfTextLimitExceededException implements Exception {
  const PdfTextLimitExceededException(this.limit);

  final String limit;

  @override
  String toString() => 'PDF exceeds the configured $limit limit.';
}

final class _BoundedPdfOutputStream extends OutputMemoryStream {
  _BoundedPdfOutputStream(this.maxBytes)
    : super(
        size: maxBytes < OutputMemoryStream.defaultBufferSize
            ? maxBytes
            : OutputMemoryStream.defaultBufferSize,
      );

  final int maxBytes;

  void _ensureCapacity(int additionalBytes) {
    if (additionalBytes < 0 || length + additionalBytes > maxBytes) {
      throw const PdfTextLimitExceededException('expanded_stream_bytes');
    }
  }

  @override
  void writeByte(int value) {
    _ensureCapacity(1);
    super.writeByte(value);
  }

  @override
  void writeBytes(List<int> bytes, {int? length}) {
    final writeLength = length ?? bytes.length;
    _ensureCapacity(writeLength);
    super.writeBytes(bytes, length: writeLength);
  }

  @override
  void writeStream(InputStream stream) {
    _ensureCapacity(stream.length);
    super.writeStream(stream);
  }
}
