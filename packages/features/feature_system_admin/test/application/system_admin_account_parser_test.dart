import 'package:feature_system_admin/src/application/system_admin_parsers.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('parseLinuxUserAccounts keeps login-capable accounts and status', () {
    const text = '''
root:x:0:0:root:/root:/usr/sbin/nologin
daemon:x:1:1:daemon:/usr/sbin:/usr/sbin/nologin
backup:x:50:50:backup:/var/backups:/bin/rbash
operator:x:1000:1000:Operator:/home/operator:/bin/bash
nobody:x:65534:65534:nobody:/nonexistent:/usr/sbin/nologin
sync:x:4:65534:sync:/bin:/bin/false
===STATUS===
root L
operator P
backup NP
''';

    final accounts = parseLinuxUserAccounts(text);

    expect(accounts.map((account) => account.username), [
      'root',
      'backup',
      'operator',
    ]);
    expect(accounts[0].uid, 0);
    expect(accounts[0].status, 'L');
    expect(accounts[0].shell, '/usr/sbin/nologin');
    expect(accounts[1].uid, 50);
    expect(accounts[1].status, 'NP');
    expect(accounts[1].homeDir, '/var/backups');
    expect(accounts[2].status, 'P');
    expect(accounts[2].gid, 1000);
    expect(accounts[2].shell, '/bin/bash');
  });

  test('parseLinuxUserAccounts uses Unknown when status output is absent', () {
    const text = 'svc:x:1001:1001:Service:/home/svc:/bin/sh\n';

    final accounts = parseLinuxUserAccounts(text);

    expect(accounts, hasLength(1));
    expect(accounts.single.username, 'svc');
    expect(accounts.single.status, 'Unknown');
  });
}
