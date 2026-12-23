> Last updated: 2026-12-23

<p align="center">
  <strong>English</strong> | <a href="./README.zh-CN.md">简体中文</a>
</p>

# feature_playbook

Playbook Feature package responsible for reusable operations playbook editing, approval binding, sequential execution, runtime status, and run history.

## Boundaries

- Consumes App SSH, connection catalog, logging, and data protection strictly via `Playbook*Port`.
- Module exclusively owns `playbook.db`, repositories, and `PlaybookService`; Route Scope creates and disposes ViewModels only.
- Never imports other Feature implementations, App `/src/`, or unified storage facades; legacy App Playbook UI/services have been deleted, leaving only Port adapters in App Shell.
- Playbook content, commands, outputs, and sensitive history must be encrypted before database writes; approval target bindings use immutable `ssh_core.SshTargetBinding` snapshots.
- `playbooks.revision` is the atomic database concurrency token. Approval snapshots carry the revision read at approval time, and every execution write advances revision via a single conditional `UPDATE`; concurrent edits committed first cause stale execution writes to fail without overwriting user edits. Migration v2 clears legacy plaintext `name`/`description` copies so display metadata reads only from encrypted `content_json`.
- Public entry exports pure Playbook route metadata; App Shell aggregates descriptions and creates page state at Route Scope without exposing implementation paths.

## Validation

Run from this package directory:

```text
dart format --output=none --set-exit-if-changed lib test
flutter analyze --no-pub
flutter test --no-pub
```

## Package contract

- Responsibility: playbook editing, approval binding, sequential execution, run status, and run history.
- Non-goals: AI orchestration, SSH implementation, credential storage, or App Shell route lifecycle.
- Public API: `package:feature_playbook/feature_playbook.dart`, including `PlaybookAutomationPort` and route metadata.
- Dependencies: `app_core`, `app_ui`, `connection_core`, `ssh_core`, Drift, Provider, and Flutter.
- Database: `PlaybookModule` owns `playbook.db`; commands, names, descriptions, outputs, and sensitive history must be encrypted, with revision CAS guarding against concurrent edits. On Android, `openPlaybookDatabaseExecutor` stays on the current isolate because `drift_flutter` spawns one worker per database during cold start; filename and location remain unchanged, and other platforms use `drift_flutter`.
- Lifecycle and resource owner: Module owns database, repository, and service; Route Scope owns ViewModels; `AppRuntime` releases injected SSH, logger, and data protection.
- Test commands: `dart format --output=none --set-exit-if-changed lib test`, `flutter analyze --no-pub`, `flutter test --no-pub`.
