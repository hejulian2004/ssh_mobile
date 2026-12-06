part of 'ai_tool_service.dart';

extension _AiToolApprovalFlow on AiToolService {
  Future<AiToolApprovalRequest?> _buildApprovalRequest(
    String name,
    Map<String, dynamic> arguments,
  ) {
    final build = _approvalRequestBuilders[name];
    if (build == null) return Future<AiToolApprovalRequest?>.value(null);
    return build(name, arguments);
  }

  Map<
    String,
    Future<AiToolApprovalRequest?> Function(String, Map<String, dynamic>)
  >
  get _approvalRequestBuilders => {
    'run_command': _approvalForRunCommand,
    'ssh_open_session': _approvalForSshOpenSession,
    'ssh_ensure_session_connected': _approvalForSshEnsureSessionConnected,
    'ssh_close_session': _approvalForSshCloseSession,
    'ssh_close_server_sessions': _approvalForSshCloseServerSessions,
    'ssh_restore_tmux_sessions': _approvalForSshRestoreTmuxSessions,
    'ssh_delete_terminal_history_record':
        _approvalForSshDeleteTerminalHistoryRecord,
    'sftp_write_text': _approvalForSftpWriteText,
    'sftp_read_text': _approvalForSftpReadText,
    'sftp_download_file': _approvalForSftpDownloadFile,
    'sftp_upload_local_file': _approvalForSftpUploadLocalFile,
    'sftp_create_directory': _approvalForSftpCreateDirectory,
    'sftp_rename_entry': _approvalForSftpRenameEntry,
    'sftp_delete_entry': _approvalForSftpDeleteEntry,
    'update_server_metadata': _approvalForUpdateServerMetadata,
    'delete_server': _approvalForDeleteServer,
    'reorder_servers': _approvalForReorderServers,
    'client_delete_log_entries': _approvalForClientDeleteLogEntries,
    'client_save_experience_skill': _approvalForClientSaveExperienceSkill,
    'client_update_skill': _approvalForClientUpdateSkill,
    'client_clear_logs': _approvalForClientClearLogs,
    'client_import_app_backup': _approvalForClientImportAppBackup,
    'monitor_set_selected_servers': _approvalForMonitorSetSelectedServers,
    'monitor_clear_selection': _approvalForMonitorClearSelection,
    'monitor_start': _approvalForMonitorStart,
    'monitor_stop': _approvalForMonitorStop,
    'monitor_stop_for_connection': _approvalForMonitorStopForConnection,
    'monitor_set_interval': _approvalForMonitorSetInterval,
    'monitor_set_history_window': _approvalForMonitorSetHistoryWindow,
    'app_update_operational_settings': _approvalForAppUpdateOperationalSettings,
    'create_playbook': _approvalForCreatePlaybook,
    'run_playbook': _approvalForRunPlaybook,
    'client_task_skip': _approvalForClientTaskSkip,
  };

  Future<AiToolApprovalRequest?> _approvalForRunCommand(
    String name,
    Map<String, dynamic> arguments,
  ) async {
    final connectionId = _arg(arguments, 'connectionId');
    final command = _arg(arguments, 'command');
    final config = storageService.getConnection(connectionId);
    final review = reviewCommand(command, platform: config?.serverPlatform);
    if (!review.requiresApproval) return null;
    return AiToolApprovalRequest(
      toolName: name,
      approvalType: 'remote_write',
      connectionId: connectionId,
      connectionName: config?.name ?? connectionId,
      command: secretPolicy.previewText(command, maxChars: 240),
      reason: review.reason,
    );
  }

  Future<AiToolApprovalRequest?> _approvalForSshOpenSession(
    String name,
    Map<String, dynamic> arguments,
  ) async {
    final connectionId = _arg(arguments, 'connectionId');
    final config = storageService.getConnection(connectionId);
    return AiToolApprovalRequest(
      toolName: name,
      approvalType: 'ssh_session_change',
      connectionId: connectionId,
      connectionName: config?.name ?? connectionId,
      command: 'OPEN SSH SESSION',
      reason: 'Opening a saved SSH session requires user approval.',
      contentPreview: _optionalString(arguments, 'displayName'),
    );
  }

