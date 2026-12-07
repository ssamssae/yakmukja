import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest_all.dart' as tz;
import 'package:timezone/timezone.dart' as tz;
import 'package:url_launcher/url_launcher.dart';

import '../models/medicine.dart';

/// 한 시각에 울릴 알림 1건. 같은 시각에 먹는 약은 한 건으로 묶는다. (T-261110-023)
class DoseSlot {
  const DoseSlot({
    required this.hour,
    required this.minute,
    required this.weekday,
    required this.count,
    this.date,
    this.countKnown = true,
  });

  final int hour;
  final int minute;

  /// 0 = 매일, 1..7 = 그 ISO 요일(월~일)에만. 한 번 울리는 알림은 그 날짜의 요일.
  final int weekday;

  /// 이 시각에 먹을 약 개수.
  final int count;

  /// 한 번만 울리는 알림이면 그 날짜(0시). null = 되풀이되는 알림.
  /// 끝나는 날이 있는 약에 쓴다 — 되풀이 알림은 스스로 멈추지 못한다. (T-261110-042)
  final DateTime? date;

  /// 개수를 믿고 말해도 되는가. 끝나는 약이 같은 시각에 끼어 있으면 날마다 개수가
  /// 달라지므로 false — 틀린 개수를 말하지 않는다. (T-261110-042)
  final bool countKnown;

  /// 알림 id.
  /// - 되풀이: (시각 × 요일칸)마다 하나. 900000 + 하루 중 분 × 10 + 요일칸 (최대 914397).
  /// - 한 번: (날짜 × 시각)마다 하나. 1000000 + (날짜 번호 % 1000) × 1440 + 하루 중 분.
  int get id {
    final day = date;
    if (day == null) return 900000 + (hour * 60 + minute) * 10 + weekday;
    // 날짜 번호 = 2020-01-01 부터의 날 수(UTC 로 세어 서머타임과 무관하다).
    final dayNumber = DateTime.utc(
      day.year,
      day.month,
      day.day,
    ).difference(DateTime.utc(2020)).inDays;
    return 1000000 + (dayNumber % 1000) * 1440 + hour * 60 + minute;
  }

  /// 잠금화면에 약 이름·복용량이 드러나지 않게 개수만 알린다.
  String get body =>
      count == 1 || !countKnown ? '드실 약이 있어요.' : '드실 약이 $count개 있어요.';
}

/// 체크하지 않은 약 시각에 자동으로 다시 울리는 1회 알림. (T-261202-110)
/// 약 시각 [doseDay] [hour]:[minute] 의 [round]번째(1·2) 다시 알림이 [at] 에 울린다.
class FollowUp {
  const FollowUp({
    required this.doseDay,
    required this.hour,
    required this.minute,
    required this.round,
    required this.at,
    required this.count,
  });

  /// 약 시각의 날짜(0시).
  final DateTime doseDay;
  final int hour;
  final int minute;

  /// 1 = 10분 뒤, 2 = 20분 뒤.
  final int round;

  /// 울릴 시각.
  final DateTime at;

  /// 아직 안 먹은 약 개수.
  final int count;

  /// 알림 id. 3000000 + (날짜 번호 % 1000) × 2880 + 하루 중 분 × 2 + (차례 - 1).
  /// 최대 5879999 — 다른 알림 id(80만·90만·100만~244만 대)와 겹치지 않고 2^27 미만.
  int get id {
    final dayNumber = DateTime.utc(
      doseDay.year,
      doseDay.month,
      doseDay.day,
    ).difference(DateTime.utc(2020)).inDays;
    return 3000000 +
        (dayNumber % 1000) * 2880 +
        (hour * 60 + minute) * 2 +
        (round - 1);
  }

  String get body => count == 1 ? '드실 약이 있어요.' : '드실 약이 $count개 있어요.';
}

/// 「알림 켜기」를 눌렀을 때의 결과. (T-261110-026)
enum NotificationEnableResult {
  /// 권한을 받았다. 알림이 켜졌다.
  granted,

  /// 앱에서는 더 물을 수 없어 기기의 앱 설정 화면을 열었다(iOS).
  openedSettings,

  /// 앱에서 켤 수 없다. 기기 설정에서 직접 켜야 한다.
  needsManual,
}

class NotificationService {
  static final _plugin = FlutterLocalNotificationsPlugin();

  /// 알림 단추. 백그라운드에서 처리하지 않고, 누르면 앱이 열린 뒤 본 isolate 에서만
  /// 처리한다. (T-261110-045)
  static const _takeActionId = 'take';
  static const _snoozeActionId = 'snooze10';
  static const _snooze30ActionId = 'snooze30';
  static const _doseCategoryId = 'dose_v1';
  static const _snoozeIdBase = 800000;
  static const _snoozeLead = Duration(minutes: 10);
  static const _snooze30Lead = Duration(minutes: 30);
  static const _snoozePrefsKey = 'yakmukja.dose_snoozes';

  /// 안드로이드 단추 request code 가 id × 16 이라 2^31 을 넘지 않게 한다.
  static const _maxNotificationId = 1 << 27;

  /// 기기에서 이 앱의 알림이 켜져 있는지. null = 아직 모른다(알림 준비 전, 또는 한 번도
  /// 읽지 못함). 읽기에 실패하면 마지막으로 읽은 값을 그대로 둔다.
  /// 꺼져 있으면 홈이 안내를 띄운다. (T-261110-026)
  static final ValueNotifier<bool?> enabled = ValueNotifier<bool?>(null);

  /// 알림의 「먹었어요」를 오늘이 아닌 날(자정을 넘겨 누른 어젯밤 약 등)의 기록으로
  /// 남겼을 때 그 날·시각. 홈이 「어제 … 약으로 기록했어요」를 띄우고 null 로 되돌린다.
  /// 홈이 뜨기 전에 남긴 것(꺼진 앱을 단추로 켬)도 홈이 뜰 때 읽는다. (T-261203-147)
  static final ValueNotifier<LateDoseRecord?> lateDoseRecorded =
      ValueNotifier<LateDoseRecord?>(null);

  /// 앱을 켤 때 받은 약 목록. 알림이 켜진 것을 알게 되면 이걸로 다시 맞춘다.
  static Iterable<Medicine> Function()? _medicines;
  static bool _initialized = false;

  static Future<void>? _initFuture;

  /// 알림을 준비한다(시간대·권한). 진행 중인 준비는 [syncAll] 이 기다린다.
  static Future<void> init() {
    final future = _init();
    _initFuture = future;
    return future;
  }

  /// 앱을 켤 때: 알림을 준비하고, 기기에 걸린 알림을 지금 약 목록과 다시 맞춘다.
  /// 예약이 빠졌거나 기기에서 사라졌어도 여기서 스스로 복구된다. (T-261110-023)
  ///
  /// [changes] 는 약 기록이 바뀔 때마다 오는 신호(Hive 상자의 watch). 홈에서 체크하거나
  /// 체크를 풀면 자동 다시 알림을 지우거나 다시 건다. (T-261202-110)
  static Future<void> initAndSync(
    Iterable<Medicine> Function() medicines, {
    Stream<Object?>? changes,
  }) async {
    _medicines = medicines;
    if (changes != null) {
      unawaited(_changesSubscription?.cancel());
      _changesSubscription = changes.listen((_) {
        unawaited(refreshFollowUps());
      });
    }
    await init();
    await syncAll(medicines());
  }

