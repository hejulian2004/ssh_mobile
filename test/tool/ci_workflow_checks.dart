// CI workflow contract checks shared by test/tool/ci_workflow_test.dart.

part of 'ci_workflow_test.dart';

void _testWidgetPresentationGates(Directory root, String workflow) {
  final androidUnit = _jobSection(workflow, 'android-unit-tests');
  _expect(
    androidUnit.contains(':app:assembleDebugAndroidTest'),
    'Android CI must compile the independent Widget instrumentation APK',
  );
  final gradle = File(
    '${root.path}/apps/ssh_mobile_full/android/app/build.gradle.kts',
  ).readAsStringSync();
  _expect(
    gradle.contains('com.example.ssh_mobile.test.WidgetInstrumentation') &&
        gradle.contains('../../test/android/widget_fixture'),
    'Widget device instrumentation must stay under test/ and be a registered runner',
  );
  for (final extension in const ['sh', 'ps1']) {
    final shell = extension == 'sh' ? 'bash' : 'powershell';
    final app = File(
      '${root.path}/scripts/$shell/ci/full_test_app.$extension',
    ).readAsStringSync();
    _expect(
      app.contains(':app:assembleDebugAndroidTest'),
      '$shell must compile the same independent Android Widget tests',
    );
  }
}

void _testWidgetBridgeGates(Directory root, String workflow) {
  final core = _jobSection(workflow, 'workspace-core-quality');
  for (final step in ['Format core packages', 'Analyze core packages']) {
    _expect(
      _stepSection(core, step).contains('--scope=android_server_widgets'),
      'Widget plugin must be included in $step',
    );
  }
  final regularTests = _stepSection(core, 'Test core packages');
  final widgetTests = _stepSection(
    core,
    'Measure Android widget Dart coverage',
  );
  _expect(
    regularTests.contains('if: matrix.shard_index == 1') &&
        !regularTests.contains('--scope=android_server_widgets') &&
        widgetTests.contains('if: matrix.shard_index == 0') &&
        widgetTests.contains(
          'working-directory: packages/infrastructure/android_server_widgets',
        ) &&
        widgetTests.contains('flutter test --no-pub --coverage'),
    'Widget Dart tests must run once, in the independent coverage step',
  );
  final dartCoverage = _stepSection(
    core,
    'Enforce Android widget Dart per-file coverage',
  );
  _expect(
    dartCoverage.contains('packages/infrastructure/android_server_widgets') &&
        dartCoverage.contains(
          '../../../apps/ssh_mobile_full/tool/check_coverage.dart',
        ) &&
        dartCoverage.contains('--minimum=90') &&
        dartCoverage.contains('--source-root=lib') &&
        dartCoverage.contains('--all-sources') &&
        dartCoverage.contains('--include=lib/src/'),
    'Widget Dart implementation must retain its 90% per-file gate',
  );
  _expect(
    _jobSection(
      workflow,
      'android-unit-tests',
    ).contains(':android_server_widgets:verifyWidgetCoverage'),
    'Android must run the widget JVM persistence and per-file coverage gate',
  );
  for (final extension in const ['sh', 'ps1']) {
    final shell = extension == 'sh' ? 'bash' : 'powershell';
    final jobs = File(
      '${root.path}/scripts/$shell/ci/full_test_jobs.$extension',
    ).readAsStringSync();
    final app = File(
      '${root.path}/scripts/$shell/ci/full_test_app.$extension',
    ).readAsStringSync();
    _expect(
      jobs.contains('android_server_widgets'),
      '$shell must test the widget Dart package',
    );
    _expect(
      jobs.contains('--coverage') &&
          jobs.contains('--all-sources') &&
          jobs.contains('--include=lib/src/') &&
          jobs.contains('--source-root=lib') &&
          jobs.contains('--minimum=90'),
      '$shell must retain independent widget Dart per-file coverage',
    );
    _expect(
      app.contains(':android_server_widgets:verifyWidgetCoverage'),
      '$shell must retain the focused widget JVM coverage gate',
    );
  }
}

