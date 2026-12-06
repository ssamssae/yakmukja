import 'medicine.dart';

/// 약 시간을 고칠 때 오늘 먹음 기록을 새 시각으로 옮긴 새 목록을 돌려준다.
/// (T-261206-105)
///
/// 옮기는 것은 오늘 키 가운데 옛 시각에는 있고 새 시각에는 없는 시각의 키뿐이다.
/// 짝은 오늘 기록이 아직 없는 새 시각 중 가장 가까운 것이다.
/// 거리가 같으면 이른 시각과 짝짓고, 새 시각 하나에는 하나만 옮긴다.
/// 지난 기록 화면(`dose_history.dart`)의 짝짓기 규칙과 같다.
/// 옮길 새 시각이 없으면 그 키는 그대로 둔다. 입력 목록은 바꾸지 않는다.
List<String> carryTodayRecords({
  required List<String> takenRecords,
  required List<DoseTime> oldTimes,
  required List<DoseTime> newTimes,
  required DateTime today,
}) {
  String todayKey(int minuteOfDay) =>
      Medicine.recordKey(today, minuteOfDay ~/ 60, minuteOfDay % 60);

  final taken = takenRecords.toSet();
  final oldMinutes = {for (final t in oldTimes) t.hour * 60 + t.minute};
  final newMinutes = {for (final t in newTimes) t.hour * 60 + t.minute};

  final dropped =
      oldMinutes
          .difference(newMinutes)
          .where((m) => taken.contains(todayKey(m)))
          .toList()
        ..sort();
  final open = newMinutes.where((m) => !taken.contains(todayKey(m))).toList()
    ..sort();

  final moves = <String, String>{};
  for (final from in dropped) {
    if (open.isEmpty) break;
    var best = 0;
    for (var i = 1; i < open.length; i++) {
      if ((open[i] - from).abs() < (open[best] - from).abs()) best = i;
    }
    moves[todayKey(from)] = todayKey(open.removeAt(best));
  }

  return [for (final record in takenRecords) moves[record] ?? record];
}