  /// 기기 설정의 알림 권한을 다시 읽는다. 앱이 다시 앞으로 올 때 부른다.
  /// 꺼져 있다가 켜진 것을 알게 되면 약 목록대로 알림을 다시 건다 —
  /// iOS 는 권한이 없는 동안 예약 자체가 실패하기 때문이다. (T-261110-026)
  static Future<void> refreshPermission() async {
    // 알림 준비를 한 적이 없거나(스토어 화면 캡처 모드) 실패했으면 권한 상태를 말하지
    // 않는다 — 알림을 걸 수 없는 채로 「꺼짐→켜짐」을 말하면 화면만 괜찮다고 한다.
    final ready = _initFuture;
    if (ready == null) return;
    await ready;
    if (!_initialized) return;
    final before = enabled.value;
    await _readPermission();
    // 켜져 있는 것을 새로 알게 됐다(꺼짐→켜짐, 모름→켜짐).
    if (before != true && enabled.value == true) {
      final medicines = _medicines;
      if (medicines != null) await syncAll(medicines());
    }
  }

  static Future<void> _readPermission() async {
    try {
      final ios = _plugin
          .resolvePlatformSpecificImplementation<
            IOSFlutterLocalNotificationsPlugin
          >();
      if (ios != null) {
        enabled.value = (await ios.checkPermissions())?.isEnabled;
        return;
      }
      final android = _plugin
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >();
      if (android != null) {
        enabled.value = await android.areNotificationsEnabled();
      }
    } catch (e, st) {
      debugPrint('[NotificationService.permission] failed: $e\n$st');
    }
  }

  static Future<NotificationEnableResult>? _enabling;

  /// 「알림 켜기」: 권한을 다시 묻는다. 그래도 꺼져 있으면 iOS 는 이 앱의 설정 화면을
  /// 연다(한 번 거절하면 앱에서 다시 물을 수 없다). (T-261110-026)
  /// 답을 기다리는 동안 또 부르면 같은 요청의 결과를 돌려준다 — 권한 창이 떠 있을 때
  /// 다시 물으면 기기가 거절해 「손으로 켜라」는 엉뚱한 안내가 나간다.
  static Future<NotificationEnableResult> requestEnable() =>
      _enabling ??= _requestEnable().whenComplete(() => _enabling = null);

  static Future<NotificationEnableResult> _requestEnable() async {
    try {
      final ios = _plugin
          .resolvePlatformSpecificImplementation<
            IOSFlutterLocalNotificationsPlugin
          >();
      if (ios != null) {
        await ios.requestPermissions(alert: true, badge: true, sound: true);
        await refreshPermission();
        if (enabled.value == true) return NotificationEnableResult.granted;
        final opened = await launchUrl(Uri.parse('app-settings:'));
        if (opened) return NotificationEnableResult.openedSettings;
        return NotificationEnableResult.needsManual;
      }
      final android = _plugin
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >();
      if (android != null) {
        await android.requestNotificationsPermission();
        await refreshPermission();
        if (enabled.value == true) return NotificationEnableResult.granted;
        // 안드로이드 13+ 에서 두 번 거절하면 권한 창이 다시 뜨지 않는다 —
        // 이 앱의 알림 설정 화면을 연다. (T-261206-102)
        if (await _openAndroidNotificationSettings()) {
          return NotificationEnableResult.openedSettings;
        }
      }
    } catch (e, st) {
      debugPrint('[NotificationService.requestEnable] failed: $e\n$st');
    }
    return NotificationEnableResult.needsManual;
  }

  /// MainActivity.kt 와 짝인 채널. (T-261206-102)
  static const _appSettingsChannel = MethodChannel('yakmukja/app_settings');

  /// 안드로이드 앱 알림 설정 화면을 연다. 열지 못하면(채널 없음·기기 오류 포함) false.
  static Future<bool> _openAndroidNotificationSettings() async {
    try {
      return await _appSettingsChannel.invokeMethod<bool>(
            'openNotificationSettings',
          ) ??
          false;
    } catch (e, st) {
      debugPrint('[NotificationService.appSettings] failed: $e\n$st');
      return false;
    }
  }

  static Future<void> _init() async {
    try {
      tz.initializeTimeZones();
      final tzInfo = await FlutterTimezone.getLocalTimezone();
      tz.setLocalLocation(tz.getLocation(tzInfo.identifier));

      const androidSettings = AndroidInitializationSettings(
        '@mipmap/ic_launcher',
      );
      // 카테고리 단추는 factory 라 이 설정은 const 가 아니다. (T-261110-045)
      final iosSettings = DarwinInitializationSettings(
        requestAlertPermission: true,
        requestBadgePermission: true,
        requestSoundPermission: true,
        notificationCategories: [_doseCategory()],
      );

      await _plugin.initialize(
        settings: InitializationSettings(
          android: androidSettings,
          iOS: iosSettings,
        ),
        onDidReceiveNotificationResponse: _onNotificationResponse,
      );

      // iOS 권한 요청
      await _plugin
          .resolvePlatformSpecificImplementation<
            IOSFlutterLocalNotificationsPlugin
          >()
          ?.requestPermissions(alert: true, badge: true, sound: true);

      // Android 권한 요청
      final android = _plugin
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >();
      await android?.requestNotificationsPermission();
      // Android 12+ 정확한 알람 권한 — 없으면 Doze 에서 지정시각이 지연됨
      await android?.requestExactAlarmsPermission();

      await _readPermission();
      _initialized = true;
      // 다시 알림 목록은 여기서 한 번만 읽는다. 맞추기 도중 다시 읽으면
      // 위젯 시험의 가짜 시계가 그 퓨처를 못 깨운다. (T-261110-045)
      await _loadSnoozes();
      // 단추로 앱이 새로 켜진 경우는 콜백이 없다. initialize 다음에 한 번만 읽는다.
      try {
        await _consumeLaunchResponse();
      } catch (e, st) {
        debugPrint('[NotificationService.launch] failed: $e\n$st');
      }
    } catch (e, st) {
      debugPrint('[NotificationService.init] failed: $e\n$st');
      _initialized = false;
    }
  }

  static const _notificationDetails = NotificationDetails(
    android: AndroidNotificationDetails(
      'medicine_reminder',
      '복용 알림',
      channelDescription: '약 복용 시간 알림',
      importance: Importance.high,
      priority: Priority.high,
      visibility: NotificationVisibility.private,
      actions: <AndroidNotificationAction>[
        AndroidNotificationAction(
          _takeActionId,
          '먹었어요',
          showsUserInterface: true,
        ),
        AndroidNotificationAction(
          _snoozeActionId,
          '10분 뒤 다시',
          showsUserInterface: true,
        ),
        // 미루기 시간을 고를 수 있게 30분도 둔다. 안드로이드 단추는 3개까지다.
        // (T-261203-147)
        AndroidNotificationAction(
          _snooze30ActionId,
          '30분 뒤 다시',
          showsUserInterface: true,
        ),
      ],
    ),
    iOS: DarwinNotificationDetails(
      presentAlert: true,
      presentBadge: true,
      presentSound: true,
      categoryIdentifier: _doseCategoryId,
      // 집중 모드(수면·방해금지)에서도 약 알림이 보이게 한다. Runner.entitlements 의
      // com.apple.developer.usernotifications.time-sensitive 권한과 짝이다. (T-261202-110)
      interruptionLevel: InterruptionLevel.timeSensitive,
    ),
  );