  Future<AiToolApprovalRequest?> _approvalForSshEnsureSessionConnected(
    String name,
    Map<String, dynamic> arguments,
  ) async {
    final sessionId = _arg(arguments, 'sessionId');
    final connectionId = _arg(arguments, 'connectionId');
    final session = sshService.getSession(sessionId);
    final config = storageService.getConnection(connectionId);
    return AiToolApprovalRequest(
      toolName: name,
      approvalType: 'ssh_session_change',
      connectionId: connectionId,
      connectionName: config?.name ?? connectionId,
      command: 'CONNECT SSH SESSION $sessionId',
      reason: 'Connecting an SSH session requires user approval.',
      contentPreview: session?.displayName,
      executionBinding: AiToolApprovalExecutionBinding(
        resourceKind: 'ssh_session',
        resourceId: sessionId,
        resourceFingerprint: session?.connectionId,
      ),
    );
  }

  Future<AiToolApprovalRequest?> _approvalForSshCloseSession(
    String name,
    Map<String, dynamic> arguments,
  ) async {
    final sessionId = _arg(arguments, 'sessionId');
    final session = sshService.getSession(sessionId);
    final connectionId = session?.connectionId ?? _clientScopeId;
    return AiToolApprovalRequest(
      toolName: name,
      approvalType: 'ssh_session_change',
      connectionId: connectionId,
      connectionName: session?.connectionName ?? _clientScopeName,
      command: 'CLOSE SSH SESSION $sessionId',
      reason: 'Closing an SSH session requires user approval.',
      contentPreview: session?.displayName,
    );
  }

  Future<AiToolApprovalRequest?> _approvalForSshCloseServerSessions(
    String name,
    Map<String, dynamic> arguments,
  ) async {
    final connectionId = _arg(arguments, 'connectionId');
    final config = storageService.getConnection(connectionId);
    return AiToolApprovalRequest(
      toolName: name,
      approvalType: 'ssh_session_change',
      connectionId: connectionId,
      connectionName: config?.name ?? connectionId,
      command: 'CLOSE ALL SSH SESSIONS',
      reason: 'Closing all SSH sessions for a server requires user approval.',
    );
  }

  Future<AiToolApprovalRequest?> _approvalForSshRestoreTmuxSessions(
    String name,
    Map<String, dynamic> arguments,
  ) async {
    return AiToolApprovalRequest(
      toolName: name,
      approvalType: 'ssh_session_change',
      connectionId: _clientScopeId,
      connectionName: _clientScopeName,
      command: 'RESTORE TMUX SESSIONS',
      reason:
          'Restoring saved tmux-backed SSH sessions requires user approval.',
    );
  }

  Future<AiToolApprovalRequest?> _approvalForSshDeleteTerminalHistoryRecord(
    String name,
    Map<String, dynamic> arguments,
  ) async {
    final sessionId = _arg(arguments, 'sessionId');
    return AiToolApprovalRequest(
      toolName: name,
      approvalType: 'terminal_history_change',
      connectionId: _clientScopeId,
      connectionName: _clientScopeName,
      command: 'DELETE TERMINAL HISTORY $sessionId',
      reason: 'Deleting saved terminal history requires user approval.',
      destructive: true,
    );
  }

  Future<AiToolApprovalRequest?> _approvalForSftpWriteText(
    String name,
    Map<String, dynamic> arguments,
  ) async {
    final connectionId = _arg(arguments, 'connectionId');
    final path = _arg(arguments, 'path');
    final content = _arg(arguments, 'content');
    final config = storageService.getConnection(connectionId);
    final bytes = utf8.encode(content).length;
    return AiToolApprovalRequest(
      toolName: name,
      approvalType: 'remote_write',
      connectionId: connectionId,
      connectionName: config?.name ?? connectionId,
      command: 'SFTP WRITE $path ($bytes bytes)',
      reason: 'Remote file write requires user approval.',
      targetPath: path,
      byteLength: bytes,
      contentPreview: secretPolicy.previewText(content, maxChars: 200),
    );
  }

  Future<AiToolApprovalRequest?> _approvalForSftpReadText(
    String name,
    Map<String, dynamic> arguments,
  ) async {
    return _remoteApproval(
      _RemoteApprovalRequest(
        identity: _RemoteApprovalIdentity(toolName: name, arguments: arguments),
        summary: (connectionId, path) => 'SFTP READ $path',
        reason:
            'Remote file reads require user approval because file contents may contain secrets.',
        effect: const _RemoteApprovalEffect(approvalType: 'remote_read'),
      ),
    );
  }

  Future<AiToolApprovalRequest?> _approvalForSftpDownloadFile(
    String name,
    Map<String, dynamic> arguments,
  ) async {
    return _remoteApproval(
      _RemoteApprovalRequest(
        identity: _RemoteApprovalIdentity(toolName: name, arguments: arguments),
        summary: (connectionId, path) => 'SFTP DOWNLOAD $path',
        reason:
            'Remote file downloads require user approval because file contents may contain secrets.',
        effect: const _RemoteApprovalEffect(approvalType: 'remote_read'),
      ),
    );
  }

