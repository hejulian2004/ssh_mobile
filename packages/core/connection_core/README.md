> Last updated: 2026-12-23

<p align="center">
  <strong>English</strong> | <a href="./README.zh-CN.md">简体中文</a>
</p>

# connection_core

Pass `id`, `name`, `host`, and `username` when constructing a connection, setting other structural fields before publishing. Use `copyWith(edit: ...)` for batched edits. Changing host or port clears trust for the previous endpoint; changing the outbound route preserves it.

`connection_core` is the Core package for the Connection domain, owning non-UI domain models, Connection/Credential/Host-Key public contracts, and the isolated Drift database containing non-sensitive connection structure only.

## Boundaries

- Password and private-key fields on `ConnectionConfig` are short-lived runtime data actively excluded from database mapping.
- `ConnectionRepository` manages connection structure and ordering; `CredentialRepository` manages passwords and private keys in secure storage; `HostKeyRepository` manages host-key trust metadata.
- Optional `ConnectionCatalogChanges.watchConnections()` on `DriftConnectionRepository` emits immutable snapshots of initial, updated, and deleted connection structures without credentials. Callers cancel their subscription; `AppRuntime` still closes the database. Verified by `test/connection_catalog_changes_test.dart`.
- Connection IDs must be non-empty and canonical (never silently trimmed). Secure storage uses versioned collision-free encoded keys, migrating legacy keys on first read via write-new-then-delete-old.
- `ConnectionDatabase` (`connection.sqlite`) is created and closed by `AppRuntime` without reading legacy unified databases or SharedPreferences. On Android, `openConnectionDatabaseExecutor` stays on the current isolate because `drift_flutter` spawns a dedicated worker isolate per DB (~730 ms contention during parallel cold start); filename and location remain unchanged, and other platforms still use `drift_flutter`.
- Depends on no Feature and exposes no `/src/` paths to callers.
- Optional `CredentialCryptoPort` injects platform-authenticated encryption while `SecureCredentialRepository` remains the sole credential owner. `CredentialProtectionRepository` exposes protection toggle, read-only revision, single full-pair unlock, and explicit protected updates; ordinary getters/saves return typed `locked`/`corrupt` on protected records without touching legacy keys.
- Protected-pair JSON plaintext budget is 512 KiB; platform owners handle AES-GCM, auth, and per-revision keys with AAD bound to canonical connection ID and random revision. New protected APIs accept 1–256 char IDs without altering legacy unprotected ID rules. Reads, writes, migrations, and protection toggles serialize per ID.
- Ciphertext records are read-back verified before deleting legacy keys. Failed/ambiguous writes retain recoverable ciphertext and keys; deletes best-effort remove versioned keys and known Keystore revisions, keeping a tombstone blocking legacy reads when partial failures occur. Protection records, revision ledgers, and secrets share the same secure storage namespace; new-revision cleanup ledgers persist and verify before the platform may seal/generate a Keystore key so post-kill recovery can clean undelivered keys.
- Save coordination retains an opaque lease on the old key via `captureProtectedSnapshot`; call `discardProtectedSnapshot` on success or `restoreProtectedSnapshot` on failure without decryption. `restore` consumes the lease, `discard` is idempotent on consumed leases, and leases only roll back their own immediate successor.
- Full App's legacy Connection models, ViewModels, and page entries have reached zero references; `AppRuntime` supplies the sole owner via public contracts.

## Validation

```bash
flutter pub get
dart run build_runner build
flutter analyze
flutter test
```

## Package contract

- Responsibility: Connection models, repositories, credential/host-key contracts, and non-sensitive Drift database.
- Non-goals: UI, SSH sessions, Feature orchestration, or global App lifecycle.
- Public API: `package:connection_core/connection_core.dart`.
- Dependencies: `app_core`, Drift, `flutter_secure_storage`, and Flutter SDK.
- Database: `ConnectionDatabase` owns `connection.sqlite`; tables must never store passwords, private keys, or tokens.
- Lifecycle and resource owner: `AppRuntime` creates and closes the database, repositories, and secure-storage capabilities; callers must not hide owners behind static singletons.
- Test commands: `dart run build_runner build`, `flutter analyze`, `flutter test`.