  static DarwinNotificationCategory _doseCategory() {
    return DarwinNotificationCategory(
      _doseCategoryId,
      actions: [
        DarwinNotificationAction.plain(
          _takeActionId,
          '먹었어요',
          options: const {DarwinNotificationActionOption.foreground},
        ),
        DarwinNotificationAction.plain(
          _snoozeActionId,
          '10분 뒤 다시',
          options: const {DarwinNotificationActionOption.foreground},
        ),
        DarwinNotificationAction.plain(
          _snooze30ActionId,
          '30분 뒤 다시',
          options: const {DarwinNotificationActionOption.foreground},
        ),
      ],
    );
  }

  static String _dosePayload(int hour, int minute) =>
      'dose:${hour.toString().padLeft(2, '0')}:${minute.toString().padLeft(2, '0')}';

  /// 한 번 울리는 알림을 찾아볼 가장 먼 날(오늘부터). 요일 무늬는 7일마다 되풀이되고
  /// 걸 수 있는 건수에 상한이 있어, 이보다 먼 날은 볼 필요가 없다. (T-261110-042)
  static const int _oneOffHorizonDays = 370;

  /// 약 목록 → 울려야 할 알림. 같은 시각에 먹는 약은 1건으로 묶는다.
  /// - 그 시각에 먹을 약 개수가 일주일 내내 같으면 매일 알림 1건.
  /// - 요일마다 다르면 약이 있는 요일마다 1건.
  /// 휴지통 약은 뺀다.
  ///
  /// 끝나는 날이 있는 약(T-261110-042):
  /// - 끝난 약(끝나는 날 < 오늘)은 뺀다.
  /// - 되풀이 알림은 스스로 멈추지 못하므로, 남은 날짜마다 한 번 울리는 알림으로 건다
  ///   ([now] 뒤의 시각만, 가까운 것부터).
  /// - 계속 먹는 약의 되풀이 알림이 이미 울리는 시각이면 따로 걸지 않는다(같은 시각에
  ///   두 번 울리지 않게). 대신 그 되풀이 알림은 개수를 말하지 않는다.
  /// - 기기가 대기 알림을 64건까지만 받는다(iOS). 되풀이 + 한 번 알림이 [maxPending]
  ///   을 넘지 않게 한 번 알림을 자른다. 잘린 뒤쪽은 앱을 다시 열 때 채워진다.
  static List<DoseSlot> planSlots(
    Iterable<Medicine> medicines, {
    DateTime? now,
    int maxPending = 60,
  }) {
    final at = now ?? DateTime.now();
    final today = DateTime(at.year, at.month, at.day);
    final forever = <Medicine>[];
    final ending = <Medicine>[];
    for (final medicine in medicines) {
      if (medicine.deletedAt != null) continue;
      if (medicine.endDate == null) {
        forever.add(medicine);
      } else if (medicine.isActiveOn(today)) {
        ending.add(medicine);
      }
    }

    // 계속 먹는 약: 하루 중 분 → 요일(월~일)별 약 개수.
    final countsByTime = <int, List<int>>{};
    for (final medicine in forever) {
      final minutes = {for (final t in medicine.times) t.hour * 60 + t.minute};
      final weekdays = {...medicine.activeWeekdays};
      for (final minuteOfDay in minutes) {
        final counts = countsByTime.putIfAbsent(
          minuteOfDay,
          () => List.filled(7, 0),
        );
        for (final weekday in weekdays) {
          if (weekday >= 1 && weekday <= 7) counts[weekday - 1]++;
        }
      }
    }

    // 끝나는 약: 남은 날짜 × 시각. 되풀이 알림과 겹치면 그 (시각, 요일)을 적어 두고,
    // 아니면 한 번 울리는 알림으로 센다.
    final mixed = <(int, int)>{}; // (하루 중 분, 요일)
    final oneOffCounts = <DateTime, int>{}; // 울릴 시각 → 약 개수
    for (final medicine in ending) {
      final minutes = {for (final t in medicine.times) t.hour * 60 + t.minute};
      for (var ahead = 0; ahead <= _oneOffHorizonDays; ahead++) {
        // 달력 날짜로 넘긴다(서머타임이 바뀌는 날에도 하루씩).
        final day = DateTime(today.year, today.month, today.day + ahead);
        if (!medicine.isActiveOn(day)) break;
        if (!medicine.isOnWeekday(day.weekday)) continue;
        for (final minuteOfDay in minutes) {
          final when = DateTime(
            day.year,
            day.month,
            day.day,
            minuteOfDay ~/ 60,
            minuteOfDay % 60,
          );
          if (!when.isAfter(at)) continue;
          final repeats =
              (countsByTime[minuteOfDay]?[day.weekday - 1] ?? 0) > 0;
          if (repeats) {
            mixed.add((minuteOfDay, day.weekday));
          } else {
            oneOffCounts[when] = (oneOffCounts[when] ?? 0) + 1;
          }
        }
      }
    }

    final slots = <DoseSlot>[];
    for (final minuteOfDay in countsByTime.keys.toList()..sort()) {
      final counts = countsByTime[minuteOfDay]!;
      final hour = minuteOfDay ~/ 60;
      final minute = minuteOfDay % 60;
      if (counts.every((count) => count == counts.first)) {
        if (counts.first > 0) {
          slots.add(
            DoseSlot(
              hour: hour,
              minute: minute,
              weekday: 0,
              count: counts.first,
              countKnown: !mixed.any((key) => key.$1 == minuteOfDay),
            ),
          );
        }
        continue;
      }
      for (var weekday = 1; weekday <= 7; weekday++) {
        final count = counts[weekday - 1];
        if (count == 0) continue;
        slots.add(
          DoseSlot(
            hour: hour,
            minute: minute,
            weekday: weekday,
            count: count,
            countKnown: !mixed.contains((minuteOfDay, weekday)),
          ),
        );
      }
    }

    // 한 번 울리는 알림: 가까운 것부터, 대기 알림 상한 안에서.
    final room = maxPending - slots.length;
    final times = oneOffCounts.keys.toList()..sort();
    for (final when in times.take(room < 0 ? 0 : room)) {
      slots.add(
        DoseSlot(
          hour: when.hour,
          minute: when.minute,
          weekday: when.weekday,
          count: oneOffCounts[when]!,
          date: DateTime(when.year, when.month, when.day),
        ),
      );
    }
    return slots;
  }

  /// 대기 알림 상한(iOS 64건 안쪽). 약 시각 알림 + 자동 다시 알림을 합쳐 이 안에서 건다.
  static const int _maxPending = 60;

  /// 자동 다시 알림: 약 시각에서 10분 뒤·20분 뒤. (T-261202-110)
  static const List<int> followUpMinutes = [10, 20];

  /// 자동 다시 알림을 한꺼번에 걸어 둘 최대 건수(가까운 것부터).
  static const int _followUpMax = 20;

