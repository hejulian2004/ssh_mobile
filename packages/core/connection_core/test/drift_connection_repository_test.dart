import 'package:connection_core/connection_core.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late ConnectionDatabase database;
  late DriftConnectionRepository repository;

  setUp(() {
    database = ConnectionDatabase.forTesting(NativeDatabase.memory());
    repository = DriftConnectionRepository(database: database);
  });

  tearDown(() => database.dispose());

  test(
    'CRUD persists structure but never persists password or private key',
    () async {
      final source = _connection(
        id: 'server-1',
        password: 'secret-password',
        privateKey: 'secret-private-key',
      );

      await repository.addConnection(source);
      expect(repository.connections.single.password, isNull);
      expect(repository.connections.single.privateKey, isNull);

      final row = await database.select(database.connectionTable).getSingle();
      expect(row.id, 'server-1');
      expect(row.host, 'server-1.example.com');

      await repository.updateConnection(
        source.copyWith(name: 'Updated', host: 'updated.example.com'),
      );
      expect(repository.getConnection('server-1')?.name, 'Updated');
      expect(repository.getConnection('server-1')?.host, 'updated.example.com');

      await repository.deleteConnection('server-1');
      expect(repository.connections, isEmpty);
      expect(await database.select(database.connectionTable).get(), isEmpty);
    },
  );

  test('concurrent additions are serialized and reorder is durable', () async {
    await Future.wait([
      repository.addConnection(_connection(id: 'server-a')),
      repository.addConnection(_connection(id: 'server-b')),
      repository.addConnection(_connection(id: 'server-c')),
    ]);
    expect(repository.connections.map((item) => item.id), [
      'server-a',
      'server-b',
      'server-c',
    ]);

    await repository.reorderConnections(0, 2);
    expect(repository.connections.map((item) => item.id), [
      'server-b',
      'server-c',
      'server-a',
    ]);

    final reloaded = await repository.loadConnections();
    expect(reloaded.map((item) => item.id), [
      'server-b',
      'server-c',
      'server-a',
    ]);
  });

  test('Host Key trust updates only the selected connection', () async {
    await repository.addConnection(_connection(id: 'server-a'));
    await repository.addConnection(_connection(id: 'server-b'));

    await repository.trustHostKey(
      'server-b',
      algorithm: 'ssh-ed25519',
      fingerprint: 'SHA256:trusted',
      trustedAt: DateTime.utc(2040),
    );

    expect(repository.getConnection('server-a')?.hostKeyFingerprint, isNull);
    expect(
      repository.getConnection('server-b')?.hostKeyFingerprint,
      'SHA256:trusted',
    );
    expect(
      repository.getConnection('server-b')?.hostKeyAlgorithm,
      'ssh-ed25519',
    );
  });

  test('批量删除只广播一次目录变更', () async {
    // 旧实现按 id 逐条 deleteConnection，每条一个 DELETE：目录订阅者会被叫醒 N 次，
    // 每次都重建一份快照。合并为单事务里的批量删除后，观察到的广播必须只有一次，
    // 并且最终快照与内存/数据库一致——不允许"删了一半"的中间态被当成最终态投递。
    await repository.addConnection(_connection(id: 'server-a'));
    await repository.addConnection(_connection(id: 'server-b'));
    await repository.addConnection(_connection(id: 'server-c'));

    final snapshots = <List<String>>[];
    final subscription = repository.watchConnections().listen(
      (items) => snapshots.add(items.map((item) => item.id).toList()),
    );
    await _settle();
    expect(snapshots, hasLength(1), reason: '订阅时先收到一次当前快照');

    await repository.deleteConnections(['server-b', 'server-c']);
    await _settle();

    expect(snapshots, hasLength(2), reason: '两次删除合并为一次目录广播');
    expect(snapshots.last, <String>['server-a']);
    expect(repository.connections.map((item) => item.id), <String>['server-a']);
    expect(
      (await repository.loadConnections()).map((item) => item.id),
      <String>['server-a'],
    );

    await subscription.cancel();
  });

  test('missing CRUD targets fail explicitly', () async {
    await repository.initialize();
    await expectLater(
      repository.updateConnection(_connection(id: 'missing')),
      throwsStateError,
    );
    expect(repository.getConnection('missing'), isNull);
  });

  test('all repository boundaries reject non-canonical ids', () async {
    final mutable = _connection(id: 'server-a')..id = ' server-a ';

    await expectLater(repository.addConnection(mutable), throwsArgumentError);
    expect(() => repository.getConnection(' server-a '), throwsArgumentError);
    await expectLater(
      repository.deleteConnection(' server-a '),
      throwsArgumentError,
    );
    await expectLater(
      repository.deleteConnections(['server-a', ' server-b ']),
      throwsArgumentError,
    );
    await expectLater(
      repository.trustHostKey(
        ' server-a ',
        algorithm: 'ssh-ed25519',
        fingerprint: 'SHA256:trusted',
        trustedAt: DateTime.utc(2040),
      ),
      throwsArgumentError,
    );
    expect(repository.connections, isEmpty);
  });

  test('null fingerprint clears host-key trust for compensation', () async {
    await repository.addConnection(_connection(id: 'server-a'));
    await repository.trustHostKey(
      'server-a',
      algorithm: 'ssh-ed25519',
      fingerprint: 'SHA256:trusted',
      trustedAt: DateTime.utc(2040),
    );

    await repository.trustHostKey(
      'server-a',
      algorithm: null,
      fingerprint: null,
      trustedAt: null,
    );

    final connection = repository.getConnection('server-a');
    expect(connection?.hostKeyAlgorithm, isNull);
    expect(connection?.hostKeyFingerprint, isNull);
    expect(connection?.hostKeyTrustedAt, isNull);
  });
}

ConnectionConfig _connection({
  required String id,
  String? password,
  String? privateKey,
}) {
  return ConnectionConfig(
      id: id,
      name: id,
      host: '$id.example.com',
      username: 'tester',
    )
    ..password = password
    ..privateKey = privateKey;
}

/// 让 drift 的查询流把已提交的事务投递给订阅者（多轮事件循环，避免只排一个
/// microtask 时流还没跑完重查）。
Future<void> _settle() async {
  for (var attempt = 0; attempt < 10; attempt++) {
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
}
