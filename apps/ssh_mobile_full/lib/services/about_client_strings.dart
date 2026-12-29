// Localized copy for the About SSH Mobile dialog and version summary actions.
part of 'app_settings.dart';

/// Bilingual labels displayed inside the About SSH Mobile dialog.
mixin _AppAboutClientStrings on _AppLanguageStrings {
  /// 用于打开当前客户端的版本信息。
  String get aboutClient => _en ? 'About SSH Mobile' : '关于 SSH Mobile';

  /// 一句话产品简介，展示在“关于 SSH Mobile”弹窗顶部。
  String get aboutClientSummary => _en
      ? 'Cross-platform SSH/SFTP, monitoring, and device collaboration client.'
      : '跨平台 SSH / SFTP、运维监控与跨设备协作客户端';

  /// 格式化客户端版本号与构建号。
  String aboutClientVersion(String version, String buildNumber) => _en
      ? 'Version $version (Build $buildNumber)'
      : '版本 $version（构建 $buildNumber）';

  /// “关于”弹窗中的运行环境字段标签。
  String get aboutClientEnvironment => _en ? 'Environment' : '运行环境';

  /// 当前运行在轻量模式时的展示名称。
  String get aboutClientModeLightweight => _en ? 'Lightweight mode' : '轻量模式';

  /// 当前运行在完整模式时的展示名称。
  String get aboutClientModeFull => _en ? 'Full mode' : '完整模式';

  /// “关于”弹窗中的开源仓库字段标签。
  String get aboutClientRepository => _en ? 'Source repository' : '开源仓库';

  /// 复制版本与运行环境信息的按钮文案。
  String get aboutClientCopyInfo => _en ? 'Copy version info' : '复制版本信息';

  /// 复制开源仓库地址图标按钮的提示文案。
  String get aboutClientCopyRepository =>
      _en ? 'Copy repository URL' : '复制仓库地址';

  /// 版本信息或仓库地址复制成功后的提示文案。
  String get aboutClientCopied => _en ? 'Copied to clipboard' : '已复制到剪贴板';

  /// 提示用户点击系统“查看许可”按钮查阅第三方开源声明。
  String get aboutClientLicenseHint => _en
      ? 'Select "View licenses" to review third-party open-source notices.'
      : '点击“查看许可”可查阅第三方开源组件许可证声明。';
}