  Future<AiToolApprovalRequest?> _approvalForSftpUploadLocalFile(
    String name,
    Map<String, dynamic> arguments,
  ) async {
    return _remoteApproval(
      _RemoteApprovalRequest(
        identity: _RemoteApprovalIdentity(toolName: name, arguments: arguments),
        summary: (connectionId, path) => 'SFTP UPLOAD $path',
        reason: 'Remote file upload requires user approval.',
      ),
    );
  }

  Future<AiToolApprovalRequest?> _approvalForSftpCreateDirectory(
    String name,
    Map<String, dynamic> arguments,
  ) async {
    return _remoteApproval(
      _RemoteApprovalRequest(
        identity: _RemoteApprovalIdentity(toolName: name, arguments: arguments),
        summary: (connectionId, path) => 'SFTP MKDIR $path',
        reason: 'Remote directory creation requires user approval.',
      ),
    );
  }

  Future<AiToolApprovalRequest?> _approvalForSftpRenameEntry(
    String name,
    Map<String, dynamic> arguments,
  ) async {
    final connectionId = _arg(arguments, 'connectionId');
    final path = _arg(arguments, 'path');
    final newPath = _arg(arguments, 'newPath');
    final config = storageService.getConnection(connectionId);
    return AiToolApprovalRequest(
      toolName: name,
      approvalType: 'remote_write',
      connectionId: connectionId,
      connectionName: config?.name ?? connectionId,
      command: 'SFTP RENAME $path -> $newPath',
      reason: 'Remote rename or move requires user approval.',
      targetPath: path,
    );
  }

  Future<AiToolApprovalRequest?> _approvalForSftpDeleteEntry(
    String name,
    Map<String, dynamic> arguments,
  ) async {
    return _remoteApproval(
      _RemoteApprovalRequest(
        identity: _RemoteApprovalIdentity(toolName: name, arguments: arguments),
        summary: (connectionId, path) => 'SFTP DELETE $path',
        reason: 'Remote delete requires user approval.',
        effect: const _RemoteApprovalEffect(
          approvalType: 'remote_delete',
          destructive: true,
        ),
      ),
    );
  }

  Future<AiToolApprovalRequest?> _approvalForUpdateServerMetadata(
    String name,
    Map<String, dynamic> arguments,
  ) async {
    final connectionId = _arg(arguments, 'connectionId');
    final config = storageService.getConnection(connectionId);
    final changes = <String, dynamic>{
      for (final entry in arguments.entries)
        if (entry.key != 'connectionId' && entry.value != null)
          entry.key: entry.value,
    };
    final keys = changes.keys.toList(growable: false);
    final current = config == null
        ? null
        : ConnectionConfig.fromJson(config.toJson());
    final candidate = current == null
        ? null
        : serverCatalogService.buildUpdateCandidate(current, changes);
    final target = current == null
        ? null
        : ConnectionTargetBinding.fromConfig(current);
    return AiToolApprovalRequest(
      toolName: name,
      approvalType: 'server_metadata_change',
      connectionId: connectionId,
      connectionName: config?.name ?? connectionId,
      command: candidate == null
          ? 'UPDATE SERVER METADATA (${keys.join(', ')})'
          : 'UPDATE SERVER TARGET ${candidate.username}@${candidate.host}:${candidate.port}',
      reason: 'Server metadata changes require user approval.',
      contentPreview: current == null || candidate == null
          ? (keys.isEmpty ? null : keys.join(', '))
          : _serverMetadataApprovalPreview(current, candidate, keys),
      executionBinding: target == null || current == null || candidate == null
          ? null
          : AiToolApprovalExecutionBinding(
              connectionTargets: {connectionId: target},
              resourceKind: 'server_metadata_update',
              resourceId: connectionId,
              resourceFingerprint: jsonEncode(current.toJson()),
              resourceSnapshot: _ApprovedServerMetadataUpdate(
                expected: current,
                candidate: candidate,
              ),
            ),
    );
  }

