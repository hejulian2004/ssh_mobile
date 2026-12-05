part of '../ai_storage_adapter.dart';

extension SettingsOps on AppAiStorageAdapter {
  /// 从 SharedPreferences 读取密钥缓存开关和 TTL
  Future<void> _loadSecretCacheSettings() async {
    if (_prefs == null) return;
    _secretCacheEnabled =
        _prefs!.getBool(AppAiStorageAdapter._secretCacheEnabledKey) ?? true;

    final ttlSeconds = _prefs!.getInt(
      AppAiStorageAdapter._secretCacheTtlSecondsKey,
    );
    if (ttlSeconds != null && ttlSeconds > 0) {
      _secretCacheTtl = _normalizeSecretCacheTtl(Duration(seconds: ttlSeconds));
    } else {
      _secretCacheTtl = AppAiStorageAdapter._defaultSecretCacheTtl;
    }
  }

  /// 将用户输入的 TTL 规整到预设选项中最接近的大于等于值
  Duration _normalizeSecretCacheTtl(Duration value) {
    final requested = value.inMinutes.clamp(1, 120);
    final normalized = AppAiStorageAdapter._memorySecretTtlOptionsMinutes
        .firstWhere(
          (option) => option >= requested,
          orElse: () => AppAiStorageAdapter._memorySecretTtlOptionsMinutes.last,
        );
    return Duration(minutes: normalized);
  }

  Future<void> setSecretCacheEnabled(bool enabled) async {
    if (!_initialized || _prefs == null) return;
    if (_secretCacheEnabled == enabled) return;
    _secretCacheEnabled = enabled;
    if (!enabled) {
      clearSecretCache();
    }
    await _prefs!.setBool(AppAiStorageAdapter._secretCacheEnabledKey, enabled);
    notifyStorageListeners();
  }

  Future<void> setSecretCacheTtl(Duration ttl) async {
    if (!_initialized || _prefs == null) return;
    final normalized = _normalizeSecretCacheTtl(ttl);
    if (_secretCacheTtl == normalized) return;
    _secretCacheTtl = normalized;
    await _prefs!.setInt(
      AppAiStorageAdapter._secretCacheTtlSecondsKey,
      normalized.inSeconds,
    );
    notifyStorageListeners();
  }

  /// 清除所有内存中缓存的秘密（密码/私钥/API Key）
  void clearSecretCache() {
    _secretCache.remove(AppAiStorageAdapter._memoryAiApiKeyCacheKey);
    for (final key in _secretCache.keys.toList()) {
      if (key.startsWith(AppAiStorageAdapter._passwordSecretKeyPrefix) ||
          key.startsWith(AppAiStorageAdapter._privateKeySecretKeyPrefix)) {
        _secretCache.remove(key);
      }
    }
  }

  /// 加载 AI 连接设置（baseUrl、model、timeout 等），
  /// 各字段为空时返回合理的默认值。
  Future<AiConnectionSettings> loadAiConnectionSettings() async {
    final model = _readAiModelPreferences();
    final webSearchEngine = AiWebSearchEngine.normalize(
      _prefs?.getString(AppAiStorageAdapter._aiWebSearchEngineKey),
    );
    final quarkSearchEndpoint =
        _prefs
            ?.getString(AppAiStorageAdapter._aiQuarkSearchEndpointKey)
            ?.trim() ??
        'https://dashscope.aliyuncs.com/api/v1/services/search/quark';
    final credentials = await _loadAiCredentialMetadata();
    final prompts = _readAiPromptPreferences();
    final apiFormatStr = _prefs?.getString(AppAiStorageAdapter._aiApiFormatKey);
    final apiFormat = LlmApiFormat.fromValue(apiFormatStr);
    final timeoutSeconds = await getAiRequestTimeoutSeconds();
    final webSearchEnabled =
        _prefs?.getBool(AppAiStorageAdapter._aiWebSearchEnabledKey) ?? true;
    final webSearchMaxResults = AiWebSearchMaxResults.normalize(
      _prefs?.getInt(AppAiStorageAdapter._aiWebSearchMaxResultsKey),
    );
    final limits = _readAiRuntimeLimits();
    return AiConnectionSettings(
      baseUrl: model.baseUrl,
      model: model.model,
      helperModel: model.helperModel,
      auditModel: model.auditModel,
      modelFallbackPolicy: model.modelFallbackPolicy,
      contextWindowTokens: AiContextWindowSize.normalize(model.contextWindow),
      timeoutSeconds: timeoutSeconds,
      deepSeekThinkingEnabled: model.thinkingEnabled,
      deepSeekReasoningEffort: model.reasoningEffort,
      openAiReasoningEffort: model.openAiReasoningEffort,
      webSearchEnabled: webSearchEnabled,
      webSearchMaxResults: webSearchMaxResults,
      webSearchEngine: webSearchEngine,
      quarkSearchEndpoint: quarkSearchEndpoint,
      hasQuarkApiKey: credentials.hasQuarkApiKey,
      multiAgentEnabled: limits.multiAgentEnabled,
      multiAgentMaxAgents: limits.multiAgentMaxAgents,
      postToolReviewEnabled: limits.postToolReviewEnabled,
      toolCallBudget: limits.toolCallBudget,
      agentLoopMode: limits.agentLoopMode,
      maxImageSizeBytes: limits.maxImageSizeBytes,
      maxFileSizeBytes: limits.maxFileSizeBytes,
      hasApiKey: credentials.hasApiKey,
      activeApiKeyId: credentials.activeApiKeyId,
      activeApiKeyMasked: credentials.activeApiKeyMasked,
      useCustomPrompts: prompts.useCustomPrompts,
      customSystemPrompt: prompts.customSystemPrompt,
      customPlannerPrompt: prompts.customPlannerPrompt,
      customOperatorPrompt: prompts.customOperatorPrompt,
      customExplorePrompt: prompts.customExplorePrompt,
      customReviewerPrompt: prompts.customReviewerPrompt,
      customSummarizerPrompt: prompts.customSummarizerPrompt,
      customCoordinatorPrompt: prompts.customCoordinatorPrompt,
      apiFormat: apiFormat,
    );
  }

