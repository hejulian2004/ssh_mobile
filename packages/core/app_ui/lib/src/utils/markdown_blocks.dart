/// Offsets immediately after completed Markdown blocks, suitable for a lazy
/// preview or for retaining already rendered blocks during streaming.
Iterable<int> markdownBlockEnds(
  String source, {
  int start = 0,
  int minimumLength = 0,
}) sync* {
  var blockStart = start;
  var lineStart = start;
  String? delimiter;
  var fenceLength = 0;
  while (lineStart < source.length) {
    final newline = source.indexOf('\n', lineStart);
    if (newline < 0) break;
    final line = source.substring(lineStart, newline).trim();
    if (delimiter == null) {
      final fence = _fence.matchAsPrefix(line);
      if (fence != null) {
        final marker = fence.group(0)!;
        delimiter = marker[0];
        fenceLength = marker.length;
      } else if (line == r'$$' || line == r'\[') {
        delimiter = line == r'$$' ? r'$$' : r'\]';
        fenceLength = 0;
      } else if (line.isEmpty &&
          newline + 1 - blockStart >= minimumLength &&
          !_startsContinuation(source, newline + 1)) {
        yield newline + 1;
        blockStart = newline + 1;
      }
    } else if (fenceLength == 0) {
      if (line == delimiter) delimiter = null;
    } else if (line.length >= fenceLength &&
        line.startsWith(delimiter) &&
        line.codeUnits.every((unit) => unit == delimiter!.codeUnitAt(0))) {
      delimiter = null;
    }
    lineStart = newline + 1;
  }
}

final _fence = RegExp(r'`{3,}|~{3,}');
final _continuation = RegExp(r'(?:[ \t]+|>|[-+*] |\d+[.)] )');

bool _startsContinuation(String source, int offset) {
  // A list or quoted paragraph can continue across a blank line.
  return offset < source.length &&
      _continuation.matchAsPrefix(source, offset) != null;
}
