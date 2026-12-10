part of '../ai_storage_adapter.dart';

/// App 数据备份的导出/导入实现。
///
/// 备份只包含非敏感 Connection 快照和 AI/Terminal 元数据；密码、私钥、
/// API Key 及其安全存储引用永远不会进入 JSON。导入直接写入当前 Feature
/// Repository，不再依赖统一数据库，也不承诺旧数据库格式兼容。
extension AppBackupOps on AppAiStorageAdapter {
  /// 注册导入完成后的刷新回调。
  void addOnImportCallback(FutureOr<void> Function() callback) {
    registerOnImportCallback(callback);
  }

  /// 移除导入回调。
  void removeOnImportCallback(FutureOr<void> Function() callback) {
    unregisterOnImportCallback(callback);
  }

  Future<T> _exportAppData<T>(T Function(Map<String, dynamic>) encode) async {
    await init();
    final connectionPayloads = [
      for (final connection in connections)
        {...connection.toJson(), 'password': '', 'privateKey': ''},
    ];
    final settings = await loadAiConnectionSettings();
    final terminalHistory = await terminalMetadataStore
        .loadTerminalHistoryRecords();
    final payload = <String, dynamic>{
      'format': 'ssh_mobile_backup',
      'version': 3,
      'exportedAt': DateTime.now().toIso8601String(),
      'connections': connectionPayloads,
      'restorableTmuxSessions':
          (await terminalMetadataStore.loadRestorableTmuxSessions())
              .map((item) => item.toJson())
              .toList(growable: false),
      'terminalHistoryRecords': terminalHistory
          .map((item) => item.toJson())
          .toList(growable: false),
      'aiSettings': _settingsJson(settings),
      'appSettings': _preferenceJson(),
      'shortcutCommands': _shortcutJson(),
      'secretCache': {
        'enabled': isSecretCacheEnabled,
        'ttlSeconds': secretCacheTtl.inSeconds,
      },
      'aiChats': await loadAiChats(),
      'aiSkills': (await loadAiSkills()).map((item) => item.toJson()).toList(),
      'agentRunMetrics': (await loadAgentRunMetrics())
          .map((item) => item.toJson())
          .toList(),
      'playbooks': (await loadPlaybooks())
          .map((item) => item.toJson())
          .toList(),
      'powerGuideSeen': powerGuideSeen,
    };
    AppLogService.instance.info(
      'App data exported',
      details:
          'connections=${connectionPayloads.length} chats=${(payload['aiChats'] as List).length} skills=${(payload['aiSkills'] as List).length} playbooks=${(payload['playbooks'] as List).length} secrets=omitted',
    );
    return compute(encode, payload);
  }

  Future<void> _importAppData(Object source) async {
    final backup = await compute(_prepareBackup, source);
    await init();

    await deleteConnections(connections.map((item) => item.id));
    for (final connection in backup.connections) {
      await addConnection(connection);
    }

    await _importAiSettings(backup.settings['aiSettings']);
    await _importPreferences(backup.settings);
    // 模型列表是当前设备针对旧端点的运行时缓存，不属于备份数据；导入
    // 新配置后清除，避免页面继续展示与当前端点无关的模型。
    await clearCachedAiModels();
    await _importTerminalMetadata(backup.tmux, backup.history);
    await replaceAiChats(backup.chats);
    await _runExclusiveAiSkillOperation(
      () => _saveAiSkills(backup.skills, immediate: true),
    );
    await replaceAgentRunMetrics(backup.metrics);

    for (final existing in await loadPlaybooks()) {
      await deletePlaybook(existing.id);
    }
    for (final playbook in backup.playbooks) {
      await savePlaybook(playbook);
    }

    for (final callback in List<FutureOr<void> Function()>.from(
      _onImportCallbacks,
    )) {
      await callback();
    }
    notifyStorageListeners();
    AppLogService.instance.info(
      'App data imported',
      details:
          'connections=${backup.connections.length} chats=${backup.chats.length} skills=${backup.skills.length} playbooks=${backup.playbooks.length}',
    );
  }

