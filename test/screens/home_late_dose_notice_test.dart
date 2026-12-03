import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:yakmukja/main.dart';
import 'package:yakmukja/models/medicine.dart';
import 'package:yakmukja/screens/home_screen.dart';
import 'package:yakmukja/services/notification_service.dart';
import 'package:yakmukja/theme/app_theme.dart';

/// 알림의 「먹었어요」를 자정 넘어 눌러 어제 약으로 남겼으면 홈이 알려 준다.
/// 오늘 화면에는 체크가 보이지 않아 아무 일도 없던 것처럼 보이기 때문이다.
/// (T-261203-147)
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Box<Medicine> box;

  setUpAll(() async {
    Hive.init(Directory.systemTemp.path);
    if (!Hive.isAdapterRegistered(0)) Hive.registerAdapter(MedicineAdapter());
    if (!Hive.isAdapterRegistered(1)) Hive.registerAdapter(DoseTimeAdapter());
    box = await Hive.openBox<Medicine>(medicineBoxName, bytes: Uint8List(0));
  });

  setUp(() async {
    NotificationService.resetForTest();
    await box.clear();
  });

  tearDown(NotificationService.resetForTest);

  tearDownAll(() async {
    await box.close();
  });

  DateTime now() => DateTime(2026, 11, 10, 0, 20);

  Future<void> pumpHome(WidgetTester tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await box.add(
      Medicine(
        name: '수면제',
        dosage: '1알',
        times: [DoseTime(hour: 23, minute: 0)],
        memo: '',
        createdAt: DateTime(2026, 11, 1),
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: HomeScreen(clock: now),
      ),
    );
    await tester.pump();
  }

  LateDoseRecord lastNight() => LateDoseRecord(
    day: DateTime(2026, 11, 9),
    hour: 23,
    minute: 0,
    today: DateTime(2026, 11, 10),
  );

  testWidgets('홈이 떠 있을 때 어제 약으로 남기면 「어제 … 약으로 기록했어요」를 띄운다', (tester) async {
    await pumpHome(tester);

    NotificationService.lateDoseRecorded.value = lastNight();
    await tester.pump();

    expect(find.text('어제 저녁 11:00 약으로 기록했어요'), findsOneWidget);
    // 한 번 띄우면 비운다 — 다음 기록도 다시 알린다.
    expect(NotificationService.lateDoseRecorded.value, isNull);
  });

  testWidgets('홈이 뜨기 전에 남긴 기록(꺼진 앱을 단추로 켬)도 홈이 뜰 때 알린다', (tester) async {
    NotificationService.lateDoseRecorded.value = lastNight();

    await pumpHome(tester);
    await tester.pump();

    expect(find.text('어제 저녁 11:00 약으로 기록했어요'), findsOneWidget);
    expect(NotificationService.lateDoseRecorded.value, isNull);
  });
}
