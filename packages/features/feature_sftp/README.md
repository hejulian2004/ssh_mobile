> Last updated: 2026-12-23

<p align="center">
  <strong>English</strong> | <a href="./README.zh-CN.md">简体中文</a>
</p>

# feature_sftp

SFTP file browsing, transfer, preview, editing, and favorite-paths Feature.

## Browsing Directories

Search matches only entries already loaded in the current directory. Filter by file or directory beside the search box, or sort by name, size, or modified time. Clearing search, changing directories, or switching connections resets filters. Sorting acts on a display copy; item actions still use the original target snapshot. Wide layouts show clickable path segments; narrow layouts choose parent directories from the overflow menu. Active transfer progress appears below the file list.

## Boundaries

- `SftpModule` exclusively owns `sftp.db`, the path repository, and the Feature service.
- `sftp.db` stores only recent paths, favorite paths, and required transfer metadata — never passwords, private keys, or tokens.
- On Android, App Shell may inject `SftpDocumentAccessPort` to read/write a single content URI via the system document picker. Uploads and downloads reuse existing path APIs, streaming document bytes through a single-use temporary file. Other platforms retain path pickers; remote directories never appear in the system file manager.
- Document uploads snapshot connection ID, target fingerprint, and directory before opening the picker and verify consistency after copying; switching servers, rebinding the same ID, or changing directories rejects the upload. Only one document staging operation runs at a time, reporting progress through existing transfer state. Cancellation and Module teardown close sources/abort targets and await cleanup before returning; `SftpModule.dispose()` awaits `SftpService.close()` before closing the database without closing App-owned backends or SSH. Temporary files live only for that attempt and are deleted on success, error, cancellation, or document close failure.
- Consumes the legacy SFTP backend injected via `SftpBackend` and shares App Scope SSH initialization via `ssh_core.SshSessionManager`; never creates or closes global SSH/SFTP resources.
- Pages use Route-scoped `SftpViewModel`, detaching listeners on exit; the shared legacy `SftpService` remains owned by `AppRuntime` and injected via App Shell adapters.
- Module init and teardown serialize by generation; once teardown starts, late initializers close their local database without republishing repositories/services or restoring active state.
- Directory entries carry the immutable target fingerprint from creation. Preview, edit, download, and delete must match the active session fingerprint exactly; rebinding a connection ID to a new host fails closed.
- Feature logs never pass remote paths, local paths, or raw exception text; App Shell records only operation name, stable error code, non-sensitive counts, and irreversible path digests.
- Public entry exports pure SFTP route metadata; App Shell aggregates routes and creates Route Scopes without depending on other Feature implementations.

## Public Entry Points

Import `SftpModule`, `SftpViewModel`, pages, models, and ports exclusively from `package:feature_sftp/feature_sftp.dart`. App Shell Feature adapters live in `apps/ssh_mobile_full/lib/app/sftp_feature_adapters.dart`; the shared native backend exposes only through `sftp_backend_adapters.dart` / `sftp_io_backend_adapters.dart`.

## Validation

```powershell
flutter analyze
flutter test --no-pub
```

After Drift schema changes, run `dart run build_runner build` in this directory and commit the regenerated `lib/src/data/database/sftp_database.g.dart`.

## Package contract

- Responsibility: SFTP browsing, transfers, preview, editing, path history, and favorites.
- Non-goals: global SSH/SFTP connections, credential storage, or other Feature implementations.
- Public API: `package:feature_sftp/feature_sftp.dart`, including `SftpModule`, pages, ViewModels, models, and ports.
- Dependencies: `app_core`, `app_ui`, `ssh_core`, Drift, Provider, and direct SFTP/preview plugins.
- Database: `SftpModule` owns `sftp.db` (path/transfer metadata only; no passwords, private keys, or tokens).
- Lifecycle and resource owner: Module owns DB, repository, and Feature service; Route Scope owns ViewModels; `AppRuntime` owns injected SSH Manager and compatibility backend.
- Test commands: `dart run build_runner build`, `flutter analyze --no-pub`, `flutter test --no-pub`.
