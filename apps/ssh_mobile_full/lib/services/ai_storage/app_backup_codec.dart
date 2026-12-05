part of '../ai_storage_adapter.dart';

const int _maxBackupJsonChars = 10 * 1024 * 1024;
const int _maxBackupConnections = 200;
const int _maxBackupAiChats = 500;
const int _maxBackupAiSkills = 200;
const int _maxBackupPlaybooks = 200;
const int _maxBackupTerminalHistoryRecords = 500;
const int _maxBackupAgentRunMetrics = 1000;
const int _maxShortFieldChars = 128;
const int _maxHostChars = 255;
const int _maxChatMessageChars = 50000;

String _encodeBackupJson(Map<String, dynamic> payload) {
  payload['aiChats'] = (payload['aiChats'] as List<feature_ai.AiChatRecord>)
      .map((chat) => chat.toJson())
      .toList(growable: false);
  return const JsonEncoder.withIndent('  ').convert(payload);
}

Uint8List _encodeBackupBytes(Map<String, dynamic> payload) =>
    utf8.encode(_encodeBackupJson(payload));

typedef _PreparedBackup = ({
  List<ConnectionConfig> connections,
  List<RestorableTmuxSession> tmux,
  List<TerminalHistoryRecord> history,
  List<feature_ai.AiChatRecord> chats,
  List<feature_ai.AiSkillRecord> skills,
  List<feature_ai.AgentRunMetrics> metrics,
  List<feature_playbook.Playbook> playbooks,
  Map<String, dynamic> settings,
});

_PreparedBackup _prepareBackup(Object source) {
  final String jsonText;
  try {
    jsonText = switch (source) {
      String text => text,
      TransferableTypedData bytes => utf8.decode(
        bytes.materialize().asUint8List(),
      ),
      _ => utf8.decode(source as List<int>),
    };
  } on FormatException {
    throw const FormatException('Malformed backup UTF-8.');
  }
  final json = _decodeAndValidateBackupJson(jsonText);
  try {
    final settings = json['aiSettings'];
    if (settings is Map<String, dynamic>) _validateBackupAiSettings(settings);
    _checkFinitePreferenceNumbers(json['appSettings']);
    _checkFinitePreferenceNumbers(json['secretCache']);
    return (
      connections: [
        for (final item in _mapList(json['connections']))
          ConnectionConfig.fromJson(item)
            ..password = null
            ..privateKey = null,
      ],
      tmux: _mapList(
        json['restorableTmuxSessions'],
      ).map(RestorableTmuxSession.fromJson).toList(),
      history: _mapList(
        json['terminalHistoryRecords'],
      ).map(TerminalHistoryRecord.fromJson).toList(),
      chats: _mapList(
        json['aiChats'],
      ).map(feature_ai.AiChatRecord.fromJson).toList(),
      skills: _mapList(
        json['aiSkills'],
      ).map(feature_ai.AiSkillRecord.fromJson).toList(),
      metrics: _mapList(
        json['agentRunMetrics'],
      ).map(feature_ai.AgentRunMetrics.fromJson).toList(),
      playbooks: _mapList(
        json['playbooks'],
      ).map(feature_playbook.Playbook.fromJson).toList(),
      settings: {
        for (final key in [
          'aiSettings',
          'appSettings',
          'shortcutCommands',
          'secretCache',
          'powerGuideSeen',
        ])
          key: json[key],
      },
    );
  } catch (_) {
    throw StateError('Backup contains an invalid record.');
  }
}

void _checkFinitePreferenceNumbers(Object? value) {
  if (value is! Map<String, dynamic>) return;
  for (final key in const [
    'sftpDownloadLimitBytes',
    'sftpTextPreviewLimitBytes',
    'sftpRichPreviewLimitBytes',
    'sftpTextEditLimitBytes',
    'ttlSeconds',
  ]) {
    final number = value[key];
    if (number is num && !number.isFinite) {
      throw const FormatException('Invalid numeric backup setting.');
    }
  }
}

void _validateBackupAiSettings(Map<String, dynamic> settings) {
  const strings = {
    'baseUrl',
    'model',
    'helperModel',
    'auditModel',
    'modelFallbackPolicy',
    'deepSeekReasoningEffort',
    'openAiReasoningEffort',
    'webSearchEngine',
    'quarkSearchEndpoint',
    'agentLoopMode',
  };
  const numbers = {
    'contextWindowTokens',
    'timeoutSeconds',
    'webSearchMaxResults',
    'multiAgentMaxAgents',
    'toolCallBudget',
    'maxImageSizeBytes',
    'maxFileSizeBytes',
  };
  const booleans = {
    'deepSeekThinkingEnabled',
    'webSearchEnabled',
    'multiAgentEnabled',
  };
  for (final entry in settings.entries) {
    final value = entry.value;
    if (value == null) continue;
    if ((strings.contains(entry.key) && value is! String) ||
        (numbers.contains(entry.key) && (value is! num || !value.isFinite)) ||
        (booleans.contains(entry.key) && value is! bool)) {
      throw const FormatException('Invalid AI backup setting.');
    }
  }
}

Map<String, dynamic> _decodeAndValidateBackupJson(String jsonText) {
  if (jsonText.length > _maxBackupJsonChars) {
    throw StateError('Backup file is too large.');
  }
  final Object? decoded;
  try {
    decoded = jsonDecode(jsonText);
  } catch (_) {
    throw StateError('Malformed backup JSON.');
  }
  if (decoded is! Map<String, dynamic> ||
      decoded['format'] != 'ssh_mobile_backup') {
    throw StateError('Unsupported backup file.');
  }
  final version = decoded['version'];
  if (version is! num || version < 1 || version > 3) {
    throw StateError('Unsupported backup version.');
  }
  final connections = decoded['connections'];
  if (connections is! List) {
    throw StateError('Backup connections must be a list.');
  }
  _checkListLimit(decoded, 'connections', _maxBackupConnections);
  _checkListLimit(decoded, 'aiChats', _maxBackupAiChats);
  _checkListLimit(decoded, 'aiSkills', _maxBackupAiSkills);
  _checkListLimit(decoded, 'playbooks', _maxBackupPlaybooks);
  _checkListLimit(
    decoded,
    'terminalHistoryRecords',
    _maxBackupTerminalHistoryRecords,
  );
  _checkListLimit(decoded, 'agentRunMetrics', _maxBackupAgentRunMetrics);
  for (final item in connections) {
    if (item is! Map<String, dynamic>) {
      throw StateError('Backup connections must contain objects.');
    }
    _requireString(item, 'id', _maxShortFieldChars);
    _requireString(item, 'name', _maxShortFieldChars);
    _requireString(item, 'host', _maxHostChars);
    _requireString(item, 'username', _maxShortFieldChars);
  }
  for (final item in _mapList(decoded['aiChats'])) {
    for (final message in _mapList(item['messages'])) {
      final text = message['text'];
      if (text is String && text.length > _maxChatMessageChars) {
        throw StateError('Backup chat message is too large.');
      }
    }
  }
  return decoded;
}

List<Map<String, dynamic>> _mapList(Object? value) {
  if (value is! List) return const [];
  return [
    for (final item in value)
      if (item is Map<String, dynamic>) item,
  ];
}

void _checkListLimit(Map<String, dynamic> json, String key, int limit) {
  final value = json[key];
  if (value is List && value.length > limit) {
    throw StateError('Backup $key contains too many items.');
  }
}

void _requireString(Map<String, dynamic> json, String key, int limit) {
  final value = json[key];
  if (value is! String || value.trim().isEmpty || value.length > limit) {
    throw StateError('Backup $key is invalid.');
  }
}