  Map<String, dynamic> _settingsJson(AiConnectionSettings settings) => {
    'baseUrl': settings.baseUrl,
    'model': settings.model,
    'helperModel': settings.helperModel,
    'auditModel': settings.auditModel,
    'modelFallbackPolicy': settings.modelFallbackPolicy,
    'contextWindowTokens': settings.contextWindowTokens,
    'timeoutSeconds': settings.timeoutSeconds,
    'deepSeekThinkingEnabled': settings.deepSeekThinkingEnabled,
    'deepSeekReasoningEffort': settings.deepSeekReasoningEffort,
    'openAiReasoningEffort': settings.openAiReasoningEffort,
    'webSearchEnabled': settings.webSearchEnabled,
    'webSearchMaxResults': settings.webSearchMaxResults,
    'webSearchEngine': settings.webSearchEngine,
    'quarkSearchEndpoint': settings.quarkSearchEndpoint,
    'multiAgentEnabled': settings.multiAgentEnabled,
    'multiAgentMaxAgents': settings.multiAgentMaxAgents,
    'toolCallBudget': settings.toolCallBudget,
    'agentLoopMode': settings.agentLoopMode,
    'maxImageSizeBytes': settings.maxImageSizeBytes,
    'maxFileSizeBytes': settings.maxFileSizeBytes,
    'apiKey': '',
    'quarkApiKey': '',
  };

  Map<String, dynamic> _preferenceJson() => {
    'language': _prefs?.getString('app_language'),
    'themeMode': _prefs?.getString('theme_mode'),
    'colorPalette': _prefs?.getString('color_palette'),
    'darkMode': _prefs?.getBool('dark_mode'),
    'fontFamily': _prefs?.getString('font_family'),
    'sftpDownloadLimitBytes': _prefs?.getInt('sftp_download_limit_bytes'),
    'sftpTextPreviewLimitBytes': _prefs?.getInt(
      'sftp_text_preview_limit_bytes',
    ),
    'sftpRichPreviewLimitBytes': _prefs?.getInt(
      'sftp_rich_preview_limit_bytes',
    ),
    'sftpTextEditLimitBytes': _prefs?.getInt('sftp_text_edit_limit_bytes'),
    'showServerNamesInNotifications': _prefs?.getBool(
      'show_server_names_in_notifications',
    ),
  };

  Map<String, dynamic> _shortcutJson() => {
    'usage': _prefs?.getString('shortcut_command_usage'),
    'customCommands': _prefs?.getString('custom_shortcut_commands'),
    'order': _prefs?.getString('shortcut_command_order'),
    'quickKeys': _prefs?.getString('terminal_keyboard_quick_keys'),
  };

  Future<void> _importAiSettings(Object? value) async {
    final settings = value is Map<String, dynamic>
        ? value
        : const <String, dynamic>{};
    await applyAiConnectionSettings(
      AiConnectionSettingsUpdate(
        model: AiModelSettingsUpdate(
          baseUrl: settings['baseUrl'] as String? ?? 'https://api.deepseek.com',
          model: settings['model'] as String? ?? 'deepseek-v4-flash',
          helperModel: settings['helperModel'] as String? ?? '',
          auditModel: settings['auditModel'] as String? ?? '',
          modelFallbackPolicy: settings['modelFallbackPolicy'] as String?,
          contextWindowTokens: (settings['contextWindowTokens'] as num?)
              ?.toInt(),
          timeoutSeconds: (settings['timeoutSeconds'] as num?)?.toInt(),
          deepSeekThinkingEnabled: settings['deepSeekThinkingEnabled'] as bool?,
          deepSeekReasoningEffort:
              settings['deepSeekReasoningEffort'] as String?,
          openAiReasoningEffort: settings['openAiReasoningEffort'] as String?,
        ),
        search: AiSearchSettingsUpdate(
          webSearchEnabled: settings['webSearchEnabled'] as bool?,
          webSearchMaxResults: (settings['webSearchMaxResults'] as num?)
              ?.toInt(),
          webSearchEngine: settings['webSearchEngine'] as String?,
          quarkSearchEndpoint: settings['quarkSearchEndpoint'] as String?,
        ),
        limits: AiLimitSettingsUpdate(
          multiAgentEnabled: settings['multiAgentEnabled'] as bool?,
          multiAgentMaxAgents: (settings['multiAgentMaxAgents'] as num?)
              ?.toInt(),
          toolCallBudget: (settings['toolCallBudget'] as num?)?.toInt(),
          agentLoopMode: settings['agentLoopMode'] as String?,
          maxImageSizeBytes: (settings['maxImageSizeBytes'] as num?)?.toInt(),
          maxFileSizeBytes: (settings['maxFileSizeBytes'] as num?)?.toInt(),
        ),
        credentials: const AiCredentialUpdate(
          clearApiKey: true,
          clearQuarkApiKey: true,
        ),
      ),
    );
  }

