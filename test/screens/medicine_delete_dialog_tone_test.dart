import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yakmukja/models/medicine.dart';
import 'package:yakmukja/screens/medicine_edit_screen.dart';
import 'package:yakmukja/theme/app_theme.dart';

/// 약 수정 화면의 「약 삭제」 확인 창 단추가 다른 확인 창(휴지통 비우기·백업 복원·
/// iCloud 백업 지우기)과 같은 모양이다 — 둥근 14 · 굵은 흰 글자. (T-261204-024)
void main() {
  testWidgets('「약 삭제」 확인 창의 「삭제」는 둥근 14 모서리 · 굵은 흰 글자 · 빨간 바탕이다', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final medicine = Medicine(
      name: '혈압약',
      dosage: '1알',
      times: [DoseTime(hour: 8, minute: 0)],
      memo: '',
      createdAt: DateTime(2026, 11, 1),
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: MedicineEditScreen(medicine: medicine),
      ),
    );
    await tester.pumpAndSettle();

    // 화면 아래 「삭제」를 눌러 확인 창을 연다(확인은 누르지 않는다).
    await tester.tap(find.widgetWithText(TextButton, '삭제'));
    await tester.pumpAndSettle();
    expect(find.text('약 삭제'), findsOneWidget);

    final confirm = find.widgetWithText(FilledButton, '삭제');
    expect(confirm, findsOneWidget);
    final style = tester.widget<FilledButton>(confirm).style!;
    final shape = style.shape?.resolve(<WidgetState>{});
    expect(shape, isA<RoundedRectangleBorder>());
    expect(
      (shape! as RoundedRectangleBorder).borderRadius,
      BorderRadius.circular(14),
    );
    expect(style.backgroundColor?.resolve(<WidgetState>{}), AppColors.danger);

    final label = tester.widget<Text>(
      find.descendant(of: confirm, matching: find.text('삭제')),
    );
    expect(label.style?.fontWeight, FontWeight.w700);
    expect(label.style?.color, Colors.white);
    expect(label.style?.fontFamily, AppTheme.fontFamily);
  });

  // 「"혈압약"을(를)」 같은 기계 말투 대신 받침에 맞는 조사를 쓴다. (T-261206-151)
  testWidgets('받침 있는 이름은 「을 삭제할까요?」로 묻는다', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final medicine = Medicine(
      name: '혈압약',
      dosage: '1알',
      times: [DoseTime(hour: 8, minute: 0)],
      memo: '',
      createdAt: DateTime(2026, 11, 1),
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: MedicineEditScreen(medicine: medicine),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.widgetWithText(TextButton, '삭제'));
    await tester.pumpAndSettle();

    expect(find.textContaining('"혈압약"을 삭제할까요?'), findsOneWidget);
    expect(find.textContaining('을(를)'), findsNothing);
  });
}
