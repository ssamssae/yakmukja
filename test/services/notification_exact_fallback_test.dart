import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yakmukja/models/medicine.dart';
import 'package:yakmukja/services/notification_service.dart';

import '../support/fake_notification_center.dart';

/// 안드로이드에서 정확한 알람이 막히면 덜 정확한 예약으로 다시 건다. (T-261208-015)
/// iOS 와, 권한이 있는 안드로이드는 지금과 같다.
Medicine med(
  String name,
  List<List<int>> times, {
  List<int>? weekdays,
  DateTime? endDate,
}) => Medicine(
  name: name,
  dosage: '1알',
  times: [for (final t in times) DoseTime(hour: t[0], minute: t[1])],
  memo: '',
  createdAt: DateTime(2026, 11, 1),
  weekdays: weekdays,
  endDate: endDate,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late FakeNotificationCenter center;

  // 한 번 울리는 알림은 시계보다 뒤여야 기기가 받아 준다.
  final now = DateTime(2099, 1, 5, 7, 0);

  List<Medicine> threeKinds() => [
    med('혈압약', [
      [8, 0],
    ]),
    med(
      '골다공증약',
      [
        [9, 30],
      ],
      weekdays: const [3],
    ),
    med('항생제', [
      [11, 0],
    ], endDate: DateTime(2099, 1, 5)),
  ];

  int dailyId(int hour, int minute) =>
      DoseSlot(hour: hour, minute: minute, weekday: 0, count: 1).id;

  int weeklyId(int hour, int minute, int weekday) =>
      DoseSlot(hour: hour, minute: minute, weekday: weekday, count: 1).id;

  int onceId(int hour, int minute) => DoseSlot(
    hour: hour,
    minute: minute,
    weekday: now.weekday,
    count: 1,
    date: DateTime(now.year, now.month, now.day),
  ).id;

  List<({int id, String? mode, String payload})> callsFor(int id) => [
    for (final call in center.zonedScheduleCalls)
      if (call.id == id) call,
  ];

  setUp(() {
    NotificationService.resetForTest();
    NotificationService.clock = () => now;
  });

  tearDown(() {
    center.uninstall();
    NotificationService.resetForTest();
  });

  Future<void> boot(TargetPlatform platform) async {
    center = FakeNotificationCenter()..install(platform);
    await NotificationService.init();
  }

  test('① 안드로이드: 정확한 알람이 거절되면 매일·요일·한 번은 덜 정확한 예약으로 남는다', () async {
    await boot(TargetPlatform.android);
    center.exactAlarmsDenied = true;

    await NotificationService.syncAll(threeKinds());

    final expected = <int, String>{
      dailyId(8, 0): 'dose:08:00',
      weeklyId(9, 30, 3): 'dose:09:30',
      onceId(11, 0): 'dose:11:00',
    };
    for (final entry in expected.entries) {
      final calls = callsFor(entry.key);
      expect(calls.map((call) => call.mode).toList(), [
        'exactAllowWhileIdle',
        'inexactAllowWhileIdle',
      ]);
      expect(calls.map((call) => call.payload).toSet(), {entry.value});
      final stored = center.pending[entry.key];
      expect(stored, isNotNull);
      expect(stored!.payload, entry.value);
      expect(
        stored.platformSpecifics?['scheduleMode'],
        'inexactAllowWhileIdle',
      );
    }
    expect(center.alarms, contains('매일 08:00 드실 약이 있어요.'));
    expect(center.alarms, contains('수 09:30 드실 약이 있어요.'));
    expect(center.onceAlarms, ['2099-01-05 11:00 드실 약이 있어요.']);
    expect(center.followUps, isNotEmpty);
    for (final followUp in center.followUps.values) {
      expect(
        followUp.platformSpecifics?['scheduleMode'],
        'inexactAllowWhileIdle',
      );
    }
  });

  test('② 안드로이드: 정확한 알람이 되면 정확한 예약 하나만 남는다', () async {
    await boot(TargetPlatform.android);

    await NotificationService.syncAll(threeKinds());

    final ids = [dailyId(8, 0), weeklyId(9, 30, 3), onceId(11, 0)];
    for (final id in ids) {
      expect(callsFor(id).map((call) => call.mode).toList(), [
        'exactAllowWhileIdle',
      ]);
      expect(
        center.pending[id]?.platformSpecifics?['scheduleMode'],
        'exactAllowWhileIdle',
      );
    }
    expect(center.alarms, contains('매일 08:00 드실 약이 있어요.'));
    expect(center.alarms, contains('수 09:30 드실 약이 있어요.'));
    expect(center.onceAlarms, ['2099-01-05 11:00 드실 약이 있어요.']);
    for (final entry in center.followUps.entries) {
      expect(callsFor(entry.key).map((call) => call.mode).toList(), [
        'exactAllowWhileIdle',
      ]);
    }
  });

  test('③ 안드로이드: 덜 정확한 예약도 실패하면 그 시각만 빠지고 다음 시각은 걸린다', () async {
    await boot(TargetPlatform.android);
    center.exactAlarmsDenied = true;
    final failedId = dailyId(8, 0);
    final keptId = dailyId(21, 30);
    center.failScheduleIds.add(failedId);
    final logs = <String>[];
    final previous = debugPrint;
    debugPrint = (String? message, {int? wrapWidth}) {
      logs.add(message ?? '');
    };

    try {
      await NotificationService.syncAll([
        med('혈압약', [
          [8, 0],
          [21, 30],
        ]),
      ]);
    } finally {
      debugPrint = previous;
    }

    expect(callsFor(failedId).map((call) => call.mode).toList(), [
      'exactAllowWhileIdle',
      'inexactAllowWhileIdle',
    ]);
    expect(center.pending.containsKey(failedId), isFalse);
    expect(callsFor(keptId).map((call) => call.mode).toList(), [
      'exactAllowWhileIdle',
      'inexactAllowWhileIdle',
    ]);
    expect(
      center.pending[keptId]?.platformSpecifics?['scheduleMode'],
      'inexactAllowWhileIdle',
    );
    expect(center.alarms, isNot(contains('매일 08:00 드실 약이 있어요.')));
    expect(center.alarms, contains('매일 21:30 드실 약이 있어요.'));
    expect(
      logs.join('\n'),
      contains('[NotificationService.syncAll] slot $failedId failed:'),
    );
  });

  test('④ iOS: 정확한 알람 거절 흉내를 켜도 예약은 한 번이고 그대로다', () async {
    await boot(TargetPlatform.iOS);
    center.exactAlarmsDenied = true;

    await NotificationService.syncAll(threeKinds());

    final ids = [dailyId(8, 0), weeklyId(9, 30, 3), onceId(11, 0)];
    for (final id in ids) {
      final calls = callsFor(id);
      expect(calls, hasLength(1));
      expect(calls.single.mode, isNull);
      expect(center.pending.containsKey(id), isTrue);
    }
    expect(center.alarms, contains('매일 08:00 드실 약이 있어요.'));
    expect(center.alarms, contains('수 09:30 드실 약이 있어요.'));
    expect(center.onceAlarms, ['2099-01-05 11:00 드실 약이 있어요.']);
    expect(
      center.zonedScheduleCalls.map((call) => call.mode),
      isNot(contains('inexactAllowWhileIdle')),
    );
  });

  test('안드로이드: 다른 예외는 다시 걸지 않고 그 시각만 빠진다', () async {
    await boot(TargetPlatform.android);
    final failedId = dailyId(8, 0);
    final keptId = dailyId(21, 30);
    center.failScheduleIds.add(failedId);

    await NotificationService.syncAll([
      med('혈압약', [
        [8, 0],
        [21, 30],
      ]),
    ]);

    expect(callsFor(failedId).map((call) => call.mode).toList(), [
      'exactAllowWhileIdle',
    ]);
    expect(center.pending.containsKey(failedId), isFalse);
    expect(callsFor(keptId).map((call) => call.mode).toList(), [
      'exactAllowWhileIdle',
    ]);
    expect(center.alarms, contains('매일 21:30 드실 약이 있어요.'));
    expect(center.alarms, isNot(contains('매일 08:00 드실 약이 있어요.')));
  });
}
