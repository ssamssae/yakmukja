import 'package:flutter_test/flutter_test.dart';
import 'package:yakmukja/models/medicine.dart';
import 'package:yakmukja/models/today_record_carry.dart';

// 약 시간을 고치면 오늘 「먹었어요」 체크를 새 시각으로 옮긴다. (T-261206-105)
// 짝짓기 규칙은 지난 기록 화면(dose_history.dart)과 같다:
// 가장 가까운 남은 새 시각, 거리가 같으면 이른 시각, 새 시각 하나엔 하나만.

void main() {
  final today = DateTime(2026, 12, 6, 9, 15);
  final yesterday = DateTime(2026, 12, 5);
  String key(DateTime day, int h, int m) => Medicine.recordKey(day, h, m);
  DoseTime t(int h, int m) => DoseTime(hour: h, minute: m);

  test('① 오늘 08:00 먹음 + 8:00→8:30 → 08:30 키 하나, 08:00 키 없음', () {
    final result = carryTodayRecords(
      takenRecords: [key(today, 8, 0)],
      oldTimes: [t(8, 0)],
      newTimes: [t(8, 30)],
      today: today,
    );
    expect(result, [key(today, 8, 30)]);
  });

  test('② 어제 08:00 키는 그대로', () {
    final result = carryTodayRecords(
      takenRecords: [key(yesterday, 8, 0), key(today, 8, 0)],
      oldTimes: [t(8, 0)],
      newTimes: [t(8, 30)],
      today: today,
    );
    expect(result, contains(key(yesterday, 8, 0)));
    expect(result, isNot(contains(key(yesterday, 8, 30))));
    expect(result, contains(key(today, 8, 30)));
    expect(result, isNot(contains(key(today, 8, 0))));
  });

  test('③ 08:00·20:00 먹음 + 20:00→21:00 만 바꿈 → 08:00 그대로·21:00 으로 옮김', () {
    final result = carryTodayRecords(
      takenRecords: [key(today, 8, 0), key(today, 20, 0)],
      oldTimes: [t(8, 0), t(20, 0)],
      newTimes: [t(8, 0), t(21, 0)],
      today: today,
    );
    expect(result, unorderedEquals([key(today, 8, 0), key(today, 21, 0)]));
  });

  test('④ 시각이 그대로면 목록 같음', () {
    final records = [key(yesterday, 8, 0), key(today, 8, 0)];
    final result = carryTodayRecords(
      takenRecords: records,
      oldTimes: [t(8, 0), t(20, 0)],
      newTimes: [t(8, 0), t(20, 0)],
      today: today,
    );
    expect(result, records);
  });

  test('⑤ 옛 07:00·09:00 둘 다 먹음 + 새 08:00 하나 → 이른 07:00 만 08:00 으로', () {
    final result = carryTodayRecords(
      takenRecords: [key(today, 7, 0), key(today, 9, 0)],
      oldTimes: [t(7, 0), t(9, 0)],
      newTimes: [t(8, 0)],
      today: today,
    );
    expect(result, unorderedEquals([key(today, 8, 0), key(today, 9, 0)]));
  });

  test('⑥ 새 시각에 이미 오늘 키가 있으면 그 시각으로는 안 옮김(중복 0)', () {
    final result = carryTodayRecords(
      takenRecords: [key(today, 8, 0), key(today, 8, 30)],
      oldTimes: [t(8, 0)],
      newTimes: [t(8, 30)],
      today: today,
    );
    expect(result, unorderedEquals([key(today, 8, 0), key(today, 8, 30)]));
    expect(result.where((r) => r == key(today, 8, 30)).length, 1);
  });

  test('입력 목록은 바꾸지 않는다', () {
    final records = [key(today, 8, 0)];
    carryTodayRecords(
      takenRecords: records,
      oldTimes: [t(8, 0)],
      newTimes: [t(8, 30)],
      today: today,
    );
    expect(records, [key(today, 8, 0)]);
  });
}
