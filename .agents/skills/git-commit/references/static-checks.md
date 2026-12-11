> Last updated: 2026-12-11

# Static checks

Commit-time invocation and pass signal for the checks already in this
repository. Run only the section that covers the files being committed. Do not
run the full local CI suite unless the user asks. The complexity limits and the
fix rules stay in [SKILL.md](../SKILL.md). Wider gate selection stays in
[Validation](../../ssh-mobile-maintenance/references/validation.md).

These are command-line checks. Do not install Semgrep, CodeQL, or custom_lint
for this gate. The `dart_code_metrics` IDE plugin is not this gate.

## Dart format and analyzer

Run from the owning package directory. A repo-root `dart analyze` scans the
wrong tree.

```bash
dart format --output=none --set-exit-if-changed <changed dirs>
dart analyze
# Flutter package:
flutter analyze
```

Format passes when it exits 0 with no changed files. Analyze passes when it
exits 0 and reports no issues. Infos count.

## Dart fix dry run

Before staging a commit that includes Dart code, run the following from each
owning package directory.

```bash
dart fix --dry-run
```

Require the command to exit successfully. Review suggested fixes that affect
the files being committed and report any that remain. Apply changes only
within the requested scope.

## Complexity

Applies to every production symbol this change adds or edits. Run the CLI from
`third_party/xterm/example`, where `dart_code_metrics` resolves. Do not pass
the word `analyze`. Directory arguments are repo-root-relative. On PowerShell,
pass the same arguments as one command.

```bash
cd third_party/xterm/example
dart run dart_code_metrics:metrics --disable-sunset-warning \
  --reporter=console --json-path=<temp-json> \
  --root-folder=<repo> \
  --cyclomatic-complexity=20 --maximum-nesting-level=5 \
  --number-of-parameters=4 \
  --source-lines-of-code=100000 --lines-of-code=100000 \
  --halstead-volume=10000000 --number-of-methods=100000 \
  --no-fatal-warnings \
  --exclude="{/**.g.dart,/**.freezed.dart,**/test/**}" \
  <repo-root-relative lib dirs>
```

Keep the three threshold flags equal to the limits in SKILL.md. The high
source-lines, lines-of-code, Halstead, and method-count flags are not the gate.
Write the JSON outside the repository and do not commit it.

Pass by comparing each edited symbol's cyclomatic complexity, nesting, and
parameter count with those limits. Equal is allowed. Over is not. A reported
level of `none` is not a pass. The process exiting 0 is not a pass. A
constructor whose parameter count is empty still counts. Skip this command when
the change edits no Dart production symbol.

## Repository Dart checkers

Run from the repository root. These tools use the current directory. The two
telemetry checkers stop at the first `pubspec.yaml`, so a package directory is
the wrong root. Each checker below exits 1 on a violation. Pass is exit 0 plus
its success line.

```bash
dart run tool/architecture_check.dart
dart run tool/check_module_dependencies.dart
dart run tool/check_resource_owners.dart
dart run tool/check_file_sizes.dart
dart run tool/compatibility_check.dart
dart run tool/duplicate_implementation_check.dart
dart run tool/check_agent_docs.dart
dart run tool/check_telemetry_contract_generated.dart
dart run tool/check_telemetry_producers.dart
dart run tool/check_ui_consistency.dart
```

Success lines, in the same order: `Architecture check passed.`,
`Module dependency audit passed.`, `Resource owner audit passed.`, the file
size report below, `Compatibility import audit passed.`,
`Duplicate implementation audit passed.`, `Agent documentation audit passed.`,
`Generated telemetry contract artifacts are up to date.`, and
`Telemetry producer source-ban check passed.`

`check_file_sizes.dart` scans `apps/`, `packages/`, `tool/`, and `test/`. It
exits 1 for a production file over 500 lines without a valid unexpired
exemption, a numbered split, a Dart test outside `test/` or `tests/`, or an
expired or invalid exemption. The report also lists files over 300 and over
400. Those two buckets do not by themselves fail the process. `third_party/` is
outside this scan.

`check_ui_consistency.dart` accepts `--report-only`, then still exits 0 when
violations exist. Exit 0 is not a pass. Read the printed report. Pass is
`Total violations: 0`. The default rules are `disallowed-alert-dialog`,
`disallowed-show-dialog`, `disallowed-circular-progress`,
`disallowed-magic-spacing`, and `disallowed-raw-font-size`. This checker is not
part of the architecture CI job.

Use the checker that matches the diff: package boundaries and `/src/` imports
use architecture, module dependencies, and compatibility; resource ownership
uses the resource-owner checker; copied logic uses the duplicate checker; a new
or longer production file uses the file-size checker; Agent knowledge uses the
agent-doc checker; telemetry contracts or producers use the two telemetry
checkers; Flutter widget code uses the UI checker and its report.

## Rust

Run from `native/network_core`. This is the `native-network-quality` job.

```bash
cargo fmt --all -- --check
cargo clippy --workspace --all-targets --locked -- -D warnings
```

Both pass on exit 0. Clippy treats warnings as errors.

When Rust dependencies change, install the pinned scanner and run it from the
same directory. The scan command is `cargo audit`, without `--locked`. CI
installs it with `cargo install cargo-audit --locked --version 0.22.2` and
requires that version. Do not substitute another version. Pass is exit 0.

## Relay

Run from `relay`. This is the `relay-quality` job.

```bash
go fmt ./...
git diff --exit-code -- .
go vet ./...
go run golang.org/x/vuln/cmd/govulncheck@v1.6.0 ./...
```

Format passes when `git diff --exit-code` exits 0. Vet and govulncheck pass on
exit 0. Keep the govulncheck module at `v1.6.0`. The same job runs
`go test -race ./...`; that is the race test, not a linter.

## Front

Run from `front`. Install with `npm ci` before the checks when `node_modules`
is missing. This is the `front-quality` job.

```bash
npm audit --audit-level=high
npm run typecheck
npm run typecheck:tests
npm run lint
```

Each passes on exit 0. `npm audit` fails on high or critical advisories.
`typecheck` is `tsc -b --pretty false`. `typecheck:tests` is
`tsc -p tsconfig.tests.json --pretty false`. `lint` is `eslint .`.