  /// 체크하지 않은 약 시각 → 10분 뒤·20분 뒤 자동 다시 알림. (T-261202-110)
  /// - 어제·오늘·내일의 약 시각을 본다(자정을 넘는 다시 알림, 앱을 하루 안 열어도
  ///   내일 것까지). 그 뒤 날짜는 앱을 다시 열 때 채운다.
  /// - 그 시각에 먹을 약이 모두 체크돼 있으면 걸지 않는다. 일부만 체크했으면
  ///   남은 개수를 말한다.
  /// - [now] 뒤에 울릴 것만, 가까운 것부터 [limit] 건까지.
  static List<FollowUp> planFollowUps(
    Iterable<Medicine> medicines, {
    DateTime? now,
    int limit = _followUpMax,
  }) {
    final at = now ?? DateTime.now();
    final alive = [
      for (final medicine in medicines)
        if (medicine.deletedAt == null) medicine,
    ];
    final result = <FollowUp>[];
    for (var offset = -1; offset <= 1; offset++) {
      final day = DateTime(at.year, at.month, at.day + offset);
      final untaken = _untakenCounts(alive, day);
      for (final entry in untaken.entries) {
        final hour = entry.key ~/ 60;
        final minute = entry.key % 60;
        for (var round = 1; round <= followUpMinutes.length; round++) {
          // 달력 계산(분을 더함) — 자정을 넘으면 다음 날로 넘어간다.
          final fireAt = DateTime(
            day.year,
            day.month,
            day.day,
            hour,
            minute + followUpMinutes[round - 1],
          );
          if (!fireAt.isAfter(at)) continue;
          result.add(
            FollowUp(
              doseDay: day,
              hour: hour,
              minute: minute,
              round: round,
              at: fireAt,
              count: entry.value,
            ),
          );
        }
      }
    }
    result.sort((a, b) {
      final byTime = a.at.compareTo(b.at);
      return byTime != 0 ? byTime : a.id.compareTo(b.id);
    });
    return result.take(limit < 0 ? 0 : limit).toList();
  }

  /// 끝나는 약의 한 번 알림 중 이 시간 안에 울릴 것은 자동 다시 알림보다 먼저 자리를 잡는다.
  static const Duration _nearOneOffWindow = Duration(hours: 48);

  /// 대기 알림 [_maxPending] 자리를 나눈다. (T-261202-110)
  /// 1. 매일·요일 되풀이 알림(자를 수 없다)
  /// 2. 48시간 안에 울릴 끝나는 약의 한 번 알림 — 약 먹을 시각 알림이 다시 알림 때문에
  ///    빠지지 않게
  /// 3. 자동 다시 알림(가까운 것부터, 최대 [_followUpMax])
  /// 4. 나머지 한 번 알림(가까운 것부터, 남은 자리만)
  /// 되풀이 알림만으로 상한을 넘는 경우가 아니면 합계는 [_maxPending] 이하다.
  static ({List<DoseSlot> slots, List<FollowUp> followUps}) planAlarms(
    Iterable<Medicine> medicines, {
    DateTime? now,
  }) {
    final at = now ?? DateTime.now();
    final list = medicines.toList();
    // 한 번 알림은 가까운 것부터 늘어서 있다 — 상한까지 잡아 두고 48시간 안의 것을 센다.
    final full = planSlots(list, now: at, maxPending: _maxPending);
    final until = at.add(_nearOneOffWindow);
    var reserved = 0;
    for (final slot in full) {
      final date = slot.date;
      if (date == null) {
        reserved++;
        continue;
      }
      final when = DateTime(
        date.year,
        date.month,
        date.day,
        slot.hour,
        slot.minute,
      );
      if (!when.isAfter(until)) reserved++;
    }
    final room = _maxPending - reserved;
    final followUps = planFollowUps(
      list,
      now: at,
      limit: room <= 0 ? 0 : (room < _followUpMax ? room : _followUpMax),
    );
    final slots = planSlots(
      list,
      now: at,
      maxPending: _maxPending - followUps.length,
    );
    return (slots: slots, followUps: followUps);
  }

  /// 그 날 하루 중 분 → 아직 안 먹은 약 개수(0 인 시각은 없다). 휴지통 약은 뺀 목록을 받는다.
  static Map<int, int> _untakenCounts(List<Medicine> alive, DateTime day) {
    final untaken = <int, int>{};
    for (final medicine in alive) {
      if (!medicine.isActiveOn(day)) continue;
      if (!medicine.isOnWeekday(day.weekday)) continue;
      final minutes = {for (final t in medicine.times) t.hour * 60 + t.minute};
      for (final minuteOfDay in minutes) {
        final key = Medicine.recordKey(
          day,
          minuteOfDay ~/ 60,
          minuteOfDay % 60,
        );
        if (medicine.takenRecords.contains(key)) continue;
        untaken[minuteOfDay] = (untaken[minuteOfDay] ?? 0) + 1;
      }
    }
    return untaken;
  }

  /// 마지막 맞추기에서 자동 다시 알림에 내어 준 자리. 체크로 다시 맞출 때도 이만큼만 건다.
  static int _followUpRoom = _followUpMax;

  static bool _followUpRefreshQueued = false;

  /// 약 기록이 바뀔 때마다 오는 신호(Hive 상자 watch). [initAndSync] 에서 받는다.
  static StreamSubscription<Object?>? _changesSubscription;

  /// 이 앱이 걸어 둔 자동 다시 알림(id → 알림). 이미 울려 알림창에 떠 있는 것도
  /// 남겨 두어, 그 약을 체크하면 알림창에서도 지운다.
  static final Map<int, FollowUp> _followUps = <int, FollowUp>{};

  /// 알림 계획의 「지금」. 시험에서 바꾼다. (T-261110-042)
  @visibleForTesting
  static DateTime Function() clock = DateTime.now;

  /// 마지막으로 알림을 맞춘 날(0시). 날이 바뀌면 다시 맞춘다. (T-261110-042)
  static DateTime? _lastSyncDay;

  /// 마지막으로 줄 선 맞추기. 아직 한 번도 안 했으면 null.
  static Future<void>? _syncTail;
  static int _syncGeneration = 0;

  /// 기기에 걸린 알림을 약 목록과 다시 맞춘다. (T-261110-023)
  /// - 전에 걸어 둔 알림(옛 판이 약마다 걸어 둔 것 포함)은 지우고 지금 계획대로만 남긴다.
  /// - 알림 준비([init])가 진행 중이면 기다린다. 준비한 적이 없거나 실패했으면 건너뛴다
  ///   (다음에 앱을 켤 때 [initAndSync] 가 다시 맞춘다).
  /// - 연달아 부르면 마지막 약 목록이 남는다. 실패해도 예외를 던지지 않는다.
  /// - 매번 전부 지우고 다시 건다. 「이미 같으면 건너뛰기」를 하지 않는 이유: 기기가
  ///   알림을 잃어도(강제 종료 등) 플러그인이 기억하는 목록은 그대로라, 건너뛰면
  ///   스스로 복구되지 않는다.
  static Future<void> syncAll(Iterable<Medicine> medicines) {
    final List<DoseSlot> plan;
    final List<FollowUp> followUps;
    final bool Function(FollowUp) isTaken;
    final bool Function(_DoseSnooze) isSnoozeTaken;
    try {
      // 약 목록은 부른 순간의 것으로 굳힌다.
      final now = clock();
      final alarms = planAlarms(medicines, now: now);
      plan = alarms.slots;
      followUps = alarms.followUps;
      // 체크를 풀어 다시 알림이 늘어도 상한을 넘지 않게, 남은 자리만큼만 쓰게 한다.
      final free = _maxPending - plan.length;
      _followUpRoom = free < 0
          ? 0
          : (free < _followUpMax ? free : _followUpMax);
      isTaken = _takenCheck(medicines);
      isSnoozeTaken = _snoozeTakenCheck(medicines);
      _lastSyncDay = DateTime(now.year, now.month, now.day);
    } catch (e, st) {
      debugPrint('[NotificationService.syncAll] plan failed: $e\n$st');
      return _syncTail ?? Future<void>.value();
    }
    final generation = ++_syncGeneration;
    Future<void> apply() async {
      // 더 새 요청이 뒤에 줄 서 있으면 그쪽이 맞춘다.
      if (generation != _syncGeneration) return;
      await _applyIfReady(plan, followUps, isTaken, isSnoozeTaken);
    }

    // 한 번에 하나씩: 앞선 맞추기가 끝난 뒤에 건다.
    final previous = _syncTail;
    return _syncTail = previous == null
        ? apply()
        : previous.then((_) => apply());
  }

