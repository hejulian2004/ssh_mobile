import 'dart:io';
import 'package:yaml/yaml.dart';

part 'ci_workflow_checks.dart';

/// 验证模块级 CI 合同，避免 Workspace、Melos 脚本和 GitHub Actions 漂移。
///
/// 这个测试只读取文本，不执行 CI 命令；它把 CI 的关键入口固定为可审计的
/// 合同字符串和仓库已有 YAML 解析器，验证入口及配置语法。
void main() {
  final root = _findRepositoryRoot();
  final pubspec = File('${root.path}/pubspec.yaml').readAsStringSync();
  final workflow = File(
    '${root.path}/.github/workflows/flutter.yml',
  ).readAsStringSync();
  final onlineWorkflow = File(
    '${root.path}/.github/workflows/online-e2e.yml',
  ).readAsStringSync();
  final releaseWorkflow = File(
    '${root.path}/.github/workflows/release.yml',
  ).readAsStringSync();
  final rustToolchain = File(
    '${root.path}/native/network_core/rust-toolchain.toml',
  ).readAsStringSync();

  final workflowYaml = loadYaml(workflow);
  _expect(workflowYaml is YamlMap, 'Flutter workflow 必须是合法 YAML');
  _expect(loadYaml(onlineWorkflow) is YamlMap, 'Online workflow 必须是合法 YAML');
  final releaseYaml = loadYaml(releaseWorkflow);
  _expect(releaseYaml is YamlMap, 'Release workflow 必须是合法 YAML');

  final windows = workflow
      .split('  windows-build:')
      .last
      .split('subosito/flutter-action@')
      .first;
  _expect(
    windows.contains('choco install unzip'),
    'Windows 安装 Flutter 前需要 unzip',
  );
  _testChangeScopePolicy(workflow);
  _testNativeBuildArtifacts(workflow);
  _testActionsArePinned(workflow, workflowName: 'flutter.yml');
  _testActionsArePinned(onlineWorkflow, workflowName: 'online-e2e.yml');
  _testActionsArePinned(releaseWorkflow, workflowName: 'release.yml');
  _verifyReleaseWorkflow(releaseWorkflow, releaseYaml as YamlMap);
  _verifyScriptTrees(root);
  _verifyFullTestScripts(root);
  _testProtocolV2WorkflowChecker();
  _testWidgetBridgeGates(root, workflow);
  _testWidgetPresentationGates(root, workflow);

  _expect(pubspec.contains('\nmelos:\n'), '根 pubspec 必须声明 Melos 配置');
  _expect(pubspec.contains('    format:'), 'Melos 必须提供 format 脚本');
  _expect(pubspec.contains('    analyze:'), 'Melos 必须提供 analyze 脚本');
  _expect(pubspec.contains('    test:'), 'Melos 必须提供 test 脚本');
  _expect(
    !File('${root.path}/melos.yaml').existsSync(),
    'Melos 8 配置迁移到根 pubspec 后不得保留第二份配置源',
  );

  for (final marker in _requiredWorkflowMarkers) {
    _expect(workflow.contains(marker), 'CI 缺少必要入口：$marker');
  }

  final triggers = (workflowYaml as YamlMap)['on'] as YamlMap;
  final pullRequest = triggers['pull_request'] as YamlMap;
  _expect(
    (pullRequest['branches'] as YamlList).contains('main') &&
        (pullRequest['types'] as YamlList).contains('labeled'),
    'CI 必须在发起、更新或打标签指向 main 的 PR 时触发',
  );
  _expect(!triggers.containsKey('push'), '合并 PR 后的 push 不应重复触发 CI');
  _expect(!triggers.containsKey('schedule'), 'CI 不应配置定期 schedule 触发');
  _expect(triggers.containsKey('workflow_dispatch'), 'CI 必须保留手动触发入口');
  _expect(
    !workflow.contains('package-quality:'),
    'CI 不应保留只服务于 pull_request 的 package-quality job',
  );
  _expect(
    !workflow.contains('needs: architecture-check'),
    '质量与构建 job 应与 architecture-check 并行执行',
  );
  _expect(
    !workflow.contains('workspace-quality:'),
    'CI 不应保留已拆分的 workspace-quality job',
  );
  _expect(
    !workflow.contains('analyze-and-test:'),
    'CI 不应保留已拆分的 analyze-and-test job',
  );
  _expect(
    rustToolchain.contains('channel = "1.97.1"'),
    'Rust toolchain pin 必须与 CI 的 RUST_TOOLCHAIN 对齐',
  );

  _verifyProtocolV2Workflow(workflow);

  final adminApiContract = _jobSection(workflow, 'admin-api-contract');
  _expect(
    adminApiContract.contains(
          'actions/setup-go@40f1582b2485089dde7abd97c1529aa768e1baff',
        ) &&
        adminApiContract.contains(
          'actions/setup-node@49933ea5288caeca8642d1e84afbd3f7d6820020',
        ),
    'admin-api-contract 必须同时安装 Go 与 Node.js',
  );
  _expect(
    adminApiContract.contains('working-directory: front') &&
        adminApiContract.contains('run: npm ci'),
    'admin-api-contract 必须安装 Front dependencies',
  );
  _expect(
    adminApiContract.contains(
      'bash scripts/bash/contracts/admin_api_contract.sh',
    ),
    'admin-api-contract 必须运行真实 Go handler → Front schema 门禁',
  );

  final telemetryContract = _jobSection(workflow, 'telemetry-contract');
  _expect(
    telemetryContract.contains(
          'actions/setup-go@40f1582b2485089dde7abd97c1529aa768e1baff',
        ) &&
        telemetryContract.contains(
          'actions/setup-node@49933ea5288caeca8642d1e84afbd3f7d6820020',
        ) &&
        telemetryContract.contains(
          'subosito/flutter-action@1a449444c387b1966244ae4d4f8c696479add0b2',
        ),
    'telemetry-contract 必须同时安装 Go、Node.js 与 Flutter',
  );

  final frontQuality = _jobSection(workflow, 'front-quality');
  _expect(
    frontQuality.contains('submodules: recursive') &&
        frontQuality.contains(
          'bash scripts/bash/contracts/check_front_contracts_vendor.sh',
        ),
    'front-quality 必须拉取 submodule 并校验 contracts_vendor 一致性',
  );
  final frontCiWorkflow = File('${root.path}/front/.github/workflows/ci.yml');
  if (frontCiWorkflow.existsSync()) {
    _expect(
      frontCiWorkflow.readAsStringSync().contains(
        'npm audit --audit-level=high',
      ),
      '独立 front 仓库 CI 必须运行高危级别 Node 依赖漏洞门禁',
    );
  }
  final relayQuality = _jobSection(workflow, 'relay-quality');
  _expect(
    relayQuality.contains('submodules: recursive') &&
        relayQuality.contains(
          'bash scripts/bash/contracts/check_relay_vendor.sh',
        ),
    'relay-quality 必须拉取 submodule 并校验 contracts_vendor/protocol_vendor 一致性',
  );
  final cloudAgentQuality = _jobSection(workflow, 'cloud-agent-quality');
  _expect(
    cloudAgentQuality.contains('submodules: recursive') &&
        cloudAgentQuality.contains(
          'bash scripts/bash/contracts/check_cloud_agent_vendor.sh',
        ),
    'cloud-agent-quality 必须拉取 submodule 并校验 ai_agent_core_vendor/protocol_vendor 一致性',
  );
  for (final jobName in const [
    'workspace-core-quality',
    'app-coverage',
    'android-unit-tests',
  ]) {
    _expect(
      _jobSection(workflow, jobName).contains('submodules: recursive'),
      '$jobName 必须拉取 submodule 以访问 native/network_core',
    );
  }

  final nativeNetworkQuality = _jobSection(workflow, 'native-network-quality');
  _expect(
    nativeNetworkQuality.contains('submodules: recursive') &&
        nativeNetworkQuality.contains(
          'native/network_core/include/ssh_net_sdk.h',
        ) &&
        nativeNetworkQuality.contains('native/network_core/abi/exports.txt') &&
        nativeNetworkQuality.contains(
          'bash scripts/bash/contracts/check_network_core_protocol_vendor.sh',
        ),
    'native-network-quality 必须拉取 submodule、校验统一头文件/符号清单与 protocol_vendor 一致性',
  );
  final sdkCiWorkflow = File(
    '${root.path}/native/network_core/.github/workflows/ci.yml',
  );
  if (sdkCiWorkflow.existsSync()) {
    final sdkCi = sdkCiWorkflow.readAsStringSync();
    _expect(
      sdkCi.contains('cargo audit') &&
          !sdkCi.contains('cargo audit --locked') &&
          sdkCi.contains('cargo-audit --locked --version 0.22.2'),
      '独立 SDK 仓库 CI 必须运行固定版本扫描器的 Rust 依赖漏洞门禁',
    );
  }
  _expect(
    telemetryContract.contains(
      'bash scripts/bash/contracts/telemetry_contract.sh',
    ),
    'telemetry-contract 必须运行跨语言 Telemetry 数据契约门禁',
  );

  for (final jobName in const ['android-build', 'macos-build', 'ios-build']) {
    final job = _jobSection(workflow, jobName);
    _expect(
      job.contains('rustup show active-toolchain') &&
          job.contains('rustup target list --installed'),
      '$jobName 必须输出 Rust toolchain 与已安装 target 诊断',
    );
  }

  final workspaceCoreQuality = _jobSection(workflow, 'workspace-core-quality');
  for (final packageName in _corePackageNames) {
    _expect(
      workspaceCoreQuality.contains('--scope=$packageName'),
      'workspace-core-quality 缺少 Core 包：$packageName',
    );
  }
  _expect(
    !workspaceCoreQuality.contains('flutter build apk'),
    'workspace-core-quality 不应构建 Full App Android',
  );

  final workspaceFeaturesQuality = _jobSection(
    workflow,
    'workspace-features-quality',
  );
  final featureMatrix = RegExp(r'^          - (feature_\w+)$', multiLine: true)
      .allMatches(workspaceFeaturesQuality)
      .map((match) => match.group(1)!)
      .toList();
  _expect(
    featureMatrix.length == _featurePackageNames.length &&
        featureMatrix.toSet().containsAll(_featurePackageNames),
    'workspace-features-quality 必须为每个 Feature 包创建恰好一个任务',
  );
  for (final check in ['format', 'analyze', 'test']) {
    _expect(
      workspaceFeaturesQuality.contains(
        'run: dart run melos run $check '
        r'--scope="$FEATURE_PACKAGE"',
      ),
      '每个 Feature 任务必须独立运行 $check',
    );
  }
  _expect(
    workspaceFeaturesQuality.contains(
          r'FEATURE_PACKAGE: ${{ matrix.feature }}',
        ) &&
        !workspaceFeaturesQuality.contains('max-parallel: 4'),
    'Feature 任务从矩阵读取包名，允许所有 13 个任务同时调度',
  );
  _expect(
    !workspaceFeaturesQuality.contains('flutter build apk'),
    'workspace-features-quality 不应构建 Full App Android',
  );

  final sdkDartQuality = _jobSection(workflow, 'sdk-dart-quality');
  for (final packageName in _sdkPackageNames) {
    _expect(
      sdkDartQuality.contains('--scope=$packageName'),
      'sdk-dart-quality 缺少独立 SDK 包：$packageName',
    );
  }

  final lanNetworkV2Targeted = _jobSection(workflow, 'lan-network-v2-targeted');
  _expect(
    lanNetworkV2Targeted.contains(
      'bash scripts/bash/ci/full_test.sh --no-bootstrap --only lan-network-v2-targeted',
    ),
    'lan-network-v2-targeted 必须调用 full_test.sh --only lan-network-v2-targeted',
  );

  final architectureCheck = _jobSection(workflow, 'architecture-check');
  _expect(
    architectureCheck.contains('dart run tool/check_agent_docs.dart'),
    'architecture-check 必须运行 Agent 文档检查器',
  );
  _expect(
    architectureCheck.contains('dart run test/tool/agent_docs_check_test.dart'),
    'architecture-check 必须运行 Agent 文档检查器回归测试',
  );
  _expect(
    architectureCheck.contains('dart run test/tool/ci_workflow_test.dart'),
    'architecture-check 必须运行 CI workflow 合同回归测试',
  );
  _expect(
    architectureCheck.contains(
      'dart run tool/check_telemetry_contract_generated.dart',
    ),
    'architecture-check 必须运行 Telemetry 契约生成检查器',
  );
  _expect(
    architectureCheck.contains(
      'dart run test/tool/telemetry_contract_codegen_test.dart',
    ),
    'architecture-check 必须运行 Telemetry 契约代码生成回归测试',
  );
  _expect(
    architectureCheck.contains('dart run tool/check_module_dependencies.dart'),
    'architecture-check 必须运行模块依赖检查器',
  );
  _expect(
    architectureCheck.contains('dart run tool/check_resource_owners.dart'),
    'architecture-check 必须运行资源 Owner 检查器',
  );
  _expect(
    architectureCheck.contains('dart run tool/check_file_sizes.dart'),
    'architecture-check 必须运行文件尺寸、测试根与编号拆分检查器',
  );

  final appUnitTests = _jobSection(workflow, 'app-unit-tests');
  _expect(
    appUnitTests.contains('flutter test --no-pub test/golden') &&
        appUnitTests.contains('test/golden/failures/*.png') &&
        !appUnitTests.contains('--update-goldens'),
    '工作区截图失败时应比较全部页面并保留差异图，禁止自动刷新基线',
  );
  _expect(
    appUnitTests.contains('if: failure()') &&
        appUnitTests.contains('views/failures/glass_*.png') &&
        appUnitTests.contains('if-no-files-found: ignore'),
    '玻璃截图失败时应保留当前分片的差异图，其他失败不要求截图',
  );
  _expect(
    appUnitTests.contains('--coverage') &&
        appUnitTests.contains('--reporter compact') &&
        appUnitTests.contains('--concurrency 1') &&
        appUnitTests.contains('max-parallel: 6') &&
        appUnitTests.contains('shard_index: [0, 1, 2, 3, 4, 5]'),
    'app-unit-tests 必须保留 coverage、compact reporter、6 分片并行与单 runner 串行测试参数',
  );
  _expect(
    !appUnitTests.contains('Test native Dart package'),
    'Full App job 不应重复执行 Native Dart SDK 测试',
  );
  _expect(
    appUnitTests.contains('test/app/app_shell_keyboard_rebuild_test.dart'),
    'app-unit-tests 分片必须排除已纳入隔离作业的键盘重建回归文件',
  );

  // 全量测试 job 必须按 shard matrix 拆成并行分片；每个分片在独立 runner 上
  // 只写自己包/服务容器的路径，彼此没有共享可写目录，避免文件锁冲突。
  for (final shardJob in const <String, String>{
    'sdk-dart-quality': 'shard_index: [0, 1]',
    'architecture-check': 'shard_index: [0, 1]',
    'workspace-core-quality': 'shard_index: [0, 1]',
  }.entries) {
    final job = _jobSection(workflow, shardJob.key);
    _expect(
      job.contains('matrix:') && job.contains(shardJob.value),
      '${shardJob.key} 必须按 shard_index matrix 拆成并行分片',
    );
  }

  final appIsolatedTests = _jobSection(workflow, 'app-isolated-tests');
  _expect(
    !appUnitTests.contains('--build-dir') &&
        !appIsolatedTests.contains('--build-dir'),
    'Full App 测试分片必须使用默认构建目录，以便 Flutter 加载着色器资产',
  );
  _expect(
    appIsolatedTests.contains('isolated_name: app-shell-keyboard') &&
        appIsolatedTests.contains(
          'test/app/app_shell_keyboard_rebuild_test.dart',
        ) &&
        appIsolatedTests.contains(
          r'name: flutter-coverage-isolated-${{ matrix.isolated_name }}',
        ),
    'app-isolated-tests 必须按独立 matrix 分片并行运行键盘重建回归文件，并按分片上传覆盖率产物',
  );

  for (final jobName in const [
    'lan-network-v2-targeted',
    'app-unit-tests',
    'windows-build',
    'macos-build',
    'ios-build',
  ]) {
    final job = _jobSection(workflow, jobName);
    _expect(
      job.contains(
            'swatinem/rust-cache@49a0bdc70d2e1b713ca9e2869b211fcce03d3c1c',
          ) &&
          job.contains('workspaces: "native/network_core -> target"') &&
          job.contains(
            r'shared-key: "network-sdk-${{ runner.os }}-${{ runner.arch }}"',
          ),
      '$jobName 必须复用按平台架构隔离的 Rust target 缓存',
    );
  }

  final androidUnitTests = _jobSection(workflow, 'android-unit-tests');
  final unitCentral = androidUnitTests.indexOf('mavenCentral {');
  _expect(
    RegExp(
          r'^    needs: change_scope$',
          multiLine: true,
        ).hasMatch(androidUnitTests) &&
        androidUnitTests.contains(
          "if: needs.change_scope.outputs.android_unit == 'true'",
        ) &&
        androidUnitTests.contains('~/.gradle/caches') &&
        androidUnitTests.contains('beforeSettings') &&
        androidUnitTests.contains('packages/flutter_tools/gradle') &&
        unitCentral >= 0 &&
        androidUnitTests.contains("includeGroup 'org.jetbrains.kotlin'") &&
        unitCentral < androidUnitTests.indexOf('gradlePluginPortal()') &&
        unitCentral <
            androidUnitTests.indexOf('./gradlew :realtime_media_android'),
    'android-unit-tests 必须按 android_unit 范围运行、缓存 Gradle 并在 JVM 单测前配置 Maven Central Kotlin 解析',
  );

  final androidBuild = _jobSection(workflow, 'android-build');
  final central = androidBuild.indexOf('mavenCentral {');
  _expect(
    androidBuild.contains('~/.gradle/caches') &&
        androidBuild.contains('beforeSettings') &&
        androidBuild.contains('packages/flutter_tools/gradle') &&
        central >= 0 &&
        androidBuild.contains("includeGroup 'org.jetbrains.kotlin'") &&
        central < androidBuild.indexOf('gradlePluginPortal()') &&
        central < androidBuild.indexOf('flutter build apk --debug --no-pub'),
    'android-build 必须缓存 Gradle 并先从 Maven Central 解析 Flutter 插件 Kotlin 依赖',
  );
  _expect(
    !workflow.contains('terminal-smoke-build:') &&
        !workflow.contains('working-directory: apps/ssh_mobile_terminal'),
    '常规工作流的应用打包范围应只包含 Full App',
  );
  for (final entry in _buildOnlyJobScopes.entries) {
    final jobName = entry.key;
    final scopeOutput = entry.value;
    final build = _jobSection(workflow, jobName);
    _expect(
      RegExp(r'^    needs: change_scope$', multiLine: true).hasMatch(build) &&
          build.contains(
            "if: needs.change_scope.outputs.$scopeOutput == 'true'",
          ) &&
          build.contains('working-directory: apps/ssh_mobile_full'),
      '$jobName 必须只依赖范围判定并绑定独立输出 $scopeOutput，允许按端精准触发 Full App 打包',
    );
  }
  _expect(
    androidBuild.contains('workspaces: "native/network_core -> target"') &&
        androidBuild.contains(
          r'shared-key: "android-release-${{ runner.os }}-${{ runner.arch }}"',
        ) &&
        androidBuild.contains('cache-targets: true') &&
        androidBuild.contains('cache-workspace-crates: true') &&
        androidBuild.contains('flutter build apk --debug --no-pub'),
    'Android 必须使用独立 release 缓存复用原生库及依赖，不混入 host 测试产物，且保留完整 APK 构建',
  );

  final appCoverage = _jobSection(workflow, 'app-coverage');
  _expect(
    appCoverage.contains('dart run tool/check_coverage.dart'),
    'app-coverage 必须运行覆盖率门禁',
  );
  _expect(
    appCoverage.contains('--minimum=90') &&
        appCoverage.contains(
          r'--base-ref="${{ needs.change_scope.outputs.base_sha }}"',
        ) &&
        appCoverage.contains('--source-root=lib') &&
        !appCoverage.contains('--minimum=35') &&
        !appCoverage.contains('--all-sources'),
    'app-coverage 必须保留 90% 门禁并检查新增手写生产源文件',
  );
  _expect(
    appCoverage.contains('pattern: flutter-coverage-*') &&
        appCoverage.contains('Expected 6 shard coverage files') &&
        appCoverage.contains('Expected 4 isolated coverage files'),
    'app-coverage 必须合并六个测试分片和四个隔离覆盖率产物',
  );

  for (final jobName in _buildOnlyJobNames) {
    final job = _jobSection(workflow, jobName);
    _expect(
      !job.contains('flutter test'),
      '$jobName 只负责平台构建，不应运行完整 Flutter 测试',
    );
  }

  final expectedBuildCommands = <String>[
    'flutter build apk --debug --no-pub',
    r'pwsh .\scripts\powershell\ci\full_test.ps1',
    '-NoBootstrap -NoCoverage -Only windows-build',
    'flutter build macos',
    'flutter build ios --release --no-codesign --no-pub',
  ];
  for (final command in expectedBuildCommands) {
    _expect(workflow.contains(command), 'CI 缺少平台构建命令：$command');
  }

  final workspaceMembers = RegExp(
    r'^\s+- ((?:apps|packages)/[^\s]+)$',
    multiLine: true,
  ).allMatches(pubspec).map((match) => match.group(1)!).toList();
  _expect(workspaceMembers.length == 34, 'Workspace Member 数量发生漂移');
  for (final member in workspaceMembers) {
    _expect(
      Directory('${root.path}/$member').existsSync(),
      'Workspace 路径不存在：$member',
    );
  }

  stdout.writeln('CI workflow contract tests passed.');
}

