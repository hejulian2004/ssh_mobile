part of 'sftp_screen.dart';

extension _SftpFilePaneActions on _FilePane {
  Future<void> _uploadFile(BuildContext context) async {
    final sftp = context.read<SftpViewModel>();
    final settings = context.read<SftpSettingsPort>();
    final strings = SftpStrings(settings.language);
    final messenger = ScaffoldMessenger.of(context);
    final documents = _systemDocuments(context);
    if (documents != null && documents.usesSystemDocuments) {
      await _uploadSystemDocument(
        _SystemDocumentAction(
          context: context,
          sftp: sftp,
          strings: strings,
          messenger: messenger,
        ),
        documents,
      );
      return;
    }

    final file = await FilePicker.pickFile();
    if (file == null) return;

    // file_picker 13.x 的 PlatformFile 没有 size 字段：先用选择器已知的长度，
    // 未知时再要一次；仍然未知就不臆测——这里不拒绝，交给服务层读取时的既有
    // 上限校验兜底，避免为拿大小先把超限文件整份读进内存。
    final size = file.lengthSync() ?? await file.length();
    if (size != null && size > SftpService.maxUploadBytes) {
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            strings.uploadFailed(
              strings.uploadFileTooLarge(
                _formatBytes(SftpService.maxUploadBytes),
              ),
            ),
          ),
        ),
      );
      return;
    }

    final localPath = file.path;
    if (localPath == null) {
      messenger.showSnackBar(
        SnackBar(
          content: Text(strings.uploadFailed(strings.uploadFileNoAccess)),
        ),
      );
      return;
    }

    final filename = file.name.isNotEmpty ? file.name : p.basename(localPath);

    try {
      await sftp.uploadLocalFile(
        localPath: localPath,
        filename: filename,
        // uploadLocalFile 的 sizeBytes 只是展示用的信息位（上传按 localPath 走），
        // 大小报不出来时不猜一个数。
        sizeBytes: size ?? 0,
      );
      if (!context.mounted) return;
      messenger.showSnackBar(SnackBar(content: Text(strings.uploadComplete)));
    } catch (e) {
      if (!context.mounted) return;
      if (e is SftpTransferCancelledException) {
        messenger.showSnackBar(
          SnackBar(content: Text(strings.uploadCancelled)),
        );
        return;
      }
      messenger.showSnackBar(SnackBar(content: Text(strings.uploadFailed(e))));
    }
  }

  Future<void> _handleEntryAction(
    BuildContext context,
    String action,
    SftpEntry entry,
  ) async {
    switch (action) {
      case 'view':
        await _viewFile(context, entry);
        break;
      case 'edit':
        await _editFile(context, entry);
        break;
      case 'download':
        await _downloadFile(context, entry);
        break;
      case 'delete':
        await _confirmDelete(context, entry);
        break;
      case 'send_to_nearby':
        await _sendToNearby(context, entry);
        break;
    }
  }

  Future<void> _sendToNearby(BuildContext context, SftpEntry entry) async {
    final settings = context.read<SftpSettingsPort>();
    final strings = SftpStrings(settings.language);
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(strings.lanShareSendToNearby)));
  }

  Future<void> _viewFile(BuildContext context, SftpEntry entry) async {
    await _pushFilePage<void>(context, SftpFileViewerScreen(entry: entry));
  }

  /// Keep the current SFTP session available to the pushed route.
  Future<T?> _pushFilePage<T>(BuildContext context, Widget page) {
    final settings = context.read<SftpSettingsPort>();
    final sftp = context.read<SftpViewModel>();
    final logger = context.read<SftpLoggerPort?>();
    return Navigator.push<T>(
      context,
      PageRouteBuilder<T>(
        transitionDuration: const Duration(milliseconds: 300),
        reverseTransitionDuration: const Duration(milliseconds: 200),
        pageBuilder: (context, animation, secondaryAnimation) =>
            SharedAxisTransition(
              animation: animation,
              secondaryAnimation: secondaryAnimation,
              transitionType: SharedAxisTransitionType.scaled,
              child: MultiProvider(
                providers: [
                  ListenableProvider<SftpSettingsPort>.value(value: settings),
                  ChangeNotifierProvider<SftpViewModel>.value(value: sftp),
                  Provider<SftpLoggerPort?>.value(value: logger),
                ],
                child: page,
              ),
            ),
      ),
    );
  }

  Future<void> _downloadFile(BuildContext context, SftpEntry entry) async {
    final settings = context.read<SftpSettingsPort>();
    final strings = SftpStrings(settings.language);
    final sftp = context.read<SftpViewModel>();
    final messenger = ScaffoldMessenger.of(context);

    if (entry.size != null && entry.size! > settings.sftpDownloadLimitBytes) {
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            strings.downloadFailed(
              strings.downloadFileTooLarge(
                _formatBytes(settings.sftpDownloadLimitBytes),
              ),
            ),
          ),
        ),
      );
      return;
    }

    final documents = _systemDocuments(context);
    if (documents != null && documents.usesSystemDocuments) {
      await _downloadSystemDocument(
        _SystemDocumentAction(
          context: context,
          sftp: sftp,
          strings: strings,
          messenger: messenger,
        ),
        _SystemDocumentDownload(
          entry: entry,
          documents: documents,
          maxBytes: settings.sftpDownloadLimitBytes,
        ),
      );
      return;
    }

    try {
      // file_picker 13.x 的 saveFile 返回 `Uri?`。这条非 Android 分支写入本地路径，
      // 因此只接受 `file` 方案；拿不到可写路径时 fail-closed，沿用既有的
      // 「目标不可访问」提示，不猜路径。
      final savedUri = await FilePicker.saveFile(
        dialogTitle: strings.downloadFile,
        fileName: entry.name,
        bytes: Uint8List(0),
      );
      if (savedUri == null) return;
      final localPath = savedUri.scheme == 'file'
          ? savedUri.toFilePath()
          : null;
      if (localPath == null) {
        if (!context.mounted) return;
        messenger.showSnackBar(
          SnackBar(
            content: Text(strings.downloadFailed(strings.uploadFileNoAccess)),
          ),
        );
        return;
      }

      await sftp.downloadToLocalFile(
        entry: entry,
        localPath: localPath,
        maxBytes: settings.sftpDownloadLimitBytes,
      );
      if (!context.mounted) return;
      messenger.showSnackBar(SnackBar(content: Text(strings.downloadComplete)));
    } catch (e) {
      if (!context.mounted) return;
      if (e is SftpTransferCancelledException) {
        messenger.showSnackBar(
          SnackBar(content: Text(strings.downloadCancelled)),
        );
        return;
      }
      messenger.showSnackBar(
        SnackBar(content: Text(strings.downloadFailed(e))),
      );
    }
  }

  Future<void> _confirmDelete(BuildContext context, SftpEntry entry) async {
    final settings = context.read<SftpSettingsPort>();
    final strings = SftpStrings(settings.language);
    final sftp = context.read<SftpViewModel>();
    final nameController = TextEditingController();
    String? errorText;
    final confirmedName = await showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDialogState) => AppDialog.alert(
          title: Text(strings.deleteRemoteEntry),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(strings.deleteRemoteEntryContent(entry.name)),
                const SizedBox(height: 14),
                Text(
                  strings.deleteRemoteEntryConfirmPrompt,
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 6),
                SelectableText(
                  entry.name,
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: nameController,
                  autofocus: true,
                  decoration: InputDecoration(
                    labelText: strings.deleteRemoteEntryConfirmLabel,
                    errorText: errorText,
                  ),
                  onChanged: (_) {
                    if (errorText != null) {
                      setDialogState(() => errorText = null);
                    }
                  },
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text(strings.cancel),
            ),
            TextButton(
              onPressed: () {
                final typedName = nameController.text;
                if (typedName != entry.name && typedName.trim() != entry.name) {
                  setDialogState(() {
                    errorText = strings.deleteRemoteEntryConfirmMismatch;
                  });
                  return;
                }
                Navigator.pop(ctx, typedName);
              },
              style: TextButton.styleFrom(
                foregroundColor: Theme.of(context).colorScheme.error,
              ),
              child: Text(strings.delete),
            ),
          ],
        ),
      ),
    );
    nameController.dispose();
    if (confirmedName != null) {
      await sftp.deleteEntry(entry, confirmedName: confirmedName);
      if (!context.mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(strings.deleteComplete)));
    }
  }

  Future<void> _editFile(BuildContext context, SftpEntry entry) async {
    await _pushFilePage<bool>(context, SftpEditorScreen(entry: entry));
  }

  Future<void> _uploadSystemDocument(
    _SystemDocumentAction action,
    SftpDocumentAccessPort documents,
  ) async {
    final context = action.context;
    final sftp = action.sftp;
    final strings = action.strings;
    final messenger = action.messenger;
    try {
      final target = sftp.documentUploadTarget;
      final source = await documents.openForRead(
        maxBytes: SftpService.maxUploadBytes,
      );
      if (source == null) return;
      if (!context.mounted) {
        await source.close();
        return;
      }
      await sftp.uploadFromDocument(
        source: source,
        filename: source.displayName,
        target: target,
        maxBytes: SftpService.maxUploadBytes,
      );
      if (!context.mounted) return;
      messenger.showSnackBar(SnackBar(content: Text(strings.uploadComplete)));
    } on SftpFileSizeLimitException {
      if (!context.mounted) return;
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            strings.uploadFailed(
              strings.uploadFileTooLarge(
                _formatBytes(SftpService.maxUploadBytes),
              ),
            ),
          ),
        ),
      );
    } on SftpDocumentMissingException {
      if (!context.mounted) return;
      messenger.showSnackBar(
        SnackBar(
          content: Text(strings.uploadFailed(strings.uploadFileNoAccess)),
        ),
      );
    } on SftpTransferCancelledException {
      if (!context.mounted) return;
      messenger.showSnackBar(SnackBar(content: Text(strings.uploadCancelled)));
    } catch (error) {
      if (!context.mounted) return;
      messenger.showSnackBar(
        SnackBar(content: Text(strings.uploadFailed(error))),
      );
    }
  }

  Future<void> _downloadSystemDocument(
    _SystemDocumentAction action,
    _SystemDocumentDownload download,
  ) async {
    final context = action.context;
    final sftp = action.sftp;
    final strings = action.strings;
    final messenger = action.messenger;
    final entry = download.entry;
    final documents = download.documents;
    final maxBytes = download.maxBytes;
    try {
      final sink = await documents.createForWrite(suggestedName: entry.name);
      if (sink == null) return;
      if (!context.mounted) {
        await sink.abort();
        return;
      }
      await sftp.downloadToDocument(
        entry: entry,
        sink: sink,
        maxBytes: maxBytes,
      );
      if (!context.mounted) return;
      messenger.showSnackBar(SnackBar(content: Text(strings.downloadComplete)));
    } on SftpFileSizeLimitException {
      if (!context.mounted) return;
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            strings.downloadFailed(
              strings.downloadFileTooLarge(_formatBytes(maxBytes)),
            ),
          ),
        ),
      );
    } on SftpDocumentMissingException {
      if (!context.mounted) return;
      messenger.showSnackBar(
        SnackBar(
          content: Text(strings.downloadFailed(strings.uploadFileNoAccess)),
        ),
      );
    } on SftpTransferCancelledException {
      if (!context.mounted) return;
      messenger.showSnackBar(
        SnackBar(content: Text(strings.downloadCancelled)),
      );
    } catch (error) {
      if (!context.mounted) return;
      messenger.showSnackBar(
        SnackBar(content: Text(strings.downloadFailed(error))),
      );
    }
  }

  SftpDocumentAccessPort? _systemDocuments(BuildContext context) {
    try {
      return Provider.of<SftpDocumentAccessPort>(context, listen: false);
    } on ProviderNotFoundException {
      return null;
    }
  }

  String _entryMeta(SftpStrings strings, SftpEntry entry) {
    final parts = <String>[];
    parts.add(entry.isDirectory ? strings.directory : entry.sizeLabel);
    final modifiedLabel = entry.modifiedLabel;
    if (modifiedLabel != null) parts.add(modifiedLabel);
    return parts.join(' | ');
  }

  String _formatBytes(int? bytes) {
    if (bytes == null) return '-';
    if (bytes < 1024) return '$bytes B';
    final kb = bytes / 1024;
    if (kb < 1024) return '${kb.toStringAsFixed(kb < 10 ? 1 : 0)} KB';
    final mb = kb / 1024;
    if (mb < 1024) return '${mb.toStringAsFixed(mb < 10 ? 1 : 0)} MB';
    final gb = mb / 1024;
    return '${gb.toStringAsFixed(gb < 10 ? 1 : 0)} GB';
  }

  void _showPathHistorySheet(
    BuildContext context,
    SftpViewModel sftp,
    String currentPath,
  ) {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (_) => _SftpPathHistorySheet(
        strings: strings,
        sftp: sftp,
        currentPath: currentPath,
      ),
    );
  }
}

final class _SystemDocumentAction {
  const _SystemDocumentAction({
    required this.context,
    required this.sftp,
    required this.strings,
    required this.messenger,
  });

  final BuildContext context;
  final SftpViewModel sftp;
  final SftpStrings strings;
  final ScaffoldMessengerState messenger;
}

final class _SystemDocumentDownload {
  const _SystemDocumentDownload({
    required this.entry,
    required this.documents,
    required this.maxBytes,
  });

  final SftpEntry entry;
  final SftpDocumentAccessPort documents;
  final int maxBytes;
}