  /// 앱이 다시 앞으로 올 때 부른다. 마지막으로 맞춘 날과 오늘이 다르면 알림을 다시
  /// 맞춘다. (T-261110-042)
  /// - 끝나는 약의 한 번 울리는 알림은 상한까지만 걸려 있다 — 뒤쪽 날짜를 채운다.
  /// - 끝난 약이 계획에서 빠지고, 같이 울리던 되풀이 알림이 개수를 다시 말한다.
  /// - 기기가 잃어버린 알림이 있으면 다시 걸린다.
  /// 앱을 켤 때 약 목록을 받은 적이 없으면([initAndSync]) 아무것도 하지 않는다.
  static Future<void> resyncIfNewDay() async {
    final medicines = _medicines;
    if (medicines == null) return;
    final now = clock();
    if (_lastSyncDay == DateTime(now.year, now.month, now.day)) return;
    await syncAll(medicines());
  }

  /// 정확한 알람 권한이 없을 때만 덜 정확한 예약으로 한 번 더 건다.
  /// 플러그인이 던지는 코드는 `exact_alarms_not_permitted`. 다른 예외는 그대로 올린다.
  /// (T-261208-015)
  static const _exactAlarmsNotPermitted = 'exact_alarms_not_permitted';

  static Future<void> _zonedScheduleWithFallback({
    required int id,
    String? title,
    String? body,
    required tz.TZDateTime scheduledDate,
    required NotificationDetails notificationDetails,
    required AndroidScheduleMode androidScheduleMode,
    String? payload,
    DateTimeComponents? matchDateTimeComponents,
  }) async {
    Future<void> schedule(AndroidScheduleMode mode) {
      return _plugin.zonedSchedule(
        id: id,
        title: title,
        body: body,
        scheduledDate: scheduledDate,
        notificationDetails: notificationDetails,
        androidScheduleMode: mode,
        payload: payload,
        matchDateTimeComponents: matchDateTimeComponents,
      );
    }

    try {
      await schedule(androidScheduleMode);
    } on PlatformException catch (error) {
      if (error.code != _exactAlarmsNotPermitted) rethrow;
      await schedule(AndroidScheduleMode.inexactAllowWhileIdle);
    }
  }

  /// 예외를 던지지 않는다 — 던지면 뒤에 줄 선 맞추기가 모두 같은 예외로 끝난다.
  static Future<void> _applyIfReady(
    List<DoseSlot> plan,
    List<FollowUp> followUps,
    bool Function(FollowUp) isTaken,
    bool Function(_DoseSnooze) isSnoozeTaken,
  ) async {
    try {
      final ready = _initFuture;
      if (ready == null) return;
      await ready;
      if (!_initialized) return;
      // 걸어 둔 것만 지운다. 이미 울려서 알림창에 떠 있는 알림은 남긴다.
      await _plugin.cancelAllPendingNotifications();
      // 아직 안 울린 다시 알림은 방금 지워졌다. 이미 떠 있는 것만 기억해 둔다.
      final now = clock();
      _followUps.removeWhere((_, followUp) => followUp.at.isAfter(now));
    } catch (e, st) {
      // 못 지웠으면 새로 걸지 않는다 — 옛 알림과 겹쳐 두 번 울린다.
      debugPrint('[NotificationService.syncAll] failed: $e\n$st');
      return;
    }
    for (final slot in plan) {
      assert(slot.id >= 0 && slot.id < _maxNotificationId);
      final date = slot.date;
      if (date != null) {
        // 끝나는 날이 있는 약 — 그 날짜에 한 번만 울린다. (T-261110-042)
        try {
          await _zonedScheduleWithFallback(
            id: slot.id,
            title: '약먹자 💊',
            body: slot.body,
            scheduledDate: tz.TZDateTime(
              tz.local,
              date.year,
              date.month,
              date.day,
              slot.hour,
              slot.minute,
            ),
            notificationDetails: _notificationDetails,
            androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
            payload: _dosePayload(slot.hour, slot.minute),
          );
        } catch (e, st) {
          // 한 건이 실패해도(그 사이 시각이 지났거나 기기가 거절) 나머지는 건다.
          debugPrint(
            '[NotificationService.syncAll] one-off ${slot.id} failed: $e\n$st',
          );
        }
        continue;
      }
      final daily = slot.weekday == 0;
      try {
        await _zonedScheduleWithFallback(
          id: slot.id,
          title: '약먹자 💊',
          body: slot.body,
          scheduledDate: daily
              ? _nextDateTime(slot.hour, slot.minute)
              : _nextDateTimeOnWeekday(slot.weekday, slot.hour, slot.minute),
          notificationDetails: _notificationDetails,
          androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
          matchDateTimeComponents: daily
              ? DateTimeComponents.time
              : DateTimeComponents.dayOfWeekAndTime,
          payload: _dosePayload(slot.hour, slot.minute),
        );
      } catch (e, st) {
        // 한 시각이 실패해도 나머지 시각은 건다.
        debugPrint(
          '[NotificationService.syncAll] slot ${slot.id} failed: $e\n$st',
        );
      }
    }
    await _restoreSnoozes(isSnoozeTaken);
    // 체크하지 않은 약 시각의 자동 다시 알림. (T-261202-110)
    await _replaceFollowUps(followUps, isTaken);
  }

  /// 다시 알림의 약 시각에 먹을 약이 모두 체크됐는가. 부를 때의 기록을 본다.
  static bool Function(FollowUp) _takenCheck(Iterable<Medicine> medicines) {
    final alive = [
      for (final medicine in medicines)
        if (medicine.deletedAt == null) medicine,
    ];
    return (followUp) {
      final untaken = _untakenCounts(alive, followUp.doseDay);
      return (untaken[followUp.hour * 60 + followUp.minute] ?? 0) == 0;
    };
  }

  /// 미룬 알림의 약 시각에 먹을 약이 모두 체크됐는가(그 시각 약이 모두 휴지통에 갔거나
  /// 시각이 바뀌어 없어진 것 포함). 부를 때의 기록을 본다. (T-261206-106)
  /// - 복용일 = 울릴 시각 이전(같은 시각 포함)으로 가장 가까운 그 시:분의 날짜.
  ///   울릴 시각의 시:분이 약 시:분보다 이르면 전날이다(밤 11시 약을 미뤄 자정을 넘김) —
  ///   [_markDoseTaken] 과 같은 규칙.
  /// - payload 를 못 풀면 「다 먹음」으로 보지 않는다(건드리지 않는다).
  static bool Function(_DoseSnooze) _snoozeTakenCheck(
    Iterable<Medicine> medicines,
  ) {
    final alive = [
      for (final medicine in medicines)
        if (medicine.deletedAt == null) medicine,
    ];
    return (snooze) {
      final dose = _parseDosePayload(snooze.payload);
      if (dose == null) return false;
      final minuteOfDay = dose.$1 * 60 + dose.$2;
      final at = snooze.at;
      final doseDay = at.hour * 60 + at.minute < minuteOfDay
          ? DateTime(at.year, at.month, at.day - 1)
          : DateTime(at.year, at.month, at.day);
      return (_untakenCounts(alive, doseDay)[minuteOfDay] ?? 0) == 0;
    };
  }

