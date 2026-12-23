> Last updated: 2026-12-23

<p align="center">
  <strong>English</strong> | <a href="./README.zh-CN.md">简体中文</a>
</p>

# Device collaboration

The desktop settings route names the controller and the controlled computer, and configures the display, dragged edge position, and shortcut mode. The public entry is `package:feature_device_collaboration/feature_device_collaboration.dart`.

The Feature depends on Flutter, `app_ui`, `material_ui`, and an App-injected port. It has no database or native handle. The Full App persists the local user's authorization and owns active collaboration independently of this route. For authorized peers the route exposes an explicit Bluetooth pairing action when the App enables it. The App port owns system interaction and rechecks trust before connecting. The route receives only the outcome, never device addresses or pairing codes.

Run `flutter analyze --no-pub` and `flutter test --no-pub` from this package.
