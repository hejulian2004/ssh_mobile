---
name: ssh-mobile-maintenance
description: Maintain and debug SSH Mobile (Flutter/Dart, Rust SDK, Relay/Admin, React, tests, docs, and Agent guidance).
---

> Last updated: 2026-12-20

# SSH Mobile Maintenance

## Entry and ownership

For every non-trivial task: inspect `git status`, preserve unrelated work, read
the [Memory Map](references/memory-map.md), locate real owning paths, then read
each nearer `AGENTS.md` and Workspace Member `README.md`. Load only the Domain,
Feature, ADR, and Architecture documents selected by the map. Code/tests are
current-behavior truth; Accepted ADRs are decision truth; package contracts are
local edit/ownership truth. Governance is in
[`docs/agent/skill-memory-maintenance.md`](../../../docs/agent/skill-memory-maintenance.md).

The repository is in active development: migrate callers when changing a
contract, preserve compatibility bridges until their inventory permits removal,
and do not invent a protocol/version rule absent an owning ADR or contract.

## Scope and safety

For local runtime log collection/query and reproduction, use
[`ssh-mobile-logs`](../ssh-mobile-logs/SKILL.md). Its tooling reuses the public
logging/redaction boundary; it does not authorize unrelated code changes.

- Classify the request (explain/review, diagnose, implement, monitor). A review
  or diagnosis does not receive an unsolicited implementation.
- Identify every touched Domain/owner and public caller before editing. An
  unchanged API call does not load or modify the provider Domain; changes to its
  shape, semantics, errors, state, lifecycle, or ownership do.
- Keep the smallest correction inside existing owners. Do not add an abstraction,
  database, protocol path, singleton, dependency, or compatibility layer
  without evidence the current boundary cannot own it.
- App/Module/Route resources have explicit owners and release paths. Features
  use injected Ports/Capabilities and release only their leases/subscriptions;
  they never close App-owned sessions, databases, native handles, or runtimes.
- Feature packages use public package entry points, never another package's
  `/src/` or copied implementations. `ssh_core` is Client infrastructure; the
  network facade/FFI/Rust/wire path is SDK. Terminal-only remains a restricted
  composition slice with no AI/RAG/MCP/WebView/LAN/SFTP business implementation.
- Structured data stays in its owning Feature/Core database, App diagnostics
  stay separate, and production database-open failures never fall back silently
  to memory. Secrets and user-private data stay in secure storage and never in
  source, logs, tests, fixtures, screenshots, traces, exports, Skill, or Memory.
- Remote writes/uploads/renames/deletes/downloads and sensitive reads require
  existing approval bound to immutable target/action snapshots; stale snapshots,
  hidden tools, MCP review failures, destructive commands, secret paths, and
  unsafe WebView targets fail closed. Keep redaction, host-key, bounded SFTP,
  receive-sandbox, transport-auth, Delivery, Session-routing, and E2EE rules.

## Test-first and editing

Observable or automatable behavior uses Red → Green → Refactor at the lowest
reasonable layer. Bugs start with a failing regression, new behavior with an
observable failure, and risky uncovered code with a characterization test; do
not weaken/skip failures or add test-only production hooks. Pure documentation,
formatting, generated output, behavior-free configuration, and visual-only
changes are the documented exceptions. Detailed TDD and owner focus are in
[Maintenance Workflow](references/workflow.md); command selection is in
[Validation](references/validation.md).

Use `rg`/`rg --files`; inspect implementations, callers, and focused tests before
ownership/API edits. Edit generator inputs, not only generated output, and review
regenerated diffs. Keep diagnostics behind the injected logger and user text in
the localization contract. Hand-written production files over 500 lines need a
responsibility-based split, never numbered chunks or gratuitous over-splitting.
Tests/fixtures use `test/` or `tests/` (Go `_test.go`, Rust `#[cfg(test)]` or
`src/tests`, TypeScript `.test`/`.spec` are native exceptions). Use deterministic
fixtures without real credentials, networks, or user machines; preserve
cancellation, timeout, ordering, backpressure, bounded allocation, and
fail-closed paths.

### Required code comments

- Start every new hand-written code file, including tests and scripts, with a
  short comment explaining its responsibility. Preserve required headers,
  shebangs, and directives.
- Document every new function and method, including private and local helpers,
  using the language's documentation conventions. Explain its purpose and any
  non-obvious inputs, return values, side effects, failure modes, or invariants.
  For inline callbacks, place the comment at the callback or its call site.
- Explain why tricky branches or ordering constraints matter. Avoid restating
  syntax. Review the diff for missing or stale comments before finishing.

Run `dart run tool/check_dart_changes.dart HEAD` for working-tree Dart edits.
Pass the PR base SHA instead of HEAD for committed changes. The PR check covers
file headers, named function comments and production parameter counts. Supply
a fresh dart_code_metrics JSON report as the second argument to check measured
complexity and nesting. Review inline callbacks and comment quality manually.

## Documentation and validation

Update only the canonical owner: Skill/routing for Agent rules, `memory_docs/`
for costly current facts, package `README.md`/`AGENTS.md` for local contracts,
ADR for rationale, Architecture for complete design, and Git for history. Do
not append timelines, temporary failures, test results, machine paths, or full
ADR/Architecture copies to Memory. Every maintained Markdown change updates its
leading date marker. `.agents/skills/` is the only Skill source; do not create a
Claude mirror.

Keep the root `README.md` and `README.zh-CN.md` concise and aligned. Cover the
project, its main features, how to run it locally, and links to detailed docs.
Exclude Codex sharing and setup instructions, agent collaboration notes, and
chronological change logs or lists of individual fixes. Keep release history in
Git or release notes.

Run checks selected for the touched owner/risk, never claim an unrun check, and
always run `git diff --check` plus final status/diff review. Before every commit,
follow the [commit Skill](../git-commit/SKILL.md) to verify overall and per-file
test coverage against the changes being committed. Keep paired Bash/
PowerShell scripts behaviorally aligned and use the actual host toolchain. When
developing on macOS and a Windows build or Mac↔Windows joint debugging/testing
is needed, connect to the Windows machine via `ssh vcc-h` (repository checkout
at `D:\coding\ssh_mobile`), sync code through Git, and run the native Windows
toolchain remotely.

## PR/CI handoff

Open-PR local CI and the GitHub Actions watcher live only in the
[CI skill](../ssh-mobile-ci/SKILL.md). Do not copy that sequence into this
skill. Commit only when the user or that handoff requires it. Stage explicit
paths and leave unrelated work uncommitted.