void _testNativeBuildArtifacts(String workflow) {
  final producer = _jobSection(workflow, 'native-linux-build');
  _expect(
    producer.contains(
          'cargo build -p network-ffi --release --locked --target x86_64-unknown-linux-gnu',
        ) &&
        producer.contains(r'name: native-linux-${{ github.sha }}') &&
        producer.contains('include-hidden-files: true') &&
        producer.contains('native/network_core/target/release/') &&
        producer.contains(
          'native/network_core/target/x86_64-unknown-linux-gnu/release/',
        ) &&
        producer.contains('if-no-files-found: error'),
    'Native Linux producer must upload this commit\'s library, host dependencies and Cargo fingerprints',
  );
  for (final name in <String>[
    'sdk-dart-quality',
    'workspace-features-quality',
    'lan-network-v2-targeted',
    'client-backend-e2e',
    'app-unit-tests',
    'app-isolated-tests',
  ]) {
    final job = _jobSection(workflow, name);
    _expect(
      job.contains('native-linux-build') &&
          job.contains('uses: ./.github/actions/restore-native-linux'),
      '$name must depend on and restore the exact-commit native artifact before Flutter work',
    );
    _expect(
      job.indexOf('name: Restore native build artifacts') <
          job.indexOf('run: dart pub get'),
      '$name must restore native artifacts before invoking package hooks',
    );
  }
  final restore = File(
    '${_findRepositoryRoot().path}/.github/actions/restore-native-linux/action.yml',
  ).readAsStringSync();
  _expect(loadYaml(restore) is YamlMap, 'Native restore action 必须是合法 YAML');
  _expect(
    restore.contains(
          'actions/download-artifact@d3f86a106a0bac45b974a628896c90dbdf5c8093',
        ) &&
        restore.contains(r'name: native-linux-${{ github.sha }}') &&
        restore.contains('path: native/network_core/target') &&
        restore.contains('sha256sum -c') &&
        restore.contains('git diff --exit-code -- native/network_core') &&
        restore.contains(
          'git ls-files --others --exclude-standard -- native/network_core',
        ) &&
        restore.contains(r'"$GITHUB_SHA"') &&
        restore.contains(
          'cargo build -p network-ffi --release --locked --target x86_64-unknown-linux-gnu',
        ),
    'Restore must validate provenance/integrity and retain Cargo configuration checks',
  );
  // Artifact download drops the Unix exec bit, and Cargo copies the mode of its
  // linker output (`build_script_<name>-<hash>`) onto the `build-script-<name>`
  // path it execs, so a hyphen-only pattern leaves the exec target 0644.
  _expect(
    restore.contains(
          "find native/network_core/target -path '*/build/*' -exec chmod 0755 {} +",
        ) &&
        !restore.contains("-name 'build-script-*'"),
    'Restore must keep every Cargo build-script output executable',
  );
  _testActionsArePinned(
    restore,
    workflowName: 'restore-native-linux/action.yml',
  );
  final android = _jobSection(workflow, 'android-build');
  _expect(
    android.contains(
          'sudo rm -rf /usr/share/dotnet /usr/local/.ghcup /opt/ghc',
        ) &&
        !android.contains('rm -rf /usr/local/lib/android') &&
        android.indexOf('name: Prepare Android runner disk') <
            android.indexOf('subosito/flutter-action@'),
    'Android may reclaim unused hosted toolchains before downloads, while preserving its SDK',
  );
}

