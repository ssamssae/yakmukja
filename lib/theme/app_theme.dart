import 'package:flutter/material.dart';

/// 약먹자 디자인 토큰. 토스톤 라이트(프리텐다드·회색 글자·#F2F4F6) + 브랜드 초록.
/// 색·간격·라운드 토큰을 한 곳에 모아 화면 코드에서 직접 hex 박지 않도록 한다.
class AppColors {
  AppColors._();

  // 베이스
  static const bg = Color(0xFFF2F4F6); // scaffold 오프화이트
  static const surface = Color(0xFFFFFFFF); // 카드
  // 토스톤은 그림자를 쓰지 않는다. 꼭 필요하면 0 1px 2px 4% 까지만. (T-261130-006)
  static const shadow = Color(0x0A000000); // black 4%

  // 포인트 (약먹자 = 그린. 토스 파랑은 쓰지 않는다)
  static const primary = Color(0xFF22C55E);
  static const primaryDark = Color(0xFF16A34A); // 초록 글자
  static Color get primarySoft => primary.withValues(alpha: 0.12);

  // 텍스트 (토스톤)
  static const textStrong = Color(0xFF191F28);
  static const textBody = Color(0xFF4E5968);
  static const textFaint = Color(0xFF8B95A1);

  // 상태 (완료 = green, primary 와 동일 계열로 통일)
  static const success = Color(0xFF22C55E);
  static const danger = Color(0xFFEF4444);

  // 클린 클리니컬 토큰 (목업 /tmp/yak-mockup-B.html)
  static const line = Color(0xFFE5E8EB); // 리스트 행 구분선 (T-261130-006)
  static const greenSoft = Color(0xFFECFBF1); // 그린 아이콘칩 배경
  static const trackGrey = Color(0xFFE5E8EB); // 진행바 트랙
  static const chipGrey = Color(0xFFF2F4F6); // 대기 아이콘칩 배경
}

/// 간격 스케일 (4·8·12·16·20·24)
class AppSpace {
  AppSpace._();
  static const xs = 4.0;
  static const sm = 8.0;
  static const md = 12.0;
  static const lg = 16.0;
  static const xl = 20.0;
  static const xxl = 24.0;
}

class AppRadius {
  AppRadius._();
  // 휴지통 등 기존 카드. 메인 밖 화면은 이 값을 유지한다.
  static const card = 22.0;
  // 메인 흰 카드. 토스톤 16~20.
  static const homeCard = 20.0;
  static const button = 14.0;
  // 회색으로 채운 입력칸. (T-261130-006)
  static const input = 14.0;
  static const chip = 18.0;
}

class AppTheme {
  AppTheme._();

  static const fontFamily = 'Pretendard';

  static ThemeData get light {
    final scheme =
        ColorScheme.fromSeed(
          seedColor: AppColors.primary,
          brightness: Brightness.light,
        ).copyWith(
          surface: AppColors.surface,
          primary: AppColors.primary,
          error: AppColors.danger,
        );

    return ThemeData(
      useMaterial3: true,
      fontFamily: fontFamily,
      colorScheme: scheme,
      scaffoldBackgroundColor: AppColors.bg,
      textTheme: Typography.blackMountainView.apply(
        fontFamily: fontFamily,
        bodyColor: AppColors.textStrong,
        displayColor: AppColors.textStrong,
      ),
      appBarTheme: const AppBarTheme(
        centerTitle: true,
        scrolledUnderElevation: 0,
        elevation: 0,
        backgroundColor: AppColors.bg,
        foregroundColor: AppColors.textStrong,
        surfaceTintColor: Colors.transparent,
      ),
      // 흰 카드 · 그림자 없음. (T-261130-006)
      cardTheme: CardThemeData(
        elevation: 0,
        color: AppColors.surface,
        surfaceTintColor: Colors.transparent,
        shadowColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.card),
        ),
      ),
      // 회색으로 채운 입력칸 · 테두리 없음. 누르고 있을 때만 초록 테두리.
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: AppColors.bg,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppRadius.input),
          borderSide: BorderSide.none,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppRadius.input),
          borderSide: BorderSide.none,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppRadius.input),
          borderSide: const BorderSide(color: AppColors.primary, width: 1.5),
        ),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 14,
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: AppColors.surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      ),
      floatingActionButtonTheme: const FloatingActionButtonThemeData(
        elevation: 0,
        backgroundColor: AppColors.primary,
        foregroundColor: Colors.white,
      ),
    );
  }
}

/// 흰 카드 (Material Card 대신 직접 그릴 때 공용 데코). 그림자 없음. (T-261130-006)
BoxDecoration appCardDecoration({Color? color, BorderRadius? radius}) {
  return BoxDecoration(
    color: color ?? AppColors.surface,
    borderRadius: radius ?? BorderRadius.circular(AppRadius.card),
  );
}
