import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:yakmukja/main.dart';
import 'package:yakmukja/models/medicine.dart';
import 'package:yakmukja/screens/medicine_edit_screen.dart';
import 'package:yakmukja/services/notification_service.dart';
import 'package:yakmukja/theme/app_theme.dart';
import 'package:yakmukja/theme/renewal_theme.dart';

/// 약 등록 화면의 요일 빠른 선택과 시간 고르기 첫 값. (T-261203-147)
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

  tearDownAll(() async {
    await box.close();
  });

  Future<void> pumpEdit(WidgetTester tester, {DateTime? now}) async {
    tester.view.physicalSize = const Size(390, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final clock = now ?? DateTime(2026, 12, 3, 14, 7);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: MedicineEditScreen(now: () => clock),
      ),
    );
    await tester.pump();
  }

  group('시간 고르기 첫 값은 지금 시각을 5분 단위로 맞춘다', () {
    test('14:07 → 14:05', () {
      expect(pickerStartTime(DateTime(2026, 12, 3, 14, 7)), (
        hour: 14,
        minute: 5,
      ));
    });
    test('14:08 → 14:10', () {
      expect(pickerStartTime(DateTime(2026, 12, 3, 14, 8)), (
        hour: 14,
        minute: 10,
      ));
    });
    test('8:58 → 9:00 (시가 넘어간다)', () {
      expect(pickerStartTime(DateTime(2026, 12, 3, 8, 58)), (
        hour: 9,
        minute: 0,
      ));
    });
    test('23:58 → 0:00 (자정에서 돌아간다)', () {
      expect(pickerStartTime(DateTime(2026, 12, 3, 23, 58)), (
        hour: 0,
        minute: 0,
      ));
    });
  });

  testWidgets('「+ 직접 추가」 창은 오전 9:00 이 아니라 지금 시각 근처로 열린다', (tester) async {
    await pumpEdit(tester, now: DateTime(2026, 12, 3, 14, 7));

    final add = find.text('+ 직접 추가');
    await tester.ensureVisible(add);
    await tester.tap(add);
    await tester.pumpAndSettle();
    await tester.tap(find.text('추가'));
    await tester.pumpAndSettle();

    // 오후 2:05 가 들어간다(예전에는 늘 오전 9:00).
    expect(find.textContaining('2:05'), findsWidgets);
    expect(find.textContaining('9:00'), findsNothing);
  });

  testWidgets('「매일」을 눌러도 평일로 바뀌지 않고, 평일·주말 칩은 누른 대로 바뀐다', (tester) async {
    await pumpEdit(tester);

    // 새 약은 매일이다.
    expect(find.text('매일 알림을 받아요'), findsOneWidget);

    // 이미 매일인데 「매일」을 누르면 그대로 매일이다(예전에는 월~금으로 바뀜).
    await tester.ensureVisible(find.text('매일'));
    await tester.tap(find.text('매일'));
    await tester.pump();
    expect(find.text('매일 알림을 받아요'), findsOneWidget);

    await tester.tap(find.text('평일'));
    await tester.pump();
    expect(find.text('선택한 요일에만 알림을 받아요'), findsOneWidget);

    await tester.tap(find.text('주말'));
    await tester.pump();
    expect(find.text('선택한 요일에만 알림을 받아요'), findsOneWidget);

    await tester.tap(find.text('매일'));
    await tester.pump();
    expect(find.text('매일 알림을 받아요'), findsOneWidget);
  });

  testWidgets('요일 칩을 손으로 평일과 같게 고르면 「평일」이 켜진 것으로 보인다', (tester) async {
    await pumpEdit(tester);
    Color chipColor(String label) => tester
        .widget<Material>(
          find
              .ancestor(of: find.text(label), matching: find.byType(Material))
              .first,
        )
        .color!;

    expect(chipColor('매일'), RenewalColors.green);
    expect(chipColor('평일'), RenewalColors.fill);

    // 토·일을 끈다 → 월~금 = 평일.
    await tester.ensureVisible(find.text('토'));
    await tester.tap(find.text('토'));
    await tester.tap(find.text('일'));
    await tester.pump();

    expect(chipColor('평일'), RenewalColors.green);
    expect(chipColor('매일'), RenewalColors.fill);
    expect(chipColor('주말'), RenewalColors.fill);
  });
}
