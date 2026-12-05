import 'package:app_ui/app_ui.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('block boundaries keep fenced code and display math together', () {
    const code = '~~~dart\nfinal a = 1;\n\nfinal b = 2;\n~~~\n\n';
    const math = '\$\$\na + b\n\nc + d\n\$\$\n\n';
    const tail = 'next paragraph';
    final source = code + math + tail;
    expect(markdownBlockEnds(source), [code.length, code.length + math.length]);
    expect(markdownBlockEnds(source, start: code.length), [
      code.length + math.length,
    ]);
  });

  test('groups short blocks and leaves unfinished structures in the tail', () {
    const source = 'Heading\n\nBody\n\n```dart\ncode\n\n';
    expect(markdownBlockEnds(source, minimumLength: 10), [15]);
    expect(markdownBlockEnds(source, start: 15), isEmpty);
  });

  test('keeps an indented continuation in the preceding markdown block', () {
    const source = '- List item\n\n  Continuation\r\n\r\nNext';
    expect(markdownBlockEnds(source), [source.indexOf('Next')]);
  });
}