void _verifyScriptTrees(Directory root) {
  final bashRoot = Directory('${root.path}/scripts/bash');
  final powerShellRoot = Directory('${root.path}/scripts/powershell');
  final bashDirectories = bashRoot
      .listSync(recursive: true)
      .whereType<Directory>()
      .map((directory) => directory.path.substring(bashRoot.path.length + 1))
      .toSet();
  final powerShellDirectories = powerShellRoot
      .listSync(recursive: true)
      .whereType<Directory>()
      .map(
        (directory) => directory.path.substring(powerShellRoot.path.length + 1),
      )
      .toSet();
  _expect(
    bashDirectories.length == powerShellDirectories.length &&
        bashDirectories.containsAll(powerShellDirectories),
    'Bash 与 PowerShell 的功能子目录结构必须一致',
  );
  for (final shellScript
      in bashRoot
          .listSync(recursive: true)
          .whereType<File>()
          .where((file) => file.path.endsWith('.sh'))) {
    final relative = shellScript.path
        .substring(bashRoot.path.length + 1)
        .replaceAll('\\', '/');
    final pair =
        '${powerShellRoot.path}/${relative.replaceFirst(RegExp(r'\.sh$'), '.ps1')}';
    _expect(File(pair).existsSync(), 'Shell 脚本缺少 PowerShell 配对：$relative');
  }
  const powerShellOnly = <String>{
    'common/powershell_common.ps1',
    'platform/build_windows_msi.ps1',
    'platform/configure_windows_toolchain.ps1',
  };
  for (final script
      in powerShellRoot
          .listSync(recursive: true)
          .whereType<File>()
          .where((file) => file.path.endsWith('.ps1'))) {
    final relative = script.path
        .substring(powerShellRoot.path.length + 1)
        .replaceAll('\\', '/');
    if (powerShellOnly.contains(relative)) continue;
    final pair =
        '${bashRoot.path}/${relative.replaceFirst(RegExp(r'\.ps1$'), '.sh')}';
    _expect(File(pair).existsSync(), 'PowerShell 脚本缺少 Shell 配对：$relative');
  }
}

/// 查找仓库根目录，支持从测试文件目录或仓库根目录启动。
Directory _findRepositoryRoot() {
  var current = Directory.current;
  while (true) {
    if (File('${current.path}/pubspec.yaml').existsSync() &&
        File('${current.path}/.github/workflows/flutter.yml').existsSync()) {
      return current;
    }
    final parent = current.parent;
    if (parent.path == current.path) {
      throw StateError('无法找到 SSH Mobile Workspace 根目录');
    }
    current = parent;
  }
}

String _jobSection(String workflow, String jobName) {
  final startMatch = RegExp(
    '^  ${RegExp.escape(jobName)}:\\s*\\n',
    multiLine: true,
  ).firstMatch(workflow);
  if (startMatch == null) {
    throw StateError('CI 缺少 job：$jobName');
  }

  final endMatches = RegExp(
    r'^  [A-Za-z0-9_-]+:\s*$',
    multiLine: true,
  ).allMatches(workflow, startMatch.end);
  final endMatch = endMatches.isEmpty ? null : endMatches.first;
  return workflow.substring(
    startMatch.start,
    endMatch?.start ?? workflow.length,
  );
}

String _stepSection(String jobSection, String stepName) {
  final startMatch = RegExp(
    r'^\s*-\s+name:\s+' + RegExp.escape(stepName) + r'\s*$',
    multiLine: true,
  ).firstMatch(jobSection);
  if (startMatch == null) {
    throw StateError('Job 缺少 step：$stepName');
  }

  final nextStepMatches = RegExp(
    r'^\s*-\s+(?:name|uses):\s+',
    multiLine: true,
  ).allMatches(jobSection, startMatch.end);
  final nextStepMatch = nextStepMatches.isEmpty ? null : nextStepMatches.first;
  return jobSection.substring(
    startMatch.start,
    nextStepMatch?.start ?? jobSection.length,
  );
}