  Future<void> _importPreferences(Map<String, dynamic> decoded) async {
    final prefs = _prefs!;
    final appSettings = decoded['appSettings'];
    if (appSettings is Map<String, dynamic>) {
      await _writeOptionalString(
        prefs,
        'app_language',
        appSettings['language'],
      );
      await _writeOptionalString(prefs, 'theme_mode', appSettings['themeMode']);
      await _writeOptionalString(
        prefs,
        'color_palette',
        appSettings['colorPalette'],
      );
      await _writeOptionalBool(prefs, 'dark_mode', appSettings['darkMode']);
      await _writeOptionalString(
        prefs,
        'font_family',
        appSettings['fontFamily'],
      );
      for (final key in const [
        'sftpDownloadLimitBytes',
        'sftpTextPreviewLimitBytes',
        'sftpRichPreviewLimitBytes',
        'sftpTextEditLimitBytes',
      ]) {
        final value = appSettings[key];
        if (value is num) {
          await prefs.setInt(_appPreferenceKey(key), value.toInt());
        }
      }
      await _writeOptionalBool(
        prefs,
        'show_server_names_in_notifications',
        appSettings['showServerNamesInNotifications'],
      );
    }
    final shortcuts = decoded['shortcutCommands'];
    if (shortcuts is Map<String, dynamic>) {
      await _writeOptionalString(
        prefs,
        'shortcut_command_usage',
        shortcuts['usage'],
      );
      await _writeOptionalString(
        prefs,
        'custom_shortcut_commands',
        shortcuts['customCommands'],
      );
      await _writeOptionalString(
        prefs,
        'shortcut_command_order',
        shortcuts['order'],
      );
      await _writeOptionalString(
        prefs,
        'terminal_keyboard_quick_keys',
        shortcuts['quickKeys'],
      );
    }
    final secretCache = decoded['secretCache'];
    if (secretCache is Map<String, dynamic>) {
      await _writeOptionalBool(
        prefs,
        'secret_cache_enabled',
        secretCache['enabled'],
      );
      final ttl = secretCache['ttlSeconds'];
      if (ttl is num) {
        await prefs.setInt('secret_cache_ttl_seconds', ttl.toInt());
      }
      await _loadSecretCacheSettings();
    }
    if (decoded['powerGuideSeen'] is bool) {
      _powerGuideSeen = decoded['powerGuideSeen'] as bool;
      await prefs.setBool(
        AppAiStorageAdapter._powerGuideSeenKey,
        _powerGuideSeen,
      );
    }
  }

  Future<void> _importTerminalMetadata(
    List<RestorableTmuxSession> restorable,
    List<TerminalHistoryRecord> history,
  ) async {
    await terminalMetadataStore.clearRestorableTmuxSessions();
    for (final item in restorable) {
      await terminalMetadataStore.saveRestorableTmuxSession(item);
    }
    await terminalMetadataStore.replaceTerminalHistoryRecords(history);
  }

  String _appPreferenceKey(String exportedKey) => switch (exportedKey) {
    'sftpDownloadLimitBytes' => 'sftp_download_limit_bytes',
    'sftpTextPreviewLimitBytes' => 'sftp_text_preview_limit_bytes',
    'sftpRichPreviewLimitBytes' => 'sftp_rich_preview_limit_bytes',
    'sftpTextEditLimitBytes' => 'sftp_text_edit_limit_bytes',
    _ => exportedKey,
  };

  Future<void> _writeOptionalString(
    SharedPreferences prefs,
    String key,
    Object? value,
  ) async {
    if (value is String) await prefs.setString(key, value);
  }

  Future<void> _writeOptionalBool(
    SharedPreferences prefs,
    String key,
    Object? value,
  ) async {
    if (value is bool) await prefs.setBool(key, value);
  }
}