  /// 맞추기가 대기 알림을 모두 지운 뒤, 아직 안 지난 「10분 뒤 다시」만 다시 건다.
  /// 그 약 시각을 다 먹은([isTaken]) 것은 다시 걸지 않고 목록에서 뺀다. (T-261206-106)
  static Future<void> _restoreSnoozes(
    bool Function(_DoseSnooze) isTaken,
  ) async {
    // 목록 읽기는 _init 에서 끝냈다. 여기서 새 저장소 퓨처를 기다리지 않는다.
    if (!_snoozesReady) return;
    final now = clock();
    final before = _snoozes.length;
    _snoozes.removeWhere((item) => !item.at.isAfter(now) || isTaken(item));
    if (_snoozes.length != before) _persistSnoozes();
    for (final item in List<_DoseSnooze>.of(_snoozes)) {
      try {
        await _scheduleSnooze(item);
      } catch (e, st) {
        debugPrint(
          '[NotificationService.syncAll] snooze restore ${item.id} failed: $e\n$st',
        );
      }
    }
  }

  /// 약을 체크하거나 체크를 풀었을 때 부른다. 체크한 약 시각의 자동 다시 알림을
  /// 지우고(이미 떠 있는 것도), 체크를 풀었으면 다시 건다. (T-261202-110)
  /// 그 약 시각을 다 먹었으면 「10분/30분 뒤 다시」로 미룬 알림도 지운다. (T-261206-106)
  /// 맞추기와 같은 줄에 선다. 앱을 켤 때 약 목록을 받은 적이 없으면 아무것도 하지 않는다.
  static Future<void> refreshFollowUps() {
    final medicines = _medicines;
    if (medicines == null) return _syncTail ?? Future<void>.value();
    // 아직 시작 안 한 다시 맞추기가 줄에 있으면 그게 최신 기록을 본다(백업 복원처럼
    // 약이 한꺼번에 바뀌어도 한 번만 맞춘다).
    final queued = _syncTail;
    if (_followUpRefreshQueued && queued != null) return queued;
    _followUpRefreshQueued = true;
    Future<void> apply() async {
      _followUpRefreshQueued = false;
      try {
        final ready = _initFuture;
        if (ready == null) return;
        await ready;
        if (!_initialized) return;
        // 계획은 차례가 왔을 때의 기록으로 잡는다.
        final list = medicines().toList();
        // 그 약 시각을 다 먹은(체크·삭제) 미룬 알림을 지운다. 못 지운 것은 목록에
        // 남겨 다음에 다시 지운다. (T-261206-106)
        final isSnoozeTaken = _snoozeTakenCheck(list);
        var snoozesChanged = false;
        for (final snooze in List<_DoseSnooze>.of(_snoozes)) {
          if (!isSnoozeTaken(snooze)) continue;
          try {
            await _plugin.cancel(id: snooze.id);
            _snoozes.remove(snooze);
            snoozesChanged = true;
          } catch (e, st) {
            debugPrint(
              '[NotificationService.followUp] snooze cancel ${snooze.id} failed: $e\n$st',
            );
          }
        }
        if (snoozesChanged) _persistSnoozes();
        final followUps = planFollowUps(
          list,
          now: clock(),
          limit: _followUpRoom,
        );
        await _replaceFollowUps(followUps, _takenCheck(list));
      } catch (e, st) {
        debugPrint('[NotificationService.followUp] failed: $e\n$st');
      }
    }

    final previous = _syncTail;
    return _syncTail = previous == null
        ? apply()
        : previous.then((_) => apply());
  }

  /// 걸어 둔 자동 다시 알림을 [followUps] 로 바꾼다.
  /// - 빠진 것 중 아직 안 울린 것은 지운다.
  /// - 이미 울려 떠 있는 것은 그 약을 다 체크했을 때만 알림창에서 지운다.
  /// - 같은 약 시각의 「10분 뒤 다시」와 10분 안으로 겹치는 것은 두 번 울리지 않게 뺀다.
  static Future<void> _replaceFollowUps(
    List<FollowUp> followUps,
    bool Function(FollowUp) isTaken,
  ) async {
    final wanted = [
      for (final followUp in followUps)
        if (!_overlapsSnooze(followUp)) followUp,
    ];
    final wantedIds = {for (final followUp in wanted) followUp.id};
    final now = clock();
    // 하루 넘게 지난 것은 더 기억하지 않는다(알림창에서는 사용자가 지운다).
    final stale = now.subtract(const Duration(days: 1));
    _followUps.removeWhere(
      (id, followUp) => !wantedIds.contains(id) && followUp.at.isBefore(stale),
    );
    for (final entry in _followUps.entries.toList()) {
      if (wantedIds.contains(entry.key)) continue;
      final pending = entry.value.at.isAfter(now);
      if (!pending && !isTaken(entry.value)) continue;
      try {
        // cancel 은 대기 중인 것과 이미 떠 있는 것을 함께 지운다.
        await _plugin.cancel(id: entry.key);
        _followUps.remove(entry.key);
      } catch (e, st) {
        debugPrint(
          '[NotificationService.followUp] cancel ${entry.key} failed: $e\n$st',
        );
      }
    }
    for (final followUp in wanted) {
      assert(followUp.id >= 0 && followUp.id < _maxNotificationId);
      final at = followUp.at;
      try {
        // 같은 id 로 다시 걸면 바뀐 개수(일부만 체크)로 덮어쓴다.
        await _zonedScheduleWithFallback(
          id: followUp.id,
          title: '약먹자 💊',
          body: followUp.body,
          scheduledDate: tz.TZDateTime(
            tz.local,
            at.year,
            at.month,
            at.day,
            at.hour,
            at.minute,
          ),
          notificationDetails: _notificationDetails,
          androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
          payload: _dosePayload(followUp.hour, followUp.minute),
        );
        _followUps[followUp.id] = followUp;
      } catch (e, st) {
        debugPrint(
          '[NotificationService.followUp] schedule ${followUp.id} failed: $e\n$st',
        );
      }
    }
  }

  /// 같은 약 시각의 미루기가 이 다시 알림을 덮는가. (T-261202-110, T-261203-147)
  /// - 미룬 동안(울릴 때까지) 오는 자동 다시 알림은 뺀다 — 「30분 뒤 다시」를 눌렀는데
  ///   10분·20분 뒤에 또 울리지 않게.
  /// - 미룬 알림 뒤 10분이 안 되게 붙는 것도 뺀다.
  /// (예: 08:03 에 10분 미루면 08:13 — 08:10·08:20 을 뺀다.
  ///  08:00 에 30분 미루면 08:30 — 08:10·08:20 을 뺀다.)
  static bool _overlapsSnooze(FollowUp followUp) {
    final payload = _dosePayload(followUp.hour, followUp.minute);
    for (final snooze in _snoozes) {
      if (snooze.payload != payload) continue;
      final from = snooze.at.subtract(_snooze30Lead);
      final until = snooze.at.add(_snoozeLead);
      if (followUp.at.isAfter(from) && followUp.at.isBefore(until)) return true;
    }
    return false;
  }

  /// 다음 해당 ISO 요일(1=월 … 7=일)의 지정 시:분 (현재 이후).
  static tz.TZDateTime _nextDateTimeOnWeekday(
    int isoWeekday,
    int hour,
    int minute, [
    tz.TZDateTime? at,
  ]) {
    // _nextDateTime 은 오늘/내일의 시:분만 맞춤 — 요일까지 달력 날짜로 전진.
    final first = _nextDateTime(hour, minute, at);
    final daysAhead = (isoWeekday - first.weekday) % 7;
    return tz.TZDateTime(
      tz.local,
      first.year,
      first.month,
      first.day + daysAhead,
      hour,
      minute,
    );
  }

