// Entry point for Flow Link, delegating startup to InputAppBootstrap.

import 'app/input_app_bootstrap.dart';

// coverage:ignore-start
/// Process entry point for the Flow Link desktop application.
Future<void> main() => InputAppBootstrap.run();
// coverage:ignore-end