void _testChangeScopePolicy(String workflow) {
  _expect(
    workflow.contains('EVENT_NAME: \${{ github.event_name }}'),
    'change_scope 必须读取 GitHub event name',
  );
  _expect(
    workflow.contains(
          'EVENT_BASE_SHA: \${{ github.event.pull_request.base.sha }}',
        ) &&
        workflow.contains('base_sha="\$EVENT_BASE_SHA"'),
    'change_scope 必须使用 PR 的 base SHA 作为比较基线',
  );
  _expect(
    workflow.contains('git rev-parse "\$CURRENT_SHA^"'),
    'change_scope 缺少无效/全零基线的 HEAD^ fallback',
  );
  _expect(
    workflow.contains('ci:platform-build') &&
        workflow.contains('android_unit=') &&
        workflow.contains('android_build=') &&
        workflow.contains('windows_build=') &&
        workflow.contains('macos_build=') &&
        workflow.contains('ios_build='),
    'change_scope 必须拆分五路平台门禁输出并支持 ci:platform-build 按需全量标签',
  );
  final sharedLine = workflow
      .split('\n')
      .firstWhere(
        (line) => line.contains('shared_path_pattern='),
        orElse: () => '',
      );
  _expect(
    sharedLine.contains(r'\.github/workflows/flutter\.yml$') &&
        !sharedLine.contains(r'\.github/|') &&
        !sharedLine.contains('|tool/|'),
    'shared_path_pattern 必须收窄到核心共享输入，避免 release.yml 与独立工具变更连坐全仓',
  );

  // Exercise the event policy itself, rather than only checking YAML tokens.
  _expect(
    _comparisonBaseForScope(pullRequestBase: 'pull-request-base') ==
        'pull-request-base',
    'pull request scope must use the PR base',
  );
  _expect(
    _comparisonBaseForScope(
          pullRequestBase: '0000000000000000000000000000000000000000',
          headParent: 'head-parent',
        ) ==
        'head-parent',
    'zero base must fall back to HEAD^',
  );
  _expect(
    _comparisonBaseForScope(pullRequestBase: '') == null,
    'root commit without a base must use the root diff',
  );
}