  static tz.TZDateTime _nextDateTime(
    int hour,
    int minute, [
    tz.TZDateTime? at,
  ]) {
    final now = at ?? tz.TZDateTime.now(tz.local);
    final today = tz.TZDateTime(
      tz.local,
      now.year,
      now.month,
      now.day,
      hour,
      minute,
    );
    if (!today.isBefore(now)) return today;
    // 「24시간 뒤」가 아니라 달력으로 다음 날 — 서머타임이 바뀌는 날에도 시:분이 그대로다.
    return tz.TZDateTime(
      tz.local,
      now.year,
      now.month,
      now.day + 1,
      hour,
      minute,
    );
  }

  /// 앱이 떠 있을 때 알림 단추를 누르면 플러그인이 이 함수를 부른다.
  /// 반환 퓨처를 플러그인이 기다리지 않으므로, 시험은 [settleForTest] 로 끝을 본다.
  static void _onNotificationResponse(NotificationResponse response) {
    _responseChain = _responseChain.then((_) async {
      try {
        await _handleResponse(response);
      } catch (e, st) {
        debugPrint('[NotificationService.response] failed: $e\n$st');
      }
    });
  }

  static Future<void> _responseChain = Future<void>.value();
  static bool _launchHandled = false;
  static SharedPreferences? _prefs;
  static final List<_DoseSnooze> _snoozes = <_DoseSnooze>[];
  static bool _snoozesReady = false;

  /// 단추로 앱이 켜진 응답을 한 번만 처리한다. 플러그인은 이 값을 지우지 않는다.
  static Future<void> _consumeLaunchResponse() async {
    if (_launchHandled) return;
    _launchHandled = true;
    final details = await _plugin.getNotificationAppLaunchDetails();
    if (details == null || !details.didNotificationLaunchApp) return;
    final response = details.notificationResponse;
    if (response == null) return;
    await _handleResponse(response);
  }

  static Future<void> _handleResponse(NotificationResponse response) async {
    if (response.notificationResponseType !=
        NotificationResponseType.selectedNotificationAction) {
      return;
    }
    final dose = _parseDosePayload(response.payload);
    if (dose == null) return;
    switch (response.actionId) {
      case _takeActionId:
        _markDoseTaken(
          dose.$1,
          dose.$2,
          doseDay:
              _followUpDoseDay(response.id, dose.$1, dose.$2) ??
              _slotDoseDay(response.id, dose.$1, dose.$2),
        );
      case _snoozeActionId:
        await _snoozeDose(dose.$1, dose.$2);
      case _snooze30ActionId:
        await _snoozeDose(dose.$1, dose.$2, lead: _snooze30Lead);
      default:
        return;
    }
    // 먹음 → 그 시각의 자동 다시 알림을 지운다. 미룸 → 같은 분의 자동 다시 알림을 뺀다.
    // 기다리지 않는다 — 앱을 켜는 중(_init 안)이면 준비가 끝나야 줄이 풀린다. (T-261202-110)
    unawaited(refreshFollowUps());
  }

  /// `dose:HH:mm`. 시각이 아니면 null.
  static (int, int)? _parseDosePayload(String? payload) {
    if (payload == null) return null;
    final match = RegExp(r'^dose:(\d{2}):(\d{2})$').firstMatch(payload);
    if (match == null) return null;
    final hour = int.parse(match.group(1)!);
    final minute = int.parse(match.group(2)!);
    if (hour > 23 || minute > 59) return null;
    return (hour, minute);
  }

  /// 자동 다시 알림 id 에서 원래 약 시각의 날짜를 푼다. 다시 알림이 아니거나,
  /// id 가 [hour]:[minute] 과 맞지 않거나, 어제·오늘이 아니면 null. (T-261202-110)
  /// payload(`dose:HH:mm`)는 그대로 두고 id 로 푼다 — id 에 날짜 번호(% 1000)가 들어 있다.
  static DateTime? _followUpDoseDay(int? id, int hour, int minute) {
    if (id == null) return null;
    final rest = id - 3000000;
    if (rest < 0 || rest >= 1000 * 2880) return null;
    final minuteOfDay = (rest % 2880) ~/ 2;
    if (minuteOfDay != hour * 60 + minute) return null;
    final now = clock();
    // 다시 알림은 약 시각에서 길어야 20분 뒤라, 어제·오늘 약 시각만 본다.
    for (var back = 0; back <= 1; back++) {
      final day = DateTime(now.year, now.month, now.day - back);
      final followUp = FollowUp(
        doseDay: day,
        hour: hour,
        minute: minute,
        round: rest % 2 + 1,
        at: day,
        count: 1,
      );
      if (followUp.id == id) return day;
    }
    return null;
  }

  /// 1회 알림·요일 알림 id 에서 어제·오늘 중 그 알림의 날을 푼다. (T-261208-014)
  /// 매일 알림(요일칸 0)은 날마다 id 가 같아 가리지 않고 null.
  /// 어제·오늘 어느 쪽과도 안 맞으면 null — 그러면 지금 시각 규칙으로 떨어진다.
  /// id 는 [DoseSlot.id] 와 맞춰 본다.
  static DateTime? _slotDoseDay(int? id, int hour, int minute) {
    if (id == null) return null;
    final now = clock();
    for (var back = 1; back >= 0; back--) {
      final day = DateTime(now.year, now.month, now.day - back);
      final once = DoseSlot(
        hour: hour,
        minute: minute,
        weekday: day.weekday,
        count: 1,
        date: day,
      );
      if (once.id == id) return day;
      // 요일칸은 1~7. 0(매일)은 어제·오늘이 같은 id 라 넣지 않는다.
      final weekly = DoseSlot(
        hour: hour,
        minute: minute,
        weekday: day.weekday,
        count: 1,
      );
      if (weekly.id == id) return day;
    }
    return null;
  }

  /// 「먹었어요」. 그 날(기본은 오늘) 그 시각의 안 먹은 약을 모두 먹음으로 남긴다.
  /// - [doseDay] 가 없고 지금이 약 시각 이후면 오늘 기록으로 남긴다.
  /// - [doseDay] 가 없고 지금이 약 시각보다 이르면 어제 울린 알림이다(밤 11시 약을
  ///   자정 넘어 누름). 어제 기록으로 남기고 [lateDoseRecorded] 로 알린다. (T-261203-147)
  /// - [doseDay] 가 있으면(자정을 넘은 다시 알림) 그 날 기록으로 남긴다. (T-261202-110)
  static void _markDoseTaken(int hour, int minute, {DateTime? doseDay}) {
    final now = clock();
    final today = DateTime(now.year, now.month, now.day);
    final DateTime day;
    if (doseDay != null) {
      day = DateTime(doseDay.year, doseDay.month, doseDay.day);
      // 아직 오지 않은 약 시각은 남기지 않는다.
      if (DateTime(day.year, day.month, day.day, hour, minute).isAfter(now)) {
        return;
      }
    } else if (now.hour * 60 + now.minute < hour * 60 + minute) {
      // 오늘 그 시각은 아직 안 왔다 — 어제 울린 알림이다.
      day = DateTime(now.year, now.month, now.day - 1);
    } else {
      day = today;
    }
    final medicines = _medicines?.call();
    if (medicines == null) return;
    var marked = false;
    for (final medicine in medicines) {
      if (medicine.deletedAt != null) continue;
      if (!medicine.isActiveOn(day)) continue;
      if (!medicine.isOnWeekday(day.weekday)) continue;
      for (final time in medicine.times) {
        if (time.hour != hour || time.minute != minute) continue;
        medicine.markTakenOn(day, time);
        marked = true;
        break;
      }
    }
    if (marked && day != today) {
      lateDoseRecorded.value = LateDoseRecord(
        day: day,
        hour: hour,
        minute: minute,
        today: today,
      );
    }
  }