void _verifyProtocolV2Workflow(String workflow) {
  final protocolV2Contract = _jobSection(workflow, 'protocol-v2-contract');
  _expect(
    protocolV2Contract.contains(
      'subosito/flutter-action@1a449444c387b1966244ae4d4f8c696479add0b2',
    ),
    'protocol-v2-contract 必须安装 Flutter 后运行 Dart owner tests',
  );
  _expect(
    protocolV2Contract.contains('run: dart pub get'),
    'protocol-v2-contract 必须安装 workspace dependencies',
  );
  _expect(
    protocolV2Contract.contains(
          'working-directory: packages/infrastructure/ssh_mobile_network_native',
        ) &&
        protocolV2Contract.contains('run: flutter pub get'),
    'protocol-v2-contract 必须安装 native Dart package dependencies',
  );

  final paritySelfTest = _stepSection(
    protocolV2Contract,
    'Test Network V2 parity checker',
  );
  _expect(
    paritySelfTest.contains(
      'dart run scripts/bash/contracts/check_network_v2_contract.dart --test',
    ),
    'Test Network V2 parity checker 必须运行在 --test 自测模式',
  );

  final parityCheck = _stepSection(
    protocolV2Contract,
    'Check Network V2 schema parity',
  );
  _expect(
    parityCheck.contains(
      'dart run scripts/bash/contracts/check_network_v2_contract.dart',
    ),
    'Check Network V2 schema parity 必须运行正式 parity check',
  );
  _expect(
    !parityCheck.contains('--test'),
    'Check Network V2 schema parity 严禁使用 --test 模式',
  );
}

void _testProtocolV2WorkflowChecker() {
  const validSnippet = '''
  protocol-v2-contract:
    steps:
      - uses: subosito/flutter-action@1a449444c387b1966244ae4d4f8c696479add0b2
      - run: dart pub get
      - working-directory: packages/infrastructure/ssh_mobile_network_native
        run: flutter pub get
      - name: Test Network V2 parity checker
        run: dart run scripts/bash/contracts/check_network_v2_contract.dart --test
      - name: Check Network V2 schema parity
        run: dart run scripts/bash/contracts/check_network_v2_contract.dart
''';

  _verifyProtocolV2Workflow(validSnippet);

  const missingFormalStep = '''
  protocol-v2-contract:
    steps:
      - uses: subosito/flutter-action@1a449444c387b1966244ae4d4f8c696479add0b2
      - run: dart pub get
      - working-directory: packages/infrastructure/ssh_mobile_network_native
        run: flutter pub get
      - name: Test Network V2 parity checker
        run: dart run scripts/bash/contracts/check_network_v2_contract.dart --test
''';
  var failedMissing = false;
  try {
    _verifyProtocolV2Workflow(missingFormalStep);
  } catch (_) {
    failedMissing = true;
  }
  _expect(
    failedMissing,
    'CI contract checker must fail when formal parity step is missing',
  );

  const formalCheckWithTestFlag = '''
  protocol-v2-contract:
    steps:
      - uses: subosito/flutter-action@1a449444c387b1966244ae4d4f8c696479add0b2
      - run: dart pub get
      - working-directory: packages/infrastructure/ssh_mobile_network_native
        run: flutter pub get
      - name: Test Network V2 parity checker
        run: dart run scripts/bash/contracts/check_network_v2_contract.dart --test
      - name: Check Network V2 schema parity
        run: dart run scripts/bash/contracts/check_network_v2_contract.dart --test
''';
  var failedWithTestFlag = false;
  try {
    _verifyProtocolV2Workflow(formalCheckWithTestFlag);
  } catch (_) {
    failedWithTestFlag = true;
  }
  _expect(
    failedWithTestFlag,
    'CI contract checker must fail when formal parity step contains --test',
  );
}

