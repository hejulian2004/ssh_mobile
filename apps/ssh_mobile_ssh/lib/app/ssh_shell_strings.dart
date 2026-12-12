import 'package:flutter/widgets.dart';

final class SshShellStrings {
  const SshShellStrings(this.locale);

  factory SshShellStrings.of(BuildContext context) =>
      SshShellStrings(Localizations.localeOf(context));

  final Locale locale;

  bool get isEnglish => locale.languageCode == 'en';
  static const title = 'SSH';
  String get edit => isEnglish ? 'Edit' : '编辑';
  String get empty => isEnglish ? 'No connections yet' : '还没有连接';
  String get loadFailed => isEnglish ? 'Unable to load connections' : '无法读取连接';
  String get trustHostKey => isEnglish ? 'Trust host key' : '信任主机密钥';
  String get reject => isEnglish ? 'Reject' : '拒绝';
  String get trust => isEnglish ? 'Trust' : '信任';
  String get pageNotFound => isEnglish ? 'Page not found' : '页面不存在';
  String get connectionFailed =>
      isEnglish ? 'SSH connection failed.' : 'SSH 连接失败。';
}
