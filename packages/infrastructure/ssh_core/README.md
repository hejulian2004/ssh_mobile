> Last updated: 2026-12-23

<p align="center">
  <strong>English</strong> | <a href="./README.zh-CN.md">简体中文</a>
</p>

# ssh_core

`SshClientFactory.transport` bundles native stream, peer resolver, and TCP connector into an optional record. Without a custom TCP connector, standard dialing is used; failures on a chosen route propagate to the caller.

During cancellable opens, `SshClientFactory` destroys only the socket created for that dial (including late channels arriving after cancellation). Shared connectors remain owned by their original owner.

`ssh_core` is SSH Mobile's App Scope SSH infrastructure package providing:

- `SshSessionManager`, `SshSessionLease`, and a reference-counted Session Pool;
- Desktop/mobile Runtime Adapter contracts;
- SSH Client, host-key verification, and one-shot command execution boundaries;
- Non-sensitive remote target binding and secure credential runtime models.

## Dependency Boundaries

Depends only on `app_core`, `connection_core`, and `dartssh2` — never on App Shell storage implementations, Features, Flutter pages, or platform background services. Passwords and private keys never enter target bindings, logs, or serialized data; persistence injects via `CredentialRepository` and `HostKeyRepository`. Initial host-key confirmation uses an isolated candidate snapshot, updating caller configuration only after persistence succeeds; connection verification can return candidate trust only so the Feature commits structure, trust, and credentials atomically. `SshClientFactory` and `SshHostKeyPolicy` share `validateTarget` to recheck target and credential revision before socket creation and host-key confirmation. Revocations during unknown host-key prompts or trust persistence never yield auth permission; only the valid first confirmed host key may enrich the original snapshot via `authenticatedConfig`.

## Lifecycle

`AppRuntime` creates the sole `SshSessionManager`. Features acquire leases via `SshSessionManager.acquire` and release them on exit via `SshSessionLease.release` without closing shared sessions; the pool closes output streams only after references reach zero and the idle timeout expires. `AppRuntime` calls `close` on shutdown.

The app currently retains `SshService` as a legacy Terminal/Background compatibility layer sharing the same owner as `SshSessionManager`; the Terminal Pilot migrates callers incrementally.

## Package contract

- Responsibility: App Scope SSH Manager, Session Pool, leases, runtime adapters, clients, host keys, commands, and target-binding contracts.
- Non-goals: Feature UI, App Shell storage, credential persistence, or platform background services.
- Public API: `package:ssh_core/ssh_core.dart`.
- Dependencies: `app_core`, `connection_core`, `dartssh2`, and Flutter SDK.
- Database: owns no database; credentials/host keys inject via Core repository contracts.
- Lifecycle and resource owner: `AppRuntime` creates and closes the sole `SshSessionManager`; Features hold and release leases only; Pool cleans idle timers/streams.
- Test commands: `flutter analyze --no-pub`, `flutter test --no-pub`.
