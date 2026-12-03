import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:yakmukja/main.dart';
import 'package:yakmukja/models/medicine.dart';
import 'package:yakmukja/services/notification_service.dart';

import '../support/fake_notification_center.dart';

/// 집중 모드에서도 보이는 약 알림(Time Sensitive)과, 체크하지 않은 약 시각의
/// 10분 뒤·20분 뒤 자동 다시 알림. (T-261202-110)
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final day = DateTime(2099, 6, 15);
  DateTime at(int hour, int minute, {int plusDays = 0}) =>
      DateTime(day.year, day.month, day.day + plusDays, hour, minute);

  Medicine med(
    String name,
    int hour,
    int minute, {
    List<int>? weekdays,
    DateTime? endDate,
    DateTime? deletedAt,
    List<String>? takenRecords,
  }) => Medicine(
    name: name,
    dosage: '1알',
    times: [DoseTime(hour: hour, minute: minute)],
    memo: '',
    createdAt: DateTime(2026, 11, 1),
    weekdays: weekdays,
    endDate: endDate,
    deletedAt: deletedAt,
    takenRecords: takenRecords,
  );

  String taken(DateTime d, int hour, int minute) =>
      Medicine.recordKey(d, hour, minute);

  List<String> describe(List<FollowUp> followUps) {
    String two(int n) => n.toString().padLeft(2, '0');
    return [
      for (final f in followUps)
        '${f.at.month}/${f.at.day} ${two(f.at.hour)}:${two(f.at.minute)} '
            '←${two(f.hour)}:${two(f.minute)} #${f.round} ${f.body}',
    ];
  }

  group('planFollowUps — 계산만', () {
    test('체크하지 않은 시각은 오늘·내일 10분 뒤·20분 뒤에 다시 알린다', () {
      final plan = NotificationService.planFollowUps([
        med('혈압약', 8, 0),
      ], now: at(7, 0));

      expect(describe(plan), [
        '6/15 08:10 ←08:00 #1 드실 약이 있어요.',
        '6/15 08:20 ←08:00 #2 드실 약이 있어요.',
        '6/16 08:10 ←08:00 #1 드실 약이 있어요.',
        '6/16 08:20 ←08:00 #2 드실 약이 있어요.',
      ]);
      expect(NotificationService.followUpMinutes, [10, 20]);
    });

    test('오늘 체크한 시각은 오늘 다시 알리지 않는다(내일 것은 남는다)', () {
      final plan = NotificationService.planFollowUps([
        med('혈압약', 8, 0, takenRecords: [taken(day, 8, 0)]),
      ], now: at(7, 0));

      expect(describe(plan), [
        '6/16 08:10 ←08:00 #1 드실 약이 있어요.',
        '6/16 08:20 ←08:00 #2 드실 약이 있어요.',
      ]);
    });

    test('같은 시각 약 일부만 체크하면 남은 개수를 말한다', () {
      final none = NotificationService.planFollowUps([
        med('혈압약', 8, 0),
        med('비타민', 8, 0),
        med('오메가', 8, 0),
      ], now: at(8, 5));
      expect(none.first.body, '드실 약이 3개 있어요.');

      final some = NotificationService.planFollowUps([
        med('혈압약', 8, 0, takenRecords: [taken(day, 8, 0)]),
        med('비타민', 8, 0, takenRecords: [taken(day, 8, 0)]),
        med('오메가', 8, 0),
      ], now: at(8, 5));
      expect(describe(some).first, '6/15 08:10 ←08:00 #1 드실 약이 있어요.');
    });

    test('이미 지난 다시 알림은 빼고, 아직 안 지난 20분 뒤만 남긴다', () {
      final plan = NotificationService.planFollowUps([
        med('혈압약', 8, 0),
      ], now: at(8, 15));

      expect(describe(plan).first, '6/15 08:20 ←08:00 #2 드실 약이 있어요.');
      expect(plan.where((f) => f.doseDay == day), hasLength(1));
    });

    test('밤 늦은 약의 다시 알림은 자정을 넘어 다음 날에 울린다', () {
      final before = NotificationService.planFollowUps([
        med('수면제', 23, 50),
      ], now: at(23, 55));
      expect(describe(before).take(2).toList(), [
        '6/16 00:00 ←23:50 #1 드실 약이 있어요.',
        '6/16 00:10 ←23:50 #2 드실 약이 있어요.',
      ]);
      expect(before.first.doseDay, day);

      // 자정이 지난 뒤 앱을 열어도 어제 약 시각의 남은 다시 알림을 건다.
      final after = NotificationService.planFollowUps([
        med('수면제', 23, 50),
      ], now: at(0, 5, plusDays: 1));
      expect(describe(after).first, '6/16 00:10 ←23:50 #2 드실 약이 있어요.');
      expect(after.first.doseDay, day);

      // 어제 약을 체크했으면 걸지 않는다.
      final takenYesterday = NotificationService.planFollowUps([
        med('수면제', 23, 50, takenRecords: [taken(day, 23, 50)]),
      ], now: at(0, 5, plusDays: 1));
      expect(takenYesterday.where((f) => f.doseDay == day), isEmpty);
    });

    test('휴지통 약·끝난 약·먹지 않는 요일은 다시 알리지 않는다', () {
      final tomorrowWeekday = at(0, 0, plusDays: 1).weekday;
      final plan = NotificationService.planFollowUps([
        med('지운 약', 8, 0, deletedAt: DateTime(2099, 6, 1)),
        med('끝난 약', 9, 0, endDate: DateTime(2099, 6, 14)),
        med('내일만', 10, 0, weekdays: [tomorrowWeekday]),
      ], now: at(7, 0));

      expect(describe(plan), [
        '6/16 10:10 ←10:00 #1 드실 약이 있어요.',
        '6/16 10:20 ←10:00 #2 드실 약이 있어요.',
      ]);
    });

    test('가까운 것부터 limit 건까지만', () {
      final plan = NotificationService.planFollowUps(
        [med('A', 8, 0), med('B', 12, 0), med('C', 18, 0)],
        now: at(7, 0),
        limit: 3,
      );

      expect(describe(plan), [
        '6/15 08:10 ←08:00 #1 드실 약이 있어요.',
        '6/15 08:20 ←08:00 #2 드실 약이 있어요.',
        '6/15 12:10 ←12:00 #1 드실 약이 있어요.',
      ]);
      expect(
        NotificationService.planFollowUps(
          [med('A', 8, 0)],
          now: at(7, 0),
          limit: 0,
        ),
        isEmpty,
      );
    });

    test('id 는 날짜·시각·차례마다 다르고 다른 알림 id 대와 겹치지 않으며 2^27 미만이다', () {
      final ids = <int>{};
      for (var plusDays = 0; plusDays < 1000; plusDays += 37) {
        for (final minuteOfDay in [0, 1, 719, 1439]) {
          for (final round in [1, 2]) {
            final f = FollowUp(
              doseDay: DateTime(day.year, day.month, day.day + plusDays),
              hour: minuteOfDay ~/ 60,
              minute: minuteOfDay % 60,
              round: round,
              at: day,
              count: 1,
            );
            expect(ids.add(f.id), isTrue);
            expect(f.id, greaterThanOrEqualTo(3000000));
            expect(f.id, lessThan(6000000));
            expect(f.id, lessThan(1 << 27));
            expect(FakeNotificationCenter.isFollowUpId(f.id), isTrue);
          }
        }
      }
      // 약 시각 알림(되풀이 90만 대·한 번 100만~244만 대)·미루기(80만 대)는 다시 알림이 아니다.
      expect(FakeNotificationCenter.isFollowUpId(914397), isFalse);
      const lastOneOffId = 1000000 + 999 * 1440 + 1439;
      expect(FakeNotificationCenter.isFollowUpId(lastOneOffId), isFalse);
      expect(FakeNotificationCenter.isFollowUpId(801439), isFalse);
    });
  });

  group('기기에 거는 다시 알림', () {
    late FakeNotificationCenter center;
    late Box<Medicine> box;

    setUpAll(() async {
      Hive.init(Directory.systemTemp.path);
      if (!Hive.isAdapterRegistered(0)) Hive.registerAdapter(MedicineAdapter());
      if (!Hive.isAdapterRegistered(1)) {
        Hive.registerAdapter(DoseTimeAdapter());
      }
      box = await Hive.openBox<Medicine>(medicineBoxName, bytes: Uint8List(0));
    });

    setUp(() async {
      NotificationService.resetForTest();
      await box.clear();
      center = FakeNotificationCenter();
    });

    tearDown(() {
      center.uninstall();
      NotificationService.resetForTest();
    });

    tearDownAll(() async {
      await box.close();
    });

    late DateTime now;

    Future<void> boot(TargetPlatform platform, DateTime start) async {
      center = FakeNotificationCenter()..install(platform);
      now = start;
      NotificationService.clock = () => now;
      await NotificationService.initAndSync(
        () => box.values,
        changes: box.watch(),
      );
      await NotificationService.settleSyncForTest();
    }

    /// 상자 변경 신호가 닿고, 줄 선 맞추기가 끝날 때까지.
    Future<void> settle() async {
      await pumpEventQueue();
      await NotificationService.settleSyncForTest();
    }

    int followUpId(int hour, int minute, int round, {int plusDays = 0}) =>
        FollowUp(
          doseDay: DateTime(day.year, day.month, day.day + plusDays),
          hour: hour,
          minute: minute,
          round: round,
          at: day,
          count: 1,
        ).id;

    test('iOS 약 알림·다시 알림은 Time Sensitive 로 건다(집중 모드에서도 보임)', () async {
      await box.add(med('혈압약', 8, 0));
      await boot(TargetPlatform.iOS, at(7, 0));

      final all = [...center.pending.values, ...center.followUps.values];
      expect(center.pending, isNotEmpty);
      expect(center.followUps, isNotEmpty);
      for (final alarm in all) {
        expect(
          alarm.platformSpecifics?['interruptionLevel'],
          InterruptionLevel.timeSensitive.index,
        );
        expect(alarm.platformSpecifics?['categoryIdentifier'], 'dose_v1');
      }
    });

    test('앱을 켜면 체크하지 않은 시각의 다시 알림을 함께 건다', () async {
      await box.add(med('혈압약', 8, 0));
      await boot(TargetPlatform.iOS, at(7, 0));

      expect(center.alarms, ['매일 08:00 드실 약이 있어요.']);
      expect(center.followUpAlarms, [
        '2099-06-15 08:10 dose:08:00 드실 약이 있어요.',
        '2099-06-15 08:20 dose:08:00 드실 약이 있어요.',
        '2099-06-16 08:10 dose:08:00 드실 약이 있어요.',
        '2099-06-16 08:20 dose:08:00 드실 약이 있어요.',
      ]);
      for (final alarm in center.followUps.values) {
        expect(alarm.once, isTrue);
      }
    });

    test('안드로이드 다시 알림도 「먹었어요」 단추를 단다', () async {
      await box.add(med('혈압약', 8, 0));
      await boot(TargetPlatform.android, at(7, 0));

      expect(center.followUps, hasLength(4));
      for (final alarm in center.followUps.values) {
        final actions = alarm.platformSpecifics?['actions'] as List<dynamic>;
        expect((actions[0] as Map)['id'], 'take');
      }
    });

    test('알림의 「먹었어요」를 누르면 그 시각의 오늘 다시 알림을 지운다', () async {
      await box.add(med('혈압약', 8, 0));
      await boot(TargetPlatform.iOS, at(8, 0));
      now = at(8, 5);

      await center.deliverResponse(
        notificationResponseType: 1,
        actionId: 'take',
        payload: 'dose:08:00',
      );
      await NotificationService.settleSyncForTest();

      expect(box.values.single.takenRecords, [taken(day, 8, 0)]);
      expect(center.followUpAlarms, [
        '2099-06-16 08:10 dose:08:00 드실 약이 있어요.',
        '2099-06-16 08:20 dose:08:00 드실 약이 있어요.',
      ]);
      expect(
        center.cancelledIds,
        containsAll([followUpId(8, 0, 1), followUpId(8, 0, 2)]),
      );
      // 약 시각 알림은 그대로다.
      expect(center.alarms, ['매일 08:00 드실 약이 있어요.']);
    });

    test('홈에서 체크하면 다시 알림을 지우고, 체크를 풀면 다시 건다', () async {
      await box.add(med('혈압약', 8, 0));
      await boot(TargetPlatform.iOS, at(8, 0));
      now = at(8, 3);

      final medicine = box.values.single;
      medicine.markTakenOn(day, DoseTime(hour: 8, minute: 0));
      await settle();

      expect(center.followUpAlarms, [
        '2099-06-16 08:10 dose:08:00 드실 약이 있어요.',
        '2099-06-16 08:20 dose:08:00 드실 약이 있어요.',
      ]);

      medicine.takenRecords.remove(taken(day, 8, 0));
      await medicine.save();
      await settle();

      expect(center.followUpAlarms, [
        '2099-06-15 08:10 dose:08:00 드실 약이 있어요.',
        '2099-06-15 08:20 dose:08:00 드실 약이 있어요.',
        '2099-06-16 08:10 dose:08:00 드실 약이 있어요.',
        '2099-06-16 08:20 dose:08:00 드실 약이 있어요.',
      ]);
    });

    test('같은 시각 약을 하나만 체크하면 남은 개수로 바꿔 건다', () async {
      await box.add(med('혈압약', 8, 0));
      await box.add(med('비타민', 8, 0));
      await boot(TargetPlatform.iOS, at(8, 0));
      expect(center.followUps[followUpId(8, 0, 1)]?.body, '드실 약이 2개 있어요.');

      box.values.first.markTakenOn(day, DoseTime(hour: 8, minute: 0));
      await settle();

      expect(center.followUps[followUpId(8, 0, 1)]?.body, '드실 약이 있어요.');
      expect(center.followUps[followUpId(8, 0, 2)]?.body, '드실 약이 있어요.');
    });

    test('이미 떠 있는 다시 알림은 그 약을 체크해야 알림창에서 지운다', () async {
      await box.add(med('혈압약', 8, 0));
      await box.add(med('비타민', 9, 0));
      await boot(TargetPlatform.iOS, at(8, 0));
      final shownId = followUpId(8, 0, 1);
      expect(center.followUps.containsKey(shownId), isTrue);

      // 08:10 다시 알림이 울려 알림창에 떠 있다.
      now = at(8, 15);
      center.shown.add(shownId);

      // 다른 시각(09:00) 약을 미리 체크해도 08:00 다시 알림은 그대로 둔다.
      box.values.last.markTakenOn(day, DoseTime(hour: 9, minute: 0));
      await settle();
      expect(center.followUps.containsKey(shownId), isTrue);
      expect(center.cancelledIds, isNot(contains(shownId)));
      expect(center.cancelledIds, contains(followUpId(9, 0, 1)));
      expect(center.cancelledIds, contains(followUpId(9, 0, 2)));

      // 08:00 약을 체크하면 떠 있는 것까지 지운다.
      box.values.first.markTakenOn(day, DoseTime(hour: 8, minute: 0));
      await settle();
      expect(center.cancelledIds, contains(shownId));
      expect(center.followUps.containsKey(shownId), isFalse);
      expect(center.followUps.containsKey(followUpId(8, 0, 2)), isFalse);
    });

    test('「10분 뒤 다시」와 같은 분의 자동 다시 알림은 겹쳐 울리지 않는다', () async {
      await box.add(med('혈압약', 8, 0));
      await boot(TargetPlatform.iOS, at(8, 0));

      await center.deliverResponse(
        notificationResponseType: 1,
        actionId: 'snooze10',
        payload: 'dose:08:00',
      );
      await NotificationService.settleSyncForTest();

      expect(center.pending.containsKey(800000 + 8 * 60 + 10), isTrue);
      expect(center.followUpAlarms, [
        '2099-06-15 08:20 dose:08:00 드실 약이 있어요.',
        '2099-06-16 08:10 dose:08:00 드실 약이 있어요.',
        '2099-06-16 08:20 dose:08:00 드실 약이 있어요.',
      ]);

      // 다시 맞춰도(앱을 다시 켜거나 약을 고침) 겹치지 않는다.
      await NotificationService.syncAll(box.values);
      await NotificationService.settleSyncForTest();
      expect(center.followUps.containsKey(followUpId(8, 0, 1)), isFalse);
    });

    test('약 시각이 많으면 되풀이 알림 + 다시 알림이 60건을 넘지 않는다', () async {
      for (var i = 0; i < 50; i++) {
        await box.add(med('약$i', 6 + i ~/ 60, i % 60));
      }
      await boot(TargetPlatform.iOS, at(0, 30));

      expect(center.pending, hasLength(50));
      expect(center.followUps, hasLength(10));
    });

    test('끝나는 약의 한 번 알림은 다시 알림을 뺀 자리까지만 건다', () async {
      await box.add(med('혈압약', 8, 0));
      await box.add(med('항생제', 21, 0, endDate: DateTime(2099, 6, 15 + 100)));
      await boot(TargetPlatform.iOS, at(7, 0));

      // 다시 알림: 08:00·21:00 × 오늘·내일 × 2번 = 8건.
      expect(center.followUps, hasLength(8));
      expect(center.onceAlarms, hasLength(60 - 1 - 8));
      expect(
        center.pending.length + center.followUps.length,
        lessThanOrEqualTo(60),
      );
    });

    // ── 2차(아테나 검수 보류분) ──

    test('되풀이 50 + 10:00 항생제여도 10:00 약 시각 알림이 걸린다', () async {
      for (var i = 0; i < 50; i++) {
        await box.add(med('약$i', 6 + i ~/ 60, i % 60));
      }
      await box.add(med('항생제', 10, 0, endDate: DateTime(2099, 6, 15 + 6)));
      await boot(TargetPlatform.iOS, at(0, 30));

      // 48시간 안의 10:00 두 번은 다시 알림보다 먼저 자리를 잡는다.
      expect(
        center.onceAlarms,
        containsAll([
          '2099-06-15 10:00 드실 약이 있어요.',
          '2099-06-16 10:00 드실 약이 있어요.',
        ]),
      );
      expect(center.pending.length - center.onceAlarms.length, 50);
      expect(center.followUps, hasLength(60 - 50 - 2));
      expect(
        center.pending.length + center.followUps.length,
        lessThanOrEqualTo(60),
      );
    });

    test('자정을 넘은 다시 알림의 「먹었어요」는 원래 날짜 기록으로 남는다', () async {
      await box.add(med('수면제', 23, 50));
      await boot(TargetPlatform.iOS, at(23, 50));
      now = at(0, 2, plusDays: 1);

      await center.deliverResponse(
        notificationResponseType: 1,
        actionId: 'take',
        payload: 'dose:23:50',
        id: followUpId(23, 50, 1), // 6/16 00:00 에 울린 6/15 23:50 다시 알림
      );
      await NotificationService.settleSyncForTest();

      expect(box.values.single.takenRecords, [taken(day, 23, 50)]);
      // 그 날의 남은 다시 알림(00:10)도 지운다.
      expect(center.followUps.containsKey(followUpId(23, 50, 2)), isFalse);
    });

    test('자정을 넘겨 누른 어젯밤 약 시각 알림의 「먹었어요」는 어제 기록으로 남긴다', () async {
      await box.add(med('수면제', 23, 50));
      await boot(TargetPlatform.iOS, at(23, 50));
      now = at(0, 2, plusDays: 1);

      await center.deliverResponse(
        notificationResponseType: 1,
        actionId: 'take',
        payload: 'dose:23:50',
        id: 900000 + (23 * 60 + 50) * 10, // 매일 23:50 약 시각 알림
      );
      await NotificationService.settleSyncForTest();

      // 아무 기록도 없이 넘어가던 것을 어제 기록으로 남기고 알린다. (T-261203-147)
      expect(box.values.single.takenRecords, [Medicine.recordKey(day, 23, 50)]);
      expect(NotificationService.lateDoseRecorded.value?.isYesterday, isTrue);
    });

    test('「30분 뒤 다시」를 누르면 그 사이의 자동 다시 알림이 울리지 않는다', () async {
      await box.add(med('혈압약', 8, 0));
      await boot(TargetPlatform.iOS, at(8, 0));

      await center.deliverResponse(
        notificationResponseType: 1,
        actionId: 'snooze30',
        payload: 'dose:08:00',
      );
      await NotificationService.settleSyncForTest();

      // 미루기 08:30 — 그 앞의 08:10·08:20 은 빠진다. 다음 날 것은 그대로다.
      expect(center.pending.containsKey(800000 + 8 * 60 + 30), isTrue);
      expect(center.followUpAlarms, [
        '2099-06-16 08:10 dose:08:00 드실 약이 있어요.',
        '2099-06-16 08:20 dose:08:00 드실 약이 있어요.',
      ]);
    });

    test('「10분 뒤 다시」와 10분 안으로 붙는 자동 다시 알림은 모두 뺀다', () async {
      await box.add(med('혈압약', 8, 0));
      await boot(TargetPlatform.iOS, at(8, 0));
      now = at(8, 3);

      await center.deliverResponse(
        notificationResponseType: 1,
        actionId: 'snooze10',
        payload: 'dose:08:00',
      );
      await NotificationService.settleSyncForTest();

      // 미루기 08:13 — 08:10(3분 앞)·08:20(7분 뒤) 은 빠진다.
      expect(center.pending.containsKey(800000 + 8 * 60 + 13), isTrue);
      expect(center.followUpAlarms, [
        '2099-06-16 08:10 dose:08:00 드실 약이 있어요.',
        '2099-06-16 08:20 dose:08:00 드실 약이 있어요.',
      ]);

      // 다시 맞춰도 겹치지 않는다.
      await NotificationService.syncAll(box.values);
      await NotificationService.settleSyncForTest();
      expect(center.followUps.containsKey(followUpId(8, 0, 1)), isFalse);
      expect(center.followUps.containsKey(followUpId(8, 0, 2)), isFalse);
    });
  });

  group('planAlarms — 자리 나누기', () {
    int total(({List<DoseSlot> slots, List<FollowUp> followUps}) plan) =>
        plan.slots.length + plan.followUps.length;

    test('48시간 안의 끝나는 약 알림 → 다시 알림 → 나머지 한 번 알림 순', () {
      final plan = NotificationService.planAlarms([
        med('혈압약', 8, 0),
        med('항생제', 21, 0, endDate: DateTime(2099, 6, 15 + 100)),
      ], now: at(7, 0));

      expect(plan.followUps, hasLength(8));
      expect(plan.slots.where((s) => s.date == null), hasLength(1));
      expect(plan.slots.where((s) => s.date != null), hasLength(60 - 1 - 8));
      expect(total(plan), 60);
    });

    test('되풀이 알림이 많아도 48시간 안의 약 시각 알림은 빠지지 않고 합계는 60 이하다', () {
      // 48시간 안의 약 시각은 최대 4건(10:00·22:00 × 2일) — 되풀이 56 + 4 = 60 까지.
      for (final repeating in [0, 1, 30, 50, 55, 56]) {
        for (final start in [at(0, 30), at(9, 59), at(10, 1), at(23, 59)]) {
          final medicines = [
            for (var i = 0; i < repeating; i++) med('약$i', 6 + i ~/ 60, i % 60),
            med('항생제', 10, 0, endDate: DateTime(2099, 6, 15 + 30)),
            med('소염제', 22, 0, endDate: DateTime(2099, 6, 15 + 30)),
          ];
          final plan = NotificationService.planAlarms(medicines, now: start);
          final reason = '되풀이 $repeating, 지금 ${start.hour}:${start.minute}';
          expect(total(plan), lessThanOrEqualTo(60), reason: reason);

          final until = start.add(const Duration(hours: 48));
          final near = <DateTime>[];
          for (var d = 0; d <= 3; d++) {
            for (final hour in [10, 22]) {
              final when = DateTime(day.year, day.month, day.day + d, hour);
              if (when.isAfter(start) && !when.isAfter(until)) near.add(when);
            }
          }
          final once = {
            for (final s in plan.slots)
              if (s.date != null)
                DateTime(s.date!.year, s.date!.month, s.date!.day, s.hour),
          };
          expect(once, containsAll(near), reason: reason);
        }
      }
    });
  });

  group('Time Sensitive 권한', () {
    test('Runner.entitlements 에 time-sensitive 권한이 있고 빌드 설정이 그 파일을 쓴다', () {
      final entitlements = File(
        'ios/Runner/Runner.entitlements',
      ).readAsStringSync();
      expect(
        RegExp(
          r'<key>com\.apple\.developer\.usernotifications\.time-sensitive</key>\s*<true/>',
        ).hasMatch(entitlements),
        isTrue,
      );

      final pbxproj = File(
        'ios/Runner.xcodeproj/project.pbxproj',
      ).readAsStringSync();
      expect(
        'CODE_SIGN_ENTITLEMENTS = Runner/Runner.entitlements;'
            .allMatches(pbxproj)
            .length,
        3, // Debug·Release·Profile
      );
    });

    test('약 알림 설정에 interruptionLevel timeSensitive 가 있다', () {
      final source = File(
        'lib/services/notification_service.dart',
      ).readAsStringSync();
      expect(
        source,
        contains('interruptionLevel: InterruptionLevel.timeSensitive'),
      );
    });
  });
}
