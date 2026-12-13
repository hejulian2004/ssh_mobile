import 'dart:typed_data';

import 'package:app_core/app_core.dart';
import 'package:feature_ai/ai_chat.dart' show AiStrings;
import 'package:feature_ai/feature_ai.dart';
import 'package:feature_playbook/feature_playbook.dart';
import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('attachment MIME matching preserves picker-specific fallbacks', (
    tester,
  ) async {
    final ports = _Ports();
    final settings = _Settings();
    final viewModel = AiChatViewModel(
      workspace: (
        storageService: ports,
        playbookService: ports,
        ragService: ports,
        appSettings: settings,
      ),
      host: (
        sshService: ports,
        sftpService: ports,
        performanceMonitorService: ports,
      ),
    );
    addTearDown(viewModel.dispose);
    addTearDown(settings.dispose);

    final originalPicker = FilePickerPlatform.instance;
    FilePickerPlatform.instance = _Picker();
    addTearDown(() => FilePickerPlatform.instance = originalPicker);

    await tester.pumpWidget(const SizedBox());
    final context = tester.element(find.byType(SizedBox));
    const strings = AiStrings(AppLanguage.en);

    await ChatAttachmentPicker.pickFile(context, strings, viewModel);
    expect(viewModel.pendingAttachments.map((item) => item.mimeType), [
      'text/yaml',
      'application/octet-stream',
      'text/plain',
    ]);

    await ChatAttachmentPicker.pickImage(context, strings, viewModel);
    expect(viewModel.pendingAttachments.map((item) => item.mimeType), [
      'text/yaml',
      'application/octet-stream',
      'text/plain',
      'image/jpeg',
      'image/png',
    ]);
  });
}

final class _Settings extends ChangeNotifier implements AiSettingsPort {
  /// 附件测试默认关闭诊断信息，模拟常规用户。
  @override
  bool get developerMode => false;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final class _Limits extends Fake implements AiConnectionSettings {
  @override
  int get maxFileSizeBytes => 1024;

  @override
  int get maxImageSizeBytes => 1024;
}

final class _Ports extends Fake
    implements
        AiStoragePort,
        AiSshPort,
        AiSftpPort,
        AiMonitoringPort,
        PlaybookAutomationPort,
        RagCapability {
  @override
  Future<AiConnectionSettings> loadAiConnectionSettings() async => _Limits();
}

final class _Picker extends FilePickerPlatform {
  @override
  Future<List<PlatformFile>> pickFiles({
    String? dialogTitle,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Function(FilePickerStatus)? onFileLoading,
    int compressionQuality = 0,
    AndroidOptions androidOptions = const AndroidOptions(),
    DarwinOptions darwinOptions = const DarwinOptions(),
    WindowsOptions windowsOptions = const WindowsOptions(),
    LinuxOptions linuxOptions = const LinuxOptions(),
    WebOptions webOptions = const WebOptions(),
  }) async => type == FileType.image
      ? [_FixtureFile('photo.JPEG'), _FixtureFile('photo')]
      : [
          _FixtureFile('settings.YML'),
          _FixtureFile('README'),
          _FixtureFile('.PS1'),
        ];
}

final class _FixtureFile extends PlatformFile {
  _FixtureFile(this.name);

  @override
  final String name;

  @override
  Uri get uri => Uri.file(name);

  @override
  Never get xFile => throw UnsupportedError('Not used by the picker');

  @override
  Future<int> length() async => 1;

  @override
  Stream<Uint8List> readAsByteStream() => Stream.fromFuture(readAsBytes());

  @override
  int lengthSync() => 1;

  @override
  Future<Uint8List> readAsBytes() async => Uint8List(1);
}