  Future<AiToolApprovalRequest?> _approvalForDeleteServer(
    String name,
    Map<String, dynamic> arguments,
  ) async {
    final connectionId = _arg(arguments, 'connectionId');
    final config = storageService.getConnection(connectionId);
    return AiToolApprovalRequest(
      toolName: name,
      approvalType: 'server_metadata_change',
      connectionId: connectionId,
      connectionName: config?.name ?? connectionId,
      command: 'DELETE SAVED SERVER ${config?.name ?? connectionId}',
      reason: 'Deleting a saved server requires user approval.',
      destructive: true,
    );
  }

  Future<AiToolApprovalRequest?> _approvalForReorderServers(
    String name,
    Map<String, dynamic> arguments,
  ) async {
    final orderedIds = _stringList(arguments['orderedIds']);
    return AiToolApprovalRequest(
      toolName: name,
      approvalType: 'server_metadata_change',
      connectionId: _clientScopeId,
      connectionName: _clientScopeName,
      command: 'REORDER SERVERS (${orderedIds.length})',
      reason: 'Reordering saved servers requires user approval.',
      contentPreview: orderedIds.join(', '),
    );
  }

  Future<AiToolApprovalRequest?> _approvalForClientDeleteLogEntries(
    String name,
    Map<String, dynamic> arguments,
  ) async {
    final ids = _intList(arguments['ids']);
    return AiToolApprovalRequest(
      toolName: name,
      approvalType: 'local_log_change',
      connectionId: _clientScopeId,
      connectionName: _clientScopeName,
      command: 'DELETE CLIENT LOG ENTRIES (${ids.length})',
      reason: 'Deleting client logs requires user approval.',
      destructive: true,
      contentPreview: ids.join(', '),
    );
  }

  Future<AiToolApprovalRequest?> _approvalForClientSaveExperienceSkill(
    String name,
    Map<String, dynamic> arguments,
  ) async {
    final summary = _arg(arguments, 'summary');
    final title = _optionalString(arguments, 'title') ?? '';
    final details = _optionalString(arguments, 'content') ?? '';
    final rawRefs = arguments['references'];
    final inputReferences = <SkillReferenceItem>[];
    if (rawRefs is List) {
      for (final item in rawRefs) {
        if (item is Map) {
          final t = (item['title'] as String?)?.trim() ?? '';
          final c = (item['content'] as String?)?.trim() ?? '';
          inputReferences.add(SkillReferenceItem(title: t, content: c));
        }
      }
    }
    final buildResult = skillDomainService.buildCreateSkill(
      title: title.isEmpty ? null : title,
      summary: summary,
      content: details.trim().isEmpty ? null : '$summary\n\n${details.trim()}',
      references: inputReferences,
    );
    final dummyRecord = AiSkillRecord(
      id: 'temp',
      name: buildResult.name,
      description: buildResult.description,
      content: buildResult.content,
      enabled: true,
      references: buildResult.references,
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
    );
    final preview = skillDomainService.generatePreview(null, dummyRecord);
    return AiToolApprovalRequest(
      toolName: name,
      approvalType: 'local_skill_change',
      connectionId: _clientScopeId,
      connectionName: _clientScopeName,
      command: 'CREATE LOCAL SKILL: "${preview.afterName}"',
      reason:
          'Saving a new local AI experience skill/note requires user approval.',
      contentPreview:
          'Name: ${preview.afterName}\nDescription: ${preview.afterDescription}\nContent: ${preview.afterContentSnippet}\nReferences: ${preview.addedReferencesCount} added',
    );
  }

