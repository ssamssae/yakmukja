import 'package:flutter/material.dart';

import 'app_theme.dart';

/// 토스톤 색. 회색 바탕 · 흰 카드 · 그라데이션 없음. 기존 토큰과 같은 값은
/// [AppColors] 를 가리킨다. (T-261130-006)
class RenewalColors {
  RenewalColors._();

  static const green = AppColors.primary;
  static const greenDeep = AppColors.primaryDark;
  static const green50 = Color(0xFFEAFBF0);
  static const ink = AppColors.textStrong;
  static const body = AppColors.textBody;
  static const faint = AppColors.textFaint;
  static const hush = Color(0xFFB0B8C1);
  static const ring = Color(0xFFD5DAE0);
  static const line = Color(0xFFE5E8EB);
  static const fill = AppColors.bg;
  static const page = AppColors.bg;

  /// 고른 칩 · 복용량 지우기 동그라미. (T-261130-006)
  static const clear = Color(0xFFD1D6DB);

  /// 지난 약 같은 주의 표시. (T-261110-033)
  static const danger = AppColors.danger;
  static const danger50 = Color(0xFFFFEEEE);
}

class RenewalRadius {
  RenewalRadius._();

  /// 흰 카드. 토스톤 20~24. (T-261130-006)
  static const nowCard = 22.0;
  static const restCard = 22.0;

  /// 카드 안의 단추(먹었어요 · 약 등록하기 · 알림 켜기).
  static const button = 14.0;

  /// 화면 아래에 붙은 큰 단추(저장 · 삭제).
  static const bottomButton = 16.0;

  /// 회색 입력칸.
  static const input = 14.0;
  static const tag = 8.0;
}

/// 프리텐다드. 자간 기본값 = 글자 크기의 -2.2%.
/// 줄 높이 기본값 = 글자 크기의 1.2배. 프리텐다드 그대로의 줄 높이(약 1.4배)는
/// 토스톤 시안보다 카드가 길어진다. (T-261130-006)
TextStyle renewalStyle(
  double size,
  FontWeight weight,
  Color color, {
  double? spacing,
  double? height,
}) {
  return TextStyle(
    fontFamily: AppTheme.fontFamily,
    fontSize: size,
    fontWeight: weight,
    color: color,
    letterSpacing: spacing ?? -size * 0.022,
    height: height ?? 1.2,
  );
}

/// 토스톤은 그림자를 쓰지 않는다. 이름은 기존 호출부를 위해 남긴다. (T-261130-006)
const renewalNowShadows = <BoxShadow>[];

const renewalRestShadows = <BoxShadow>[];

BoxDecoration renewalCardDecoration({
  double radius = RenewalRadius.restCard,
  List<BoxShadow> shadows = renewalRestShadows,
}) {
  return BoxDecoration(
    color: Colors.white,
    borderRadius: BorderRadius.circular(radius),
    boxShadow: shadows.isEmpty ? null : shadows,
  );
}
