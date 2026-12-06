import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yakmukja/models/medicine.dart';
import 'package:yakmukja/services/notification_service.dart';

import '../support/fake_notification_center.dart';

/// 안드로이드 「알림 켜기」: 권한 창으로 켜지 못하면 이 앱의 알림 설정 화면을 연다.
/// 안드로이드 13 이상에서 두 번 거절하면 권한 창이 다시 뜨지 않는다. (T-261206-102)
List<Medicine> meds() => [
  Medicine(
    name: '혈압약',
    dosage: '1알',
    times: [DoseTime(hour: 8, minute: 0)],
    memo: '',
    createdAt: DateTime(2026, 11, 1),
  ),
];

/// MainActivity.kt 가 받는 채널. 앱 쪽 이름과 따로 적는다 — 둘이 갈리면 시험이 잡는다.
const _appSettings = MethodChannel('yakmukja/app_settings');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late FakeNotificationCenter center;

  /// 앱 설정 채널로 들어온 호출 이름(순서대로).
  late List<String> settingsCalls;

  setUp(() {
    NotificationService.resetForTest();
    settingsCalls = <String>[];
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_appSettings, null);
    center.uninstall();
  });

  /// 기기 쪽 MainActivity 흉내. [answer] 가 설정 화면을 연 결과를 정한다.
  void mockSettings(Future<Object?> Function() answer) {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_appSettings, (call) async {
          settingsCalls.add(call.method);
          return answer();
        });
  }

  /// 알림이 꺼진 기기에서 권한 창을 거절하는 사용자.
  Future<void> deniedOn(TargetPlatform platform) async {
    center = FakeNotificationCenter()..install(platform);
    center
      ..enabled = false
      ..grantOnRequest = false;
    await NotificationService.initAndSync(meds);
  }

  test('안드로이드: 권한을 못 받으면 이 앱의 알림 설정 화면을 연다', () async {
    await deniedOn(TargetPlatform.android);
    mockSettings(() async => true);

    final result = await NotificationService.requestEnable();

    expect(result, NotificationEnableResult.openedSettings);
    expect(settingsCalls, ['openNotificationSettings']);
    expect(NotificationService.enabled.value, isFalse);
  });

  test('안드로이드: 설정 화면을 열지 못하면 손으로 켜야 한다고 알려 준다', () async {
    await deniedOn(TargetPlatform.android);
    mockSettings(() async => false);

    final result = await NotificationService.requestEnable();

    expect(result, NotificationEnableResult.needsManual);
    expect(settingsCalls, ['openNotificationSettings']);
  });

  test('안드로이드: 설정 화면을 열다 기기가 오류를 내면 손으로 켜야 한다고 알려 준다', () async {
    await deniedOn(TargetPlatform.android);
    mockSettings(() async => throw PlatformException(code: 'no_activity'));

    final result = await NotificationService.requestEnable();

    expect(result, NotificationEnableResult.needsManual);
    expect(settingsCalls, ['openNotificationSettings']);
  });

  test('안드로이드: 기기 쪽 채널이 없으면(옛 빌드) 손으로 켜야 한다고 알려 준다', () async {
    // 채널 흉내를 걸지 않는다 → MissingPluginException.
    await deniedOn(TargetPlatform.android);

    final result = await NotificationService.requestEnable();

    expect(result, NotificationEnableResult.needsManual);
  });

  test('안드로이드: 권한을 받으면 설정 화면을 열지 않는다', () async {
    await deniedOn(TargetPlatform.android);
    mockSettings(() async => true);
    center.grantOnRequest = true;

    final result = await NotificationService.requestEnable();

    expect(result, NotificationEnableResult.granted);
    expect(settingsCalls, isEmpty);
  });

  test('iOS: 안드로이드 설정 채널을 부르지 않고 앱 설정 주소를 연다', () async {
    await deniedOn(TargetPlatform.iOS);
    mockSettings(() async => true);

    final result = await NotificationService.requestEnable();

    expect(result, NotificationEnableResult.openedSettings);
    expect(center.launchedUrls, ['app-settings:']);
    expect(settingsCalls, isEmpty);
  });
}