  ({
    String baseUrl,
    String model,
    String helperModel,
    String auditModel,
    String modelFallbackPolicy,
    int? contextWindow,
    bool thinkingEnabled,
    String reasoningEffort,
    String openAiReasoningEffort,
  })
  _readAiModelPreferences() {
    final baseUrl = _readAiModelText(
      AppAiStorageAdapter._aiBaseUrlKey,
      fallback: 'https://api.deepseek.com',
    );
    final model = _readAiModelText(
      AppAiStorageAdapter._aiModelKey,
      fallback: 'deepseek-v4-flash',
    );
    final helperModel = _readAiModelText(AppAiStorageAdapter._aiHelperModelKey);
    final auditModel = _readAiModelText(AppAiStorageAdapter._aiAuditModelKey);
    final modelFallbackPolicy = AgentModelFallbackPolicy.normalize(
      _prefs?.getString(AppAiStorageAdapter._aiModelFallbackPolicyKey),
    );
    final contextWindow = _prefs?.getInt(
      AppAiStorageAdapter._aiContextWindowKey,
    );
    final thinkingEnabled =
        _prefs?.getBool(AppAiStorageAdapter._aiDeepSeekThinkingEnabledKey) ??
        true;
    final reasoningEffort = DeepSeekReasoningEffort.normalize(
      _prefs?.getString(AppAiStorageAdapter._aiDeepSeekReasoningEffortKey),
    );
    final openAiReasoningEffort = OpenAiReasoningEffort.normalize(
      _prefs?.getString(AppAiStorageAdapter._aiOpenAiReasoningEffortKey),
    );
    return (
      baseUrl: baseUrl,
      model: model,
      helperModel: helperModel,
      auditModel: auditModel,
      modelFallbackPolicy: modelFallbackPolicy,
      contextWindow: contextWindow,
      thinkingEnabled: thinkingEnabled,
      reasoningEffort: reasoningEffort,
      openAiReasoningEffort: openAiReasoningEffort,
    );
  }

  String _readAiModelText(String key, {String fallback = ''}) {
    final value = _prefs?.getString(key)?.trim() ?? '';
    return value.isEmpty ? fallback : value;
  }

  Future<
    ({
      bool hasQuarkApiKey,
      bool hasApiKey,
      String? activeApiKeyId,
      String? activeApiKeyMasked,
    })
  >
  _loadAiCredentialMetadata() async {
    final quarkApiKey = await getQuarkApiKey();
    final hasQuarkApiKey = quarkApiKey?.isNotEmpty == true;
    final apiKey = await getAiApiKey();
    final activeApiKeyId = await getSelectedAiApiKeyId();
    final hasApiKey = apiKey?.isNotEmpty == true;
    final activeApiKeyMasked = hasApiKey ? maskAiApiKey(apiKey!) : null;
    return (
      hasQuarkApiKey: hasQuarkApiKey,
      hasApiKey: hasApiKey,
      activeApiKeyId: activeApiKeyId,
      activeApiKeyMasked: activeApiKeyMasked,
    );
  }

  ({
    bool useCustomPrompts,
    String customSystemPrompt,
    String customPlannerPrompt,
    String customOperatorPrompt,
    String customExplorePrompt,
    String customReviewerPrompt,
    String customSummarizerPrompt,
    String customCoordinatorPrompt,
  })
  _readAiPromptPreferences() {
    final preferences = _prefs;
    String readPrompt(String key) => preferences?.getString(key) ?? '';
    return (
      useCustomPrompts:
          preferences?.getBool(AppAiStorageAdapter._aiUseCustomPromptsKey) ??
          false,
      customSystemPrompt: readPrompt(
        AppAiStorageAdapter._aiCustomSystemPromptKey,
      ),
      customPlannerPrompt: readPrompt(
        AppAiStorageAdapter._aiCustomPlannerPromptKey,
      ),
      customOperatorPrompt: readPrompt(
        AppAiStorageAdapter._aiCustomOperatorPromptKey,
      ),
      customExplorePrompt: readPrompt(
        AppAiStorageAdapter._aiCustomExplorePromptKey,
      ),
      customReviewerPrompt: readPrompt(
        AppAiStorageAdapter._aiCustomReviewerPromptKey,
      ),
      customSummarizerPrompt: readPrompt(
        AppAiStorageAdapter._aiCustomSummarizerPromptKey,
      ),
      customCoordinatorPrompt: readPrompt(
        AppAiStorageAdapter._aiCustomCoordinatorPromptKey,
      ),
    );
  }

