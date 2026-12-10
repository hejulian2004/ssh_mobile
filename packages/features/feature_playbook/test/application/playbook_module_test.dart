// Playbook Module 生命周期、旧数据导入和绑定执行测试。

import 'dart:convert';

import 'package:app_core/app_core.dart';
import 'package:connection_core/connection_core.dart';
import 'package:drift/native.dart';
import 'package:feature_playbook/feature_playbook.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ssh_core/ssh_core.dart' as ssh_core;

import '../fakes/playbook_test_fakes.dart';

void main() {
  test('module owns the playbook database and lifecycle', () async {
    final database = PlaybookDatabase.forTesting(NativeDatabase.memory());
    final module = PlaybookModule(databaseFactory: () => database);

    await module.register(
      ModuleContext.fromMap({
        PlaybookSshPort: FakePlaybookSshPort(),
        PlaybookLoggerPort: FakePlaybookLogger(),
        PlaybookDataProtectionPort: FakePlaybookDataProtection(),
      }),
    );

    final firstInitialization = module.initialize();
    expect(identical(firstInitialization, module.initialize()), isTrue);
    await firstInitialization;
    expect(module.state, ModuleState.initialized);
    expect(module.service.playbooks, isEmpty);
    await module.service.createPlaybook(_samplePlaybook());
    expect(module.service.playbooks.single.id, 'playbook-1');

    await module.activate();
    expect(module.state, ModuleState.active);
    await module.deactivate();
    expect(module.state, ModuleState.inactive);

    final firstDispose = module.dispose();
    expect(identical(firstDispose, module.dispose()), isTrue);
    await firstDispose;
    expect(module.state, ModuleState.disposed);
    expect(() => module.service, throwsStateError);
    expect(() => module.database, throwsStateError);
  });

  test('approved execution keeps the immutable target binding', () async {
    final database = PlaybookDatabase.forTesting(NativeDatabase.memory());
    final repository = DriftPlaybookRepository(
      database: database,
      dataProtection: FakePlaybookDataProtection(),
    );
    final ssh = FakePlaybookSshPort();
    final service = PlaybookService(
      repository: repository,
      sshPort: ssh,
      logger: FakePlaybookLogger(),
    );
    addTearDown(() async {
      service.dispose();
      await database.dispose();
    });

    await repository.savePlaybook(_samplePlaybook());
    final playbook = (await repository.loadPlaybooks()).single;
    final target = ssh_core.SshTargetBinding.fromConfig(
      ConnectionConfig(
        id: 'connection-1',
        name: '测试服务器',
        host: 'example.test',
        username: 'gary',
      ),
    );

    final actionFingerprint = jsonEncode({
      'id': playbook.id,
      'name': playbook.name,
      'description': playbook.description,
      'steps': playbook.steps
          .map(
            (step) => {
              'id': step.id,
              'name': step.name,
              'command': step.command,
              'description': step.description,
              'expectedOutcomeRegex': step.expectedOutcomeRegex,
            },
          )
          .toList(growable: false),
    });

    expect(
      await service.startApprovedExecution(
        playbook: playbook,
        actionFingerprint: actionFingerprint,
        connectionTarget: target,
      ),
      isTrue,
    );
    for (var attempt = 0; attempt < 20 && service.isRunning; attempt++) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }

    expect(ssh.bindings.single.id, target.id);
    expect(ssh.commands.single, 'connection-1:uname -a');
    expect(service.isRunning, isFalse);
    expect(service.isPaused, isFalse);
    expect(service.activePlaybook?.steps.single.status, StepStatus.success);
  });

  test('approved execution rejects a stale database revision', () async {
    final database = PlaybookDatabase.forTesting(NativeDatabase.memory());
    final repository = DriftPlaybookRepository(
      database: database,
      dataProtection: FakePlaybookDataProtection(),
    );
    final ssh = FakePlaybookSshPort();
    final service = PlaybookService(
      repository: repository,
      sshPort: ssh,
      logger: FakePlaybookLogger(),
    );
    addTearDown(() async {
      service.dispose();
      await database.dispose();
    });

    await repository.savePlaybook(_samplePlaybook());
    final approved = (await repository.loadPlaybooks()).single;
    await repository.savePlaybook(
      approved.copyWith(description: 'concurrent edit'),
    );
    final actionFingerprint = jsonEncode({
      'id': approved.id,
      'name': approved.name,
      'description': approved.description,
      'steps': approved.steps
          .map(
            (step) => {
              'id': step.id,
              'name': step.name,
              'command': step.command,
              'description': step.description,
              'expectedOutcomeRegex': step.expectedOutcomeRegex,
            },
          )
          .toList(growable: false),
    });

    expect(
      await service.startApprovedExecution(
        playbook: approved,
        actionFingerprint: actionFingerprint,
        connectionTarget: ssh_core.SshTargetBinding.fromConfig(
          ConnectionConfig(
            id: 'connection-1',
            name: '测试服务器',
            host: 'example.test',
            username: 'gary',
          ),
        ),
      ),
      isFalse,
    );
    expect(ssh.commands, isEmpty);
  });

  test('a nonzero exit pauses the run and keeps the command output', () async {
    final ssh = FakePlaybookSshPort()
      ..result = const ssh_core.RemoteCommandResult(
        exitCode: 2,
        stdout: 'partial',
        stderr: 'denied',
      );
    final service = await _startedService(ssh, _samplePlaybook());
    addTearDown(service.dispose);

    expect(service.isRunning, isFalse);
    expect(service.isPaused, isTrue);
    final step = service.activePlaybook!.steps.single;
    expect(step.status, StepStatus.failed);
    expect(step.stdout, 'partial');
    expect(step.stderr, 'denied');
    expect(step.exitCode, 2);
  });

  test('an unmatched expected outcome fails the step', () async {
    final ssh = FakePlaybookSshPort();
    final playbook = _samplePlaybook().copyWith(
      steps: [
        _samplePlaybook().steps.single.copyWith(expectedOutcomeRegex: '^Linux'),
      ],
    );
    final service = await _startedService(ssh, playbook);
    addTearDown(service.dispose);

    expect(service.isPaused, isTrue);
    expect(service.activePlaybook!.steps.single.status, StepStatus.failed);
  });

  test('a command exception pauses with exit code -1', () async {
    final ssh = FakePlaybookSshPort()..error = StateError('socket closed');
    final service = await _startedService(ssh, _samplePlaybook());
    addTearDown(service.dispose);

    expect(service.isPaused, isTrue);
    final step = service.activePlaybook!.steps.single;
    expect(step.status, StepStatus.failed);
    expect(step.exitCode, -1);
    expect(step.stderr, contains('socket closed'));
  });
}

