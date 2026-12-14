import 'dart:async';

import 'package:app_ui/app_ui.dart';
import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../../data/cache/rag_cache_store.dart';
import '../../../domain/rag_models.dart';
import '../../../domain/rag_ports.dart';
import '../viewmodels/rag_knowledge_viewmodel.dart';
import 'rag_aliyun_settings_dialog.dart';
import 'rag_screen_strings.dart';

final _kPlaceholderRagDocuments = List.generate(
  4,
  (i) => RagDocumentMetadata(
    id: 'placeholder-doc-$i',
    name: i.isEven
        ? 'system_architecture_${i + 1}.pdf'
        : 'deployment_guide_${i + 1}.md',
    mimeType: i.isEven ? 'application/pdf' : 'text/markdown',
    sizeBytes: 1024 * 1024 * (i + 1),
    uploadedAt: DateTime(2026, 9, 1),
    chunkCount: 12 + i * 4,
  ),
);

final class _DocumentListRequest {
  const _DocumentListRequest({
    required this.viewModel,
    required this.strings,
    required this.theme,
    required this.documents,
  });

  final RagKnowledgeViewModel viewModel;
  final RagScreenStrings strings;
  final ThemeData theme;
  final List<RagDocumentMetadata> documents;
}

class RagKnowledgeScreen extends StatefulWidget {
  const RagKnowledgeScreen({super.key});

  @override
  State<RagKnowledgeScreen> createState() => _RagKnowledgeScreenState();
}