  ({
    bool multiAgentEnabled,
    int multiAgentMaxAgents,
    bool postToolReviewEnabled,
    int toolCallBudget,
    String agentLoopMode,
    int maxImageSizeBytes,
    int maxFileSizeBytes,
  })
  _readAiRuntimeLimits() => (
    multiAgentEnabled:
        _prefs?.getBool(AppAiStorageAdapter._aiMultiAgentEnabledKey) ?? true,
    multiAgentMaxAgents: AiMultiAgentMaxAgents.normalize(
      _prefs?.getInt(AppAiStorageAdapter._aiMultiAgentMaxAgentsKey),
    ),
    postToolReviewEnabled:
        _prefs?.getBool(AppAiStorageAdapter._aiPostToolReviewEnabledKey) ??
        true,
    toolCallBudget: AiToolCallBudget.normalize(
      _prefs?.getInt(AppAiStorageAdapter._aiToolCallBudgetKey),
    ),
    agentLoopMode: AiAgentLoopMode.normalize(
      _prefs?.getString(AppAiStorageAdapter._aiAgentLoopModeKey),
    ),
    maxImageSizeBytes: AiUploadSizeLimit.normalizeImage(
      _prefs?.getInt(AppAiStorageAdapter._aiMaxImageSizeBytesKey),
    ),
    maxFileSizeBytes: AiUploadSizeLimit.normalizeFile(
      _prefs?.getInt(AppAiStorageAdapter._aiMaxFileSizeBytesKey),
    ),
  );

  Future<List<String>> loadCachedAiModels({String? baseUrl}) async {
    if (!_initialized || _prefs == null) return const [];
    final normalizedBaseUrl = _normalizeAiModelsCacheBaseUrl(
      baseUrl?.trim().isNotEmpty == true
          ? baseUrl!
          : (_prefs!.getString(AppAiStorageAdapter._aiBaseUrlKey) ??
                'https://api.deepseek.com'),
    );
    if (normalizedBaseUrl.isEmpty) return const [];
    final cache = _readAiModelsCacheMap();
    return List.unmodifiable(cache[normalizedBaseUrl] ?? const <String>[]);
  }

  Future<List<String>> loadAiBaseUrlHistory() async {
    if (!_initialized || _prefs == null) return const [];
    final currentBaseUrl = _prefs?.getString(AppAiStorageAdapter._aiBaseUrlKey);
    return List.unmodifiable(
      _normalizeAiBaseUrlHistory(
        _readStringListPref(AppAiStorageAdapter._aiBaseUrlHistoryKey),
        prependValue: currentBaseUrl,
      ),
    );
  }

  Future<void> removeAiBaseUrlHistoryEntry(String baseUrl) async {
    if (!_initialized || _prefs == null) return;
    final normalizedTarget = _normalizeAiModelsCacheBaseUrl(baseUrl);
    if (normalizedTarget.isEmpty) return;
    final nextHistory = _normalizeAiBaseUrlHistory(
      _readStringListPref(AppAiStorageAdapter._aiBaseUrlHistoryKey),
    )..remove(normalizedTarget);
    await _writeStringListPref(
      AppAiStorageAdapter._aiBaseUrlHistoryKey,
      nextHistory,
    );
  }

  Future<List<AiApiKeyHistoryEntry>> loadAiApiKeyHistory() async {
    if (!_initialized || _prefs == null) return const [];
    await _ensureAiApiKeyHistoryMigrated();
    final selectedId = await getSelectedAiApiKeyId();
    final ids = _readAiApiKeyRefIds();
    final entries = <AiApiKeyHistoryEntry>[];
    final staleIds = <String>[];
    for (final id in ids) {
      final value = await _readSecure(_aiApiKeyStorageKey(id));
      final normalized = _normalizeAiApiKey(value);
      if (normalized == null) {
        staleIds.add(id);
        if (value != null && value.isNotEmpty) {
          await _deleteSecure(_aiApiKeyStorageKey(id));
        }
        continue;
      }
      entries.add(
        AiApiKeyHistoryEntry(
          id: id,
          maskedValue: maskAiApiKey(normalized),
          isSelected: id == selectedId,
        ),
      );
    }
    if (staleIds.isNotEmpty) {
      final nextIds = ids.where((id) => !staleIds.contains(id)).toList();
      await _writeAiApiKeyRefIds(nextIds);
      if (selectedId != null && staleIds.contains(selectedId)) {
        await _setSelectedAiApiKeyId(nextIds.isNotEmpty ? nextIds.first : null);
      }
    }
    return List.unmodifiable(entries);
  }

  /// Alias for loadAiApiKeyHistory to support getAiApiKeyHistory
  Future<List<AiApiKeyHistoryEntry>> getAiApiKeyHistory() =>
      loadAiApiKeyHistory();

