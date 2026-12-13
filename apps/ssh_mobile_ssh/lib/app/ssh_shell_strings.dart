// Client support for SSH shell strings.
import 'package:flutter/widgets.dart';

final class SshShellStrings {
  const SshShellStrings(this.locale);

  factory SshShellStrings.of(BuildContext context) =>
      SshShellStrings(Localizations.localeOf(context));

  final Locale locale;

  /// Check whether this shell uses English labels.
  bool get isEnglish => locale.languageCode == 'en';
  static const title = 'SSH';

  /// Localized edit label.
  String get edit => isEnglish ? 'Edit' : '编辑';

  /// Localized empty label.
  String get empty => isEnglish ? 'No connections yet' : '还没有连接';

  /// Localized load failed label.
  String get loadFailed => isEnglish ? 'Unable to load connections' : '无法读取连接';

  /// Localized trust host key label.
  String get trustHostKey => isEnglish ? 'Trust host key' : '信任主机密钥';

  /// Localized reject label.
  String get reject => isEnglish ? 'Reject' : '拒绝';

  /// Localized trust label.
  String get trust => isEnglish ? 'Trust' : '信任';

  /// Localized page not found label.
  String get pageNotFound => isEnglish ? 'Page not found' : '页面不存在';

  /// Localized connection failed label.
  String get connectionFailed =>
      isEnglish ? 'SSH connection failed.' : 'SSH 连接失败。';
}