  Future<AiToolApprovalRequest?> _approvalForClientUpdateSkill(
    String name,
    Map<String, dynamic> arguments,
  ) async {
    final skillId = _arg(arguments, 'skillId');
    final skills = await storageService.loadAiSkills();
    final idx = skills.indexWhere((s) => s.id == skillId);
    if (idx == -1) return null;
    final current = skills[idx];

    final nameArg = _optionalString(arguments, 'name');
    final descriptionArg = _optionalString(arguments, 'description');
    final contentArg = _optionalString(arguments, 'content');
    final enabledArg = _optionalBool(arguments, 'enabled');
    final rawRefs = arguments['references'];
    List<SkillReferenceItem>? targetReferences;
    if (rawRefs is List) {
      targetReferences = [];
      for (final item in rawRefs) {
        if (item is Map) {
          final t = (item['title'] as String?)?.trim() ?? '';
          final c = (item['content'] as String?)?.trim() ?? '';
          targetReferences.add(SkillReferenceItem(title: t, content: c));
        }
      }
    }

    final buildResult = skillDomainService.buildUpdateSkill(
      current,
      name: nameArg,
      description: descriptionArg,
      content: contentArg,
      references: targetReferences,
    );

    final updated = current.copyWith(
      name: buildResult.name,
      description: buildResult.description,
      content: buildResult.content,
      enabled: enabledArg ?? current.enabled,
      references: buildResult.references,
      updatedAt: DateTime.now(),
    );

    final preview = skillDomainService.generatePreview(current, updated);
    final buffer = StringBuffer();
    if (preview.beforeName != preview.afterName) {
      buffer.writeln('Name: "${preview.beforeName}" -> "${preview.afterName}"');
    }
    if (preview.beforeDescription != preview.afterDescription) {
      buffer.writeln(
        'Description: "${preview.beforeDescription}" -> "${preview.afterDescription}"',
      );
    }
    if (preview.beforeEnabled != preview.afterEnabled) {
      buffer.writeln(
        'Enabled: ${preview.beforeEnabled} -> ${preview.afterEnabled}',
      );
    }
    if (preview.beforeContentSnippet != preview.afterContentSnippet) {
      buffer.writeln('Content modified');
    }
    final refChanges = <String>[];
    if (preview.addedReferencesCount > 0) {
      refChanges.add('${preview.addedReferencesCount} added');
    }
    if (preview.removedReferencesCount > 0) {
      refChanges.add('${preview.removedReferencesCount} removed');
    }
    if (preview.modifiedReferencesCount > 0) {
      refChanges.add('${preview.modifiedReferencesCount} modified');
    }
    if (refChanges.isNotEmpty) {
      buffer.writeln('References: ${refChanges.join(', ')}');
    }
    if (buffer.isEmpty) {
      buffer.write('No visible changes or updating other fields');
    }

    return AiToolApprovalRequest(
      toolName: name,
      approvalType: 'local_skill_change',
      connectionId: _clientScopeId,
      connectionName: _clientScopeName,
      command: 'UPDATE LOCAL SKILL: $skillId',
      reason:
          'Updating a saved AI experience skill/note requires user approval.',
      contentPreview: buffer.toString(),
      executionBinding: AiToolApprovalExecutionBinding(
        resourceKind: 'ai_skill',
        resourceId: skillId,
        resourceFingerprint: _aiSkillFingerprint(current),
        resourceSnapshot: _ApprovedSkillUpdate(
          expected: current,
          updated: updated,
        ),
      ),
    );
  }

  Future<AiToolApprovalRequest?> _approvalForClientClearLogs(
    String name,
    Map<String, dynamic> arguments,
  ) async {
    return AiToolApprovalRequest(
      toolName: name,
      approvalType: 'local_log_change',
      connectionId: _clientScopeId,
      connectionName: _clientScopeName,
      command: 'CLEAR CLIENT LOGS',
      reason: 'Clearing client logs requires user approval.',
      destructive: true,
    );
  }

  Future<AiToolApprovalRequest?> _approvalForClientImportAppBackup(
    String name,
    Map<String, dynamic> arguments,
  ) async {
    return AiToolApprovalRequest(
      toolName: name,
      approvalType: 'local_import',
      connectionId: _clientScopeId,
      connectionName: _clientScopeName,
      command: 'IMPORT APP BACKUP',
      reason:
          'Importing a backup replaces local saved data. Credential fields remain ignored.',
      destructive: true,
    );
  }

  Future<AiToolApprovalRequest?> _approvalForMonitorSetSelectedServers(
    String name,
    Map<String, dynamic> arguments,
  ) async {
    final ids = _stringList(arguments['connectionIds']);
    return AiToolApprovalRequest(
      toolName: name,
      approvalType: 'monitor_state_change',
      connectionId: _clientScopeId,
      connectionName: _clientScopeName,
      command: 'MONITOR SELECT (${ids.length})',
      reason: 'Changing monitor selection requires user approval.',
      contentPreview: ids.join(', '),
    );
  }

  Future<AiToolApprovalRequest?> _approvalForMonitorClearSelection(
    String name,
    Map<String, dynamic> arguments,
  ) async {
    return AiToolApprovalRequest(
      toolName: name,
      approvalType: 'monitor_state_change',
      connectionId: _clientScopeId,
      connectionName: _clientScopeName,
      command: 'MONITOR CLEAR SELECTION',
      reason: 'Changing monitor selection requires user approval.',
    );
  }

  Future<AiToolApprovalRequest?> _approvalForMonitorStart(
    String name,
    Map<String, dynamic> arguments,
  ) async {
    return AiToolApprovalRequest(
      toolName: name,
      approvalType: 'monitor_state_change',
      connectionId: _clientScopeId,
      connectionName: _clientScopeName,
      command: 'MONITOR START',
      reason: 'Starting performance monitoring requires user approval.',
    );
  }