  Future<String?> getAiApiKeyById(String id) async {
    if (!_initialized) return null;
    await _ensureAiApiKeyHistoryMigrated();
    final normalizedId = id.trim();
    if (normalizedId.isEmpty) return null;
    final value = await _readSecure(_aiApiKeyStorageKey(normalizedId));
    return _normalizeAiApiKey(value);
  }

  Future<void> removeAiApiKeyHistoryEntry(String id) async {
    if (!_initialized || _prefs == null) return;
    await _ensureAiApiKeyHistoryMigrated();
    final ids = _readAiApiKeyRefIds();
    if (!ids.contains(id)) return;
    final nextIds = ids.where((item) => item != id).toList();
    await _deleteSecure(_aiApiKeyStorageKey(id));
    await _writeAiApiKeyRefIds(nextIds);
    final selectedId = _prefs
        ?.getString(AppAiStorageAdapter._aiSelectedApiKeyIdKey)
        ?.trim();
    if (selectedId == id) {
      await _setSelectedAiApiKeyId(nextIds.isNotEmpty ? nextIds.first : null);
    }
    _secretCache.remove(AppAiStorageAdapter._memoryAiApiKeyCacheKey);
  }

  /// Alias for removeAiApiKeyHistoryEntry to support deleteAiApiKey
  Future<void> deleteAiApiKey(String id) => removeAiApiKeyHistoryEntry(id);

  Future<String?> getSelectedAiApiKeyId() async {
    if (!_initialized || _prefs == null) return null;
    await _ensureAiApiKeyHistoryMigrated();
    final ids = _readAiApiKeyRefIds();
    if (ids.isEmpty) {
      await _setSelectedAiApiKeyId(null);
      return null;
    }
    final selectedId = _prefs
        ?.getString(AppAiStorageAdapter._aiSelectedApiKeyIdKey)
        ?.trim();
    if (selectedId != null && ids.contains(selectedId)) {
      return selectedId;
    }
    final fallbackId = ids.first;
    await _setSelectedAiApiKeyId(fallbackId);
    return fallbackId;
  }

  /// Alias for _setSelectedAiApiKeyId to support selectAiApiKey
  Future<void> selectAiApiKey(String id) => _setSelectedAiApiKeyId(id);

  Future<void> saveCachedAiModels({
    required String baseUrl,
    required Iterable<String> models,
  }) async {
    if (!_initialized || _prefs == null) return;
    final normalizedBaseUrl = _normalizeAiModelsCacheBaseUrl(baseUrl);
    if (normalizedBaseUrl.isEmpty) return;
    final normalizedModels = _normalizeAiModelList(models);
    final cache = _readAiModelsCacheMap();
    if (normalizedModels.isEmpty) {
      cache.remove(normalizedBaseUrl);
    } else {
      cache[normalizedBaseUrl] = normalizedModels;
    }
    await _prefs!.setString(
      AppAiStorageAdapter._aiModelsCacheKey,
      jsonEncode(cache),
    );
  }

  Future<void> clearCachedAiModels({String? baseUrl}) async {
    if (!_initialized || _prefs == null) return;
    if (baseUrl == null) {
      await _prefs!.remove(AppAiStorageAdapter._aiModelsCacheKey);
      return;
    }
    final normalizedBaseUrl = _normalizeAiModelsCacheBaseUrl(baseUrl);
    if (normalizedBaseUrl.isEmpty) return;
    final cache = _readAiModelsCacheMap();
    cache.remove(normalizedBaseUrl);
    if (cache.isEmpty) {
      await _prefs!.remove(AppAiStorageAdapter._aiModelsCacheKey);
      return;
    }
    await _prefs!.setString(
      AppAiStorageAdapter._aiModelsCacheKey,
      jsonEncode(cache),
    );
  }

  Future<int> getAiRequestTimeoutSeconds() async {
    return AiRequestTimeout.normalize(
      _prefs?.getInt(AppAiStorageAdapter._aiTimeoutSecondsKey),
    );
  }

  Future<String?> getAiApiKey() async {
    if (!_initialized) return null;
    await _ensureAiApiKeyHistoryMigrated();
    final cache = _readCachedSecretEntry(
      AppAiStorageAdapter._memoryAiApiKeyCacheKey,
    );
    if (cache != null) return cache.value;

    while (true) {
      final selectedId = await getSelectedAiApiKeyId();
      if (selectedId == null) {
        _secretCache.remove(AppAiStorageAdapter._memoryAiApiKeyCacheKey);
        return null;
      }
      final value = await _readSecure(_aiApiKeyStorageKey(selectedId));
      final normalized = _normalizeAiApiKey(value);
      if (value != null && value.isNotEmpty && normalized == null) {
        await removeAiApiKeyHistoryEntry(selectedId);
        AppLogService.instance.warning(
          'Invalid LLM API key cleared',
          details:
              'Stored key contained characters that cannot be used safely.',
        );
        continue;
      }
      if (_secretCacheEnabled) {
        _secretCache[AppAiStorageAdapter._memoryAiApiKeyCacheKey] =
            _MemorySecret(value: normalized, loadedAt: DateTime.now());
      }
      return normalized;
    }
  }

  Future<String?> getQuarkApiKey() async {
    if (!_initialized) return null;
    final value = await _readSecure(AppAiStorageAdapter._quarkApiKeySecureKey);
    return value?.trim();
  }

