// Regression cases for incremental Dart file, documentation and API checks.
import 'package:test/test.dart';

import '../../tool/check_dart_changes.dart';

/// Use source snippets to cover changes independently of the calling Git branch.
void main() {
  test('missing file and declaration comments are independent findings', () {
    expect(checkSource('lib/new.dart', null, 'void run() {}'), hasLength(2));
    expect(
      checkSource(
        'lib/new.dart',
        null,
        '// Entry point.\nimport "dart:io";\n/// Start the job.\nvoid run() {}',
      ),
      isEmpty,
    );
  });

  test('private and local functions are scoped to their owner', () {
    const original = 'class A { void run() {} }';
    final issues = checkSource(
      'lib/a.dart',
      original,
      '$original class B { void run() { void _nested() {} } }',
    );
    expect(issues, hasLength(2));
    expect(issues.last, contains('_nested'));
  });

  test('changed constructors include named and field parameters', () {
    const source = 'class A { A(this.a,this.b,this.c,{this.d,this.e}); }';
    expect(
      checkSource('lib/a.dart', 'class A {}', source).single,
      contains('5 parameters'),
    );
    expect(checkSource('lib/a.dart', source, source), isEmpty);
    expect(checkSource('test/a_test.dart', 'class A {}', source), isEmpty);
  });

  test(
    'conditional complexity uses the same inclusive thresholds as the skill',
    () {
      expect(metricFindings([20, 5, 4]), isEmpty);
      expect(metricFindings([21, 6, 5]), hasLength(3));
    },
  );
}
