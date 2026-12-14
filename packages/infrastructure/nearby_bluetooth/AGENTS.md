> Last updated: 2026-12-14

# nearby_bluetooth

Keep the plugin independent of Feature, App and network runtime implementations.
Do not auto-start, persist identifiers, log payloads, grant trust or accept files.
The central and peripheral roles must work independently. Release exact radio
handles on stop and engine detach. Test the Dart channel and platform callbacks,
including cancellation and stale generations. See README.md for checks.
