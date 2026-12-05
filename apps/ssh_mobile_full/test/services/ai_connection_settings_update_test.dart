import 'package:feature_ai/feature_ai.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../test_utils/ai_port_adapters.dart';
import '../test_utils/test_storage_adapter.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late TestStorageAdapter storage;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
  });

  tearDown(() async {
    await storage.shutdown();
    storage.dispose();
  });

  test(
    'omitted settings sections keep stored models, search, and API key',
    () async {
      storage = TestStorageAdapter();
      await storage.init();
      attachTestAiRepository(storage);
      await storage.applyAiConnectionSettings(
        const AiConnectionSettingsUpdate(
          model: AiModelSettingsUpdate(
            baseUrl: 'https://api.example.com/v1',
            model: 'demo-model',
            helperModel: 'helper-model',
          ),
          search: AiSearchSettingsUpdate(webSearchEnabled: false),
          credentials: AiCredentialUpdate(apiKey: 'sk-existing'),
        ),
      );

      await storage.applyAiConnectionSettings(
        const AiConnectionSettingsUpdate(
          prompts: AiPromptSettingsUpdate(
            useCustomPrompts: true,
            customSystemPrompt: 'keep the system prompt',
          ),
        ),
      );

      final settings = await storage.loadAiConnectionSettings();
      expect(settings.baseUrl, 'https://api.example.com/v1');
      expect(settings.model, 'demo-model');
      expect(settings.helperModel, 'helper-model');
      expect(settings.webSearchEnabled, isFalse);
      expect(settings.useCustomPrompts, isTrue);
      expect(settings.customSystemPrompt, 'keep the system prompt');
      expect(await storage.getAiApiKey(), 'sk-existing');
    },
  );

  test(
    'empty helper model clears and a later model update can keep it clear',
    () async {
      storage = TestStorageAdapter();
      await storage.init();
      attachTestAiRepository(storage);
      await storage.applyAiConnectionSettings(
        const AiConnectionSettingsUpdate(
          model: AiModelSettingsUpdate(
            baseUrl: 'https://api.example.com/v1',
            model: 'demo-model',
            helperModel: 'helper-model',
            auditModel: 'audit-model',
          ),
        ),
      );

      await storage.applyAiConnectionSettings(
        const AiConnectionSettingsUpdate(
          model: AiModelSettingsUpdate(
            baseUrl: 'https://api.example.com/v1',
            model: 'next-model',
            helperModel: '',
          ),
        ),
      );
      final cleared = await storage.loadAiConnectionSettings();
      expect(cleared.model, 'next-model');
      expect(cleared.helperModel, isEmpty);
      expect(cleared.auditModel, 'audit-model');

      await storage.applyAiConnectionSettings(
        const AiConnectionSettingsUpdate(
          model: AiModelSettingsUpdate(
            baseUrl: 'https://other.example/v1',
            model: 'next-model',
          ),
        ),
      );
      final kept = await storage.loadAiConnectionSettings();
      expect(kept.baseUrl, 'https://other.example/v1');
      expect(kept.helperModel, isEmpty);
      expect(kept.auditModel, 'audit-model');
    },
  );

  test(
    'credential clear is explicit and omitted credentials stay stored',
    () async {
      storage = TestStorageAdapter();
      await storage.init();
      attachTestAiRepository(storage);
      await storage.applyAiConnectionSettings(
        const AiConnectionSettingsUpdate(
          model: AiModelSettingsUpdate(
            baseUrl: 'https://api.example.com/v1',
            model: 'demo-model',
          ),
          credentials: AiCredentialUpdate(
            apiKey: 'sk-existing',
            quarkApiKey: 'quark-secret',
          ),
        ),
      );

      await storage.applyAiConnectionSettings(
        const AiConnectionSettingsUpdate(
          model: AiModelSettingsUpdate(
            baseUrl: 'https://api.example.com/v1',
            model: 'demo-model',
          ),
          credentials: AiCredentialUpdate(apiKey: ''),
        ),
      );
      expect(await storage.getAiApiKey(), 'sk-existing');
      expect(await storage.getQuarkApiKey(), 'quark-secret');

      await storage.applyAiConnectionSettings(
        const AiConnectionSettingsUpdate(
          credentials: AiCredentialUpdate(clearApiKey: true),
        ),
      );
      expect(await storage.getAiApiKey(), isNull);
      expect(await storage.getQuarkApiKey(), 'quark-secret');

      await storage.applyAiConnectionSettings(
        const AiConnectionSettingsUpdate(
          credentials: AiCredentialUpdate(quarkApiKey: ''),
        ),
      );
      expect(await storage.getQuarkApiKey(), isNull);
    },
  );
}
