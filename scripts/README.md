> Last updated: 2026-12-27

<p align="center">
  <strong>English</strong> | <a href="./README.zh-CN.md">简体中文</a>
</p>

# Repository scripts

Agents choose the tree matching the actual host:

- `bash/` for Linux and WSL;
- `powershell/` for native Windows PowerShell 7.

Both trees use the same functional layout: `ci`, `coverage`, `contracts`,
`e2e`, `terminal`, `platform`, and `common`. A `.sh` and `.ps1` at the same
relative path and with the same base name form one maintenance unit. Update
their parameters, environment variables, steps, timeouts, cleanup, exit
semantics, and validation scope together.

`powershell/platform/` contains Windows-only toolchain and MSI packaging tasks,
and `powershell/common/` contains the shared native-process runtime. Their Bash
directories are intentionally documentation-only until Linux-specific
counterparts are needed.

The native network quality pair runs the common Rust format, workspace-test,
and Clippy gates on both platforms. Its coturn host-network fallback test is a
Linux-only capability: the PowerShell aggregate reports that step as an explicit
environment GAP after completing the common checks.

The CI aggregate entrypoints are intentionally thin dispatchers:
`ci/full_test.sh` and `ci/full_test.ps1` load paired configuration, runtime,
runner, App, and workspace/service helper modules. Each helper stays below the
500-line review limit by keeping functional and responsibility boundaries
cohesive; mechanically numbered chunks (`part_01`, `file_01`) and gratuitous
over-splitting are prohibited. The helpers preserve the same job names,
arguments, timeout behavior, cleanup, and exit statuses across hosts.
When to run `bash scripts/bash/ci/full_test.sh` or its native PowerShell
counterpart is defined by `.agents/skills/ssh-mobile-ci/SKILL.md` (optional
manual/troubleshooting full suite; routine PRs rely on host-native focused
checks plus GitHub Actions).

`--platform-only` and `-PlatformOnly` select the build owned by the current
CI host plus its Dart, Flutter and Cargo dependency setup. Bash selects
`android-build` and PowerShell selects `windows-build`. Use
`--no-bootstrap` or `-NoBootstrap` with dependencies already installed.

Hosted CI splits Gradle-cached Android JVM/Widget tests (`android-unit-tests`)
from full APK builds (`android-build`), triggers platform builds per OS
directory (`ci:platform-build` label, `main`, or `force_full` for all four;
post-merge releases via `.github/workflows/release.yml`), and runs Full App unit
tests across 6 Ubuntu shards with Linux-only Golden baselines. `android-build`
reuses Cargo release and Gradle caches and reclaims unused .NET/Haskell toolchains.

`native-linux-build` builds the Linux FFI library once for a commit and uploads
its Cargo release dependencies and fingerprints. Linux SDK/Feature/App/E2E
consumers depend on that producer and restore the exact-commit artifact through
`.github/actions/restore-native-linux`; the action verifies revision/checksum,
restores build-script permissions, and keeps Cargo's compiler/configuration
checks. Other platforms and Android ABIs remain independent build targets.
This reuses compilation, not test results: existing tests and coverage gates
still run on each consumer.

`e2e/online_e2e.sh` and `e2e/online_e2e.ps1` are an explicit external-deployment
gate. They are manual-only and never start Compose or join the routine CI
aggregate.

## Page and navigation smoke tests

Run the Full App page and navigation smoke tests from the repository root
after installing the workspace dependencies.

```sh
dart run tool/page_smoke.dart --list
dart run tool/page_smoke.dart
```

The runner discovers widget test files in the Full App and client Feature
packages. It runs each package with the host Flutter SDK, reports failed
packages and exits with a failure status if any suite fails. The named-route
tests exercise the App Shell, and Feature tests exercise interactions such as
opening SFTP previews and editors from the file browser. Coverage follows the
existing widget tests. System file pickers, signed apps, live services, native
crashes and other device-only behavior need separate validation.

## Local development diagnostics

Runtime output and agent queries follow the [local diagnostic contract](../docs/agent/runtime-diagnostics.md).
App composition roots inject `app_diagnostics` through public Core logging
contracts; Feature dependencies remain unchanged. Development tools own launched
processes and file queries, and are never imported by runtime packages.