  /// 「10분 뒤 다시」·「30분 뒤 다시」. 지금 + [lead] 에 1회 알림.
  /// id 는 800000 + 울릴 시각의 하루 중 분. (T-261203-147: 30분 추가)
  static Future<void> _snoozeDose(
    int hour,
    int minute, {
    Duration lead = _snoozeLead,
  }) async {
    final fireAt = clock().add(lead);
    final snooze = _DoseSnooze(
      at: fireAt,
      payload: _dosePayload(hour, minute),
      body: _bodyForDose(hour, minute),
    );
    _snoozes.removeWhere((item) => item.id == snooze.id);
    _snoozes.add(snooze);
    _persistSnoozes();
    try {
      await _scheduleSnooze(snooze);
    } catch (e, st) {
      debugPrint('[NotificationService.snooze] schedule failed: $e\n$st');
    }
  }

  /// 그 시각 알림과 같은 문구. 오늘 이미 울린 한 번 알림도 보게 자정부터 계획을 잡는다.
  static String _bodyForDose(int hour, int minute) {
    final medicines = _medicines?.call();
    if (medicines == null) return '드실 약이 있어요.';
    final now = clock();
    final start = DateTime(now.year, now.month, now.day);
    final List<DoseSlot> slots;
    try {
      slots = planSlots(medicines, now: start);
    } catch (e, st) {
      debugPrint('[NotificationService.snooze] body failed: $e\n$st');
      return '드실 약이 있어요.';
    }
    for (final slot in slots) {
      if (slot.hour != hour || slot.minute != minute) continue;
      final day = slot.date;
      if (day != null) {
        final sameDay =
            day.year == start.year &&
            day.month == start.month &&
            day.day == start.day;
        if (!sameDay) continue;
      } else if (slot.weekday != 0 && slot.weekday != now.weekday) {
        continue;
      }
      return slot.body;
    }
    return '드실 약이 있어요.';
  }

  static Future<void> _scheduleSnooze(_DoseSnooze snooze) async {
    final at = snooze.at;
    assert(snooze.id >= 0 && snooze.id < _maxNotificationId);
    await _zonedScheduleWithFallback(
      id: snooze.id,
      title: '약먹자 💊',
      body: snooze.body,
      scheduledDate: tz.TZDateTime(
        tz.local,
        at.year,
        at.month,
        at.day,
        at.hour,
        at.minute,
        at.second,
      ),
      notificationDetails: _notificationDetails,
      androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
      payload: snooze.payload,
    );
  }

  /// 준비 때 한 번 읽는다. 실패하면 목록을 비우거나 덮어쓰지 않는다.
  static Future<void> _loadSnoozes() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getStringList(_snoozePrefsKey) ?? const <String>[];
      _prefs = prefs;
      _snoozes
        ..clear()
        ..addAll([for (final item in raw) ?_DoseSnooze.decode(item)]);
      _snoozesReady = true;
    } catch (e, st) {
      debugPrint('[NotificationService.snooze] read failed: $e\n$st');
    }
  }

  /// 메모리 목록을 기기에 적는다. 캐시는 바로 바뀌고, 디스크 쓰기는 기다리지 않는다.
  static void _persistSnoozes() {
    final prefs = _prefs;
    if (prefs == null) return;
    prefs.setStringList(_snoozePrefsKey, [
      for (final item in _snoozes) item.encode(),
    ]);
  }

  // 테스트 전용 접근자 — 순수 계산 로직(다음 알림 시각)을 단위 테스트로 검증.
  // 동작/디자인 변경 없음(기존 private 로직을 그대로 위임).
  @visibleForTesting
  static tz.TZDateTime nextDateTimeForTest(
    int hour,
    int minute, {
    tz.TZDateTime? now,
  }) => _nextDateTime(hour, minute, now);

  @visibleForTesting
  static tz.TZDateTime nextDateTimeOnWeekdayForTest(
    int isoWeekday,
    int hour,
    int minute, {
    tz.TZDateTime? now,
  }) => _nextDateTimeOnWeekday(isoWeekday, hour, minute, now);

  /// 떠 있는 앱에서 받은 알림 단추 처리가 끝날 때까지 기다린다.
  @visibleForTesting
  static Future<void> settleForTest() => _responseChain;

  /// 시험마다 처음 상태(알림 준비 전)에서 시작하게 한다.
  @visibleForTesting
  static void resetForTest() {
    _initialized = false;
    _initFuture = null;
    _syncTail = null;
    _syncGeneration = 0;
    _medicines = null;
    _enabling = null;
    enabled.value = null;
    lateDoseRecorded.value = null;
    clock = DateTime.now;
    _lastSyncDay = null;
    _responseChain = Future<void>.value();
    _launchHandled = false;
    _prefs = null;
    _snoozes.clear();
    _snoozesReady = false;
    _followUps.clear();
    _followUpRoom = _followUpMax;
    _followUpRefreshQueued = false;
    unawaited(_changesSubscription?.cancel());
    _changesSubscription = null;
  }

  /// 줄 선 맞추기·자동 다시 알림 맞추기가 모두 끝날 때까지 기다린다.
  @visibleForTesting
  static Future<void> settleSyncForTest() async {
    await _responseChain;
    while (true) {
      final tail = _syncTail;
      if (tail == null) return;
      await tail;
      if (identical(tail, _syncTail)) return;
    }
  }
}

/// 알림의 「먹었어요」를 오늘이 아닌 날의 기록으로 남긴 것. (T-261203-147)
@immutable
class LateDoseRecord {
  const LateDoseRecord({
    required this.day,
    required this.hour,
    required this.minute,
    required this.today,
  });

  /// 기록을 남긴 날(0시).
  final DateTime day;
  final int hour;
  final int minute;

  /// 남길 때의 오늘(0시). 「어제」인지 가린다.
  final DateTime today;

  bool get isYesterday =>
      DateTime(today.year, today.month, today.day - 1) == day;
}

/// 「10분 뒤 다시」로 걸어 둔 1회 알림. 맞추기가 대기 알림을 지운 뒤 다시 건다.
class _DoseSnooze {
  _DoseSnooze({required this.at, required this.payload, required this.body});

  final DateTime at;
  final String payload;
  final String body;

  int get id => NotificationService._snoozeIdBase + at.hour * 60 + at.minute;

  String encode() => jsonEncode({
    'at': at.millisecondsSinceEpoch,
    'payload': payload,
    'body': body,
  });

  static _DoseSnooze? decode(String raw) {
    try {
      final map = jsonDecode(raw);
      if (map is! Map) return null;
      final at = map['at'];
      final payload = map['payload'];
      final body = map['body'];
      if (at is! int || payload is! String || body is! String) return null;
      return _DoseSnooze(
        at: DateTime.fromMillisecondsSinceEpoch(at),
        payload: payload,
        body: body,
      );
    } catch (_) {
      return null;
    }
  }
}
