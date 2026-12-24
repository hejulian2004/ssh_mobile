---
name: ssh-mobile-ci
description: SSH Mobile CI and PR gate. When the user says 发起 PR or asks to open a PR, run host-native focused checks, coverage, and affected desktop build (no mandatory WSL aggregate CI), open a Draft PR, and watch GitHub Actions. Also use for CI traps, format gates, and PR watcher failures.
---

> Last updated: 2026-12-24

# SSH Mobile CI & PR Gatekeeper

Follow `AGENTS.md` and [maintenance Skill](../ssh-mobile-maintenance/SKILL.md)
first.

## 1. Local vs. GitHub Actions

- **Host-native focused checks only**: Routine edits and PRs run focused checks
  on macOS or native Windows (format, analyze, complexity, ≥90% coverage,
  affected unit/contract tests, plus matching macOS/Windows build when
  desktop/native code changes). GitHub Actions (`ubuntu-latest`) owns full
  Linux/Docker checks (`coturn`, Relay MySQL/Redis + `-race`, Linux Golden
  baselines, 6-shard Full App coverage).
- **WSL / aggregate scripts are optional**: Run `scripts/bash/ci/full_test.sh`
  or `scripts/powershell/ci/full_test.ps1` only when explicitly requested or
  reproducing a cross-domain/Linux failure. Keep paired `.sh`/`.ps1` aligned;
  never cross-call Windows/WSL toolchains.
- **Per-platform PR triggers**: Ordinary PRs run `android-unit-tests` (cached
  JVM/Widget) on Android/Widget edits and `windows-build`/`macos-build`/
  `ios-build` only on their own platform directories. Full 4-platform builds
  (including full `android-build` APK) run on daily schedule, `main`,
  `force_full`, or PR label `ci:platform-build`; post-merge releases are built
  by `.github/workflows/release.yml`.

## 2. High-frequency CI traps (check BEFORE pushing)

- **Workspace & architecture (`architecture-check`)**:
  - Adding/removing a workspace member in `pubspec.yaml`: update
    `workspaceMembers.length` in `test/tool/ci_workflow_test.dart`, add
    `README.md` + `AGENTS.md`, and run `dart run test/tool/ci_workflow_test.dart`.
  - New Feature forward dependency: register in
    `tool/check_module_dependencies.dart` and run it.
  - Maintained Markdown must begin with `> Last updated: YYYY-MM-DD` or
    `> 最新更新时间：YYYY-MM-DD`; canonical Skills live only in
    `.agents/skills/`. Run `dart run tool/check_agent_docs.dart`.
- **Zero-diff formatting**:
  - Dart: `dart format --output=none --set-exit-if-changed lib test`
  - Go (`relay/` submodule): `gofmt`/`vet`/`-race`/90% coverage/`govulncheck`/
    Docker builds run in `ssh_mobile_relay` CI; `ssh_mobile` verifies
    `contracts_vendor` & `protocol_vendor` parity via `check_relay_vendor.sh`.
  - Cloud Agent (`cloud_agent/` submodule): Go `mysql:8.4` `agent_control`
    `-race`/90% coverage/`govulncheck`, Dart `agent_sandbox_server`, and
    3-image Docker smoke builds run in `ssh_mobile_cloud_agent` CI;
    `ssh_mobile` verifies `ai_agent_core_vendor` & `protocol_vendor` parity via
    `check_cloud_agent_vendor.sh`.
  - Rust (`native/network_core/` submodule): runs `fmt`, `clippy`, `audit`,
    coturn TURN tests, 90% public-crate coverage, and `cbindgen` ABI checks in
    `ssh_mobile_network_core` CI; `ssh_mobile` CI verifies submodule parity and
    `protocol_vendor/relay_v2` drift via `check_network_core_protocol_vendor.sh`.
  - Front (`front/` submodule): `typecheck`, `typecheck:tests`, `lint`, `npm audit`,
    90% Vitest coverage, and Docker build run in `ssh_mobile_front` CI;
    `ssh_mobile` verifies `contracts_vendor/telemetry` parity via
    `check_front_contracts_vendor.sh`.
  - Git: `git diff --check`
- **Protocol (`protocol/`)**: `buf lint` (`PACKAGE_DIRECTORY_MATCH`,
  `ENUM_ZERO_VALUE_SUFFIX`).
- **Size, coverage & Goldens**: New hand-written production files ≤ 500 lines
  with independent tests and ≥ 90% coverage. Golden screenshots use Linux-only
  baselines (`expectLinuxGolden`) enforced in Ubuntu CI. Never weaken/skip a
  failing assertion.

## 3. Open a PR

1. Run `git status --short`, `git diff --check`, and the [commit skill](../git-commit/SKILL.md)
   checks (format, analyze, complexity, ≥90% coverage, affected unit/contract
   tests). Stage explicit paths only.
2. Run host-native desktop build when touched:
   - `apps/ssh_mobile_full/macos/` → local `CARGO_PROFILE_RELEASE_STRIP=none flutter build macos ...`
   - `apps/ssh_mobile_full/windows/` or MSI script → native Windows `pwsh .\scripts\powershell\ci\full_test.ps1 -PlatformOnly -NoBootstrap`
   - `native/network_core/` → Rust format/clippy/tests + affected desktop build (or label PR `ci:platform-build`).
   - Do **not** run WSL `full_test.sh` unless explicitly asked (when asked, wait
     for exit 0 with zero GAP/timeout/failure before pushing).
3. Push and open a Draft PR:
   ```text
   git push -u origin <branch>
   gh pr create --draft --base main --head <branch> --title "..." --body-file <tmp>
   ```
4. Immediately watch the exact commit SHA in the background:
   ```text
   gh run list --commit <sha> --json databaseId,workflowName,status,conclusion,url
   gh run watch <run-id> --exit-status
   ```
   Restart on transient network/TLS timeouts. For an already-failed job while
   the run is in progress, inspect `gh run view <run-id> --json jobs` and
   `gh api --allow-escape-sequences repos/<owner>/<repo>/actions/jobs/<job-id>/logs`.
5. **Auto-fix loop**: fix root cause, re-run focused check + coverage, commit,
   push, cancel old watcher, and watch the new SHA until all required checks
   pass. A timeout, gap, or skipped required job is never PASS.
6. **Never** auto-approve or auto-merge; report local results before watcher
   results.