  Future<AiToolApprovalRequest?> _approvalForMonitorStop(
    String name,
    Map<String, dynamic> arguments,
  ) async {
    return AiToolApprovalRequest(
      toolName: name,
      approvalType: 'monitor_state_change',
      connectionId: _clientScopeId,
      connectionName: _clientScopeName,
      command: 'MONITOR STOP',
      reason: 'Stopping performance monitoring requires user approval.',
    );
  }

  Future<AiToolApprovalRequest?> _approvalForMonitorStopForConnection(
    String name,
    Map<String, dynamic> arguments,
  ) async {
    final connectionId = _arg(arguments, 'connectionId');
    final config = storageService.getConnection(connectionId);
    return AiToolApprovalRequest(
      toolName: name,
      approvalType: 'monitor_state_change',
      connectionId: connectionId,
      connectionName: config?.name ?? connectionId,
      command: 'MONITOR STOP FOR ${config?.name ?? connectionId}',
      reason: 'Changing monitor state requires user approval.',
    );
  }

  Future<AiToolApprovalRequest?> _approvalForMonitorSetInterval(
    String name,
    Map<String, dynamic> arguments,
  ) async {
    final seconds = _argInt(arguments, 'seconds');
    return AiToolApprovalRequest(
      toolName: name,
      approvalType: 'monitor_state_change',
      connectionId: _clientScopeId,
      connectionName: _clientScopeName,
      command: 'MONITOR SET INTERVAL ${seconds}s',
      reason: 'Changing monitor sampling settings requires user approval.',
    );
  }

  Future<AiToolApprovalRequest?> _approvalForMonitorSetHistoryWindow(
    String name,
    Map<String, dynamic> arguments,
  ) async {
    final seconds = _argInt(arguments, 'seconds');
    return AiToolApprovalRequest(
      toolName: name,
      approvalType: 'monitor_state_change',
      connectionId: _clientScopeId,
      connectionName: _clientScopeName,
      command: 'MONITOR SET HISTORY ${seconds}s',
      reason: 'Changing monitor history settings requires user approval.',
    );
  }

  Future<AiToolApprovalRequest?> _approvalForAppUpdateOperationalSettings(
    String name,
    Map<String, dynamic> arguments,
  ) async {
    final keys = arguments.keys.toList(growable: false);
    return AiToolApprovalRequest(
      toolName: name,
      approvalType: 'app_setting_change',
      connectionId: _clientScopeId,
      connectionName: _clientScopeName,
      command: 'UPDATE APP SETTINGS (${keys.join(', ')})',
      reason: 'Changing app operational settings requires user approval.',
      contentPreview: keys.isEmpty
          ? null
          : secretPolicy.previewText(
              jsonEncode(
                secretPolicy.redactValue(
                  arguments,
                  truncateLongStrings: true,
                  maxChars: 80,
                ),
              ),
              maxChars: 200,
            ),
    );
  }

  Future<AiToolApprovalRequest?> _approvalForCreatePlaybook(
    String name,
    Map<String, dynamic> arguments,
  ) async {
    final playbookName = _arg(arguments, 'name');
    final steps = arguments['steps'] as List? ?? [];
    return AiToolApprovalRequest(
      toolName: name,
      approvalType: 'playbook_create',
      connectionId: _clientScopeId,
      connectionName: _clientScopeName,
      command: 'CREATE PLAYBOOK: "$playbookName" (${steps.length} steps)',
      reason: 'Creating a custom playbook requires user approval.',
      contentPreview: _arg(arguments, 'description'),
    );
  }

  Future<AiToolApprovalRequest?> _approvalForRunPlaybook(
    String name,
    Map<String, dynamic> arguments,
  ) async {
    final playbookId = _arg(arguments, 'playbookId');
    final connectionId = _arg(arguments, 'connectionId');
    final config = storageService.getConnection(connectionId);
    final playbooks = await storageService.loadPlaybooks();
    final playbookIndex = playbooks.indexWhere(
      (playbook) => playbook.id == playbookId,
    );
    if (playbookIndex == -1) return null;
    final playbook = Playbook.fromJson(playbooks[playbookIndex].toJson());
    final commandPreview = playbook.steps
        .take(3)
        .map((step) => secretPolicy.previewText(step.command, maxChars: 80))
        .join('\n');
    return AiToolApprovalRequest(
      toolName: name,
      approvalType: 'playbook_run',
      connectionId: connectionId,
      connectionName: config?.name ?? connectionId,
      command:
          'RUN PLAYBOOK: ${playbook.name} (${playbook.steps.length} steps)',
      reason:
          'Executing sequential commands on a server requires user approval.',
      contentPreview: commandPreview,
      executionBinding: AiToolApprovalExecutionBinding(
        resourceKind: 'playbook',
        resourceId: playbookId,
        resourceFingerprint: _playbookActionFingerprint(playbook),
        resourceSnapshot: _ApprovedPlaybookRun(
          playbook: playbook,
          actionFingerprint: _playbookActionFingerprint(playbook),
        ),
      ),
    );
  }

