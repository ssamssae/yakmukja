import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:yakmukja/services/local_store_recovery.dart';

/// 상자(Hive)를 못 열어 지우기 전에 옆에 보관하는지 (T-261206-103).
void main() {
  late Directory dir;
  final corruptBytes = <int>[0xde, 0xad, 0xbe, 0xef, 0x00, 0x01, 0x02, 0xff];

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('yak_store_recovery_');
  });

  tearDown(() async {
    if (await dir.exists()) await dir.delete(recursive: true);
  });

  File boxFile([String name = 'medicines']) =>
      File('${dir.path}${Platform.pathSeparator}$name.hive');

  List<String> backupNames() =>
      dir
          .listSync()
          .whereType<File>()
          .map((f) => f.uri.pathSegments.last)
          .where((n) => n.endsWith('.hive.bak'))
          .toList()
        ..sort();

  test('① 원본 바이트 그대로 보관 파일을 만들고 원본은 남긴다', () async {
    await boxFile().writeAsBytes(corruptBytes);

    final saved = await preserveCorruptBox(
      dir: dir,
      boxName: 'medicines',
      now: DateTime(2026, 12, 6, 18, 1, 2),
    );

    expect(saved, isNotNull);
    expect(
      saved!.uri.pathSegments.last,
      'medicines.corrupt-20261206180102.hive.bak',
    );
    expect(await saved.readAsBytes(), corruptBytes);
    expect(await boxFile().readAsBytes(), corruptBytes, reason: '이동이 아니라 복사');
  });

  test('① Hive 처럼 상자 이름을 소문자 파일로 찾는다', () async {
    await boxFile().writeAsBytes(corruptBytes);

    final saved = await preserveCorruptBox(
      dir: dir,
      boxName: 'Medicines',
      now: DateTime(2026, 12, 6, 18, 1, 2),
    );

    expect(saved?.uri.pathSegments.last,
        'medicines.corrupt-20261206180102.hive.bak');
  });

  test('② 4번 부르면 새것 3개만 남는다', () async {
    await boxFile().writeAsBytes(corruptBytes);

    for (var minute = 1; minute <= 4; minute++) {
      await preserveCorruptBox(
        dir: dir,
        boxName: 'medicines',
        now: DateTime(2026, 12, 6, 18, minute, 0),
      );
    }

    expect(backupNames(), [
      'medicines.corrupt-20261206180200.hive.bak',
      'medicines.corrupt-20261206180300.hive.bak',
      'medicines.corrupt-20261206180400.hive.bak',
    ]);
  });

  test('② 방금 만든 보관 파일은 시계가 뒤로 가도 지우지 않는다', () async {
    await boxFile().writeAsBytes(corruptBytes);
    for (var minute = 1; minute <= 3; minute++) {
      await preserveCorruptBox(
        dir: dir,
        boxName: 'medicines',
        now: DateTime(2026, 12, 6, 18, minute, 0),
      );
    }

    final saved = await preserveCorruptBox(
      dir: dir,
      boxName: 'medicines',
      now: DateTime(2020, 1, 1),
    );

    expect(saved, isNotNull);
    expect(await saved!.exists(), isTrue);
    expect(backupNames(), hasLength(3));
  });

  test('② 정리는 이 함수가 만든 꼴의 보관 파일만 지운다', () async {
    await boxFile().writeAsBytes(corruptBytes);
    final others = [
      'medicines.hive.bak',
      'medicines.corrupt-old.hive.bak',
      'other.corrupt-20200101000000.hive.bak',
      'medicines.corrupt-20200101000000.hive.bak.txt',
    ];
    for (final name in others) {
      await File('${dir.path}${Platform.pathSeparator}$name').writeAsString('x');
    }

    for (var minute = 1; minute <= 4; minute++) {
      await preserveCorruptBox(
        dir: dir,
        boxName: 'medicines',
        now: DateTime(2026, 12, 6, 18, minute, 0),
      );
    }

    for (final name in others) {
      expect(
        File('${dir.path}${Platform.pathSeparator}$name').existsSync(),
        isTrue,
        reason: '$name 은 보관 파일 꼴이 아니라 남아야 한다',
      );
    }
    expect(boxFile().existsSync(), isTrue, reason: '원본 상자는 지우지 않는다');
  });

  test('③ 원본이 없으면 null 이고 파일을 만들지 않는다', () async {
    final saved = await preserveCorruptBox(dir: dir, boxName: 'medicines');

    expect(saved, isNull);
    expect(dir.listSync(), isEmpty);
  });

  test('④ 폴더가 없어도 예외 없이 null', () async {
    final missing =
        Directory('${dir.path}${Platform.pathSeparator}no_such_dir');

    final saved = await preserveCorruptBox(dir: missing, boxName: 'medicines');

    expect(saved, isNull);
  });

  test('④ 쓰기에 실패해도 예외 없이 null', () async {
    await boxFile().writeAsBytes(corruptBytes);
    // 보관 파일 자리에 폴더가 있으면 복사가 실패한다 (권한과 무관하게 재현).
    await Directory('${dir.path}${Platform.pathSeparator}'
            'medicines.corrupt-20261206180102.hive.bak')
        .create();

    final saved = await preserveCorruptBox(
      dir: dir,
      boxName: 'medicines',
      now: DateTime(2026, 12, 6, 18, 1, 2),
    );

    expect(saved, isNull);
    expect(await boxFile().readAsBytes(), corruptBytes);
  });

  test('앱 문서 폴더 찾기가 실패해도 예외 없이 null', () async {
    final saved = await preserveCorruptBoxInAppDocuments(
      'medicines',
      appDocumentsDir: () async => throw const FileSystemException('no dir'),
    );

    expect(saved, isNull);
  });

  test('앱 문서 폴더(= Hive.initFlutter 폴더)에 보관한다', () async {
    await boxFile().writeAsBytes(corruptBytes);

    final saved = await preserveCorruptBoxInAppDocuments(
      'medicines',
      appDocumentsDir: () async => dir,
    );

    expect(saved, isNotNull);
    expect(saved!.parent.path, dir.path);
    expect(await saved.readAsBytes(), corruptBytes);
  });
}
