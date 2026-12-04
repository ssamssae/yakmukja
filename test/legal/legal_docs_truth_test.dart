// 앱 안 개인정보처리방침·이용약관이 앱의 실제 기능을 빠뜨리지 않는지 지킨다. (T-261204-068)
//
// 설정의 「개인정보처리방침」「이용약관」은 docs/legal/*.md 자산을 그대로 보여 준다.
// 앱에 광고 제거 구매(in_app_purchase)·배너 광고(google_mobile_ads)·iCloud·파일 백업이
// 들어 있는데 문서가 그 기능을 말하지 않으면, 심사(애플 5.1.1·플레이 데이터 보안)에서
// 방침이 실제 앱과 다르다는 지적을 받는다. 기능 코드가 있는 동안 문장이 빠지면 이 시험이 실패한다.
//
// 저장소 뿌리의 파일을 dart:io 로 읽기만 한다. 앱 코드는 부르지 않는다.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

const _privacyPath = 'docs/legal/privacy-policy.md';
const _termsPath = 'docs/legal/terms-of-service.md';
const _settingsPath = 'lib/screens/settings_screen.dart';
const _icloudBackupPath = 'lib/services/icloud_medicine_backup.dart';
const _fileBackupPath = 'lib/services/backup_file_gateway.dart';

String _read(String path) => File(path).readAsStringSync();

/// pubspec 의 dependencies 아래에 [name] 패키지가 있는지.
bool _hasDependency(String pubspec, String name) =>
    RegExp('^\\s+$name\\s*:', multiLine: true).hasMatch(pubspec);

/// [required] 의 낱말 묶음마다, 그 낱말이 모두 들어 있는 줄이 [text] 에 하나라도 있는지 본다.
/// 없는 묶음을 `경로: 한 줄에 「…」·「…」 없음` 으로 돌려준다.
List<String> missingPhrases(
  String path,
  String text,
  List<List<String>> required,
) {
  final lines = text.split('\n');
  final missing = <String>[];
  for (final words in required) {
    if (!lines.any((line) => words.every(line.contains))) {
      missing.add('$path: 한 줄에 ${words.map((w) => '「$w」').join('·')} 없음');
    }
  }
  return missing;
}

void main() {
  final pubspec = _read('pubspec.yaml');
  final privacy = _read(_privacyPath);
  final terms = _read(_termsPath);

  test('설정 화면이 여는 문서가 이 시험이 읽는 문서다', () {
    final settings = _read(_settingsPath);
    expect(settings, contains("assetPath: '$_privacyPath'"));
    expect(settings, contains("assetPath: '$_termsPath'"));
    expect(
      RegExp(r'^\s+-\s+docs/legal/\s*$', multiLine: true).hasMatch(pubspec),
      isTrue,
      reason: 'pubspec.yaml assets 에 docs/legal/ 이 있어야 앱 안에서 문서가 열린다',
    );
  });

  test('광고 제거 구매가 있으면 두 문서가 구매·복원·스토어 결제를 말한다', () {
    if (!_hasDependency(pubspec, 'in_app_purchase')) return;
    final missing = [
      ...missingPhrases(_privacyPath, privacy, [
        ['광고 제거', '1회'],
        ['구매 복원'],
        ['결제', 'App Store', 'Google Play'],
        ['카드', '받지 않'],
      ]),
      ...missingPhrases(_termsPath, terms, [
        ['광고 제거', '1회'],
        ['구매 복원'],
        ['환불', 'App Store', 'Google Play'],
      ]),
    ];
    expect(missing, isEmpty, reason: missing.join('\n'));
  });

  test('배너 광고가 있으면 방침이 광고 종류·광고 제거 뒤 동작을 말한다', () {
    if (!_hasDependency(pubspec, 'google_mobile_ads')) return;
    final missing = missingPhrases(_privacyPath, privacy, [
      ['AdMob'],
      ['배너', '탭 막대'],
      ['광고 제거', '불러오지 않'],
    ]);
    expect(missing, isEmpty, reason: missing.join('\n'));
  });

  test('iCloud 백업이 있으면 방침이 iCloud 백업·복원·보관 개수를 말한다', () {
    final icloud = File(_icloudBackupPath);
    if (!icloud.existsSync()) return;
    final keep = RegExp(
      r'static const keep = (\d+);',
    ).firstMatch(icloud.readAsStringSync());
    expect(
      keep,
      isNotNull,
      reason: '$_icloudBackupPath 의 보관 개수(keep)를 찾지 못했다 — 시험을 코드에 맞춰 고칠 것',
    );
    final missing = missingPhrases(_privacyPath, privacy, [
      ['백업', 'iCloud'],
      ['복원', 'iCloud'],
      ['최근 백업 ${keep!.group(1)}개'],
      ['Apple', 'iCloud'],
    ]);
    expect(missing, isEmpty, reason: missing.join('\n'));
  });

  test('파일 백업이 있으면 방침이 파일 백업·고른 파일만 읽는 복원을 말한다', () {
    if (!File(_fileBackupPath).existsSync()) return;
    final missing = missingPhrases(_privacyPath, privacy, [
      ['파일', '백업'],
      ['고른 파일'],
    ]);
    expect(missing, isEmpty, reason: missing.join('\n'));
  });
}
