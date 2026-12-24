> Last updated: 2026-12-23

<p align="center">
  <strong>English</strong> | <a href="./README.zh-CN.md">简体中文</a>
</p>

# feature_connection

SSH Mobile's Connection Feature owning connection profile editing UI and application orchestration.

Calling `ConnectionViewModel.cancelVerification()` during verification keeps the user on the form to retry. Cancellation invalidates the current verification result and host-key confirmation without committing profiles or credentials. Once persistence starts, the original coordinator owns commit and rollback.

## Boundaries

- Accesses connection data strictly through `connection_core`'s `ConnectionRepository`, `CredentialRepository`, and `HostKeyRepository`.
- SSH/SFTP/monitoring runtime capabilities are injected via `ConnectionRuntimePort` and `ConnectionVerificationPort`; the Feature never creates App services.
- Verification ports return only candidate host keys without persisting early; the ViewModel uses an independent persistence coordinator to commit connection structure, host key, and credentials serially, rolling back in reverse order on any failure.
- Save, delete, bulk delete, and reorder share one mutation queue. Once a delete begins structural persistence, credential cleanup completes even if the Route generation changes to prevent orphaned secrets.
- Owns no Connection database; `AppRuntime` owns its lifecycle.
- Owns connection-specific UI components, layout metrics, and bilingual copy built on shared `app_ui`.
- When the App injects a `CredentialProtectionRepository`, the editor lets users toggle biometric protection on saved connections. Protection relies on platform-authenticated encryption; the Feature never implements keys or password storage. Protected credentials start locked and require one explicit unlock of the full pair before displaying fields; saving re-authenticates and re-encrypts. Unsaved edits cannot directly mutate saved protection state.
- `ConnectionCredentialEditor` is Route-owned: locking, backgrounding, or closing the route clears edited plaintext; in-flight enable-protection auth also invalidates on hide, retryable after foregrounding. Target structure freezes on initial load; observing an external change keeps it invalidated until reopening so retries never pour a new target's credentials into an old form. Target, revision, or edit-lifecycle changes fail closed; unsupported, cancelled, invalidated-key, and corrupt states use stable bilingual copy.
- Save clicks and verification recheck the frozen target; once committing, the ViewModel compares the original snapshot against the pending structure. The Editor grants a short-lived lease bound to the same pair, revision, and Route generation so explicit host edits are not mistaken for external rebinding.
- On invalidated keys or corrupt ciphertext, recovery requires deleting and re-adding the connection; the editor exposes no auth-bypass disable or plaintext fallback, and Core continues failing closed on legacy protected records.
- Protected saves lease only Core's opaque ciphertext snapshot; failures restore it and compensate structure and host keys, releasing the lease on both outcomes without reading old passwords/keys or falling back to plaintext. Other platforms and unprotected connections keep their existing path.
- Public entry also exports pure Route metadata; App Shell aggregates descriptions and instantiates ViewModels at Route Scope without placing widgets or ViewModels in Core.
- Full App's legacy `features/connection/` path has been removed; `apps/ssh_mobile_full/lib/app/connection_*_adapters.dart` remains the App Shell port-adapter boundary.

## Public Entry Points

Business code may import only `package:feature_connection/feature_connection.dart`, never `lib/src/`:

- `ConnectionViewModel`
- `ConnectionCredentialEditor`
- `ConnectionSaveRollbackException`
- `ConnectionRuntimePort`
- `ConnectionVerificationPort`
- `ConnectionStrings`
- `AddEditScreen`

## Lifecycle

`ConnectionViewModel` is Route/Provider-scoped and only removes Repository listeners on dispose; `AppRuntime` or injectors release repositories, credential storage, and SSH/SFTP services.

## Package contract

- Responsibility: connection editing UI, ViewModel, copy, and Route metadata.
- Non-goals: Connection database, secure storage, SSH/SFTP implementations, or App Scope resources.
- Public API: `package:feature_connection/feature_connection.dart`.
- Dependencies: `app_core`, `app_ui`, `connection_core`, Flutter, Provider, and direct UI dependencies.
- Database: owns no database; `connection_core` owns Connection data.
- Lifecycle and resource owner: Route Scope owns `ConnectionViewModel`; `AppRuntime` owns repositories, credentials, host keys, and SSH/SFTP resources.
- Test commands: `dart format --output=none --set-exit-if-changed lib test`, `flutter analyze --no-pub`, `flutter test --no-pub`.
