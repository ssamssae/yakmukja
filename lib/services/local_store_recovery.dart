import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

/// 남겨 둘 보관 파일 수.
const int kMaxPreservedCorruptBoxes = 3;

/// 상자(Hive)를 못 열어 지우기 직전에 `<dir>/<boxName>.hive` 를
/// 같은 폴더의 `<boxName>.corrupt-<yyyyMMddHHmmss>.hive.bak` 로 **복사**한다
/// (원본은 그대로 둔다). 지운 뒤에도 약·기록을 되살릴 길을 남긴다.
///
/// - 상자 이름은 Hive 처럼 소문자로 바꿔 찾는다
///   (hive_ce 2.19.3 `hive_impl.dart` deleteBoxFromDisk 의 `toLowerCase`,
///   `backend_manager.dart` 의 `'$path$_delimiter$name.hive'`).
/// - 보관 파일은 새것 [kMaxPreservedCorruptBoxes]개만 남긴다. 지우는 것은
///   이 함수가 만든 `<boxName>.corrupt-<14자리>.hive.bak` 꼴뿐이다.
/// - 어떤 실패도 밖으로 던지지 않고 null 을 돌려준다 — 앱 시작을 막지 않는다.
Future<File?> preserveCorruptBox({
  required Directory dir,
  required String boxName,
  DateTime? now,
}) async {
  final name = boxName.toLowerCase();
  final sep = Platform.pathSeparator;
  final File backup;
  try {
    final source = File('${dir.path}$sep$name.hive');
    if (!await source.exists()) return null;
    final stamp = _stamp(now ?? DateTime.now());
    backup = await source.copy('${dir.path}$sep$name.corrupt-$stamp.hive.bak');
  } catch (e, st) {
    debugPrint('[local_store_recovery] preserve failed: $e\n$st');
    return null;
  }

  try {
    await _pruneOldBackups(dir: dir, name: name, keep: backup);
  } catch (e, st) {
    // 보관은 이미 됐다 — 정리 실패는 보관 결과를 바꾸지 않는다.
    debugPrint('[local_store_recovery] prune failed: $e\n$st');
  }
  return backup;
}

/// [preserveCorruptBox] 를 `Hive.initFlutter()` 와 같은 폴더에서 부른다.
///
/// 근거: hive_ce_flutter 2.3.4 `lib/src/hive_extensions.dart:24-26` —
/// subDir 없이 부르면 `getApplicationDocumentsDirectory()` 를 상자 폴더로 쓴다.
/// 폴더 찾기가 실패해도 던지지 않고 null 을 돌려준다.
Future<File?> preserveCorruptBoxInAppDocuments(
  String boxName, {
  Future<Directory> Function() appDocumentsDir =
      getApplicationDocumentsDirectory,
}) async {
  try {
    final dir = await appDocumentsDir();
    return await preserveCorruptBox(dir: dir, boxName: boxName);
  } catch (e, st) {
    debugPrint('[local_store_recovery] app documents dir failed: $e\n$st');
    return null;
  }
}

String _stamp(DateTime t) {
  String two(int v) => v.toString().padLeft(2, '0');
  return '${t.year.toString().padLeft(4, '0')}${two(t.month)}${two(t.day)}'
      '${two(t.hour)}${two(t.minute)}${two(t.second)}';
}

Future<void> _pruneOldBackups({
  required Directory dir,
  required String name,
  required File keep,
}) async {
  final pattern =
      RegExp('^${RegExp.escape(name)}\\.corrupt-\\d{14}\\.hive\\.bak\$');
  final keepName = keep.uri.pathSegments.last;
  final older = <File>[];
  await for (final entity in dir.list(followLinks: false)) {
    if (entity is! File) continue;
    final fileName = entity.uri.pathSegments.last;
    if (fileName == keepName || !pattern.hasMatch(fileName)) continue;
    older.add(entity);
  }
  // 14자리 시각 이름이라 이름 역순 = 새것 먼저. 방금 만든 것 1개 + 새것 (keep-1)개.
  older.sort((a, b) => b.path.compareTo(a.path));
  for (final file in older.skip(kMaxPreservedCorruptBoxes - 1)) {
    await file.delete();
  }
}
