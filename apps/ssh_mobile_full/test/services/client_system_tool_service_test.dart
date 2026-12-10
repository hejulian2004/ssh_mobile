import 'package:cross_file/cross_file.dart';
import 'package:feature_ai/feature_ai.dart' as ai;
import 'package:feature_sftp/feature_sftp.dart' show SftpService;
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:ssh_mobile/services/app_log_service.dart';
import 'package:ssh_mobile/services/client_system_tool_service.dart';

void _setChannelHandler(
  MethodChannel channel,
  Future<Object?>? Function(MethodCall call)? handler,
) {
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(channel, handler);
}

/// 文件选择上限与实现同源（`SftpService.maxUploadBytes`），测试不另造数字。
const int _pickedFileLimitBytes = SftpService.maxUploadBytes;

/// 替 `FilePickerPlatform` 记账的假实现：只用于测试，不给生产类加注入缝隙。
/// 继承 `FilePickerPlatform` 才能通过 `PlatformInterface` 的 token 校验；基类对
/// 未实现的方法直接抛 `UnimplementedError`，所以这里只覆写被测代码真正调用的
/// `pickFile`，误用别的方法会立刻失败而不是静默返回假数据。
class _RecordingFilePickerPlatform extends FilePickerPlatform {
  _RecordingFilePickerPlatform(this._result);

  final PlatformFile? _result;
  int pickCalls = 0;

  @override
  Future<PlatformFile?> pickFile({
    String? dialogTitle,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Function(FilePickerStatus)? onFileLoading,
    int compressionQuality = 0,
    AndroidOptions androidOptions = const AndroidOptions(),
    DarwinOptions darwinOptions = const DarwinOptions(),
    WindowsOptions windowsOptions = const WindowsOptions(),
    LinuxOptions linuxOptions = const LinuxOptions(),
    WebOptions webOptions = const WebOptions(),
  }) async {
    pickCalls += 1;
    return _result;
  }
}

/// file_picker 13.x 的 `PlatformFile` 是抽象基类：大小由 `lengthSync`/`length` 报告，
/// `path` 由 `uri` 推导。测试用它分别构造「选择器报了大小」和「报不出大小」两种情形，
/// 并用 [readCalls] 直接断言有没有真的读字节。
final class _FakePickedFile extends PlatformFile {
  _FakePickedFile({
    required this.name,
    required List<int> bytes,
    required this.declaredLength,
    required this.localPath,
  }) : _bytes = Uint8List.fromList(bytes),
       uri = Uri.file(localPath);

  @override
  final String name;
  @override
  final Uri uri;
  final String localPath;

  /// `null` 表示选择器报不出大小。
  final int? declaredLength;
  final Uint8List _bytes;

  /// 生产代码真的读了几次字节。
  int readCalls = 0;

  @override
  XFile get xFile => XFile(uri.toFilePath(), name: name);

  @override
  int? lengthSync() => declaredLength;

  @override
  Future<int?> length() async => declaredLength;

  @override
  Future<Uint8List> readAsBytes() async {
    readCalls += 1;
    return _bytes;
  }

  @override
  Stream<Uint8List> readAsByteStream() async* {
    readCalls += 1;
    yield _bytes;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final service = ClientSystemToolService.instance;

  tearDown(() {
    AppLogService.instance.clear();
    debugDefaultTargetPlatformOverride = null;
  });

  test('permission status returns graceful non-Android fallback', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;

    final result = await service.getPermissionStatus();

    expect(result['execution'], 'client');
    expect(result['supportsBatteryOptimizationExemption'], isFalse);
    expect(result['note'], contains('Android-only'));
  });

