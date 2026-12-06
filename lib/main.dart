import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:hive_ce_flutter/hive_ce_flutter.dart';

import 'config.dart';
import 'models/medicine.dart';
import 'screens/splash_screen.dart';
import 'services/ads_service.dart';
import 'services/iap_service.dart';
import 'services/local_store_recovery.dart';
import 'services/notification_service.dart';
import 'theme/app_theme.dart';

const String medicineBoxName = 'medicines';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);

  Object? fatalError;
  try {
    await _initLocalStore();
  } catch (e, st) {
    debugPrint('[main] Hive init fatal: $e\n$st');
    fatalError = e;
  }

  runApp(
    fatalError == null
        ? const YakmukjaApp()
        : _FatalErrorApp(error: fatalError),
  );

  if (fatalError == null) {
    _startDeferredColdStartWork();
  }
}

Future<void> _initLocalStore() async {
  await Hive.initFlutter();
  Hive.registerAdapter(MedicineAdapter());
  Hive.registerAdapter(DoseTimeAdapter());
  try {
    await Hive.openBox<Medicine>(medicineBoxName);
  } catch (e, st) {
    final preserved = await preserveCorruptBoxInAppDocuments(medicineBoxName);
    debugPrint('[main] openBox failed, preserved box (${preserved?.path}) '
        'then starting fresh: $e\n$st');
    await Hive.deleteBoxFromDisk(medicineBoxName);
    await Hive.openBox<Medicine>(medicineBoxName);
  }
  if (kScreenshotSeed) {
    await _seedScreenshotData();
  }
}

/// 스토어 스크린샷용 샘플 약. 보관함이 비어 있을 때만 넣는다.
Future<void> _seedScreenshotData() async {
  final box = Hive.box<Medicine>(medicineBoxName);
  if (box.isNotEmpty) return;
  final now = DateTime.now();
  await box.addAll([
    Medicine(
      name: '비타민D',
      dosage: '1알',
      times: [DoseTime(hour: 8, minute: 0)],
      memo: '',
      createdAt: now,
    ),
    Medicine(
      name: '오메가3',
      dosage: '2알',
      times: [DoseTime(hour: 8, minute: 0), DoseTime(hour: 20, minute: 0)],
      memo: '',
      createdAt: now,
    ),
    Medicine(
      name: '유산균',
      dosage: '1알',
      times: [DoseTime(hour: 21, minute: 30)],
      memo: '',
      createdAt: now,
    ),
  ]);
}

void _startDeferredColdStartWork() {
  unawaited(
    Future<void>(() async {
      await _runDeferredStartupStep('pruneOldRecords', () {
        // 30일 초과 복용 기록 정리 (무한 누적 방지). 첫 프레임 이후로 미뤄
        // cold-start 흰 화면 시간을 늘리지 않는다.
        // 휴지통 30일 경과분도 함께 영구 삭제. (T-260614-12)
        final cutoff = DateTime.now().subtract(Medicine.trashRetention);
        for (final m in Hive.box<Medicine>(medicineBoxName).values.toList()) {
          m.pruneOldRecords();
          if (m.deletedAt != null && m.deletedAt!.isBefore(cutoff)) {
            m.delete();
          }
        }
      });
      // 결제 준비(광고 제거 구매 복원)와 알림 맞추기는 서로 기다리지 않는다.
      // - 알림 준비는 권한 창이 닫힐 때까지 기다릴 수 있다. 복원이 그 뒤로 밀리면
      //   구매한 사람에게 배너가 잠깐 보인다.
      // - 스토어 연결이 느려도 알림은 바로 맞춰져야 한다. (T-261110-023)
      final iapReady = _runDeferredStartupStep(
        'IapService.init',
        IapService.init,
      );
      if (!kScreenshotMode) {
        // 알림을 준비하고, 기기에 걸린 알림을 약 목록과 다시 맞춘다.
        // 스토어 스크린샷 캡처 때는 알림권한 다이얼로그가 뜨지 않게 건너뛴다.
        await _runDeferredStartupStep(
          'NotificationService.initAndSync',
          () => NotificationService.initAndSync(
            () => Hive.box<Medicine>(medicineBoxName).values,
            // 약을 체크하면 그 시각의 자동 다시 알림을 지운다. (T-261202-110)
            changes: Hive.box<Medicine>(medicineBoxName).watch(),
          ),
        );
      }
      await iapReady;
      if (!kScreenshotMode) {
        // 스토어 스크린샷 캡처 시 광고 로드를 끈다.
        await _runDeferredStartupStep('AdsService.init', AdsService.init);
      }
    }),
  );
}

Future<void> _runDeferredStartupStep(
  String label,
  FutureOr<void> Function() action,
) async {
  try {
    await action();
  } catch (e, st) {
    debugPrint('[main] deferred $label failed: $e\n$st');
  }
}

class _FatalErrorApp extends StatelessWidget {
  final Object error;
  const _FatalErrorApp({required this.error});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light,
      home: Scaffold(
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(
                  Icons.error_outline,
                  color: AppColors.primary,
                  size: 48,
                ),
                const SizedBox(height: 16),
                const Text(
                  '앱을 시작할 수 없어요',
                  style: TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textStrong,
                  ),
                ),
                const SizedBox(height: 8),
                const Text(
                  '저장소 초기화 중 오류가 발생했습니다. 앱을 재실행해 주세요.',
                  style: TextStyle(color: AppColors.textBody),
                ),
                const SizedBox(height: 16),
                Text(
                  '$error',
                  style: const TextStyle(
                    color: AppColors.textFaint,
                    fontSize: 12,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class YakmukjaApp extends StatelessWidget {
  const YakmukjaApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: '약먹자',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light,
      // 한국어 앱이다 — 붙여넣기 같은 기본 문구와 화면 읽기 안내를 한국어로 낸다.
      // (T-261110-025)
      supportedLocales: const [Locale('ko')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      home: const SplashScreen(),
    );
  }
}
