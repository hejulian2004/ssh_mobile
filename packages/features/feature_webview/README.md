> Last updated: 2026-12-23

<p align="center">
  <strong>English</strong> | <a href="./README.zh-CN.md">简体中文</a>
</p>

# feature_webview

Client WebView Feature handling chat-bound WebView sessions, navigation, public web search, visible plain-text extraction, and sensitive-page blocking.

## Boundaries

- `ClientWebViewService` is owned by `AppRuntime`, tracking `WebViewController`, loading state, and AI browsing mutex tokens per chat ID; disposing the service cleans up all sessions.
- Reads language via `WebViewSettingsPort` (not `AppSettings`) and logs via injected `AppLogger` (no static `Service.instance`).
- Directly depends on `webview_flutter`; App Shell imports pages and services only from `package:feature_webview/feature_webview.dart`.
- AI never depends on this Feature's implementation — App Shell adapts it through `AiWebViewPort`.
- URLs allow only HTTP/HTTPS, blocking localhost, private CIDRs, metadata endpoints, sensitive form pages, and unsafe schemes across both UI navigation and AI tool calls.
- The WebView never connects directly to remote hosts. App Shell's controlled loader re-resolves DNS on every initial request and redirect, rejects any non-globally-routable IP, and pins sockets to the verified address; the Feature renders only escaped plain text and safe links as local HTML without remote subresources. Generated documents use a one-time session-and-generation navigation lease while rejecting other `about:`/`data:` navigations.

## Public Entry Points

Import only from `package:feature_webview/feature_webview.dart`, never `lib/src/`. Key exports: `ClientWebViewService`, `ClientWebViewAdapter`, `ClientWebViewSafeNetworkLoader`, `ClientWebViewSafeDocumentRenderer`, `ClientWebViewScreen`, `ClientWebViewViewModel`, and `WebViewSettingsPort`.

## Validation

```text
dart format --output=none --set-exit-if-changed lib test
dart analyze lib test
flutter test --no-pub
```

## Package contract

- Responsibility: chat-bound WebView, navigation, visible text extraction, search parsing, and WebView security policy.
- Non-goals: AI orchestration, remote SSH, other Feature implementations, or persisting sensitive page bodies.
- Public API: `package:feature_webview/feature_webview.dart`, including service, screen, ViewModel, adapter, and settings port.
- Dependencies: `app_core`, `app_ui`, Provider, and `webview_flutter`.
- Database: owns no database; sessions and controllers stay in `AppRuntime` memory.
- Lifecycle and resource owner: `AppRuntime` owns `ClientWebViewService`, controller sessions, and mutex tokens; Route Scope owns ViewModel listeners.
- Test commands: `dart format --output=none --set-exit-if-changed lib test`, `flutter analyze --no-pub`, `flutter test --no-pub`.
