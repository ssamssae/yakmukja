import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yakmukja/screens/medicine_edit_screen.dart';
import 'package:yakmukja/screens/settings_screen.dart';
import 'package:yakmukja/services/icloud_medicine_backup.dart';
import 'package:yakmukja/theme/app_theme.dart';
import 'package:yakmukja/widgets/renewal_dock.dart';

/// 접근성 최대 글자(배율 3.12)와 보통 글자에서
/// 홈 아래 메뉴와 약 등록 화면이 칸 밖으로 넘치지 않는다.
/// (T-261111-042)
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const widths = <double>[375, 402];
  const scales = <double>[1, 3.12];

  Future<void> setSurface(
    WidgetTester tester, {
    required double width,
    required double textScale,
  }) async {
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    tester.view.physicalSize = Size(width, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  List<Object> takeErrors(WidgetTester tester) {
    final errors = <Object>[];
    while (true) {
      final error = tester.takeException();
      if (error == null) return errors;
      errors.add(error);
    }
  }

  Finder dockBar() {
    return find
        .descendant(
          of: find.byType(RenewalDock),
          matching: find.byType(Container),
        )
        .first;
  }

  group('홈 아래 메뉴', () {
    for (final width in widths) {
      for (final scale in scales) {
        testWidgets('폭 $width·글씨 $scale배에서 메뉴 글자가 칸 안에 있다', (tester) async {
          await setSurface(tester, width: width, textScale: scale);
          await tester.pumpWidget(
            MaterialApp(
              theme: AppTheme.light,
              home: const Scaffold(
                body: SizedBox.expand(),
                bottomNavigationBar: RenewalDock(index: 0),
              ),
            ),
          );
          await tester.pump();

          expect(takeErrors(tester), isEmpty);
          final bar = tester.getRect(dockBar());
          // 흰 탭바(T-261130-006): 보통 글자에서 50 + 아래 여백 6.
          if (scale == 1) {
            expect(bar.height, 56);
          } else {
            expect(bar.height, greaterThanOrEqualTo(56));
          }
          for (final label in ['약 목록', '약 등록', '설정']) {
            expect(find.text(label), findsOneWidget);
            final rect = tester.getRect(find.text(label));
            expect(
              rect.left,
              greaterThanOrEqualTo(bar.left - 0.1),
              reason: label,
            );
            expect(
              rect.right,
              lessThanOrEqualTo(bar.right + 0.1),
              reason: label,
            );
            expect(
              rect.top,
              greaterThanOrEqualTo(bar.top - 0.1),
              reason: label,
            );
            expect(
              rect.bottom,
              lessThanOrEqualTo(bar.bottom + 0.1),
              reason: label,
            );
          }
        });
      }
    }
  });

  group('약 등록', () {
    for (final width in widths) {
      for (final scale in scales) {
        testWidgets('폭 $width·글씨 $scale배에서 제목·요일·저장이 칸 안에 있다', (tester) async {
          await setSurface(tester, width: width, textScale: scale);
          await tester.pumpWidget(
            MaterialApp(
              theme: AppTheme.light,
              home: const MedicineEditScreen(),
            ),
          );
          await tester.pump();

          expect(takeErrors(tester), isEmpty);

          // 복용량은 「선택」 묶음 카드의 한 줄이다(T-261130-006). 줄 이름·값과
          // 묶음 이름이 칸 안에 있고, 보통 글자에서 이름과 「고르기」가 한 줄이다.
          final title = tester.getRect(find.text('복용량'));
          final pick = tester.getRect(find.text('고르기'));
          final group = tester.getRect(find.text('선택'));
          final card = tester.getRect(
            find
                .ancestor(
                  of: find.text('복용량'),
                  matching: find.byType(DecoratedBox),
                )
                .first,
          );
          expect(title.left, greaterThanOrEqualTo(card.left - 0.1));
          expect(title.right, lessThanOrEqualTo(card.right + 0.1));
          expect(pick.left, greaterThanOrEqualTo(card.left - 0.1));
          expect(pick.right, lessThanOrEqualTo(card.right + 0.1));
          expect(group.left, greaterThanOrEqualTo(card.left - 0.1));
          expect(group.right, lessThanOrEqualTo(card.right + 0.1));
          expect(group.bottom, lessThanOrEqualTo(card.top + 0.1));
          if (scale == 1) {
            expect((title.center.dy - pick.center.dy).abs(), lessThan(2));
          }

          for (final label in ['월', '화', '수', '목', '금', '토', '일']) {
            final text = tester.renderObject<RenderParagraph>(find.text(label));
            expect(text.debugHasOverflowShader, isFalse, reason: label);
            final circle = tester.getRect(
              find
                  .ancestor(of: find.text(label), matching: find.byType(Ink))
                  .first,
            );
            final glyph = tester.getRect(find.text(label));
            expect(
              glyph.left,
              greaterThanOrEqualTo(circle.left - 0.1),
              reason: label,
            );
            expect(
              glyph.right,
              lessThanOrEqualTo(circle.right + 0.1),
              reason: label,
            );
            expect(
              glyph.top,
              greaterThanOrEqualTo(circle.top - 0.1),
              reason: label,
            );
            expect(
              glyph.bottom,
              lessThanOrEqualTo(circle.bottom + 0.1),
              reason: label,
            );
          }
          if (scale == 1) {
            final top = tester.getRect(find.text('월')).center.dy;
            expect(
              (tester.getRect(find.text('일')).center.dy - top).abs(),
              lessThan(1),
            );
          }

          final save = tester.renderObject<RenderParagraph>(find.text('저장'));
          expect(save.debugHasOverflowShader, isFalse);
          final button = tester.getRect(
            find
                .ancestor(of: find.text('저장'), matching: find.byType(Ink))
                .first,
          );
          final saveRect = tester.getRect(find.text('저장'));
          expect(saveRect.top, greaterThanOrEqualTo(button.top - 0.1));
          expect(saveRect.bottom, lessThanOrEqualTo(button.bottom + 0.1));
          expect(saveRect.left, greaterThanOrEqualTo(button.left - 0.1));
          expect(saveRect.right, lessThanOrEqualTo(button.right + 0.1));
          // 아래 고정 저장 단추 = 높이 56 (T-261130-006, 종전 60).
          if (scale == 1) {
            expect(button.height, 56);
          } else {
            expect(button.height, greaterThanOrEqualTo(56));
          }
        });
      }
    }
  });

  group('설정 백업', () {
    // T-261116-043 — 아이폰은 iCloud 줄이 파일 줄 위에 더 붙는다. 두 기기 모두 본다.
    const labelsFor = {
      TargetPlatform.android: [
        '파일로 백업',
        '파일에서 복원',
        '폰을 바꾸거나 아이폰으로 옮길 때도 이 파일로 복원하면 돼요. '
            '백업 파일에는 약 이름과 복용 기록이 들어 있어요. 믿을 수 있는 곳에 보관해 주세요.',
      ],
      TargetPlatform.iOS: [
        'iCloud에 백업',
        '2026-11-16 19:05',
        '2KB',
        '복원',
        '지우기',
        '로그인 없이 이 기기의 iCloud에 약 목록과 복용 기록을 저장해요. '
            '같은 Apple 계정의 새 아이폰·아이패드에서 복원할 수 있어요. 최근 백업 5개를 보관해요.',
        '파일로 백업',
        '파일에서 복원',
        '안드로이드 폰으로 옮길 때는 파일로 백업해 새 폰에서 복원하세요. '
            '백업 파일에는 약 이름과 복용 기록이 들어 있어요. 믿을 수 있는 곳에 보관해 주세요.',
      ],
    };

    for (final MapEntry(key: platform, value: labels) in labelsFor.entries) {
      for (final width in widths) {
        for (final scale in scales) {
          testWidgets('${platform.name} 폭 $width·글씨 $scale배에서 백업 줄이 칸 안에 있다', (
            tester,
          ) async {
            await setSurface(tester, width: width, textScale: scale);
            await tester.pumpWidget(
              MaterialApp(
                locale: const Locale('ko'),
                supportedLocales: const [Locale('ko'), Locale('en')],
                localizationsDelegates: GlobalMaterialLocalizations.delegates,
                theme: AppTheme.light,
                home: SettingsScreen(
                  platform: platform,
                  icloud: platform == TargetPlatform.iOS
                      ? _QuietICloud()
                      : null,
                ),
              ),
            );
            await tester.pump();
            await tester.pump();

            expect(takeErrors(tester), isEmpty);
            for (final label in labels) {
              // 큰 글씨에서는 아래쪽 줄이 아직 만들어지지 않았을 수 있어 내려가며 찾는다.
              await tester.scrollUntilVisible(
                find.text(label),
                200,
                scrollable: find.byType(Scrollable).first,
              );
              final text = tester.renderObject<RenderParagraph>(
                find.text(label),
              );
              expect(text.debugHasOverflowShader, isFalse, reason: label);
              final rect = tester.getRect(find.text(label));
              expect(rect.left, greaterThanOrEqualTo(-0.1), reason: label);
              expect(rect.right, lessThanOrEqualTo(width + 0.1), reason: label);
              expect(rect.width, greaterThan(0), reason: label);
            }
          });
        }
      }
    }
  });
}

/// 글자 크기 시험은 기기 iCloud 를 부르지 않는다.
class _QuietICloud extends ICloudMedicineBackup {
  @override
  Future<List<ICloudBackupFile>> list() async => [
    ICloudBackupFile(
      name: 'yakmukja-backup-20261116-1905.json',
      modified: DateTime(2026),
      size: 2048,
    ),
  ];
}
