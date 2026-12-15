最新更新时间：2026-12-15

# Device collaboration

The Feature owns collaboration controls, the display layout model, the shortcut
mode, and the route's presentation. Its only workspace dependency is `app_ui`.
It consumes the App's public port. Keep LAN trust,
authorization persistence, native input, and network lifetime in their owners.
Ordinary input and peer keys never cross this Feature. Closing its route
releases the view only. Run `flutter analyze --no-pub` and
`flutter test --no-pub` from this package when changing behavior.
