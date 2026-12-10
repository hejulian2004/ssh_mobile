// ignore_for_file: invalid_use_of_protected_member
part of '../llm_chat_screen.dart';

class _ChatAttachmentPreview extends StatelessWidget {
  const _ChatAttachmentPreview();

  @override
  Widget build(BuildContext context) {
    return Selector<AiChatViewModel, List<AiChatAttachment>>(
      selector: (_, vm) =>
          List<AiChatAttachment>.unmodifiable(vm.pendingAttachments),
      shouldRebuild: (prev, next) => !listEquals(prev, next),
      builder: (context, pendingAttachments, _) {
        if (pendingAttachments.isEmpty) return const SizedBox.shrink();
        final viewModel = context.read<AiChatViewModel>();
        return Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              for (var i = 0; i < pendingAttachments.length; i++)
                AttachmentChip(
                  attachment: pendingAttachments[i],
                  onRemove: () {
                    viewModel.removeAttachmentAt(i);
                  },
                ),
            ],
          ),
        );
      },
    );
  }
}

class ChatAttachmentPicker {
  static const _mimeTypesByExtension = {
    '.bat': 'text/plain',
    '.bmp': 'image/bmp',
    '.css': 'text/css',
    '.csv': 'text/csv',
    '.dart': 'text/plain',
    '.gif': 'image/gif',
    '.htm': 'text/html',
    '.html': 'text/html',
    '.jpeg': 'image/jpeg',
    '.jpg': 'image/jpeg',
    '.js': 'text/javascript',
    '.json': 'application/json',
    '.log': 'text/plain',
    '.md': 'text/markdown',
    '.pdf': 'application/pdf',
    '.png': 'image/png',
    '.ps1': 'text/plain',
    '.py': 'text/plain',
    '.sh': 'text/plain',
    '.svg': 'image/svg+xml',
    '.txt': 'text/plain',
    '.webp': 'image/webp',
    '.xml': 'text/xml',
    '.yaml': 'text/yaml',
    '.yml': 'text/yaml',
    '.zip': 'application/zip',
  };

  static Future<void> pickImage(
    BuildContext context,
    AiStrings strings,
    AiChatViewModel viewModel,
  ) async {
    try {
      // file_picker 13.x：pickFiles 直接返回 List，取消时是空列表（FilePickerResult
      // 已不存在）。
      final files = await FilePicker.pickFiles(type: FileType.image);
      if (files.isEmpty) return;

      final settings = await viewModel.loadAiConnectionSettings();
      final maxBytes =
          settings.maxImageSizeBytes <
              AiAttachmentBudget.maxSingleAttachmentBytes
          ? settings.maxImageSizeBytes
          : AiAttachmentBudget.maxSingleAttachmentBytes;
      var remainingBytes = AiAttachmentBudget.remainingBytes(
        viewModel.pendingAttachments,
      );

      for (final file in files) {
        if (viewModel.pendingAttachments.length >=
            AiAttachmentBudget.maxAttachmentCount) {
          break;
        }
        final declaredSize = await _declaredSize(file);
        if (declaredSize == 0) continue;
        if (declaredSize != null &&
            (declaredSize > maxBytes || declaredSize > remainingBytes)) {
          if (context.mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(
                  strings.imageTooLarge(
                    file.name,
                    AiUploadSizeLimit.label(maxBytes),
                  ),
                ),
              ),
            );
          }
          continue;
        }
        final bytes = await file.readAsBytes();
        if (bytes.isEmpty ||
            bytes.length > maxBytes ||
            bytes.length > remainingBytes) {
          continue;
        }
        final mimeType = _guessMimeType(file.name, fallback: 'image/png');
        viewModel.addAttachment(
          AiChatAttachment(
            fileName: file.name,
            mimeType: mimeType,
            sizeBytes: bytes.length,
            dataBase64: base64Encode(bytes),
          ),
        );
        remainingBytes -= bytes.length;
      }
    } catch (e, stackTrace) {
      AppLogService.instance.error(
        'Image pick failed',
        error: e,
        stackTrace: stackTrace,
      );
    }
  }

  static Future<void> pickFile(
    BuildContext context,
    AiStrings strings,
    AiChatViewModel viewModel,
  ) async {
    try {
      final files = await FilePicker.pickFiles();
      if (files.isEmpty) return;

      final settings = await viewModel.loadAiConnectionSettings();
      final maxBytes =
          settings.maxFileSizeBytes <
              AiAttachmentBudget.maxSingleAttachmentBytes
          ? settings.maxFileSizeBytes
          : AiAttachmentBudget.maxSingleAttachmentBytes;
      var remainingBytes = AiAttachmentBudget.remainingBytes(
        viewModel.pendingAttachments,
      );

      for (final file in files) {
        if (viewModel.pendingAttachments.length >=
            AiAttachmentBudget.maxAttachmentCount) {
          break;
        }
        final declaredSize = await _declaredSize(file);
        if (declaredSize == 0) continue;
        if (declaredSize != null &&
            (declaredSize > maxBytes || declaredSize > remainingBytes)) {
          if (context.mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(
                  strings.fileTooLarge(
                    file.name,
                    AiUploadSizeLimit.label(maxBytes),
                  ),
                ),
              ),
            );
          }
          continue;
        }
        final bytes = await file.readAsBytes();
        if (bytes.isEmpty ||
            bytes.length > maxBytes ||
            bytes.length > remainingBytes) {
          continue;
        }
        final mimeType = _guessMimeType(file.name);
        viewModel.addAttachment(
          AiChatAttachment(
            fileName: file.name,
            mimeType: mimeType,
            sizeBytes: bytes.length,
            dataBase64: base64Encode(bytes),
          ),
        );
        remainingBytes -= bytes.length;
      }
    } catch (e, stackTrace) {
      AppLogService.instance.error(
        'File pick failed',
        error: e,
        stackTrace: stackTrace,
      );
    }
  }

  /// file_picker 13.x 的 `PlatformFile` 不再有 `size` 字段：先取选择器已经报出的
  /// 长度（`lengthSync()`），拿不到再问一次（`length()`）。返回 `null` 只表示
  /// 「大小未知」，调用方不得据此臆测大小——此时仍按读到的字节数走既有上限校验。
  static Future<int?> _declaredSize(PlatformFile file) async =>
      file.lengthSync() ?? await file.length();

  static String _guessMimeType(
    String fileName, {
    String fallback = 'application/octet-stream',
  }) {
    final dot = fileName.lastIndexOf('.');
    if (dot < 0) return fallback;
    return _mimeTypesByExtension[fileName.substring(dot).toLowerCase()] ??
        fallback;
  }
}