class _RagKnowledgeScreenState extends State<RagKnowledgeScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        unawaited(context.read<RagKnowledgeViewModel>().initRag());
      }
    });
  }

  Future<void> _handleUpload(
    BuildContext context,
    RagScreenStrings strings,
    RagKnowledgeViewModel viewModel,
  ) async {
    final messenger = ScaffoldMessenger.of(context);

    try {
      final file = await FilePicker.pickFile(
        type: FileType.custom,
        allowedExtensions: [
          'pdf',
          'md',
          'txt',
          'log',
          'json',
          'yaml',
          'yml',
          'csv',
        ],
      );

      if (file == null) return;
      // 读取前先按缓存策略的既有单文档上限拒绝：内存峰值不再取决于用户
      // 选了多大的文件。服务层 `policy.maxSourceBytes` 的读后校验保持不变，
      // 上限同源（RagCachePolicy.defaultMaxSourceBytes），不是新增的数字。
      // file_picker 13.x 没有 size 字段：优先用选择器已知的长度，取不到再问一次，
      // 两者都给不出时不臆测，仍交给读后校验兜底。
      final size = file.lengthSync() ?? await file.length();
      if (size != null && size > RagCachePolicy.defaultMaxSourceBytes) {
        messenger.showSnackBar(SnackBar(content: Text(strings.errorTooLarge)));
        return;
      }
      final bytes = await file.readAsBytes();
      if (bytes.isEmpty) return;

      await viewModel.addDocument(
        file.name,
        bytes,
        file.extension == 'pdf' ? 'application/pdf' : 'text/plain',
      );

      messenger.showSnackBar(SnackBar(content: Text(strings.successAdded)));
    } catch (e) {
      messenger.showSnackBar(
        // ui-consistency: allow raw-ui-copy: Already localized label and runtime failure detail.
        SnackBar(content: Text('${strings.errorAdd}: $e')),
      );
    }
  }

  Future<void> _handleDelete(
    BuildContext context,
    RagScreenStrings strings,
    RagKnowledgeViewModel viewModel,
    RagDocumentMetadata doc,
  ) async {
    final messenger = ScaffoldMessenger.of(context);

    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AppDialog.alert(
        title: Text(strings.deleteConfirmTitle),
        content: Text(strings.deleteConfirmContent(doc.name)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(strings.cancel),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.error,
              foregroundColor: Theme.of(context).colorScheme.onError,
            ),
            onPressed: () => Navigator.pop(context, true),
            child: Text(strings.delete),
          ),
        ],
      ),
    );

    if (confirm == true) {
      try {
        await viewModel.deleteDocument(doc.id);
      } catch (e) {
        messenger.showSnackBar(
          // ui-consistency: allow raw-ui-copy: Already localized label and runtime failure detail.
          SnackBar(content: Text('${strings.deleteFailed}: $e')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final isEnglish = context.select<RagSettingsPort, bool>((s) => s.isEnglish);
    final viewModel = context.watch<RagKnowledgeViewModel>();
    final strings = RagScreenStrings(isEnglish);
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppPageAppBar(
        title: Text(strings.title),
        elevation: 0,
        actions: [
          IconButton(
            icon: const Icon(Icons.settings_outlined),
            tooltip: strings.aliyunSettings,
            onPressed: () => showRagAliyunSettingsDialog(
              context: context,
              strings: strings,
              loadApiKey: viewModel.getAliyunApiKey,
              saveApiKey: viewModel.saveAliyunApiKey,
            ),
          ),
        ],
      ),
      body: Stack(
        children: [
          _buildBody(context, viewModel, strings, theme),
          if (viewModel.isProcessing)
            Container(
              color: Theme.of(context).colorScheme.scrim.withValues(alpha: 0.3),
              child: Center(
                child: Card(
                  child: Padding(
                    padding: const EdgeInsets.all(24.0),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        AppLoadingIndicator(
                          size: 32,
                          strokeWidth: 2.5,
                          color: theme.colorScheme.primary,
                        ),
                        const SizedBox(height: 16),
                        Text(
                          strings.uploading,
                          style: const TextStyle(fontWeight: FontWeight.bold),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: viewModel.isProcessing
            ? null
            : () => _handleUpload(context, strings, viewModel),
        tooltip: strings.title,
        child: const Icon(Icons.add),
      ),
    );
  }

  Widget _buildBody(
    BuildContext context,
    RagKnowledgeViewModel viewModel,
    RagScreenStrings strings,
    ThemeData theme,
  ) {
    if (viewModel.isInitialLoading) {
      return AppSkeletonizer(
        enabled: true,
        semanticsLabel: strings.loadingKnowledge,
        child: _buildDocumentList(
          context,
          _DocumentListRequest(
            viewModel: viewModel,
            strings: strings,
            theme: theme,
            documents: _kPlaceholderRagDocuments,
          ),
          isSkeleton: true,
        ),
      );
    }

    if (viewModel.initializationError != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32.0),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                Icons.error_outline_rounded,
                size: 64,
                color: theme.colorScheme.error,
              ),
              const SizedBox(height: 16),
              Text(
                strings.initFailed,
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: viewModel.retryInit,
                icon: const Icon(Icons.refresh_rounded),
                label: Text(strings.retry),
              ),
            ],
          ),
        ),
      );
    }

    if (viewModel.documents.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32.0),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                Icons.auto_stories,
                size: 80,
                color: theme.colorScheme.primary.withValues(alpha: 0.3),
              ),
              const SizedBox(height: 20),
              Text(
                strings.noDocuments,
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 12),
              Text(
                strings.uploadHint,
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.textTheme.bodySmall?.color,
                ),
              ),
            ],
          ),
        ),
      );
    }

    return _buildDocumentList(
      context,
      _DocumentListRequest(
        viewModel: viewModel,
        strings: strings,
        theme: theme,
        documents: viewModel.documents,
      ),
    );
  }

  Widget _buildDocumentList(
    BuildContext context,
    _DocumentListRequest request, {
    bool isSkeleton = false,
  }) {
    final viewModel = request.viewModel;
    final strings = request.strings;
    final theme = request.theme;
    final documents = request.documents;
    return ListView.builder(
      physics: isSkeleton
          ? const NeverScrollableScrollPhysics()
          : const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.all(12),
      itemCount: documents.length,
      itemBuilder: (context, index) {
        final doc = documents[index];
        final isPdf = doc.name.toLowerCase().endsWith('.pdf');
        final dateStr = DateFormat('yyyy-MM-dd HH:mm').format(doc.uploadedAt);

        return Card(
          margin: const EdgeInsets.only(bottom: 12),
          elevation: 1,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
          ),
          child: ListTile(
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 16,
              vertical: 8,
            ),
            leading: CircleAvatar(
              backgroundColor: isPdf
                  ? theme.colorScheme.errorContainer
                  : theme.colorScheme.primaryContainer,
              foregroundColor: isPdf
                  ? theme.colorScheme.onErrorContainer
                  : theme.colorScheme.onPrimaryContainer,
              child: Icon(isPdf ? Icons.picture_as_pdf : Icons.description),
            ),
            title: Text(
              doc.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
            subtitle: Padding(
              padding: const EdgeInsets.only(top: 6.0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        Icons.storage_outlined,
                        size: 14,
                        color: theme.textTheme.bodySmall?.color,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        formatRagDocumentSize(doc.sizeBytes),
                        style: theme.textTheme.bodySmall,
                      ),
                      const SizedBox(width: 12),
                      Icon(
                        Icons.grid_view_outlined,
                        size: 14,
                        color: theme.textTheme.bodySmall?.color,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        strings.chunkCount(doc.chunkCount),
                        style: theme.textTheme.bodySmall,
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    strings.uploadedAtLabel(dateStr),
                    style: theme.textTheme.bodySmall,
                  ),
                ],
              ),
            ),
            trailing: IconButton(
              icon: const Icon(Icons.delete_outline),
              color: theme.colorScheme.error,
              onPressed: isSkeleton
                  ? null
                  : () => _handleDelete(context, strings, viewModel, doc),
            ),
          ),
        );
      },
    );
  }
}
