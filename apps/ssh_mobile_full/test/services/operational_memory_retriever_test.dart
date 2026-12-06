import 'package:flutter/foundation.dart';
import '../test_utils/ai_port_adapters.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:feature_ai/ai_chat.dart';
import 'package:feature_rag/feature_rag.dart' as feature_rag;

import '../test_utils/test_storage_adapter.dart';
import 'package:feature_ai/ai_skills.dart';
import 'package:ssh_mobile/utils/text_chunker.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late TestStorageAdapter storage;
  late OperationalMemoryRetriever retriever;

  setUp(() async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});

    storage = TestStorageAdapter();
    await storage.init();
    // Operational memory reads AI chat history through the injected repository；
    // 测试夹具显式安装独立内存仓库，保持模块边界和资源生命周期可验证。
    attachTestAiRepository(storage);
    retriever = OperationalMemoryRetriever(
      storageService: aiStoragePort(storage),
    );
  });

  tearDown(() {
    storage.dispose();
    debugDefaultTargetPlatformOverride = null;
  });

  test('Skill hits recall with frontmatter metadata fallback', () async {
    final skill = AiSkillRecord(
      id: 'skill-fm-test',
      name: '',
      description: '',
      content: '''---
name: Nginx Deploy Guide
description: Steps to setup reverse proxy and static sites
---

This is the main body that mentions proxying.''',
      enabled: true,
      references: const [],
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
    );

    await storage.saveAiSkill(skill);

    // 1. 尝试用 frontmatter 的 description 检索
    final resultDesc = await retriever.retrieve(
      OperationalMemoryRetrievalRequest(
        query: OperationalMemoryQuery(query: 'reverse proxy'),
      ),
    );
    expect(resultDesc.hits, isNotEmpty);
    expect(resultDesc.hits.first.title, equals('Nginx Deploy Guide'));

    // 2. 尝试用 frontmatter 的 name 检索
    final resultName = await retriever.retrieve(
      OperationalMemoryRetrievalRequest(
        query: OperationalMemoryQuery(query: 'Nginx Deploy'),
      ),
    );
    expect(resultName.hits, isNotEmpty);
    expect(resultName.hits.first.title, equals('Nginx Deploy Guide'));
  });

  test(
    'Skill hits recall with references title or content and clips matches',
    () async {
      final skill = AiSkillRecord(
        id: 'skill-ref-test',
        name: 'Docker Management',
        description: 'How to manage docker containers',
        content: 'Main docker instructions...',
        enabled: true,
        references: const [
          SkillReferenceItem(
            title: 'Docker Prune Command',
            content: 'Run docker system prune -a to clean up resources.',
          ),
          SkillReferenceItem(
            title: 'Kubernetes Apply Guide',
            content: 'Use kubectl apply -f manifest.yaml for deployments.',
          ),
        ],
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );

      await storage.saveAiSkill(skill);

      // 1. 通过 reference title 检索
      final resultTitle = await retriever.retrieve(
        OperationalMemoryRetrievalRequest(
          query: OperationalMemoryQuery(query: 'Prune Command'),
        ),
      );
      expect(resultTitle.hits, isNotEmpty);
      expect(
        resultTitle.hits.first.content,
        contains('### Reference: Docker Prune Command'),
      );
      expect(
        resultTitle.hits.first.content,
        isNot(contains('Kubernetes Apply Guide')),
      );

      // 2. 通过 reference content 检索
      final resultCont = await retriever.retrieve(
        OperationalMemoryRetrievalRequest(
          query: OperationalMemoryQuery(query: 'kubectl apply'),
        ),
      );
      expect(resultCont.hits, isNotEmpty);
      expect(
        resultCont.hits.first.content,
        contains('### Reference: Kubernetes Apply Guide'),
      );
      expect(
        resultCont.hits.first.content,
        isNot(contains('Docker Prune Command')),
      );
    },
  );

  test('Chinese text tokenization and recall for skills', () async {
    final skill = AiSkillRecord(
      id: 'skill-zh-test',
      name: '部署Nginx服务器',
      description: '配置反向代理与静态资源服务器的指南',
      content: '一些关于运维的记录。',
      enabled: true,
      references: const [],
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
    );

    await storage.saveAiSkill(skill);

    // 1. 通过中文短语词检索（分词优化）
    final resultZh = await retriever.retrieve(
      OperationalMemoryRetrievalRequest(
        query: OperationalMemoryQuery(query: '部署反向代理'),
      ),
    );
    expect(resultZh.hits, isNotEmpty);
    expect(resultZh.hits.first.title, equals('部署Nginx服务器'));
  });

  test(
    'Legacy Skill JSON import handles missing name/description and fallbacks properly',
    () async {
      final legacyJson = <String, dynamic>{
        'id': 'legacy-skill-1',
        'content': '''---
name: Legacy Imported Title
description: Legacy Imported Desc
---
body instructions here''',
        'enabled': true,
        'createdAt': DateTime.now().toIso8601String(),
        'updatedAt': DateTime.now().toIso8601String(),
      };

      final record = AiSkillRecord.fromJson(legacyJson);

      expect(record.name, isEmpty);
      expect(record.description, isEmpty);
      expect(record.displayName, equals('Legacy Imported Title'));
      expect(record.displayDescription, equals('Legacy Imported Desc'));

      await storage.saveAiSkill(record);

      final result = await retriever.retrieve(
        OperationalMemoryRetrievalRequest(
          query: OperationalMemoryQuery(query: 'Imported Title'),
        ),
      );
      expect(result.hits, isNotEmpty);
      expect(result.hits.first.title, equals('Legacy Imported Title'));
      expect(result.hits.first.content, contains('body instructions here'));
    },
  );

  test(
    'fallbacks to legacy search when SkillIndexService throws Exception',
    () async {
      final brokenRetriever = OperationalMemoryRetriever(
        storageService: aiStoragePort(storage),
        skillIndexService: _MockBrokenSkillIndexService(),
      );

      final skill = AiSkillRecord(
        id: 'skill-fallback-test',
        name: 'Nginx Service',
        description: 'Setup nginx service web',
        content: 'Nginx commands...',
        enabled: true,
        references: const [],
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );
      await storage.saveAiSkill(skill);

      // Should successfully retrieve and fallback to legacy search without throwing exception
      final result = await brokenRetriever.retrieve(
        OperationalMemoryRetrievalRequest(
          query: OperationalMemoryQuery(query: 'nginx service web'),
        ),
      );
      expect(result.hits, isNotEmpty);
      expect(result.hits.first.title, equals('Nginx Service'));
    },
  );

  test(
    'trace hits skip rag context and bonus the selected connection',
    () async {
      final now = DateTime.utc(2026, 12, 6, 8);
      await storage.saveAiChat(
        AiChatRecord(
          id: 'chat-trace',
          title: 'Ops',
          model: 'test-model',
          createdAt: now,
          updatedAt: now,
          messages: [
            AiChatMessageRecord(
              role: 'user',
              text: 'nginx reload',
              createdAt: now,
              traces: [
                AiMessageTrace(
                  id: 'user-trace',
                  kind: 'tool',
                  title: 'nginx reload user',
                  content: 'nginx reload from the user role',
                  createdAt: now,
                ),
              ],
            ),
            AiChatMessageRecord(
              role: 'assistant',
              text: 'Checked the service',
              createdAt: now,
              traces: [
                AiMessageTrace(
                  id: 'rag-trace',
                  kind: 'rag_context',
                  title: 'nginx reload rag',
                  content: 'secret-rag-body',
                  createdAt: now,
                ),
                AiMessageTrace(
                  id: 'tool-trace',
                  kind: 'tool',
                  title: 'nginx reload failed',
                  content: 'systemctl reload nginx',
                  createdAt: now,
                ),
              ],
              todoSteps: const [
                AiTodoStep(
                  id: 'step-1',
                  name: 'Reload',
                  command: 'systemctl reload nginx',
                  description: 'Reload the service',
                  connectionId: 'conn-1',
                ),
              ],
            ),
          ],
        ),
      );

      final scoped = await retriever.retrieve(
        OperationalMemoryRetrievalRequest(
          query: OperationalMemoryQuery(
            query: 'nginx',
            selectedConnectionIds: const {'conn-1'},
          ),
        ),
      );
      final unscoped = await retriever.retrieve(
        OperationalMemoryRetrievalRequest(
          query: OperationalMemoryQuery(query: 'nginx'),
        ),
      );
      final scopedTrace = scoped.hits.singleWhere(
        (hit) => hit.sourceType == 'trace',
      );
      final unscopedTrace = unscoped.hits.singleWhere(
        (hit) => hit.sourceType == 'trace',
      );

      expect(scopedTrace.title, 'nginx reload failed');
      expect(scopedTrace.content, 'systemctl reload nginx');
      expect(scopedTrace.score, 2);
      expect(unscopedTrace.score, 1);
      expect(
        scoped.hits.map((hit) => hit.content).join('\n'),
        isNot(contains('secret-rag-body')),
      );
      expect(
        scoped.hits.map((hit) => hit.content).join('\n'),
        isNot(contains('user role')),
      );
    },
  );

  test('forwards the turn-scoped RAG mode, limit, and key', () async {
    final recordingRag = _RecordingTestRagService(storage: storage);
    final scopedRetriever = OperationalMemoryRetriever(
      storageService: aiStoragePort(storage),
      ragService: aiRagCapability(recordingRag),
    );

    await scopedRetriever.retrieve(
      OperationalMemoryRetrievalRequest(
        query: OperationalMemoryQuery(query: 'nginx status'),
        rag: const OperationalMemoryRagQuery(
          enabled: true,
          limit: 8,
          searchMode: 'hybrid',
          aliyunApiKey: 'turn-key',
        ),
      ),
    );

    expect(recordingRag.receivedLimit, 8);
    expect(recordingRag.receivedSearchMode, 'hybrid');
    expect(recordingRag.receivedExpectedKey, isTrue);
  });
}

class _RecordingTestRagService extends ChangeNotifier
    implements feature_rag.RagCapability {
  int? receivedLimit;
  String? receivedSearchMode;
  bool receivedExpectedKey = false;

  _RecordingTestRagService({required TestStorageAdapter storage});

  @override
  Future<List<RagChunk>> retrieve(
    feature_rag.RagRetrievalRequest request,
  ) async {
    receivedLimit = request.limit;
    receivedSearchMode = request.options.searchMode;
    receivedExpectedKey = request.options.aliyunApiKey == 'turn-key';
    return const [];
  }
}

class _MockBrokenSkillIndexService extends SkillIndexService {
  @override
  void updateIndex(List<AiSkillRecord> skills) {
    throw StateError('Mock index error');
  }
}