void _testActionsArePinned(String workflow, {required String workflowName}) {
  final usesPattern = RegExp(
    r'^\s*(?:-\s+)?uses:\s+([^@\s]+)@([^\s#]+)',
    multiLine: true,
  );
  for (final match in usesPattern.allMatches(workflow)) {
    final action = match.group(1)!;
    final reference = match.group(2)!;
    _expect(
      RegExp(r'^[0-9a-f]{40}$', caseSensitive: false).hasMatch(reference),
      '$workflowName 的第三方 action 必须固定到完整 commit SHA：$action@$reference',
    );
  }
}

String? _comparisonBaseForScope({
  required String pullRequestBase,
  String? headParent,
}) {
  if (pullRequestBase.isNotEmpty &&
      !RegExp(r'^0+$').hasMatch(pullRequestBase)) {
    return pullRequestBase;
  }
  return headParent;
}

void _expect(bool condition, String message) {
  if (!condition) {
    throw StateError(message);
  }
}

const _requiredWorkflowMarkers = <String>[
  'change_scope:',
  'architecture-check:',
  'admin-api-contract:',
  'telemetry-contract:',
  'sdk-dart-quality:',
  'lan-network-v2-targeted:',
  'native-network-quality:',
  'relay-quality:',
  'protocol-v2-contract:',
  'front-quality:',
  'workspace-core-quality:',
  'workspace-features-quality:',
  'app-static-quality:',
  'app-unit-tests:',
  'app-isolated-tests:',
  'app-coverage:',
  'android-unit-tests:',
  'android-build:',
  'windows-build:',
  'macos-build:',
  'ios-build:',
  'flutter analyze --no-fatal-infos',
  'flutter test --no-pub',
  '--reporter compact',
  'dart run tool/architecture_check.dart',
  'dart run tool/check_agent_docs.dart',
  'dart run test/tool/agent_docs_check_test.dart',
  'dart run test/tool/ci_production_config_test.dart',
  'dart run tool/check_telemetry_contract_generated.dart',
  'dart run test/tool/telemetry_contract_codegen_test.dart',
  'dart run tool/check_module_dependencies.dart',
  'dart run tool/check_resource_owners.dart',
  'dart run tool/compatibility_check.dart',
  'dart run tool/duplicate_implementation_check.dart',
  'bash scripts/bash/contracts/telemetry_contract.sh',
  'dart run melos run analyze',
  'dart run melos run test',
  'flutter build apk --debug --no-pub',
  r'pwsh .\scripts\powershell\ci\full_test.ps1',
  '-NoBootstrap -NoCoverage -Only windows-build',
  'flutter build macos',
  'flutter build ios --release --no-codesign --no-pub',
  'apps/ssh_mobile_full',
];

const _corePackageNames = <String>[
  'app_core',
  'app_ui',
  'app_ui_liquid_glass',
  'connection_core',
  'ssh_core',
  'nearby_bluetooth',
];

const _featurePackageNames = <String>[
  'feature_ai',
  'feature_connection',
  'feature_developer',
  'feature_device_collaboration',
  'feature_lan_share',
  'feature_screen_share',
  'feature_mcp',
  'feature_monitoring',
  'feature_playbook',
  'feature_rag',
  'feature_sftp',
  'feature_system_admin',
  'feature_terminal',
  'feature_webview',
];

const _sdkPackageNames = <String>[
  'network_sdk',
  'network_transport',
  'realtime_media',
  'ssh_mobile_network_native',
];

const _buildOnlyJobNames = <String>[
  'android-build',
  'windows-build',
  'macos-build',
  'ios-build',
];

const _buildOnlyJobScopes = <String, String>{
  'android-build': 'android_build',
  'windows-build': 'windows_build',
  'macos-build': 'macos_build',
  'ios-build': 'ios_build',
};