  Future<AiToolApprovalRequest?> _approvalForClientTaskSkip(
    String name,
    Map<String, dynamic> arguments,
  ) async {
    final taskId = _arg(arguments, 'taskId');
    final reason = _arg(arguments, 'reason');
    return AiToolApprovalRequest(
      toolName: name,
      approvalType: 'plan_task_change',
      connectionId: _clientScopeId,
      connectionName: _clientScopeName,
      command: 'SKIP PLAN TASK $taskId',
      reason: 'Skipping an execution plan step requires user approval.',
      contentPreview: 'Reason: $reason',
    );
  }

  Future<AiToolApprovalRequest?> _buildMcpApprovalRequest(
    String name,
    Map<String, dynamic> arguments,
  ) async {
    switch (name) {
      case 'app_clear_secret_cache':
        return AiToolApprovalRequest(
          toolName: name,
          approvalType: 'local_app_change',
          connectionId: _clientScopeId,
          connectionName: _clientScopeName,
          command: 'CLEAR SECRET CACHE',
          reason: 'Clearing the in-memory secret cache requires user approval.',
        );
      default:
        return null;
    }
  }

  Future<AiToolApprovalRequest> _bindApprovalRequest(
    AiToolApprovalRequest request,
    Map<String, dynamic> arguments,
  ) async {
    final existing = request.executionBinding;
    final targets = <String, ConnectionTargetBinding>{
      ...?existing?.connectionTargets,
    };
    var resourceKind = existing?.resourceKind;
    var resourceId = existing?.resourceId;
    var resourceFingerprint = existing?.resourceFingerprint;
    final resourceSnapshot = existing?.resourceSnapshot;

    _addApprovalTarget(targets, request.connectionId, false);
    switch (request.toolName) {
      case 'monitor_set_selected_servers':
        for (final id in _stringList(arguments['connectionIds'])) {
          _addApprovalTarget(targets, id, true);
        }
        break;
      case 'monitor_start':
        final state = performanceMonitorToolService.getState();
        final rawSelectedIds = state['selectedConnectionIds'];
        final selectedIds = rawSelectedIds is List
            ? rawSelectedIds
                  .map((item) => item?.toString().trim() ?? '')
                  .where((item) => item.isNotEmpty)
                  .toList(growable: false)
            : <String>[];
        selectedIds.sort();
        for (final id in selectedIds) {
          _addApprovalTarget(targets, id, true);
        }
        resourceKind = 'monitor_selection';
        resourceId = 'selected_connections';
        resourceFingerprint = jsonEncode(selectedIds);
        break;
      case 'ssh_restore_tmux_sessions':
        final sessions = await storageService.loadRestorableTmuxSessions();
        for (final session in sessions) {
          _addApprovalTarget(targets, session.connectionId, true);
        }
        break;
    }

    final binding = AiToolApprovalExecutionBinding(
      connectionTargets: Map<String, ConnectionTargetBinding>.unmodifiable(
        targets,
      ),
      resourceKind: resourceKind,
      resourceId: resourceId,
      resourceFingerprint: resourceFingerprint,
      resourceSnapshot: resourceSnapshot,
    );
    final singleTarget = targets[request.connectionId];
    final targetSummary = targets.values
        .map(
          (target) =>
              '${target.config.name} (${target.config.username}@${target.config.host}:${target.config.port})',
        )
        .join('\n');
    final preview =
        request.connectionId == _clientScopeId && targetSummary.isNotEmpty
        ? [
            if (request.contentPreview?.trim().isNotEmpty == true)
              request.contentPreview!.trim(),
            'Targets:\n$targetSummary',
          ].join('\n')
        : request.contentPreview;
    return request.copyWith(
      connectionName: singleTarget?.config.name,
      contentPreview: preview,
      executionBinding: binding,
    );
  }

