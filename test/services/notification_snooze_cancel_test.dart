import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:yakmukja/main.dart';
import 'package:yakmukja/models/medicine.dart';
import 'package:yakmukja/services/notification_service.dart';

import '../support/fake_notification_center.dart';

/// 「10분 뒤 다시」·「30분 뒤 다시」로 미룬 알림은 그 약 시각을 다 먹으면(체크·삭제)
/// 울리지 않는다. 체크 때 갱신·다시 맞추기 두 길 모두. (T-261206-106)
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final day = DateTime(2099, 6, 15);
  DateTime at(int hour, int minute, {int plusDays = 0}) =>
      DateTime(day.year, day.month, day.day + plusDays, hour, minute);

  Medicine med(String name, int hour, int minute) => Medicine(
    name: name,
    dosage: '1알',
    times: [DoseTime(hour: hour, minute: minute)],
    memo: '',
    createdAt: DateTime(2026, 11, 1),
  );

  /// 미룬 알림 id = 800000 + 울릴 시각의 하루 중 분.
  int snoozeId(int hour, int minute) => 800000 + hour * 60 + minute;

  late FakeNotificationCenter center;
  late Box<Medicine> box;
  late DateTime now;

  setUpAll(() async {
    Hive.init(Directory.systemTemp.path);
    if (!Hive.isAdapterRegistered(0)) Hive.registerAdapter(MedicineAdapter());
    if (!Hive.isAdapterRegistered(1)) Hive.registerAdapter(DoseTimeAdapter());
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

  /// [watchChanges] 가 false 면 상자 변경 신호를 받지 않는다 — 다시 맞추기 길만 본다.
  Future<void> boot(DateTime start, {bool watchChanges = true}) async {
    center = FakeNotificationCenter()..install(TargetPlatform.iOS);
    now = start;
    NotificationService.clock = () => now;
    await NotificationService.initAndSync(
      () => box.values,
      changes: watchChanges ? box.watch() : null,
    );
    await NotificationService.settleSyncForTest();
  }

  /// 상자 변경 신호가 닿고, 줄 선 맞추기가 끝날 때까지.
  Future<void> settle() async {
    await pumpEventQueue();
    await NotificationService.settleSyncForTest();
  }

  Future<void> resync() async {
    await NotificationService.syncAll(box.values);
    await NotificationService.settleSyncForTest();
  }

  Future<void> snooze(String actionId, String payload) async {
    await center.deliverResponse(
      notificationResponseType: 1,
      actionId: actionId,
      payload: payload,
    );
    await NotificationService.settleSyncForTest();
  }

  /// 기기에 저장한 미룬 알림 목록(앱을 다시 켜면 이걸 읽어 다시 건다).
  Future<List<String>> savedSnoozes() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getStringList('yakmukja.dose_snoozes') ?? const <String>[];
  }

  test('① 「10분 뒤 다시」 뒤 그 약을 체크하면 미룬 알림을 지운다', () async {
    await box.add(med('혈압약', 8, 0));
    await boot(at(8, 0));
    now = at(8, 3);
    await snooze('snooze10', 'dose:08:00');
    final id = snoozeId(8, 13);
    expect(center.pending.containsKey(id), isTrue);
    expect(await savedSnoozes(), hasLength(1));

    box.values.single.markTakenOn(day, DoseTime(hour: 8, minute: 0));
    await settle();

    expect(center.pending.containsKey(id), isFalse);
    expect(center.cancelledIds, contains(id));
    expect(await savedSnoozes(), isEmpty);

    // 다시 맞춰도 되살아나지 않는다. 약 시각 알림은 그대로다.
    await resync();
    expect(center.pending.containsKey(id), isFalse);
    expect(center.alarms, ['매일 08:00 드실 약이 있어요.']);
  });

  test('② 같은 시각 약 둘 중 하나만 체크하면 미룬 알림은 그대로다', () async {
    await box.add(med('혈압약', 8, 0));
    await box.add(med('비타민', 8, 0));
    await boot(at(8, 0));
    now = at(8, 3);
    await snooze('snooze10', 'dose:08:00');
    final id = snoozeId(8, 13);
    expect(center.pending.containsKey(id), isTrue);

    box.values.first.markTakenOn(day, DoseTime(hour: 8, minute: 0));
    await settle();

    expect(center.pending.containsKey(id), isTrue);
    expect(center.cancelledIds, isNot(contains(id)));
    expect(await savedSnoozes(), hasLength(1));

    await resync();
    expect(center.pending.containsKey(id), isTrue);
    expect(await savedSnoozes(), hasLength(1));
  });

  test('③ 미룬 뒤 그 약을 휴지통으로 옮기면 다시 맞출 때 다시 걸지 않는다', () async {
    await box.add(med('혈압약', 8, 0));
    await boot(at(8, 0), watchChanges: false);
    now = at(8, 3);
    await snooze('snooze10', 'dose:08:00');
    final id = snoozeId(8, 13);
    expect(center.pending.containsKey(id), isTrue);

    // 약 고치기 화면의 삭제와 같다: 휴지통 표시 → 저장 → 다시 맞추기.
    final medicine = box.values.single;
    medicine.deletedAt = now;
    await medicine.save();
    await resync();

    expect(center.pending.containsKey(id), isFalse);
    expect(await savedSnoozes(), isEmpty);
  });

  test('④ 체크하지 않으면 다시 맞춘 뒤에도 미룬 알림을 다시 건다', () async {
    await box.add(med('혈압약', 8, 0));
    await boot(at(8, 0));
    now = at(8, 3);
    await snooze('snooze10', 'dose:08:00');
    final id = snoozeId(8, 13);

    await resync();

    expect(center.pending.containsKey(id), isTrue);
    expect(center.cancelledIds, isNot(contains(id)));
    expect(await savedSnoozes(), hasLength(1));
  });

  test('⑤ 자정을 넘겨 울릴 미룬 알림은 어제 그 시각을 체크하면 지운다', () async {
    await box.add(med('수면제', 23, 55));
    await boot(at(23, 55));
    now = at(23, 58);
    await snooze('snooze10', 'dose:23:55');
    // 다음 날 00:08 에 울린다.
    final id = snoozeId(0, 8);
    expect(center.pending.containsKey(id), isTrue);

    now = at(0, 1, plusDays: 1);
    box.values.single.markTakenOn(day, DoseTime(hour: 23, minute: 55));
    await settle();

    expect(center.pending.containsKey(id), isFalse);
    expect(center.cancelledIds, contains(id));
    expect(await savedSnoozes(), isEmpty);
  });

  test('⑥ 「30분 뒤 다시」 뒤 그 약을 체크해도 미룬 알림을 지운다', () async {
    await box.add(med('혈압약', 8, 0));
    await boot(at(8, 0));
    now = at(8, 3);
    await snooze('snooze30', 'dose:08:00');
    final id = snoozeId(8, 33);
    expect(center.pending.containsKey(id), isTrue);

    box.values.single.markTakenOn(day, DoseTime(hour: 8, minute: 0));
    await settle();

    expect(center.pending.containsKey(id), isFalse);
    expect(center.cancelledIds, contains(id));
    expect(await savedSnoozes(), isEmpty);
  });
}