  test(
    'permission status marks Android battery optimization support',
    () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;

      final result = await service.getPermissionStatus();

      expect(result['execution'], 'client');
      expect(result['supportsBatteryOptimizationExemption'], isTrue);
      expect(result.containsKey('ignoringBatteryOptimizations'), isTrue);
    },
  );

  test('reports client time and device information without server secrets', () {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;

    final time = service.getClientTime();
    final device = service.getClientDeviceInfo();

    expect(time['execution'], 'client');
    expect(time['target'], 'client_device');
    expect(time['nowLocal'], isA<String>());
    expect(time['nowUtc'], isA<String>());
    expect(time['timezoneOffset'], matches(RegExp(r'^[+-]\d{2}:\d{2}$')));
    expect(device['execution'], 'client');
    expect(device['target'], 'client_device');
    expect(device['dartOperatingSystem'], isA<String>());
    expect(device['numberOfProcessors'], greaterThanOrEqualTo(1));
    expect(device['supportsSystemAlarm'], isFalse);
  });

  test(
    'returns non-Android network, battery, and settings fallbacks',
    () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;

      final network = await service.getNetworkInfo();
      final battery = await service.getBatteryStatus();
      final settings = await service.openAppSettings();

      expect(network['supported'], isFalse);
      expect(network['note'], contains('Android'));
      expect(battery['supported'], isFalse);
      expect(battery['note'], contains('Android'));
      expect(settings['supported'], isFalse);
      expect(settings['opened'], isFalse);
    },
  );

  test(
    'updates clipboard and exposes log counts and deletion results',
    () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      AppLogService.instance.clear();
      AppLogService.instance.info('client tool info');
      AppLogService.instance.error('client tool error');

      final clipboard = await service.setClipboard('hello');
      final counts = await service.getLogCounts();
      final deleted = await service.deleteLogEntries(<int>[999999]);

      expect(clipboard['updated'], isTrue);
      expect(clipboard['textLength'], 5);
      expect(counts['counts'], containsPair('info', greaterThanOrEqualTo(1)));
      expect(deleted['deleted'], 0);

      final cleared = await service.clearLogs();
      expect(cleared['cleared'], greaterThanOrEqualTo(2));
      expect(cleared['remaining'], 0);
    },
  );

  test('schedules, lists, and cancels an in-app alarm on desktop', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;

    final alarm = await service.setAlarm(
      const ai.ClientSystemAlarmRequest(
        schedule: ai.ClientSystemAlarmSchedule(delaySeconds: 90),
        label: '  check later  ',
        useSystemAlarm: false,
      ),
    );
    expect(alarm['alarmId'], startsWith('client_alarm_'));
    expect(alarm['label'], 'check later');
    expect(alarm['localReminder'], containsPair('scheduled', isTrue));
    expect(alarm['systemAlarm'], containsPair('requested', isFalse));

    final listed = await service.listAlarms();
    expect(
      (listed['alarms'] as List<dynamic>)
          .cast<Map<String, dynamic>>()
          .single['alarmId'],
      alarm['alarmId'],
    );

    final cancelled = await service.cancelAlarm(alarm['alarmId']! as String);
    expect(cancelled['cancelled'], isTrue);
    expect((await service.listAlarms())['alarms'], isEmpty);
    final missing = await service.cancelAlarm('missing-alarm');
    expect(missing['cancelled'], isFalse);
  });

  test('validates alarm trigger formats and delay bounds', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;

    final clockAlarm = await service.setAlarm(
      const ai.ClientSystemAlarmRequest(
        schedule: ai.ClientSystemAlarmSchedule(triggerAt: '23:59:59'),
        useSystemAlarm: false,
      ),
    );
    expect(clockAlarm['fireAtLocal'], isA<String>());
    await service.cancelAlarm(clockAlarm['alarmId']! as String);

    final isoAlarm = await service.setAlarm(
      ai.ClientSystemAlarmRequest(
        schedule: ai.ClientSystemAlarmSchedule(
          triggerAt: DateTime.now()
              .add(const Duration(minutes: 2))
              .toIso8601String(),
        ),
        useSystemAlarm: false,
      ),
    );
    expect(isoAlarm['secondsUntilFire'], greaterThan(0));
    await service.cancelAlarm(isoAlarm['alarmId']! as String);

    await expectLater(
      service.setAlarm(
        const ai.ClientSystemAlarmRequest(
          schedule: ai.ClientSystemAlarmSchedule(triggerAt: 'not-a-time'),
          useSystemAlarm: false,
        ),
      ),
      throwsA(isA<StateError>()),
    );
    await expectLater(
      service.setAlarm(
        const ai.ClientSystemAlarmRequest(
          schedule: ai.ClientSystemAlarmSchedule(delaySeconds: 0),
          useSystemAlarm: false,
        ),
      ),
      throwsA(isA<StateError>()),
    );
  });

  test(
    'file picker operations propagate the platform cancellation/error',
    () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;

      await expectLater(
        service.saveBytesToFile(fileName: 'client.txt', bytes: <int>[1, 2, 3]),
        throwsA(anything),
      );
      await expectLater(
        service.pickFile(allowedExtensions: const <String>['txt']),
        throwsA(anything),
      );
    },
  );

  test('pickFile rejects an oversized pick before reading any bytes', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    final original = FilePickerPlatform.instance;
    addTearDown(() => FilePickerPlatform.instance = original);

    final picked = _FakePickedFile(
      name: 'huge.bin',
      bytes: const <int>[0],
      declaredLength: _pickedFileLimitBytes + 1,
      localPath: '/picker-test/huge.bin',
    );
    FilePickerPlatform.instance = _RecordingFilePickerPlatform(picked);

    await expectLater(
      service.pickFile(allowedExtensions: const <String>['bin']),
      throwsA(
        isA<StateError>().having(
          (error) => error.message,
          'message',
          contains('too large'),
        ),
      ),
    );
    // 读前就拒绝：一个字节都不许读——这正是这条优化要守住的性质。
    expect(picked.readCalls, 0);
  });

  test(
    'pickFile keeps reading at the limit and when the size is unknown',
    () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      final original = FilePickerPlatform.instance;
      addTearDown(() => FilePickerPlatform.instance = original);

      final localPath = Uri.file('/picker-test/small.bin').toFilePath();
      // 上限本身不是"超限"（严格大于才拒绝）；选择器报不出大小（null）时不臆断。
      // 两种情况都必须照常把内容读回来。
      for (final declaredLength in <int?>[_pickedFileLimitBytes, null]) {
        final picked = _FakePickedFile(
          name: 'small.bin',
          bytes: const <int>[1, 2, 3],
          declaredLength: declaredLength,
          localPath: localPath,
        );
        FilePickerPlatform.instance = _RecordingFilePickerPlatform(picked);

        final result = await service.pickFile(
          allowedExtensions: const <String>['bin'],
        );
        expect(result, isNotNull, reason: 'declaredLength=$declaredLength');
        expect(result!.name, 'small.bin');
        expect(result.bytes, const <int>[1, 2, 3]);
        expect(result.localPath, localPath);
        expect(picked.readCalls, 1, reason: '上限处与大小未知都要真的读取');
      }
    },
  );

  test(
    'uses Android channel results for device status and system alarms',
    () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      final systemChannel = const MethodChannel('ssh_mobile/client_system');
      final permissionChannel = const MethodChannel(
        'flutter.baseflow.com/permissions/methods',
      );
      final powerChannel = const MethodChannel('ssh_mobile/power');
      final notificationsChannel = const MethodChannel(
        'dexterous.com/flutter/local_notifications',
      );
      addTearDown(() {
        _setChannelHandler(systemChannel, null);
        _setChannelHandler(permissionChannel, null);
        _setChannelHandler(powerChannel, null);
        _setChannelHandler(notificationsChannel, null);
      });

      _setChannelHandler(systemChannel, (call) async {
        switch (call.method) {
          case 'getNetworkInfo':
            return <String, dynamic>{'type': 'wifi', 'connected': true};
          case 'getBatteryStatus':
            return <String, dynamic>{'level': 88};
          case 'openAppSettings':
            return true;
          case 'setSystemAlarm':
            return true;
          default:
            return null;
        }
      });
      _setChannelHandler(permissionChannel, (call) async {
        switch (call.method) {
          case 'checkPermissionStatus':
            return 1;
          case 'requestPermissions':
            return <int, int>{17: 1};
          default:
            return null;
        }
      });
      _setChannelHandler(powerChannel, (call) async {
        if (call.method == 'isIgnoringBatteryOptimizations') return true;
        return null;
      });
      _setChannelHandler(notificationsChannel, (call) async {
        if (call.method == 'initialize') return true;
        return null;
      });
      AndroidFlutterLocalNotificationsPlugin.registerWith();

      final network = await service.getNetworkInfo();
      final battery = await service.getBatteryStatus();
      final settings = await service.openAppSettings();
      final permissions = await service.getPermissionStatus();
      final alarm = await service.setAlarm(
        const ai.ClientSystemAlarmRequest(
          schedule: ai.ClientSystemAlarmSchedule(delaySeconds: 30),
          label: 'android check',
        ),
      );

      expect(network['supported'], isTrue);
      expect(network['connected'], isTrue);
      expect(battery['level'], 88);
      expect(settings['opened'], isTrue);
      expect(permissions['notificationGranted'], isTrue);
      expect(permissions['ignoringBatteryOptimizations'], isTrue);
      expect(alarm['systemAlarm'], containsPair('scheduled', isTrue));
      await service.cancelAlarm(alarm['alarmId']! as String);
    },
  );

  test('returns stable error payloads when Android channels fail', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    final systemChannel = const MethodChannel('ssh_mobile/client_system');
    final permissionChannel = const MethodChannel(
      'flutter.baseflow.com/permissions/methods',
    );
    final powerChannel = const MethodChannel('ssh_mobile/power');
    addTearDown(() {
      _setChannelHandler(systemChannel, null);
      _setChannelHandler(permissionChannel, null);
      _setChannelHandler(powerChannel, null);
    });

    _setChannelHandler(systemChannel, (call) async {
      throw PlatformException(code: 'unavailable', message: call.method);
    });
    _setChannelHandler(permissionChannel, (call) async {
      throw PlatformException(code: 'denied', message: call.method);
    });
    _setChannelHandler(powerChannel, (call) async {
      throw PlatformException(code: 'denied', message: call.method);
    });

    final network = await service.getNetworkInfo();
    final battery = await service.getBatteryStatus();
    final settings = await service.openAppSettings();
    final permissions = await service.getPermissionStatus();

    expect(network['error'], contains('unavailable'));
    expect(battery['error'], contains('unavailable'));
    expect(settings['opened'], isFalse);
    expect(settings['error'], contains('unavailable'));
    expect(permissions['notificationPermission'], 'denied');
    expect(permissions['notificationGranted'], isFalse);
    expect(permissions['ignoringBatteryOptimizations'], isFalse);
  });

  test(
    'queryLogs filters, limits, truncates, and returns redacted entries',
    () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      AppLogService.instance.clear();
      AppLogService.instance.warning('older warning');
      AppLogService.instance.warning('latest warning password=secret-token');
      AppLogService.instance.info('info entry password=ignore-me');

      final result = await service.queryLogs(
        level: 'warning',
        contains: 'warning',
        limit: 1,
      );
      final entries = result['entries'] as List<dynamic>;
      final first = entries.single as Map<String, dynamic>;

      expect(result['matched'], 2);
      expect(result['truncated'], isTrue);
      expect(first['message'], contains('latest warning'));
      expect(first['message'], contains('[REDACTED]'));
      expect(first['message'], isNot(contains('secret-token')));
      expect(result['note'], contains('redacted'));
    },
  );
}
