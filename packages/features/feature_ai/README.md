> Last updated: 2026-12-23

<p align="center">
  <strong>English</strong> | <a href="./README.zh-CN.md">简体中文</a>
</p>

# feature_ai

## Chat Dependencies and Screen Parameters

`AiChatRuntimeFactory` and `AiChatViewModel` share `workspace` (storage, playbooks, retrieval, and settings) and `host` (SSH, SFTP, and monitoring). The factory accepts optional adapters via `client` and `services`; the ViewModel accepts overrides via `overrides`. Injectors retain ownership of dependency lifecycles.

`LlmChatScreen.presentation` passes active page state, settings requests, initial text, and history-panel callbacks. `LlmSettingsScreen.history` passes model and connection history.

## Chat Presentation

Standard mode shows replies, target server, task plans, and essential approval/blocking prompts; completed plans collapse by default. Observing `AiSettingsPort.developerMode` reveals context usage, run summaries, tool traces, and token counts without altering session data or approval rules.

Quick tasks hide while a draft exists. Long-press or hover local user messages to edit; reply overflow menus offer regenerate and branch. The message list marks the latest context-switch boundary. Cloud sessions and messages prior to the local boundary disallow edit/resend or regenerate. Branches inherit execution target and context boundary while still requiring fresh cloud consent. Typing `/plan` in cloud mode preserves the draft and prompts switching back to local.

Hosts can increment `LlmChatScreen.settingsRequest` to open model settings once the AI tab is active and the initial session has loaded; each request fires once, and leaving the page cancels pending requests. Cloud settings collapse by default when no gateway is configured.

## Cloud Execution

The App injects a configurable gateway via `AiChatRuntimeFactory.cloudGateway`. Model Settings saves or clears the HTTPS origin independently. The chat screen listens for gateway changes and borrows only the current run stream. Authorization binds to the session instance; changing gateways requires re-confirmation. Switching environments persists `cloudExecution` and `contextStart` in `ai.db` (upgrading schema v1 → v2 keeps existing sessions local). Cloud requests send only the current prompt and post-boundary cloud text pairs, excluding local retrieval, attachments, summaries, and tool records. Re-login requires re-confirming sharing scope.

A single target bound to a host fingerprint can explicitly enable `run_command`, `sftp_read_text`, and `sftp_write_text`. Targets come from local snapshots, and tool calls require client approval. Reopening a session restores pending tasks from the first frame; callbacks missing original authorization fail.

AI chat, Agent, Skills, LLM provider/runtime, and tool-orchestration Feature. Exclusively owns `ai.db` and receives remote command, file transfer, monitoring, Playbook, RAG, MCP, and other Core capabilities from App Shell without depending directly on other Feature implementations.

## Boundaries

- `AiModule` owns `ai.db`, repositories, protection ports, and logging ports; `ai.db`, provider/runtime, and tool registry open lazily upon entering the AI route or issuing an explicit AI request.
- `chat/`, `agent/`, `skills/`, `llm/`, `tools/`, and `data/` split by business subdomain rather than regrowing a monolithic `ai_service.dart`.
- Tool-round controllers hold only sequencing and execution/approval state; visibility/plan gates, budget audits, and unified folding of provider messages, system hints, ledger, and trace live in independent collaborators shared across parallel and sequential paths.
- Chats, agent metrics, traces, and sensitive message fields write through `DriftAiRepository` to `ai.db`, encrypted via App Shell's `AiTextProtectionPort`; DB failures never silently fall back to memory.
- Chat titles use only localized "New chat" plus local time, never copied from the first user prompt. Route teardown calls `AiChatViewModel.close()`, rejecting pending approvals, cancelling LLM network requests, and awaiting generation futures before silencing further UI/DB writes.
- Consumes only `app_core` capability contracts and explicit ports; RAG, Playbook, and MCP remain owned by their respective Feature Modules.
- App Shell imports only `package:feature_ai/feature_ai.dart` or public category barrels, never `src/`.
- Public entry exports pure Skills route metadata; AI screen state remains Route-scoped.

## Validation

```text
dart format --output=none --set-exit-if-changed lib test
dart analyze
flutter test
```

## Package contract

- Responsibility: AI chat, Agent, Skills, LLM provider/runtime, tool orchestration, and `ai.db`.
- Non-goals: concrete App implementations of SSH, SFTP, RAG, MCP, WebView, logging, or settings.
- Public API: `package:feature_ai/feature_ai.dart` and categorized public barrels; never import `src/`.
- Dependencies: `ai_agent_core`, `app_core`, `app_ui`, `connection_core`, `feature_playbook`, `ssh_core`, Flutter/Provider, Drift, and direct AI plugins.
- Database: `AiModule` owns `ai.db`; sensitive bodies/traces/metrics are encrypted before persistence.
- History panels read summaries via `AiStoragePort` and load bodies by ID; body search batches and decrypts body/context columns, retaining only matching IDs afterward.
- Multi-agent runs enter `MultiAgentCoordinatorAdapter.run` via `MultiAgentRunRequest`, separating strategy, model callbacks, and locale/prompt/cancellation context (empty prompt fields preserve built-in role prompts).
- Partial AI connection settings updates use `AiConnectionSettingsUpdate` (omitted sections unchanged, `null` preserves, empty strings clear assistant/review models). Credentials replace only via `AiCredentialUpdate` with explicit `clearApiKey` / `clearQuarkApiKey`.
- Lifecycle and resource owner: Module owns DB/repository and guards against late revival; Route Scope owns AI ViewModels, generation cancel/drain barriers, streams, timers, and controllers; `AppRuntime` owns injected App ports.
- Test commands: `dart format --output=none --set-exit-if-changed lib test`, `flutter analyze --no-pub`, `flutter test --no-pub`.
