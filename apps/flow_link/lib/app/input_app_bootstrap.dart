// Process bootstrap binding Flutter and launching the Flow Link desktop shell.

import 'package:flutter/widgets.dart';

import 'input_app.dart';
import 'input_app_runtime.dart';
import 'macos_single_keychain_vault.dart';

/// Launches Flow Link with a production [InputAppRuntime].
// coverage:ignore-start
abstract final class InputAppBootstrap {
  /// Initializes Flutter bindings, opens the runtime, and mounts the app.
  static Future<void> run() async {
    WidgetsFlutterBinding.ensureInitialized();
    MacosSingleKeychainVaultPlatform.installIfNeeded();
    final runtime = await InputAppRuntime.create();
    runApp(InputSharingApp(runtime: runtime));
  }
}
// coverage:ignore-end
