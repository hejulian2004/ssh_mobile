---
name: ssh-mobile-ci
description: Pre-push CI checklist, architecture/format/coverage gates, and GitHub Actions PR watcher troubleshooting workflow for SSH Mobile (ci-skill).
---

> Last updated: 2026-12-03

# SSH Mobile CI & PR Gatekeeper

Follow the repository bootstrap (`AGENTS.md`) and canonical maintenance Skill
(`.agents/skills/ssh-mobile-maintenance/SKILL.md`) first. This skill captures
SSH Mobile's concrete CI invariants, common failure traps, and the GitHub
Actions PR watcher loop.

## 1. Local CI vs. GitHub Actions policy

- **Do NOT run aggregate local CI by default** (`scripts/bash/ci/full_test.sh`
  or `scripts/powershell/ci/full_test.ps1`); run it only when the user
  explicitly requests local CI.
- For normal changes and PR handoffs, run focused owner checks (format, static
  analysis, unit tests, architecture checks) and let GitHub Actions parallel
  jobs serve as the full CI baseline.
- Keep paired Bash (`scripts/bash/**`) and PowerShell (`scripts/powershell/**`)
  scripts aligned in parameters, env, steps, timeouts, cleanup, and exit codes.
- Never cross-call Windows/WSL toolchains or share caches/build outputs across
  the two checkouts.

## 2. High-frequency CI traps (check BEFORE pushing)

### A. Workspace Member & architecture gates (`architecture-check`)

1. **Adding/removing a Dart/Flutter Workspace Member** in root `pubspec.yaml`:
   - Update the member count assertion in `test/tool/ci_workflow_test.dart`
     (`workspaceMembers.length == <N>`).
   - Provide both `README.md` and `AGENTS.md` inside the new package.
   - Run `dart run test/tool/ci_workflow_test.dart`.
2. **Adding a direct workspace dependency from a Feature package**:
   - Register the allowed forward dependency in
     `tool/check_module_dependencies.dart` (`businessDomainForwardDependencies`).
   - Run `dart run tool/check_module_dependencies.dart`.
3. **Editing Agent docs, Skills, Memory, or README/AGENTS contracts**:
   - Every maintained Markdown file must start with `> Last updated: YYYY-MM-DD`
     (English) or `最新更新时间：YYYY-MM-DD` (Chinese), updated with content.
   - Canonical Skills live **only** in `.agents/skills/`; never create a Claude
     mirror.
   - Run `dart run tool/check_agent_docs.dart`.

### B. Formatting gates (strictly zero-diff)

- **Dart/Flutter**: `dart format --output=none --set-exit-if-changed lib test`
  (include `bin` for Dart CLI packages).
- **Go (`relay/`)**: `gofmt -l .` MUST return empty (`relay-quality (0)` fails
  on any alignment diff). Run `gofmt -w .` before committing.
- **Rust (`native/network_core/`)**: `cargo fmt --check`.
- **Front (`front/`)**: `npm run typecheck`, `npm run lint`, `npm run test:run`.
- **Git hygiene**: `git diff --check` must pass with zero trailing whitespace or
  conflict markers.

### C. Protocol & Buf contract (`protocol-v2-contract`)

- Proto module root is `protocol/proto/`; package `foo.v1` must live in
  `protocol/proto/foo/v1/*.proto` (`PACKAGE_DIRECTORY_MATCH`).
- Enum zero values must end with `_UNSPECIFIED` (`ENUM_ZERO_VALUE_SUFFIX`).
- Validate with `buf lint` inside `protocol/` (in restricted Windows sandboxes,
  set `BUF_CACHE_DIR=$env:TEMP\buf_cache`).

### D. Coverage & file-size gates

- New hand-written production files must stay **≤ 500 lines** (split by
  responsibility, never numbered chunks).
- New hand-written production files require independent unit tests and **≥ 90%
  coverage** across all four domains (Client, SDK, Backend Go, Front).
- Check Go package coverage explicitly with `go test ./internal/<pkg>/... -cover`.
- Never weaken, skip, or mute a failing assertion to turn CI green.

## 3. PR push & background watcher loop

1. **Inspect & stage explicitly**: run `git status --short` and `git diff --check`.
   Stage exact paths only—never include unrelated worktree changes, temporary
   coverage files (`*.cov`), local build outputs, or secrets.
2. **Push & open Draft PR**:
   ```text
   git push -u origin <branch>
   gh pr create --draft --base main --head <branch> --title "..." --body-file <tmp>
   ```
3. **Bind a background watcher to the exact commit SHA immediately**:
   ```text
   gh run list --commit <sha> --json databaseId,workflowName,status,conclusion,url
   gh run watch <run-id> --exit-status
   ```
   - If `gh run watch` exits due to a transient network/TLS timeout, restart it
     for the same `<run-id>`.
4. **Fast failure diagnosis while a run is still in progress**:
   - `gh run view <run-id> --log-failed` waits until the entire workflow finishes.
   - To inspect an already-failed job immediately without waiting, fetch its
     `databaseId` via `gh run view <run-id> --json jobs` and read its log with:
     ```text
     gh api --allow-escape-sequences repos/<owner>/<repo>/actions/jobs/<job-id>/logs
     ```
5. **Auto-fix loop**:
   - Diagnose the first actionable root cause, apply the smallest in-scope fix,
     re-run the relevant focused check locally, commit, push, cancel the old
     watcher, and bind a fresh watcher to the new SHA.
   - Repeat until all required jobs pass or a concrete blocker requires user
     input. A timeout, gap, or skipped job is never PASS.
6. **Approval & merge boundary**:
   - **Never** approve or merge a PR automatically; only the user decides when
     to merge.