  Future<bool> _isApprovalTargetCurrentImpl(
    AiToolApprovalRequest request,
  ) async {
    final binding = request.executionBinding;
    if (binding == null) {
      return request.connectionId.trim().isEmpty ||
          request.connectionId == _clientScopeId;
    }
    if (request.connectionId != _clientScopeId &&
        !binding.connectionTargets.containsKey(request.connectionId)) {
      return false;
    }
    for (final target in binding.connectionTargets.values) {
      if (!target.matches(storageService.getConnection(target.id))) {
        return false;
      }
    }
    return _approvalResourceStillCurrent(request, binding);
  }

  void _addApprovalTarget(
    Map<String, ConnectionTargetBinding> targets,
    String rawId,
    bool allowOutsideTurn,
  ) {
    final id = rawId.trim();
    if (id.isEmpty || id == _clientScopeId || targets.containsKey(id)) {
      return;
    }
    ConnectionTargetBinding? target;
    final turnTargets = _connectionTargets;
    if (turnTargets == null || allowOutsideTurn) {
      final config = storageService.getConnection(id);
      if (config != null) {
        target = ConnectionTargetBinding.fromConfig(config);
      }
    } else {
      target = turnTargets[id];
    }
    if (target != null) targets[id] = target;
  }

  Future<bool> _approvalResourceStillCurrent(
    AiToolApprovalRequest request,
    AiToolApprovalExecutionBinding binding,
  ) async {
    switch (binding.resourceKind) {
      case 'ai_skill':
        final skills = await storageService.loadAiSkills();
        final index = skills.indexWhere(
          (skill) => skill.id == binding.resourceId,
        );
        return index >= 0 &&
            _aiSkillFingerprint(skills[index]) == binding.resourceFingerprint;
      case 'playbook':
        final playbooks = await storageService.loadPlaybooks();
        final index = playbooks.indexWhere(
          (playbook) => playbook.id == binding.resourceId,
        );
        return index >= 0 &&
            _playbookActionFingerprint(playbooks[index]) ==
                binding.resourceFingerprint;
      case 'monitor_selection':
        final rawSelectedIds = performanceMonitorToolService
            .getState()['selectedConnectionIds'];
        if (rawSelectedIds is! List) return false;
        final selectedIds =
            rawSelectedIds
                .map((item) => item?.toString().trim() ?? '')
                .where((item) => item.isNotEmpty)
                .toList(growable: false)
              ..sort();
        final boundIds = binding.connectionTargets.keys.toList()..sort();
        return selectedIds.isNotEmpty &&
            jsonEncode(selectedIds) == binding.resourceFingerprint &&
            _listEquals(selectedIds, boundIds);
      case 'server_metadata_update':
        final current = storageService.getConnection(
          binding.resourceId ?? request.connectionId,
        );
        return current != null &&
            jsonEncode(current.toJson()) == binding.resourceFingerprint;
      case 'ssh_session':
        final sessionId = binding.resourceId;
        if (sessionId == null || sessionId.isEmpty) return false;
        final session = sshService.getSession(sessionId);
        return session != null &&
            session.connectionId == binding.resourceFingerprint;
      default:
        return true;
    }
  }

  AiToolApprovalRequest _remoteApproval(_RemoteApprovalRequest request) {
    final arguments = request.identity.arguments;
    final connectionId = _arg(arguments, 'connectionId');
    final path = _arg(arguments, 'path');
    final config = storageService.getConnection(connectionId);
    final effect = request.effect;
    return AiToolApprovalRequest(
      toolName: request.identity.toolName,
      approvalType: effect?.approvalType ?? 'remote_write',
      connectionId: connectionId,
      connectionName: config?.name ?? connectionId,
      command: request.summary(connectionId, path),
      reason: request.reason,
      targetPath: path,
      destructive: effect?.destructive ?? false,
    );
  }
}

final class _RemoteApprovalIdentity {
  const _RemoteApprovalIdentity({
    required this.toolName,
    required this.arguments,
  });

  final String toolName;
  final Map<String, dynamic> arguments;
}

final class _RemoteApprovalEffect {
  const _RemoteApprovalEffect({
    required this.approvalType,
    this.destructive = false,
  });

  final String approvalType;
  final bool destructive;
}

final class _RemoteApprovalRequest {
  const _RemoteApprovalRequest({
    required this.identity,
    required this.summary,
    required this.reason,
    this.effect,
  });

  final _RemoteApprovalIdentity identity;
  final String Function(String connectionId, String path) summary;
  final String reason;
  final _RemoteApprovalEffect? effect;
}
