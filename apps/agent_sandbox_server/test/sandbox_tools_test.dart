import 'dart:io';

import 'package:agent_sandbox_server/agent_sandbox_server.dart';
import 'package:test/test.dart';

void main() {
  late Directory tempDir;
  late SandboxToolExecutor tools;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('sandbox_tools_test_');
    tools = SandboxToolExecutor(workspaceRoot: tempDir.path);
  });

  tearDown(() async {
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  test('the agent event store is private', () async {
    await Directory('${tempDir.path}/.agent').create();
    expect((await tools.listDirectory('.agent')).ok, isFalse);
    expect((await tools.listDirectory()).output, isNot(contains('.agent')));
  });

  test(
    'reads, writes, and lists files inside workspace while rejecting escapes',
    () async {
      final writeRes = await tools.writeFile('notes/hello.txt', 'hello world');
      expect(writeRes.ok, isTrue);

      final readRes = await tools.readFile('notes/hello.txt');
      expect(readRes.ok, isTrue);
      expect(readRes.output, 'hello world');

      final listRes = await tools.listDirectory('notes');
      expect(listRes.ok, isTrue);
      expect(listRes.output, contains('file:'));

      final escapeRes = await tools.readFile('../../etc/passwd');
      expect(escapeRes.ok, isFalse);
      expect(escapeRes.errorCode, 'POLICY_BLOCKED');

      final secretPathRes = await tools.writeFile('.env.local', 'API_KEY=123');
      expect(secretPathRes.ok, isFalse);
      expect(secretPathRes.errorCode, 'POLICY_BLOCKED');
    },
  );

  test(
    'blocks destructive commands, env dumps, and metadata endpoints in shell',
    () async {
      final envRes = await tools.runShell('printenv');
      expect(envRes.ok, isFalse);
      expect(envRes.errorCode, 'POLICY_BLOCKED');

      final metaRes = await tools.runShell(
        'curl http://169.254.169.254/latest/meta-data',
      );
      expect(metaRes.ok, isFalse);
      expect(metaRes.errorCode, 'POLICY_BLOCKED');

      final rmRes = await tools.runShell('rm -rf /');
      expect(rmRes.ok, isFalse);
      expect(rmRes.errorCode, 'POLICY_BLOCKED');

      final okRes = await tools.runShell('echo sandbox_ok');
      expect(okRes.ok, isTrue);
      expect(okRes.output, contains('sandbox_ok'));
    },
  );

  test('blocks loopback, RFC1918, and metadata hosts in web.fetch', () async {
    for (final blocked in [
      'http://127.0.0.1:8080/secret',
      'http://localhost/admin',
      'http://10.0.0.1/internal',
      'http://172.16.0.10/relay',
      'http://192.168.1.1/router',
      'http://169.254.169.254/latest/meta-data',
      'http://metadata.google.internal/computeMetadata/v1/',
    ]) {
      final res = await tools.webFetch(blocked);
      expect(res.ok, isFalse, reason: '$blocked must be blocked');
      expect(res.errorCode, 'SSRF_BLOCKED');
    }

    final schemeRes = await tools.webFetch('file:///etc/passwd');
    expect(schemeRes.ok, isFalse);
    expect(schemeRes.errorCode, 'POLICY_BLOCKED');

    // DNS rebinding to cloud metadata or RFC1918 must fail closed.
    final rebindTools = SandboxToolExecutor(
      workspaceRoot: tempDir.path,
      dnsLookup: (_) async => [InternetAddress('169.254.169.254')],
    );
    final rebindRes = await rebindTools.webFetch('https://rebind.example.com/');
    expect(rebindRes.ok, isFalse);
    expect(rebindRes.errorCode, 'SSRF_BLOCKED');

    final dnsFailTools = SandboxToolExecutor(
      workspaceRoot: tempDir.path,
      dnsLookup: (_) async => throw const SocketException('nxdomain'),
    );
    final dnsFailRes = await dnsFailTools.webFetch('https://nx.example.com/');
    expect(dnsFailRes.ok, isFalse);
    expect(dnsFailRes.errorCode, 'SSRF_BLOCKED');
  });
}