Future<PlaybookService> _startedService(
  FakePlaybookSshPort ssh,
  Playbook source,
) async {
  final database = PlaybookDatabase.forTesting(NativeDatabase.memory());
  final repository = DriftPlaybookRepository(
    database: database,
    dataProtection: FakePlaybookDataProtection(),
  );
  final service = PlaybookService(
    repository: repository,
    sshPort: ssh,
    logger: FakePlaybookLogger(),
  );
  addTearDown(database.dispose);
  await repository.savePlaybook(source);
  final playbook = (await repository.loadPlaybooks()).single;
  final started = await service.startApprovedExecution(
    playbook: playbook,
    actionFingerprint: _actionFingerprint(playbook),
    connectionTarget: ssh_core.SshTargetBinding.fromConfig(
      ConnectionConfig(
        id: 'connection-1',
        name: '测试服务器',
        host: 'example.test',
        username: 'gary',
      ),
    ),
  );
  expect(started, isTrue);
  for (var attempt = 0; attempt < 20 && service.isRunning; attempt++) {
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
  return service;
}

String _actionFingerprint(Playbook playbook) {
  return jsonEncode({
    'id': playbook.id,
    'name': playbook.name,
    'description': playbook.description,
    'steps': playbook.steps
        .map(
          (step) => {
            'id': step.id,
            'name': step.name,
            'command': step.command,
            'description': step.description,
            'expectedOutcomeRegex': step.expectedOutcomeRegex,
          },
        )
        .toList(growable: false),
  });
}

Playbook _samplePlaybook() {
  final timestamp = DateTime.utc(2026, 8, 8);
  return Playbook(
    id: 'playbook-1',
    name: '诊断',
    description: '服务器诊断流程',
    steps: [
      PlaybookStep(
        id: 'step-1',
        name: '版本',
        command: 'uname -a',
        description: '读取系统版本',
      ),
    ],
    createdAt: timestamp,
    updatedAt: timestamp,
  );
}
