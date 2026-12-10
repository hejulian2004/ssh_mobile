> Last updated: 2026-12-03

# Performance Acceptance Scenarios

Use these scenarios before and after changes that touch rendering, storage,
SSH/SFTP, AI streaming, or monitoring. Record device/emulator, build mode,
commit, and observed regressions.

## Loading and Streaming Frame Time

- Use the Full App in Android `profile` mode. Use the same device, refresh
  rate, data, and build mode before and after the change. Record at least
  five repetitions of each scenario.
- Exercise RAG PDF import and retrieval, AI history open and body search, SFTP
  cache hit and miss on a large preview, backup import and export, long AI
  streaming replies, and terminal history with live output. Use synthetic
  fixtures and local test targets.
- Record time to the first visible loading frame, UI build and raster P95,
  the longest run of consecutive frames over budget, end-to-end duration, and
  peak memory. Check that UI build P95 fits the display interval and that
  there are fewer than three consecutive over-budget UI build frames.
- Record the longest interval without a UI frame during loading. A stalled
  operation can report few frames and a deceptively low P95. For SFTP cache
  profiling, run the same loading animation without I/O or encryption once
  per comparison set to measure the rendering cost on that device.
- For cold start, capture fresh data, populated data, and an upgrade that
  requires migration as separate scenarios. Use the same data state for
  each before-and-after comparison.

## Terminal Large Output

- Run a command that prints at least 100k lines or several megabytes of text.
- Verify the terminal remains responsive while output is arriving.
- Verify scrolling history, font-size changes, selection/copy, and shortcut bar
  actions still work.
- Watch for frame jank, memory growth, and delayed encrypted history writes.
- Delay history loading while more than 200,000 characters arrive. Verify the
  newest tail remains visible, the prefix is evicted, and memory stays bounded.
- Migrate a large legacy plaintext history. Verify encryption is chunked, the
  original survives an injected failure, and only a complete replacement is
  published.

## AI Long Streaming Reply

- Ask for a long Markdown response with code blocks and tables.
- Verify partial text updates are batched, the current assistant bubble shows a
  running indicator before first token, and stop/cancel saves partial output.
- Verify context-token display does not update on every streamed chunk.

## SFTP Large Directory

- Open a directory with hundreds or thousands of entries.
- Verify connect, refresh, upload, download, delete confirmation, preview, and
  edit actions do not rebuild the whole page unnecessarily.
- Confirm large downloads respect the normal download cap while preview/edit
  limits remain protective.

## Multi-Server Monitor

- Start performance sampling for several servers.
- Verify sampling starts only after the user taps Start, selected servers stay
  frozen for the run, and failures back off without noisy banners.
- Stop and immediately restart against an edited target while an old probe is
  pending. Verify late success/error/retry from the old epoch is discarded and
  every command in the new run uses its captured target binding.
- Check charts, disk sections, ports, and applications tabs for rebuild jank and
  refresh-button disabled states.

## Cold Start (Android)

- Build the Full App in `profile` mode and run
  `scripts/powershell/perf/android_cold_start_benchmark.ps1` (native Windows
  PowerShell 7) or its Linux/WSL counterpart
  `scripts/bash/perf/android_cold_start_benchmark.sh` — same options, same
  JSON/CSV output and exit semantics, kept in sync per the paired-script rule —
  with one online device/emulator, for the requested iteration count.
- Record `am_total_ms` (launch command to displayed), `displayed_ms`, and the
  Dart-side `startup_timings` phases (`run_app_start`, `core_ready`,
  `runtime_ready`, `home_ready`); the script persists JSON/CSV with device,
  build mode, commit, and medians.
- Compare only under identical device, build mode, iteration count, and app
  data state (whether the power guide has been seen). The metric is a process
  cold start after `force-stop`, not a post-reboot first launch.
- A regression is any sustained growth of the medians beyond normal run-to-run
  noise; record the device, build mode, commit, and observed deltas.
- Baseline Profile: regenerate with
  `scripts/powershell/perf/generate_baseline_profile.ps1` or
  `scripts/bash/perf/generate_baseline_profile.sh` (device-side ART
  rules via `pm dump-profiles`, no root, API 33+); AGP packaging input lives
  under the app module `src/main/generate/baselineProfiles/`. Known gap
  (2026-11-27): the AGP toolchain emits binary profiles with magic version
  1.0.0, which API 37 rejects at install ("no valid profile"), so no baseline
  gain may be claimed until the emitter produces a platform-accepted version.
  A dynamic-profile ceiling probe (`cmd package compile -m speed-profile -f
  <pkg>`, then re-measure with `-SkipInstall` because reinstall resets dexopt)
  showed no measurable Java-side win on the x86_64 emulator; the startup floor
  is engine-fixed-cost bound. Release measurement must go through
  `flutter build` — a bare `:app:assembleRelease` compiles Dart in a mismatched
  mode and invalidates timings (and today also crashes at provider install via
  the known R8 `androidx.startup` keep-rule gap).

## Suggested Metrics

- Flutter DevTools frame chart: no sustained frame build/raster spikes during
  steady-state streaming or sampling.
- Memory: no unbounded growth after five minutes of terminal output or monitor
  sampling.
- Logs: no high-frequency debug lines bypass `AppLogService`.
- Background: SSH/tmux sessions survive app backgrounding according to platform
  policy and configured keep-alive settings.
