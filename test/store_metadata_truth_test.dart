// 스토어 소개 글이 앱의 광고·구매 사실을 부정하지 않는지 지킨다. (T-261204-049)
//
// 앱에 광고 SDK(google_mobile_ads)나 인앱 구매(in_app_purchase)가 들어 있는데
// 소개 글에 「광고 없음」「In-App Purchase: 없음」이 남으면, 그 글대로 넣은
// 플레이 「광고 포함」·데이터 보안 신고와 앱스토어 소개(심사 2.3)가 거짓이 된다.
// 같은 문구가 다시 들어오면 이 시험이 실패한다.
//
// 저장소 뿌리의 파일을 dart:io 로 읽기만 한다. 앱 코드는 부르지 않는다.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// 스토어 소개 글 파일. 없는 폴더는 건너뛴다.
const _storeTextFile = 'store_metadata.md';
const _fastlaneDirs = [
  'fastlane/metadata',
  'ios/fastlane/metadata',
  'android/fastlane/metadata',
];

/// 광고가 없다고 신고하는 꼴.
/// 「광고 제거를 사면 광고 없이」처럼 같은 줄 앞쪽에 「광고 제거」가 있는 문장은
/// 맞는 문장이라 [_removalBefore] 로 뺀다. 「광고 없이」 자체는 넣지 않는다.
final adDenialPatterns = <RegExp>[
  RegExp(r'광고\s*없음'),
  RegExp(r'광고\s*(도|는)\s*없'),
  RegExp(r'광고\s*없는\s*앱'),
  RegExp(r'광고\s*미포함'),
  RegExp(r'광고\s*(포함|게재)\s*(여부)?\s*[:：]?\s*(아니오|아니요|없음)'),
  RegExp(r'contains\s+ads\s*[:：]?\s*no\b', caseSensitive: false),
  RegExp(r'\bno\s+ads\b', caseSensitive: false),
  RegExp(r'\bad[-\s]?free\b', caseSensitive: false),
];

/// 인앱 구매가 없다고 신고하는 꼴. 「구독 없음」은 맞는 말이라 넣지 않는다.
final iapDenialPatterns = <RegExp>[
  RegExp(
    r'in[-\s]?app\s*purchases?\s*[:：]\s*(없음|아니오|아니요|no\b|none\b)',
    caseSensitive: false,
  ),
  RegExp(r'\bno\s+in[-\s]?app\s+purchases?', caseSensitive: false),
  RegExp(r'(인앱|앱\s*내)\s*(결제|구매)\s*(없음|도\s*없|은\s*없|는\s*없|[:：]\s*(없음|아니오|아니요))'),
];

/// 안드로이드 광고 App ID 가 매니페스트에 있는데 「미발급」이라 적는 꼴.
final androidAdIdDenialPatterns = <RegExp>[
  RegExp(r'광고\s*(단위\s*)?ID[^\n]*미발급'),
  RegExp(r'App\s*ID[^\n]*미발급'),
];

final _removalBefore = RegExp(r'광고\s*제거|remove\s*ads', caseSensitive: false);

/// [text] 에서 [patterns] 에 걸리는 줄을 `경로:줄: 내용` 으로 돌려준다. 한 줄은 한 번만 적는다.
List<String> findClaims(
  String path,
  String text,
  List<RegExp> patterns, {
  bool allowRemovalContext = false,
}) {
  final hits = <String>[];
  final lines = text.split('\n');
  for (var i = 0; i < lines.length; i++) {
    final line = lines[i];
    final hit = patterns.any(
      (p) => p
          .allMatches(line)
          .any(
            (m) =>
                !allowRemovalContext ||
                !_removalBefore.hasMatch(line.substring(0, m.start)),
          ),
    );
    if (hit) hits.add('$path:${i + 1}: ${line.trim()}');
  }
  return hits;
}

bool declaresPackage(String pubspec, String name) =>
    RegExp('^\\s+$name\\s*:', multiLine: true).hasMatch(pubspec);

List<File> storeTextFiles(Directory root) {
  final files = <File>[File('${root.path}/$_storeTextFile')];
  for (final dir in _fastlaneDirs) {
    final d = Directory('${root.path}/$dir');
    if (!d.existsSync()) continue;
    files.addAll(
      d
          .listSync(recursive: true)
          .whereType<File>()
          .where((f) => f.path.endsWith('.txt')),
    );
  }
  files.sort((a, b) => a.path.compareTo(b.path));
  return files;
}