  Future<void> saveQuarkApiKey(String key) async {
    if (!_initialized) return;
    final trimmed = key.trim();
    if (trimmed.isEmpty) {
      await _deleteSecure(AppAiStorageAdapter._quarkApiKeySecureKey);
    } else {
      await _writeSecure(AppAiStorageAdapter._quarkApiKeySecureKey, trimmed);
    }
  }

  Future<void> clearQuarkApiKey() async {
    if (!_initialized) return;
    await _deleteSecure(AppAiStorageAdapter._quarkApiKeySecureKey);
  }

  Future<String?> getAliyunApiKey() async {
    if (!_initialized) return null;
    final value = await _readSecure(AppAiStorageAdapter._aliyunApiKeySecureKey);
    return value?.trim();
  }

  Future<void> saveAliyunApiKey(String key) async {
    if (!_initialized) return;
    final trimmed = key.trim();
    if (trimmed.isEmpty) {
      await _deleteSecure(AppAiStorageAdapter._aliyunApiKeySecureKey);
    } else {
      await _writeSecure(AppAiStorageAdapter._aliyunApiKeySecureKey, trimmed);
    }
  }

  Future<void> _saveAiConnectionSettings(
    AiConnectionSettingsUpdate update,
  ) async {
    if (!_initialized || _prefs == null) return;
    final modelUpdate = update.model;
    final model = modelUpdate == null
        ? null
        : await _saveAiModelPreferences(modelUpdate);
    final search = update.search;
    if (search != null) await _saveAiSearchPreferences(search);
    final prompts = update.prompts;
    if (prompts != null) await _saveAiPromptPreferences(prompts);
    final limits = update.limits;
    if (limits != null) await _saveAiLimitPreferences(limits);

    final credentials = update.credentials;
    final apiKey = credentials?.apiKey;
    final selectedApiKeyId = credentials?.selectedApiKeyId;
    final clearApiKey = credentials?.clearApiKey ?? false;
    final quarkApiKey = credentials?.quarkApiKey;
    final clearQuarkApiKey = credentials?.clearQuarkApiKey ?? false;
    final loggedModel = model ?? _storedModelLogFields();
    await _ensureAiApiKeyHistoryMigrated();
    var apiKeyUpdated = false;
    final hasReplacementApiKey = apiKey?.trim().isNotEmpty == true;
    if (hasReplacementApiKey) {
      final replacementApiKey = apiKey!;
      final normalizedApiKey = _normalizeAiApiKey(apiKey);
      if (normalizedApiKey == null) {
        AppLogService.instance.warning(
          'LLM settings rejected invalid API key',
          details:
              'hasBaseUrl=${loggedModel.baseUrl.isNotEmpty} modelConfigured=${loggedModel.model.isNotEmpty} apiKeyProvided=${replacementApiKey.isNotEmpty}',
        );
        throw const FormatException('Invalid API key format.');
      }
      final selectedId = await _upsertAiApiKeyHistoryEntry(normalizedApiKey);
      await _setSelectedAiApiKeyId(selectedId);
      if (_secretCacheEnabled) {
        _secretCache[AppAiStorageAdapter._memoryAiApiKeyCacheKey] =
            _MemorySecret(value: normalizedApiKey, loadedAt: DateTime.now());
      }
      apiKeyUpdated = true;
    } else if (selectedApiKeyId?.trim().isNotEmpty == true) {
      await _setSelectedAiApiKeyId(selectedApiKeyId!.trim());
      _secretCache.remove(AppAiStorageAdapter._memoryAiApiKeyCacheKey);
    } else if (clearApiKey) {
      final currentId = await getSelectedAiApiKeyId();
      if (currentId != null) {
        await removeAiApiKeyHistoryEntry(currentId);
      } else {
        await _clearLegacyAiApiKeySecret();
      }
      apiKeyUpdated = true;
    }

    var quarkApiKeyUpdated = false;
    if (quarkApiKey != null) {
      final trimmed = quarkApiKey.trim();
      if (trimmed.isNotEmpty) {
        await _writeSecure(AppAiStorageAdapter._quarkApiKeySecureKey, trimmed);
        quarkApiKeyUpdated = true;
      } else {
        await _deleteSecure(AppAiStorageAdapter._quarkApiKeySecureKey);
        quarkApiKeyUpdated = true;
      }
    } else if (clearQuarkApiKey) {
      await _deleteSecure(AppAiStorageAdapter._quarkApiKeySecureKey);
      quarkApiKeyUpdated = true;
    }
    AppLogService.instance.info(
      'LLM settings saved',
      details:
          'hasBaseUrl=${loggedModel.baseUrl.isNotEmpty} modelConfigured=${loggedModel.model.isNotEmpty} helperModelConfigured=${loggedModel.helperModel.isNotEmpty} auditModelConfigured=${loggedModel.auditModel.isNotEmpty} quarkEndpointConfigured=${_prefs!.getString(AppAiStorageAdapter._aiQuarkSearchEndpointKey)?.trim().isNotEmpty == true} apiKeyUpdated=$apiKeyUpdated quarkApiKeyUpdated=$quarkApiKeyUpdated customPromptsUpdated=${update.prompts?.useCustomPrompts != null}',
    );
  }

