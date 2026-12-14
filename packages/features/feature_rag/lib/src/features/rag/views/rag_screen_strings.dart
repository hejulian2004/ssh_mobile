import 'package:flutter/foundation.dart';

/// RAG 知识库页面的展示文案与数值格式化。
///
/// 从 `rag_knowledge_screen.dart` 拆出：本地化文案表与文件大小格式化是一项独立的
/// 展示职责，页面 Widget 只消费它，不拥有它。对话框等兄弟组件也复用同一份文案，
/// 避免同一条错误提示在两个文件里各写一遍而逐渐漂移。
@immutable
class RagScreenStrings {
  final bool isEn;
  const RagScreenStrings(this.isEn);

  String get title => isEn ? 'Ops Knowledge Base' : '运维知识库';
  String get loadingKnowledge =>
      isEn ? 'Loading knowledge base...' : '正在加载运维知识库...';
  String get initFailed =>
      isEn ? 'Failed to initialize knowledge base' : '知识库初始化失败';
  String get retry => isEn ? 'Retry' : '重试';
  String get noDocuments => isEn ? 'No documents uploaded yet' : '暂无上传的运维文档';
  String get uploadHint => isEn
      ? 'Tap + to upload a document (PDF, Markdown, Txt, Log)'
      : '点击右下角 + 按钮上传本地 PDF、Markdown 或文本日志文档';
  String get documentName => isEn ? 'Document Name' : '文档名称';
  String get uploadTime => isEn ? 'Uploaded At' : '上传时间';
  String get size => isEn ? 'Size' : '大小';
  String get chunks => isEn ? 'Chunks' : '分块数';
  String get deleteConfirmTitle => isEn ? 'Delete Document' : '删除文档';
  String deleteConfirmContent(String name) => isEn
      ? 'Are you sure you want to delete "$name" from the knowledge base?'
      : '确定要从知识库中删除文档 "$name" 吗？该操作不可恢复。';
  String get delete => isEn ? 'Delete' : '删除';
  String get cancel => isEn ? 'Cancel' : '取消';
  String get uploading => isEn ? 'Uploading & indexing...' : '正在上传并构建索引...';
  String get errorNoText =>
      isEn ? 'No valid text found in this document.' : '未在文档中提取到有效文本内容。';
  String get successAdded =>
      isEn ? 'Document indexed successfully' : '文档上传并构建索引成功';
  String get deleteFailed => isEn ? 'Delete failed' : '删除失败';
  String get errorAdd => isEn ? 'Failed to process document' : '上传/处理文档失败';
  String get errorTooLarge => isEn
      ? 'File is larger than the knowledge base limit (16 MB)'
      : '文件超过知识库上限（16 MB）';

  /// Localized aliyun API key label.
  String get aliyunApiKey => isEn ? 'Aliyun DashScope API Key' : '阿里云百炼 API 密钥';

  /// Localized aliyun API key example.
  String get aliyunApiKeyExample =>
      isEn ? 'apiKey (e.g. sk-...)' : 'API 密钥（例如 sk-…）';

  String get aliyunSettings =>
      isEn ? 'Aliyun DashScope Settings' : '阿里云 DashScope 设置';
  String get aliyunHint => isEn
      ? 'Configure the API Key to enable semantic vector and hybrid search. DashScope keys start with "sk-".'
      : '配置 API 密钥以启用语义向量与双模混合检索。通义千问 DashScope 密钥通常以 "sk-" 开头。';
  String get save => isEn ? 'Save' : '保存';
  String chunkCount(int count) => isEn ? '$count chunks' : '$count 个分块';
  String uploadedAtLabel(String date) =>
      isEn ? 'Uploaded at $date' : '上传于 $date';
}

/// 文档大小的展示格式化：≥1 MiB 用 MB，其余用 KB。
///
/// 与 `RagCachePolicy` 的字节口径无关，只是 UI 呈现，因此留在视图层而不是策略层。
String formatRagDocumentSize(int bytes) {
  if (bytes >= 1024 * 1024) {
    return '${(bytes / (1024 * 1024)).toStringAsFixed(2)} MB';
  }
  return '${(bytes / 1024).toStringAsFixed(1)} KB';
}
