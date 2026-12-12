import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ssh_mobile_ssh/app/ssh_shell_strings.dart';

void main() {
  test('shell fallback messages are available in Chinese and English', () {
    const chinese = SshShellStrings(Locale('zh'));
    const english = SshShellStrings(Locale('en'));

    expect(chinese.empty, '还没有连接');
    expect(english.empty, 'No connections yet');
    expect(chinese.pageNotFound, '页面不存在');
    expect(english.pageNotFound, 'Page not found');
    expect(chinese.connectionFailed, 'SSH 连接失败。');
    expect(english.connectionFailed, 'SSH connection failed.');
  });
}