  ({String baseUrl, String model, String helperModel, String auditModel})
  _storedModelLogFields() {
    return (
      baseUrl:
          _prefs!.getString(AppAiStorageAdapter._aiBaseUrlKey)?.trim() ?? '',
      model: _prefs!.getString(AppAiStorageAdapter._aiModelKey)?.trim() ?? '',
      helperModel:
          _prefs!.getString(AppAiStorageAdapter._aiHelperModelKey)?.trim() ??
          '',
      auditModel:
          _prefs!.getString(AppAiStorageAdapter._aiAuditModelKey)?.trim() ?? '',
    );
  }

  Future<
    ({String baseUrl, String model, String helperModel, String auditModel})
  >
  _saveAiModelPreferences(AiModelSettingsUpdate update) async {
    final normalizedBaseUrl = update.baseUrl.trim();
    final normalizedModel = update.model.trim();
    await _prefs!.setString(
      AppAiStorageAdapter._aiBaseUrlKey,
      normalizedBaseUrl,
    );
    if (update.apiFormat != null) {
      await _prefs!.setString(
        AppAiStorageAdapter._aiApiFormatKey,
        update.apiFormat!.value,
      );
    }
    await _persistAiBaseUrlHistory(normalizedBaseUrl);
    await _prefs!.setString(AppAiStorageAdapter._aiModelKey, normalizedModel);
    final normalizedHelperModel = await _writeOptionalModelName(
      AppAiStorageAdapter._aiHelperModelKey,
      update.helperModel,
    );
    final normalizedAuditModel = await _writeOptionalModelName(
      AppAiStorageAdapter._aiAuditModelKey,
      update.auditModel,
    );
    await _prefs!.setString(
      AppAiStorageAdapter._aiModelFallbackPolicyKey,
      AgentModelFallbackPolicy.normalize(
        update.modelFallbackPolicy ??
            _prefs!.getString(AppAiStorageAdapter._aiModelFallbackPolicyKey),
      ),
    );
    await _prefs!.setInt(
      AppAiStorageAdapter._aiContextWindowKey,
      AiContextWindowSize.normalize(update.contextWindowTokens),
    );
    await _prefs!.setInt(
      AppAiStorageAdapter._aiTimeoutSecondsKey,
      AiRequestTimeout.normalize(update.timeoutSeconds),
    );
    await _prefs!.setBool(
      AppAiStorageAdapter._aiDeepSeekThinkingEnabledKey,
      update.deepSeekThinkingEnabled ??
          (_prefs!.getBool(AppAiStorageAdapter._aiDeepSeekThinkingEnabledKey) ??
              true),
    );
    await _prefs!.setString(
      AppAiStorageAdapter._aiDeepSeekReasoningEffortKey,
      DeepSeekReasoningEffort.normalize(
        update.deepSeekReasoningEffort ??
            _prefs!.getString(
              AppAiStorageAdapter._aiDeepSeekReasoningEffortKey,
            ),
      ),
    );
    await _prefs!.setString(
      AppAiStorageAdapter._aiOpenAiReasoningEffortKey,
      OpenAiReasoningEffort.normalize(
        update.openAiReasoningEffort ??
            _prefs!.getString(AppAiStorageAdapter._aiOpenAiReasoningEffortKey),
      ),
    );
    return (
      baseUrl: normalizedBaseUrl,
      model: normalizedModel,
      helperModel: normalizedHelperModel,
      auditModel: normalizedAuditModel,
    );
  }

  /// null 保留已存模型名，空字符串清除。
  Future<String> _writeOptionalModelName(String key, String? value) async {
    if (value == null) {
      return _prefs!.getString(key)?.trim() ?? '';
    }
    final normalized = value.trim();
    if (normalized.isEmpty) {
      await _prefs!.remove(key);
      return '';
    }
    await _prefs!.setString(key, normalized);
    return normalized;
  }

  Future<void> _saveAiSearchPreferences(AiSearchSettingsUpdate update) async {
    final webSearchEnabled = update.webSearchEnabled;
    final webSearchMaxResults = update.webSearchMaxResults;
    final webSearchEngine = update.webSearchEngine;
    final quarkSearchEndpoint = update.quarkSearchEndpoint;
    await _prefs!.setBool(
      AppAiStorageAdapter._aiWebSearchEnabledKey,
      webSearchEnabled ??
          (_prefs!.getBool(AppAiStorageAdapter._aiWebSearchEnabledKey) ?? true),
    );
    await _prefs!.setInt(
      AppAiStorageAdapter._aiWebSearchMaxResultsKey,
      AiWebSearchMaxResults.normalize(
        webSearchMaxResults ??
            _prefs!.getInt(AppAiStorageAdapter._aiWebSearchMaxResultsKey),
      ),
    );
    await _prefs!.setString(
      AppAiStorageAdapter._aiWebSearchEngineKey,
      AiWebSearchEngine.normalize(
        webSearchEngine ??
            _prefs!.getString(AppAiStorageAdapter._aiWebSearchEngineKey),
      ),
    );
    if (quarkSearchEndpoint != null) {
      await _prefs!.setString(
        AppAiStorageAdapter._aiQuarkSearchEndpointKey,
        quarkSearchEndpoint.trim(),
      );
    }
  }