void _verifyFullTestScripts(Directory root) {
  final bashFullTest = File(
    '${root.path}/scripts/bash/ci/full_test.sh',
  ).readAsStringSync();
  final bashJobs = File(
    '${root.path}/scripts/bash/ci/full_test_jobs.sh',
  ).readAsStringSync();
  final powerShellFullTest = File(
    '${root.path}/scripts/powershell/ci/full_test.ps1',
  ).readAsStringSync();
  final powerShellJobs = File(
    '${root.path}/scripts/powershell/ci/full_test_jobs.ps1',
  ).readAsStringSync();

  _expect(
    bashJobs.contains(
      "step 'Test Network V2 schema parity checker' dart run scripts/bash/contracts/check_network_v2_contract.dart --test",
    ),
    'full_test_jobs.sh 缺少 Network V2 schema parity checker self-test step',
  );
  _expect(
    bashJobs.contains(
      "step 'Run Network V2 schema parity check' dart run scripts/bash/contracts/check_network_v2_contract.dart",
    ),
    'full_test_jobs.sh 缺少 Network V2 schema parity check step',
  );
  _expect(
    bashJobs.contains(
      "step 'Check Telemetry data contract across Go, Front, and Dart' bash \"\$ROOT_DIR/scripts/bash/contracts/telemetry_contract.sh\"",
    ),
    'full_test_jobs.sh 缺少 Telemetry contract check step',
  );
  _expect(
    bashFullTest.contains('source "\$SCRIPT_DIR/full_test_jobs.sh"'),
    'full_test.sh 必须加载 workspace/service CI helper',
  );

  _expect(
    powerShellJobs.contains(
      "Cmd dart @('run','scripts/bash/contracts/check_network_v2_contract.dart','--test')",
    ),
    'full_test_jobs.ps1 缺少 Network V2 schema parity checker self-test',
  );
  _expect(
    powerShellJobs.contains(
      "Cmd dart @('run','scripts/bash/contracts/check_network_v2_contract.dart')",
    ),
    'full_test_jobs.ps1 缺少 Network V2 schema parity check',
  );
  _expect(
    powerShellJobs.contains(
      "Script (Join-Path \$PSScriptRoot '..\\contracts\\telemetry_contract.ps1')",
    ),
    'full_test_jobs.ps1 缺少 Telemetry contract check',
  );
  _expect(
    powerShellFullTest.contains("full_test_jobs.ps1"),
    'full_test.ps1 必须加载 workspace/service CI helper',
  );
  _expect(
    bashJobs.contains(
      "step 'Typecheck front tests' run_in front npm run typecheck:tests",
    ),
    'full_test_jobs.sh 必须运行 Front test TypeScript gate',
  );
  _expect(
    powerShellJobs.contains("'typecheck:tests'"),
    'full_test_jobs.ps1 必须运行 Front test TypeScript gate',
  );

  // 本地 Feature/Core/SDK 测试仍按有限的包组调度，包范围与 hosted CI 保持一致。
  _expect(
    bashJobs.contains('features_shard_scopes') &&
        bashJobs.contains('job_features_shard') &&
        bashJobs.contains('job_core_shard') &&
        bashJobs.contains('job_sdk_shard'),
    'full_test_jobs.sh 必须提供与 CI matrix 对应的 shard 作用域分区函数',
  );
  _expect(
    powerShellJobs.contains(r'function JobSdk([int]$Shard)') &&
        powerShellJobs.contains(r'function JobCore([int]$Shard)') &&
        powerShellJobs.contains(r'function JobFeatures([int]$Shard)'),
    'full_test_jobs.ps1 必须提供与 CI matrix 对应的 shard 参数化 job',
  );
  final bashFeatureScopes = RegExp(
    r'^features_shard_scopes\(\) \{.*?^\}',
    multiLine: true,
    dotAll: true,
  ).firstMatch(bashJobs)?.group(0);
  final powerShellFeatureScopes = RegExp(
    r'^function FeaturesShardScopes[^\r\n]+',
    multiLine: true,
  ).firstMatch(powerShellJobs)?.group(0);
  for (final scopes in [bashFeatureScopes, powerShellFeatureScopes]) {
    final packages = RegExp(
      r'\bfeature_\w+\b',
    ).allMatches(scopes ?? '').map((match) => match.group(0)!).toList();
    _expect(
      packages.length == _featurePackageNames.length &&
          packages.toSet().containsAll(_featurePackageNames),
      'Bash 和 PowerShell 本地分片必须各包含每个 Feature 包一次',
    );
  }
  // 本地聚合 CI 与 CI matrix 同步拆分：bash 入口用 run_shard_group 声明每个
  // shard 组，PowerShell 调度（full_test.ps1 + full_test_runner.ps1）以显式
  // Batch 名单暴露同名分片；并行调度默认关闭，只由
  // FULL_TEST_WORKSPACE_SHARDS_PARALLEL 显式开启（文件锁安全优先）。
  final powerShellScheduling =
      powerShellFullTest +
      File(
        '${root.path}/scripts/powershell/ci/full_test_runner.ps1',
      ).readAsStringSync();
  final bashConfig = File(
    '${root.path}/scripts/bash/ci/full_test_config.sh',
  ).readAsStringSync();
  _expect(
    bashConfig.contains('--platform-only)') &&
        bashConfig.contains('ONLY_JOBS=bootstrap,android-build') &&
        powerShellFullTest.contains(r'[switch]$PlatformOnly') &&
        powerShellFullTest.contains(r"$Only = 'bootstrap,windows-build'") &&
        powerShellScheduling.contains(
          r"$processInfo.ArgumentList.Add('-PlatformOnly')",
        ),
    '平台构建模式只选择本机负责的构建和对应的依赖准备',
  );
  for (final group in const <String, String>{
    'sdk-dart-quality': 'job_sdk_shard 2',
    'workspace-core-quality': 'job_core_shard 2',
    'workspace-features-quality': 'job_features_shard 4',
  }.entries) {
    _expect(
      bashFullTest.contains('run_shard_group ${group.key} ${group.value}'),
      'full_test.sh 必须通过 run_shard_group 暴露 ${group.key} 分片 job',
    );
    final scopeCount = int.parse(group.value.split(' ').last);
    final shardNames = List<String>.generate(
      scopeCount,
      (index) => "'${group.key}-shard-$index'",
    ).join(',');
    _expect(
      powerShellScheduling.contains('Batch @($shardNames)'),
      'PowerShell 调度必须以同名分片 job 暴露 ${group.key}（与 bash 同步）',
    );
  }
  _expect(
    bashConfig.contains('FULL_TEST_WORKSPACE_SHARDS_PARALLEL') &&
        powerShellScheduling.contains('FULL_TEST_WORKSPACE_SHARDS_PARALLEL'),
    '本地 workspace shard 并行调度必须由 FULL_TEST_WORKSPACE_SHARDS_PARALLEL 显式开启',
  );

  final powerShellApp = File(
    '${root.path}/scripts/powershell/ci/full_test_app.ps1',
  ).readAsStringSync();
  final powerShellRuntime = File(
    '${root.path}/scripts/powershell/ci/full_test_runtime.ps1',
  ).readAsStringSync();
  _expect(
    powerShellApp.contains(
          r'Initialize-ShardFlutterBuild "full-test-shard-$Shard"',
        ) &&
        powerShellJobs.contains(
          r'Initialize-ShardFlutterBuild "ci-ws-sdk-$Shard"',
        ) &&
        powerShellJobs.contains(
          r'Initialize-ShardFlutterBuild "ci-ws-core-$Shard"',
        ) &&
        powerShellJobs.contains(
          r'Initialize-ShardFlutterBuild "ci-ws-features-$Shard"',
        ) &&
        powerShellRuntime.contains(r'$env:APPDATA = $configRoot') &&
        powerShellRuntime.contains("'--build-dir'"),
    'Windows Flutter 分片必须使用独立的配置和构建目录',
  );
}