List<String> claimsInStoreText(
  Directory root,
  List<RegExp> patterns, {
  bool allowRemovalContext = false,
}) {
  final hits = <String>[];
  for (final file in storeTextFiles(root)) {
    final rel = file.path.substring(root.path.length + 1);
    hits.addAll(
      findClaims(
        rel,
        file.readAsStringSync(),
        patterns,
        allowRemovalContext: allowRemovalContext,
      ),
    );
  }
  return hits;
}

void main() {
  final root = Directory.current;
  final pubspecFile = File('${root.path}/pubspec.yaml');
  final pubspec = pubspecFile.existsSync()
      ? pubspecFile.readAsStringSync()
      : '';
  final hasAds = declaresPackage(pubspec, 'google_mobile_ads');
  final hasIap = declaresPackage(pubspec, 'in_app_purchase');
  final manifest = File(
    '${root.path}/android/app/src/main/AndroidManifest.xml',
  );
  final hasAndroidAdAppId =
      manifest.existsSync() &&
      manifest.readAsStringSync().contains(
        'com.google.android.gms.ads.APPLICATION_ID',
      );

  test('저장소 뿌리에서 돌고, 소개 글 파일이 있다', () {
    expect(
      pubspecFile.existsSync(),
      isTrue,
      reason: '${root.path} 에 pubspec.yaml 이 없다 — 저장소 뿌리에서 돌려야 한다',
    );
    expect(
      File('${root.path}/$_storeTextFile').existsSync(),
      isTrue,
      reason: '$_storeTextFile 이 없으면 이 시험이 빈 통과가 된다',
    );
  });

  group('꼴 범위', () {
    test('거짓 신고 꼴은 걸린다', () {
      for (final s in [
        '- 광고 없음',
        '광고도 없고 가입도 없어요',
        '광고 포함 여부: 아니오',
        'Contains ads: No',
      ]) {
        expect(
          findClaims('x', s, adDenialPatterns, allowRemovalContext: true),
          isNotEmpty,
          reason: s,
        );
      }
      for (final s in ['- In-App Purchase: 없음', '인앱결제 없음', '앱 내 구매: 아니오']) {
        expect(findClaims('x', s, iapDenialPatterns), isNotEmpty, reason: s);
      }
      expect(
        findClaims(
          'x',
          'Android 광고 ID/App ID 는 미발급.',
          androidAdIdDenialPatterns,
        ),
        isNotEmpty,
      );
    });

    test('맞는 문장은 걸리지 않는다', () {
      for (final s in [
        '광고 제거를 사면 광고 없이 쓸 수 있어요',
        '광고 제거(한 번 구매) 후에는 광고 없음',
        '광고 포함 여부: 예',
        '하단 배너 광고 1개를 표시합니다',
      ]) {
        expect(
          findClaims('x', s, adDenialPatterns, allowRemovalContext: true),
          isEmpty,
          reason: s,
        );
      }
      for (final s in [
        '- In-App Purchase: 있음 — 광고 제거(비소모성)',
        '## 자동 갱신/구독\n없음.',
        '구독 없음',
      ]) {
        expect(findClaims('x', s, iapDenialPatterns), isEmpty, reason: s);
      }
    });
  });

  test(
    '광고 SDK 가 있으면 소개 글에 「광고 없음」 꼴 신고가 없다',
    () {
      expect(
        claimsInStoreText(root, adDenialPatterns, allowRemovalContext: true),
        isEmpty,
        reason: 'pubspec.yaml 에 google_mobile_ads 가 있다 — 광고가 없다고 적으면 거짓 신고다',
      );
    },
    skip: hasAds ? false : 'pubspec.yaml 에 google_mobile_ads 없음',
  );

  test(
    '인앱 구매가 있으면 소개 글에 「In-App Purchase: 없음」 꼴 신고가 없다',
    () {
      expect(
        claimsInStoreText(root, iapDenialPatterns),
        isEmpty,
        reason: 'pubspec.yaml 에 in_app_purchase 가 있다 — 구매가 없다고 적으면 거짓 신고다',
      );
    },
    skip: hasIap ? false : 'pubspec.yaml 에 in_app_purchase 없음',
  );

  test(
    '안드로이드 광고 App ID 가 있으면 소개 글에 「광고 ID 미발급」이 없다',
    () {
      expect(
        claimsInStoreText(root, androidAdIdDenialPatterns),
        isEmpty,
        reason:
            'AndroidManifest.xml 에 com.google.android.gms.ads.APPLICATION_ID 가 있다',
      );
    },
    skip: hasAds && hasAndroidAdAppId ? false : '안드로이드 광고 App ID 없음',
  );
}