  Future<void> _saveAiPromptPreferences(AiPromptSettingsUpdate update) async {
    final useCustomPrompts = update.useCustomPrompts;
    if (useCustomPrompts != null) {
      await _prefs!.setBool(
        AppAiStorageAdapter._aiUseCustomPromptsKey,
        useCustomPrompts,
      );
    }
    final prompts = {
      AppAiStorageAdapter._aiCustomSystemPromptKey: update.customSystemPrompt,
      AppAiStorageAdapter._aiCustomPlannerPromptKey: update.customPlannerPrompt,
      AppAiStorageAdapter._aiCustomOperatorPromptKey:
          update.customOperatorPrompt,
      AppAiStorageAdapter._aiCustomExplorePromptKey: update.customExplorePrompt,
      AppAiStorageAdapter._aiCustomReviewerPromptKey:
          update.customReviewerPrompt,
      AppAiStorageAdapter._aiCustomSummarizerPromptKey:
          update.customSummarizerPrompt,
      AppAiStorageAdapter._aiCustomCoordinatorPromptKey:
          update.customCoordinatorPrompt,
    };
    for (final entry in prompts.entries) {
      final prompt = entry.value;
      if (prompt != null) await _prefs!.setString(entry.key, prompt);
    }
  }

  Future<void> _saveAiLimitPreferences(AiLimitSettingsUpdate update) async {
    final multiAgentEnabled = update.multiAgentEnabled;
    final postToolReviewEnabled = update.postToolReviewEnabled;
    final multiAgentMaxAgents = update.multiAgentMaxAgents;
    final toolCallBudget = update.toolCallBudget;
    final agentLoopMode = update.agentLoopMode;
    final maxImageSizeBytes = update.maxImageSizeBytes;
    final maxFileSizeBytes = update.maxFileSizeBytes;
    await _prefs!.setBool(
      AppAiStorageAdapter._aiMultiAgentEnabledKey,
      multiAgentEnabled ??
          (_prefs!.getBool(AppAiStorageAdapter._aiMultiAgentEnabledKey) ??
              true),
    );
    await _prefs!.setBool(
      AppAiStorageAdapter._aiPostToolReviewEnabledKey,
      postToolReviewEnabled ??
          (_prefs!.getBool(AppAiStorageAdapter._aiPostToolReviewEnabledKey) ??
              true),
    );
    await _prefs!.setInt(
      AppAiStorageAdapter._aiMultiAgentMaxAgentsKey,
      AiMultiAgentMaxAgents.normalize(
        multiAgentMaxAgents ??
            _prefs!.getInt(AppAiStorageAdapter._aiMultiAgentMaxAgentsKey),
      ),
    );
    await _prefs!.setInt(
      AppAiStorageAdapter._aiToolCallBudgetKey,
      AiToolCallBudget.normalize(
        toolCallBudget ??
            _prefs!.getInt(AppAiStorageAdapter._aiToolCallBudgetKey),
      ),
    );
    await _prefs!.setString(
      AppAiStorageAdapter._aiAgentLoopModeKey,
      AiAgentLoopMode.normalize(
        agentLoopMode ??
            _prefs!.getString(AppAiStorageAdapter._aiAgentLoopModeKey),
      ),
    );
    await _prefs!.setInt(
      AppAiStorageAdapter._aiMaxImageSizeBytesKey,
      AiUploadSizeLimit.normalizeImage(
        maxImageSizeBytes ??
            _prefs!.getInt(AppAiStorageAdapter._aiMaxImageSizeBytesKey),
      ),
    );
    await _prefs!.setInt(
      AppAiStorageAdapter._aiMaxFileSizeBytesKey,
      AiUploadSizeLimit.normalizeFile(
        maxFileSizeBytes ??
            _prefs!.getInt(AppAiStorageAdapter._aiMaxFileSizeBytesKey),
      ),
    );
  }

  String? _normalizeAiApiKey(String? value) {
    final trimmed = value?.trim();
    if (trimmed == null || trimmed.isEmpty) return null;
    if (trimmed.contains(RegExp(r'[\r\n\t]'))) return null;
    if (trimmed.contains('package:flutter/') ||
        trimmed.contains('Failed assertion') ||
        trimmed.contains('docs.flutter.dev/testing/errors')) {
      return null;
    }
    if (trimmed.length > 4096) return null;
    return trimmed;
  }

  Future<void> _clearLegacyAiApiKeySecret() async {
    _secretCache.remove(AppAiStorageAdapter._memoryAiApiKeyCacheKey);
    await _deleteSecure(AppAiStorageAdapter._aiApiKeyKey);
  }

  Future<void> _ensureAiApiKeyHistoryMigrated() async {
    if (!_initialized || _prefs == null) return;
    if (_readAiApiKeyRefIds().isNotEmpty) return;
    final legacyValue = await _readSecure(AppAiStorageAdapter._aiApiKeyKey);
    final normalizedLegacy = _normalizeAiApiKey(legacyValue);
    if (normalizedLegacy == null) {
      if (legacyValue != null && legacyValue.isNotEmpty) {
        await _deleteSecure(AppAiStorageAdapter._aiApiKeyKey);
      }
      return;
    }
    final id = _traceUuid.v4();
    await _writeSecure(_aiApiKeyStorageKey(id), normalizedLegacy);
    await _writeAiApiKeyRefIds([id]);
    await _setSelectedAiApiKeyId(id);
    await _deleteSecure(AppAiStorageAdapter._aiApiKeyKey);
  }