/// Verifies security boundaries, triggers, versioning, and packaging in release.yml.
void _verifyReleaseWorkflow(String workflow, YamlMap yaml) {
  final triggers = yaml['on'] as YamlMap;
  final pullRequest = triggers['pull_request'] as YamlMap;
  _expect(
    (pullRequest['branches'] as YamlList).contains('main') &&
        (pullRequest['types'] as YamlList).contains('closed') &&
        !triggers.containsKey('push') &&
        triggers.containsKey('workflow_dispatch'),
    'Release workflow 必须仅在指向 main 的 PR 关闭合并时与手动 workflow_dispatch 触发',
  );
  final topPermissions = yaml['permissions'] as YamlMap;
  _expect(
    topPermissions.length == 1 && topPermissions['contents'] == 'read',
    'Release workflow 顶层权限必须最小化为 contents: read',
  );
  final concurrency = yaml['concurrency'] as YamlMap;
  _expect(
    concurrency['group'] == 'release-main' &&
        concurrency['cancel-in-progress'] == false,
    'Release workflow 并发策略必须按 release-main 排队而非中途取消正在发布的版本',
  );
  final env = yaml['env'] as YamlMap;
  _expect(
    env['RUST_TOOLCHAIN'] == '1.97.1',
    'Release workflow 的 RUST_TOOLCHAIN 必须与仓库保持一致',
  );

  final prepare = _jobSection(workflow, 'prepare-release');
  _expect(
    prepare.contains('github.event.pull_request.merged == true') &&
        prepare.contains('github.event.pull_request.merge_commit_sha') &&
        prepare.contains('fetch-depth: 0') &&
        prepare.contains('git fetch --tags --force') &&
        prepare.contains('dart run tool/next_release_version.dart') &&
        prepare.contains('dart run tool/generate_release_notes.dart'),
    'prepare-release 必须只在 PR 已合并或手动触发时检出合并提交、计算递增版本号并生成结构化变更日志',
  );

  final android = _jobSection(workflow, 'build-android');
  _expect(
    android.contains('flutter build apk --release --no-pub') &&
        android.contains('--build-name=') &&
        android.contains('--build-number=') &&
        android.contains('--dart-define=APP_VERSION=') &&
        android.contains('--dart-define=APP_BUILD_NUMBER=') &&
        android.contains('SSH_MOBILE_KEYSTORE_FILE') &&
        android.contains('if: always()'),
    'build-android 必须注入发布版本号、Dart APP_VERSION/APP_BUILD_NUMBER、支持可选 keystore 签名并在 always 步骤清理密钥文件',
  );

  final windows = _jobSection(workflow, 'build-windows');
  _expect(
    windows.contains('choco install unzip') &&
        windows.contains(
          'scripts\\powershell\\platform\\build_windows_msi.ps1',
        ) &&
        windows.contains('-Version') &&
        windows.contains('-BuildNumber') &&
        windows.contains('-windows-x64.msi'),
    'build-windows 必须调用 build_windows_msi.ps1 产出带版本号的 MSI 安装包',
  );

  final macos = _jobSection(workflow, 'build-macos');
  _expect(
    macos.contains('flutter build macos --release --no-pub') &&
        macos.contains('--build-name=') &&
        macos.contains('--build-number=') &&
        macos.contains('--dart-define=APP_VERSION=') &&
        macos.contains('--dart-define=APP_BUILD_NUMBER=') &&
        macos.contains('hdiutil create') &&
        macos.contains('hdiutil verify') &&
        macos.contains('-macos.dmg'),
    'build-macos 必须构建带版本号与 Dart APP_VERSION/APP_BUILD_NUMBER 的 Release app 并通过 hdiutil 打包和校验 DMG 镜像',
  );

  final publish = _jobSection(workflow, 'publish-release');
  _expect(
    publish.contains('contents: write') &&
        publish.contains('-windows-x64.msi') &&
        publish.contains('-macos.dmg') &&
        publish.contains('SHA256SUMS.txt') &&
        publish.contains('gh release create') &&
        publish.contains('--notes-file') &&
        publish.contains('--latest'),
    'publish-release 必须仅在本 job 申请 contents: write、校验 MSI/DMG/APK 与校验和并用结构化发布说明发布 Latest Release',
  );

  final msiScript = File(
    '${_findRepositoryRoot().path}/scripts/powershell/platform/build_windows_msi.ps1',
  ).readAsStringSync();
  _expect(
    msiScript.contains(r'[int]$BuildNumber') &&
        msiScript.contains('--build-name=') &&
        msiScript.contains('--build-number=') &&
        msiScript.contains('--dart-define=APP_VERSION=') &&
        msiScript.contains('--dart-define=APP_BUILD_NUMBER='),
    'build_windows_msi.ps1 必须支持传入 BuildNumber 并注入 Flutter Windows Release 与 Dart 构建版本号',
  );
}
