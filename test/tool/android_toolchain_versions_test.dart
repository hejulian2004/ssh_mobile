import 'dart:io';

import 'package:yaml/yaml.dart';

void main() {
  final versions = _properties('gradle/android-versions.properties');
  final gradle = versions['gradle'];
  final checksum = versions['gradle.sha256'];
  final flutter = versions['flutter'];
  _require(gradle != null && flutter != null, 'Missing toolchain versions');
  _require(
    checksum != null && RegExp(r'^[a-f0-9]{64}$').hasMatch(checksum),
    'Missing or invalid Gradle distribution checksum',
  );
  for (final project in [
    'apps/ssh_mobile_full',
    'apps/ssh_mobile_network',
    'apps/ssh_mobile_ssh',
    'apps/ssh_mobile_terminal',
    'packages/infrastructure/ssh_mobile_network_native/example',
  ]) {
    final wrapper = _properties(
      '$project/android/gradle/wrapper/gradle-wrapper.properties',
    );
    _require(
      wrapper['distributionUrl'] ==
              'https\\://services.gradle.org/distributions/gradle-$gradle-bin.zip' &&
          wrapper['distributionSha256Sum'] == checksum,
      '$project wrapper must match gradle/android-versions.properties',
    );
  }
  for (final name in ['flutter', 'online-e2e', 'release']) {
    final workflow = File('.github/workflows/$name.yml').readAsStringSync();
    final yaml = loadYaml(workflow) as YamlMap;
    _require(
      (yaml['env'] as YamlMap)['FLUTTER_VERSION'] == flutter,
      '$name CI must use Flutter $flutter',
    );
    _require(
      workflow.contains('dart pub get --enforce-lockfile'),
      '$name CI must enforce the Workspace lockfile',
    );
  }
}

Map<String, String> _properties(String path) {
  final entries = File(path)
      .readAsLinesSync()
      .map((line) => line.trim())
      .where((line) => line.isNotEmpty && !line.startsWith('#'));
  return {
    for (final entry in entries)
      entry.substring(0, entry.indexOf('=')): entry.substring(
        entry.indexOf('=') + 1,
      ),
  };
}

void _require(bool condition, String message) {
  if (!condition) throw StateError(message);
}
