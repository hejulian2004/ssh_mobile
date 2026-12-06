part of 'lan_chat_screen.dart';

/// Owns attachment selection, document handoff, and send failure presentation.
extension _LanChatAttachments on _LanChatScreenState {
  LanDocumentAccessPort? _documentPort(BuildContext context) {
    try {
      return Provider.of<LanDocumentAccessPort>(context, listen: false);
    } on ProviderNotFoundException {
      return null;
    }
  }

  Future<void> _pickAndSend(
    _LanAttachmentSession session,
    BuildContext sheetContext,
    _LanAttachmentPayload payload,
    LanDiscoveredPeer? device,
  ) async {
    final context = session.context;
    Navigator.pop(sheetContext);
    final documents = _documentPort(context);
    if (documents != null && documents.usesSystemDocuments) {
      try {
        final source = await documents.openForRead(
          mimeType: payload.mimeType,
          maxBytes: LanDocumentLimits.maxSendBytes,
        );
        if (source == null) return;
        if (!context.mounted) {
          await source.close();
          return;
        }
        final result = await lanUiIgnored(
          session.viewModel.sendDocument(
            peerId: session.peerId,
            source: source,
            discovery: device,
          ),
        );
        if (result.failure != null && context.mounted) {
          _showAttachmentFailure(session, result.failure!, payload.failure);
        }
      } catch (_) {
        if (!context.mounted) return;
        _showAttachmentFailureMessage(session, payload.failure);
      }
      return;
    }

    final fileType = payload.fileType;
    final file = fileType == null
        ? await FilePicker.pickFile()
        : await FilePicker.pickFile(type: fileType);
    if (file == null || file.path == null || !context.mounted) return;
    final result = await lanUiIgnored(
      session.viewModel.sendFile(
        peerId: session.peerId,
        filePath: file.path!,
        discovery: device,
      ),
    );
    if (result.failure != null && context.mounted) {
      _showAttachmentFailure(session, result.failure!, payload.failure);
    }
  }

  void _showAttachmentFailure(
    _LanAttachmentSession session,
    LanUiFailure failure,
    _LanAttachmentFailureCopy copy,
  ) {
    if (failure.kind == LanUiFailureKind.authenticationFailed) {
      _showE2ENotSupportedError(session.context, session.strings);
      return;
    }
    _showAttachmentFailureMessage(session, copy, failure.message);
  }

  void _showAttachmentFailureMessage(
    _LanAttachmentSession session,
    _LanAttachmentFailureCopy copy, [
    String? detail,
  ]) {
    final suffix = detail == null || detail.isEmpty ? '' : ': $detail';
    final chineseSuffix = detail == null || detail.isEmpty ? '' : '：$detail';
    ScaffoldMessenger.of(session.context).showSnackBar(
      SnackBar(
        content: Text(
          session.strings.isEnglish
              ? '${copy.english}$suffix'
              : '${copy.chinese}$chineseSuffix',
        ),
      ),
    );
  }

  void _showAttachmentOptions(
    _LanAttachmentSession session, {
    required LanDiscoveredPeer? device,
  }) {
    final strings = session.strings;
    showModalBottomSheet(
      context: session.context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.photo_library_rounded),
              title: Text(strings.lanShareSelectImage),
              onTap: () => _pickAndSend(
                session,
                ctx,
                const _LanAttachmentPayload(
                  mimeType: 'image/*',
                  fileType: FileType.image,
                  failure: _LanAttachmentFailureCopy(
                    english: 'Failed to send image',
                    chinese: '发送图片失败',
                  ),
                ),
                device,
              ),
            ),
            ListTile(
              leading: const Icon(Icons.video_library_rounded),
              title: Text(strings.lanShareSelectVideo),
              onTap: () => _pickAndSend(
                session,
                ctx,
                const _LanAttachmentPayload(
                  mimeType: 'video/*',
                  fileType: FileType.video,
                  failure: _LanAttachmentFailureCopy(
                    english: 'Failed to send video',
                    chinese: '发送视频失败',
                  ),
                ),
                device,
              ),
            ),
            ListTile(
              leading: const Icon(Icons.insert_drive_file_rounded),
              title: Text(strings.lanShareSelectFile),
              onTap: () => _pickAndSend(
                session,
                ctx,
                const _LanAttachmentPayload(
                  mimeType: '*/*',
                  failure: _LanAttachmentFailureCopy(
                    english: 'Failed to send file',
                    chinese: '发送文件失败',
                  ),
                ),
                device,
              ),
            ),

            ListTile(
              leading: const Icon(Icons.content_paste_rounded),
              title: Text(strings.lanShareClipboard),
              onTap: () async {
                Navigator.pop(ctx);
                if (device == null) {
                  ScaffoldMessenger.of(session.context).showSnackBar(
                    SnackBar(
                      content: Text(
                        strings.isEnglish
                            ? 'Clipboard sync requires direct local network.'
                            : '剪贴板同步暂不支持中继传输，需处于同一局域网。',
                      ),
                    ),
                  );
                  return;
                }
                final data = await Clipboard.getData(Clipboard.kTextPlain);
                if (data != null &&
                    data.text != null &&
                    data.text!.isNotEmpty) {
                  final result = await lanUiIgnored(
                    session.viewModel.sendClipboard(device, data.text!),
                  );
                  if (result.failure?.kind ==
                          LanUiFailureKind.authenticationFailed &&
                      session.context.mounted) {
                    _showE2ENotSupportedError(session.context, strings);
                  }
                }
              },
            ),
          ],
        ),
      ),
    );
  }
}

final class _LanAttachmentSession {
  const _LanAttachmentSession({
    required this.context,
    required this.strings,
    required this.viewModel,
    required this.peerId,
  });

  final BuildContext context;
  final LanShareStrings strings;
  final LanShareViewModel viewModel;
  final String peerId;
}

final class _LanAttachmentFailureCopy {
  const _LanAttachmentFailureCopy({
    required this.english,
    required this.chinese,
  });

  final String english;
  final String chinese;
}

final class _LanAttachmentPayload {
  const _LanAttachmentPayload({
    required this.mimeType,
    required this.failure,
    this.fileType,
  });

  final String mimeType;
  final FileType? fileType;
  final _LanAttachmentFailureCopy failure;
}