  Future<String> _upsertAiApiKeyHistoryEntry(String apiKey) async {
    final normalizedApiKey = _normalizeAiApiKey(apiKey);
    if (normalizedApiKey == null) {
      throw const FormatException('Invalid API key format.');
    }
    final ids = _readAiApiKeyRefIds();
    String? matchedId;
    for (final id in ids) {
      final value = await _readSecure(_aiApiKeyStorageKey(id));
      if (_normalizeAiApiKey(value) == normalizedApiKey) {
        matchedId = id;
        break;
      }
    }
    final targetId = matchedId ?? _traceUuid.v4();
    await _writeSecure(_aiApiKeyStorageKey(targetId), normalizedApiKey);
    final nextIds = <String>[targetId, ...ids.where((id) => id != targetId)];
    await _writeAiApiKeyRefIds(nextIds);
    return targetId;
  }

  Future<void> _setSelectedAiApiKeyId(String? id) async {
    if (_prefs == null) return;
    final normalized = id?.trim();
    if (normalized == null || normalized.isEmpty) {
      await _prefs!.remove(AppAiStorageAdapter._aiSelectedApiKeyIdKey);
      return;
    }
    await _prefs!.setString(
      AppAiStorageAdapter._aiSelectedApiKeyIdKey,
      normalized,
    );
  }

  List<String> _readAiApiKeyRefIds() {
    return _readStringListPref(AppAiStorageAdapter._aiApiKeyRefsKey);
  }

  Future<void> _writeAiApiKeyRefIds(List<String> ids) async {
    await _writeStringListPref(AppAiStorageAdapter._aiApiKeyRefsKey, ids);
  }

  String _aiApiKeyStorageKey(String id) =>
      '${AppAiStorageAdapter._aiApiKeyEntryPrefix}$id';

  Future<void> _persistAiBaseUrlHistory(String currentBaseUrl) async {
    await _writeStringListPref(
      AppAiStorageAdapter._aiBaseUrlHistoryKey,
      _normalizeAiBaseUrlHistory(
        _readStringListPref(AppAiStorageAdapter._aiBaseUrlHistoryKey),
        prependValue: currentBaseUrl,
      ),
    );
  }

  List<String> _readStringListPref(String key) {
    final raw = _prefs?.getString(key);
    if (raw == null || raw.trim().isEmpty) return <String>[];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return <String>[];
      return decoded.whereType<String>().toList();
    } catch (_) {
      return <String>[];
    }
  }

  Future<void> _writeStringListPref(String key, List<String> values) async {
    if (_prefs == null) return;
    if (values.isEmpty) {
      await _prefs!.remove(key);
      return;
    }
    await _prefs!.setString(key, jsonEncode(values));
  }

  List<String> _normalizeAiBaseUrlHistory(
    Iterable<String> history, {
    String? prependValue,
  }) {
    final seen = <String>{};
    final normalized = <String>[];
    void addValue(String value) {
      final item = _normalizeAiModelsCacheBaseUrl(value);
      if (item.isEmpty || !seen.add(item)) return;
      normalized.add(item);
    }

    if (prependValue != null) {
      addValue(prependValue);
    }
    for (final item in history) {
      addValue(item);
    }
    return normalized;
  }

  Map<String, List<String>> _readAiModelsCacheMap() {
    final raw = _prefs?.getString(AppAiStorageAdapter._aiModelsCacheKey);
    if (raw == null || raw.trim().isEmpty) {
      return <String, List<String>>{};
    }
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) {
        return <String, List<String>>{};
      }
      final cache = <String, List<String>>{};
      for (final entry in decoded.entries) {
        final normalizedBaseUrl = _normalizeAiModelsCacheBaseUrl(entry.key);
        if (normalizedBaseUrl.isEmpty || entry.value is! List) continue;
        final normalizedModels = _normalizeAiModelList(
          (entry.value as List).whereType<String>(),
        );
        if (normalizedModels.isNotEmpty) {
          cache[normalizedBaseUrl] = normalizedModels;
        }
      }
      return cache;
    } catch (_) {
      return <String, List<String>>{};
    }
  }

  List<String> _normalizeAiModelList(Iterable<String> models) {
    return models
        .map((model) => model.trim())
        .where((model) => model.isNotEmpty)
        .toSet()
        .toList()
      ..sort();
  }

  String _normalizeAiModelsCacheBaseUrl(String value) {
    var normalized = value.trim();
    while (normalized.endsWith('/')) {
      normalized = normalized.substring(0, normalized.length - 1);
    }
    return normalized;
  }

  _MemorySecret? _readCachedSecretEntry(String cacheKey) {
    if (!_secretCacheEnabled) return null;
    final cached = _secretCache[cacheKey];
    if (cached == null) return null;
    if (DateTime.now().difference(cached.loadedAt) > _secretCacheTtl) {
      _secretCache.remove(cacheKey);
      return null;
    }
    return cached;
  }
}
