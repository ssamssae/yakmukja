import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:hive_ce/hive.dart';

import '../main.dart';
import '../models/medicine.dart';
import '../models/today_record_carry.dart';
import '../services/notification_service.dart';
import '../theme/renewal_theme.dart';
import '../utils/korean_particle.dart';

class MedicineEditScreen extends StatefulWidget {
  final Medicine? medicine;

  /// 달력의 오늘. 비우면 [DateTime.now].
  /// 시험이 끝나는 날 달력을 고정된 날짜로 열 때 쓴다. (T-261110-042)
  final DateTime Function()? now;

  const MedicineEditScreen({super.key, this.medicine, this.now});

  bool get isEditing => medicine != null;

  /// 복용량 선택 창의 양: 0.5~10(0.5 단위)에 물약용 큰 양을 더한다. (T-261110-029)
  static final List<String> dosageAmounts = [
    for (int i = 1; i <= 20; i++) (i * 0.5).toString().replaceAll('.0', ''),
    '15',
    '20',
    '25',
    '30',
  ];

  /// 복용량 단위. 첫 칸(알)이 기본값이다. (T-261110-029)
  static const List<String> dosageUnits = [
    '알',
    '캡슐',
    '포',
    '개',
    'ml',
    '방울',
    '회',
  ];

  @override
  State<MedicineEditScreen> createState() => _MedicineEditScreenState();
}

class _MedicineEditScreenState extends State<MedicineEditScreen> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _nameCtrl;
  late final TextEditingController _memoCtrl;
  late List<DoseTime> _times;
  // 복용 요일 (ISO: 1=월 … 7=일). 기본 = 매일(전체 선택).
  late Set<int> _weekdays;

  /// 끝나는 날. 날짜만 둔다(0시). null = 계속 먹는 약. (T-261110-042)
  DateTime? _endDate;
  bool _isSaving = false;

  // 요일 칩 라벨 (월→일, ISO 1..7 순서)
  static const _weekdayLabels = ['월', '화', '수', '목', '금', '토', '일'];

  String? _dosage; // null이면 고르지 않음(선택 사항)

  final _scroll = ScrollController();

  /// 큰 제목이 위로 올라가면 위 막대에 작은 제목을 띄운다. (T-261130-006)
  final _navTitle = ValueNotifier<bool>(false);

  @override
  void initState() {
    super.initState();
    final m = widget.medicine;
    _nameCtrl = TextEditingController(text: m?.name ?? '');
    _memoCtrl = TextEditingController(text: m?.memo ?? '');
    _times = m == null
        ? <DoseTime>[]
        : m.times.map((t) => DoseTime(hour: t.hour, minute: t.minute)).toList();
    // 신규 등록 기본 = 매일. 수정 시 기존 요일(마이그레이션 안전 게터) 사용.
    _weekdays = m == null ? {...Medicine.allWeekdays} : {...m.activeWeekdays};
    final end = m?.endDate;
    _endDate = end == null ? null : DateTime(end.year, end.month, end.day);

    if (m != null && m.dosage.isNotEmpty) {
      _dosage = m.dosage;
    }
    _scroll.addListener(_onScroll);
  }

  @override
  void dispose() {
    _scroll.dispose();
    _navTitle.dispose();
    _nameCtrl.dispose();
    _memoCtrl.dispose();
    super.dispose();
  }

  void _onScroll() {
    final show = _scroll.hasClients && _scroll.offset > 40;
    if (_navTitle.value != show) _navTitle.value = show;
  }

  void _showDosagePicker() {
    final amounts = MedicineEditScreen.dosageAmounts;
    const units = MedicineEditScreen.dosageUnits;
    // 「5ml」 → 양 5, 단위 ml. 고른 적이 없거나 모르는 값이면 1알에서 시작한다.
    final current = RegExp(
      r'^\s*([0-9]+(?:\.[0-9]+)?)\s*(.*)$',
    ).firstMatch(_dosage ?? '');
    int amountIndex = amounts.indexOf(current?.group(1) ?? '1');
    if (amountIndex < 0) amountIndex = amounts.indexOf('1');
    int unitIndex = units.indexOf(current?.group(2)?.trim() ?? '');
    if (unitIndex < 0) unitIndex = 0;

    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (ctx) {
        return SafeArea(
          child: SizedBox(
            height: 300,
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 16, 8, 0),
                  child: Row(
                    children: [
                      Text(
                        '복용량 선택',
                        style: renewalStyle(
                          17,
                          FontWeight.w800,
                          RenewalColors.ink,
                        ),
                      ),
                      const Spacer(),
                      TextButton(
                        onPressed: () => Navigator.pop(ctx),
                        child: Text(
                          '취소',
                          style: renewalStyle(
                            15,
                            FontWeight.w700,
                            RenewalColors.faint,
                          ),
                        ),
                      ),
                      TextButton(
                        onPressed: () {
                          setState(
                            () => _dosage =
                                '${amounts[amountIndex]}${units[unitIndex]}',
                          );
                          Navigator.pop(ctx);
                        },
                        child: Text(
                          '확인',
                          style: renewalStyle(
                            15,
                            FontWeight.w800,
                            RenewalColors.greenDeep,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: Row(
                    children: [
                      Expanded(
                        child: CupertinoPicker(
                          key: const Key('dosage-amount-picker'),
                          scrollController: FixedExtentScrollController(
                            initialItem: amountIndex,
                          ),
                          itemExtent: 44,
                          onSelectedItemChanged: (i) => amountIndex = i,
                          children: [
                            for (final amount in amounts)
                              Center(
                                child: Text(
                                  amount,
                                  style: renewalStyle(
                                    22,
                                    FontWeight.w600,
                                    RenewalColors.ink,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                      Expanded(
                        child: CupertinoPicker(
                          key: const Key('dosage-unit-picker'),
                          scrollController: FixedExtentScrollController(
                            initialItem: unitIndex,
                          ),
                          itemExtent: 44,
                          onSelectedItemChanged: (i) => unitIndex = i,
                          children: [
                            for (final unit in units)
                              Center(
                                child: Text(
                                  unit,
                                  style: renewalStyle(
                                    22,
                                    FontWeight.w600,
                                    RenewalColors.ink,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  // 12시간제 시 표시: 12, 1, 2, 3 ... 11
  static const _hourLabels = [12, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11];

  // 자주 쓰는 복용 시간 — 휠을 돌리지 않고 한 번 눌러 넣는다. (T-261110-032)
  static const _quickTimes = [
    (label: '아침', hour: 8, minute: 0),
    (label: '점심', hour: 12, minute: 30),
    (label: '저녁', hour: 19, minute: 0),
    (label: '자기 전', hour: 22, minute: 0),
  ];

  bool _hasTime(int hour, int minute) =>
      _times.any((t) => t.hour == hour && t.minute == minute);

  /// 「8:00」「12:30」「7:00」 — 12시간제 시:분.
  static String _clockText(int hour, int minute) {
    final h = hour == 0 ? 12 : (hour > 12 ? hour - 12 : hour);
    return '$h:${minute.toString().padLeft(2, '0')}';
  }

  /// 복용 시간을 넣고 시간순으로 정렬한다. 이미 있는 시간이면 넣지 않고 false.
  bool _addTime(int hour, int minute) {
    if (_hasTime(hour, minute)) return false;
    setState(() {
      _times.add(DoseTime(hour: hour, minute: minute));
      _times.sort(
        (a, b) => (a.hour * 60 + a.minute).compareTo(b.hour * 60 + b.minute),
      );
    });
    return true;
  }

  void _showTimePicker() {
    // 지금 시각을 5분 단위로 맞춘 값에서 시작한다(늘 오전 9:00 이던 것). (T-261203-147)
    final start = pickerStartTime((widget.now ?? DateTime.now)());
    int amPmIndex = start.hour < 12 ? 0 : 1; // 0=오전, 1=오후
    int hourIndex = start.hour % 12; // _hourLabels[0] = 12, [1] = 1 …
    int minuteIndex = start.minute ~/ 5;

    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (ctx) {
        return SafeArea(
          child: SizedBox(
            height: 300,
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 16, 8, 0),
                  child: Row(
                    children: [
                      Text(
                        '복용 시간',
                        style: renewalStyle(
                          17,
                          FontWeight.w800,
                          RenewalColors.ink,
                        ),
                      ),
                      const Spacer(),
                      TextButton(
                        onPressed: () => Navigator.pop(ctx),
                        child: Text(
                          '취소',
                          style: renewalStyle(
                            15,
                            FontWeight.w700,
                            RenewalColors.faint,
                          ),
                        ),
                      ),
                      TextButton(
                        onPressed: () {
                          // 12시간제 -> 24시간제 변환
                          final displayHour =
                              _hourLabels[hourIndex]; // 12,1,2...11
                          int h;
                          if (amPmIndex == 0) {
                            // 오전: 12->0, 1->1, ... 11->11
                            h = displayHour == 12 ? 0 : displayHour;
                          } else {
                            // 오후: 12->12, 1->13, ... 11->23
                            h = displayHour == 12 ? 12 : displayHour + 12;
                          }
                          final min = minuteIndex * 5;
                          final added = _addTime(h, min);
                          Navigator.pop(ctx);
                          if (!added) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(content: Text('이미 등록된 시간입니다.')),
                            );
                          }
                        },
                        child: Text(
                          '추가',
                          style: renewalStyle(
                            15,
                            FontWeight.w800,
                            RenewalColors.greenDeep,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: Row(
                    children: [
                      Expanded(
                        flex: 2,
                        child: CupertinoPicker(
                          scrollController: FixedExtentScrollController(
                            initialItem: amPmIndex,
                          ),
                          itemExtent: 40,
                          onSelectedItemChanged: (i) => amPmIndex = i,
                          children: [
                            Center(
                              child: Text(
                                '오전',
                                style: renewalStyle(
                                  18,
                                  FontWeight.w600,
                                  RenewalColors.ink,
                                ),
                              ),
                            ),
                            Center(
                              child: Text(
                                '오후',
                                style: renewalStyle(
                                  18,
                                  FontWeight.w600,
                                  RenewalColors.ink,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      Expanded(
                        flex: 2,
                        child: CupertinoPicker(
                          scrollController: FixedExtentScrollController(
                            initialItem: hourIndex,
                          ),
                          itemExtent: 40,
                          onSelectedItemChanged: (i) => hourIndex = i,
                          children: [
                            for (final h in _hourLabels)
                              Center(
                                child: Text(
                                  '$h시',
                                  style: renewalStyle(
                                    18,
                                    FontWeight.w600,
                                    RenewalColors.ink,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                      Expanded(
                        flex: 2,
                        child: CupertinoPicker(
                          scrollController: FixedExtentScrollController(
                            initialItem: minuteIndex,
                          ),
                          itemExtent: 40,
                          onSelectedItemChanged: (i) => minuteIndex = i,
                          children: [
                            for (int m = 0; m < 60; m += 5)
                              Center(
                                child: Text(
                                  '${m.toString().padLeft(2, '0')}분',
                                  style: renewalStyle(
                                    18,
                                    FontWeight.w600,
                                    RenewalColors.ink,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  String _endDateLabel(DateTime date) =>
      '${date.year}년 ${date.month}월 ${date.day}일';

  /// 달력이 보는 오늘. 시각은 버리고 날짜만 쓴다.
  DateTime _today() {
    final clock = widget.now ?? DateTime.now;
    final now = clock();
    return DateTime(now.year, now.month, now.day);
  }

  /// 고를 수 있는 첫날. 오늘은 기본이고, 이미 지난 끝나는 날이 있으면 그 날도 보인다.
  DateTime _endDateFirstDay() {
    var first = _today();
    final saved = widget.medicine?.endDate;
    if (saved != null) {
      final savedDay = DateTime(saved.year, saved.month, saved.day);
      if (savedDay.isBefore(first)) first = savedDay;
    }
    final editing = _endDate;
    if (editing != null && editing.isBefore(first)) first = editing;
    return first;
  }

  Future<void> _pickEndDate() async {
    final today = _today();
    final first = _endDateFirstDay();
    var last = DateTime(today.year + 10, 12, 31);
    final editing = _endDate;
    if (editing != null && editing.isAfter(last)) last = editing;
    var initial = editing ?? today;
    if (initial.isBefore(first)) initial = first;
    if (initial.isAfter(last)) initial = last;

    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: first,
      lastDate: last,
      currentDate: today,
      locale: const Locale('ko'),
      helpText: '끝나는 날',
      cancelText: '취소',
      confirmText: '선택',
    );
    if (picked == null || !mounted) return;
    setState(() {
      _endDate = DateTime(picked.year, picked.month, picked.day);
    });
  }

  Future<void> _save() async {
    if (_isSaving) return;
    if (!_formKey.currentState!.validate()) return;
    // 복용량은 선택 사항이다 — 비워 두면 홈에도 복용량을 적지 않는다. (T-261110-029)
    if (_times.isEmpty) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('복용 시간을 1개 이상 추가해 주세요.')));
      return;
    }
    if (_weekdays.isEmpty) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('복용 요일을 1개 이상 선택해 주세요.')));
      return;
    }

    final weekdays = _weekdays.toList()..sort();
    final end = _endDate;
    final endDate = end == null ? null : DateTime(end.year, end.month, end.day);

    setState(() => _isSaving = true);
    try {
      final box = Hive.box<Medicine>(medicineBoxName);
      final existing = widget.medicine;
      if (existing == null) {
        final medicine = Medicine(
          name: _nameCtrl.text.trim(),
          dosage: _dosage ?? '',
          times: _times,
          memo: _memoCtrl.text.trim(),
          createdAt: DateTime.now(),
          weekdays: weekdays,
          endDate: endDate,
        );
        await box.add(medicine);
      } else {
        // 시간을 고치면 오늘 먹음 체크를 새 시각으로 옮긴다. (T-261206-105)
        existing.takenRecords = carryTodayRecords(
          takenRecords: existing.takenRecords,
          oldTimes: existing.times,
          newTimes: _times,
          today: DateTime.now(),
        );
        existing
          ..name = _nameCtrl.text.trim()
          ..dosage = _dosage ?? ''
          ..times = _times
          ..memo = _memoCtrl.text.trim()
          ..weekdays = weekdays
          ..endDate = endDate;
        await existing.save();
      }
      // 저장이 끝난 뒤 기기 알림을 약 목록과 다시 맞춘다. 화면은 기다리지 않는다 —
      // 알림 쪽이 늦거나 실패해도 저장은 끝났고, 다음에 앱을 켤 때 다시 맞춰진다.
      // (T-261110-023)
      unawaited(NotificationService.syncAll(box.values));
      if (mounted) Navigator.of(context).pop();
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  Future<void> _delete() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        title: Text(
          '약 삭제',
          style: renewalStyle(20, FontWeight.w800, RenewalColors.ink),
        ),
        content: Text(
          '"${widget.medicine!.name}"${objectParticle(widget.medicine!.name)} 삭제할까요?\n삭제한 약은 휴지통에서 30일간 복원할 수 있어요.',
          style: renewalStyle(15, FontWeight.w500, RenewalColors.body),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(
              '취소',
              style: renewalStyle(15, FontWeight.w700, RenewalColors.faint),
            ),
          ),
          // 다른 확인 창(휴지통 비우기 · 백업 복원 · iCloud 백업 지우기)과 같은 모양 —
          // 둥근 14 · 굵은 흰 글자. (T-261204-024)
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            style: FilledButton.styleFrom(
              backgroundColor: RenewalColors.danger,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(RenewalRadius.button),
              ),
            ),
            child: Text(
              '삭제',
              style: renewalStyle(15, FontWeight.w700, Colors.white),
            ),
          ),
        ],
      ),
    );
    if (confirm != true) return;
    // 휴지통으로 이동(소프트 삭제) — 알림은 약 목록대로 다시 맞춘다(휴지통 약은
    // 빠진다). 복원하면 다시 걸린다. (T-260614-12, T-261110-023)
    widget.medicine!.deletedAt = DateTime.now();
    await widget.medicine!.save();
    unawaited(
      NotificationService.syncAll(Hive.box<Medicine>(medicineBoxName).values),
    );
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top;
    final title = widget.isEditing ? '약 수정' : '약 등록';
    // 아직 넣지 않은 자주 쓰는 시간. (T-261110-032)
    final quickTimes = [
      for (final q in _quickTimes)
        if (!_hasTime(q.hour, q.minute)) q,
    ];

    // 토스톤 — 회색 바탕 · 흰 카드 · 회색 입력칸 · 아래 고정 저장. 필수 칸은 위 카드,
    // 복용량·끝나는 날·메모는 아래 「선택」 카드. (T-261130-006)
    return Scaffold(
      backgroundColor: RenewalColors.page,
      resizeToAvoidBottomInset: true,
      body: Column(
        children: [
          _NavBar(
            top: top,
            title: title,
            showTitle: _navTitle,
            onClose: () => Navigator.maybePop(context),
          ),
          Expanded(
            child: Form(
              key: _formKey,
              child: SingleChildScrollView(
                controller: _scroll,
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _Header(title: title),
                    const SizedBox(height: 16),
                    _FormCard(
                      children: [
                        const _FieldLabel('약 이름'),
                        const SizedBox(height: 8),
                        _NameField(controller: _nameCtrl),
                        const SizedBox(height: 20),
                        _LabelRow(
                          label: '복용 시간',
                          trailing: _LinkButton(
                            text: '+ 직접 추가',
                            semanticsLabel: '복용 시간 추가',
                            onTap: _showTimePicker,
                          ),
                        ),
                        const SizedBox(height: 10),
                        // 넣은 시간(초록)과 자주 쓰는 시간(회색 「+」)을 한 줄에 흘려 둔다.
                        // 자주 쓰는 시간이 남아 있을 때만 이 줄이 빠른 추가 줄이다.
                        // (T-261110-032)
                        Wrap(
                          key: quickTimes.isEmpty
                              ? null
                              : const Key('quick-time-row'),
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            for (int i = 0; i < _times.length; i++)
                              _TimeChip(
                                label: _times[i].format(),
                                onDeleted: () =>
                                    setState(() => _times.removeAt(i)),
                              ),
                            for (final q in quickTimes)
                              _QuickTimeChip(
                                key: Key('quick-time-${q.hour}-${q.minute}'),
                                label:
                                    '${q.label} ${_clockText(q.hour, q.minute)}',
                                onTap: () => _addTime(q.hour, q.minute),
                              ),
                          ],
                        ),
                        if (_times.isNotEmpty) ...[
                          const SizedBox(height: 8),
                          const _AlarmNote(),
                        ],
                        const SizedBox(height: 20),
                        // 「매일」 하나를 누르면 평일로 바뀌던 것을, 누르면 그대로 되는
                        // 「매일·평일·주말」 세 칩으로 나눈다. (T-261203-147)
                        _LabelRow(
                          label: '복용 요일',
                          trailing: Wrap(
                            alignment: WrapAlignment.end,
                            spacing: 6,
                            runSpacing: 6,
                            children: [
                              for (final (label, days) in _weekdayPresets)
                                _WeekdayPresetChip(
                                  label: label,
                                  selected:
                                      _weekdays.length == days.length &&
                                      _weekdays.containsAll(days),
                                  onTap: () {
                                    setState(() {
                                      _weekdays
                                        ..clear()
                                        ..addAll(days);
                                    });
                                  },
                                ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 12),
                        LayoutBuilder(
                          builder: (context, constraints) {
                            final size = ((constraints.maxWidth - 36) / 7)
                                .clamp(30.0, 38.0);
                            return Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                for (int wd = 1; wd <= 7; wd++)
                                  _WeekdayChip(
                                    label: _weekdayLabels[wd - 1],
                                    selected: _weekdays.contains(wd),
                                    size: size,
                                    onTap: () {
                                      setState(() {
                                        if (_weekdays.contains(wd)) {
                                          _weekdays.remove(wd);
                                        } else {
                                          _weekdays.add(wd);
                                        }
                                      });
                                    },
                                  ),
                              ],
                            );
                          },
                        ),
                        const SizedBox(height: 8),
                        // 알림이 꺼져 있으면 알림을 받는다고 말하지 않는다.
                        // (T-261110-026)
                        ValueListenableBuilder<bool?>(
                          valueListenable: NotificationService.enabled,
                          builder: (context, enabled, _) {
                            final off = enabled == false;
                            return Text(
                              _weekdays.isEmpty
                                  ? '요일을 1개 이상 선택해 주세요'
                                  : _weekdays.length == 7
                                  ? (off ? '매일 먹는 약이에요' : '매일 알림을 받아요')
                                  : (off
                                        ? '선택한 요일에만 먹는 약이에요'
                                        : '선택한 요일에만 알림을 받아요'),
                              style: renewalStyle(
                                13,
                                FontWeight.w400,
                                RenewalColors.faint,
                              ),
                            );
                          },
                        ),
                      ],
                    ),
                    const _GroupLabel('선택'),
                    _OptionCard(
                      children: [
                        // 비워 둬도 저장된다. (T-261110-029)
                        Semantics(
                          container: true,
                          button: true,
                          label: _dosage == null ? '복용량 추가' : '복용량 바꾸기',
                          onTap: _showDosagePicker,
                          child: _dosage == null
                              ? ExcludeSemantics(
                                  child: _OptionRow(
                                    label: '복용량',
                                    onTap: _showDosagePicker,
                                    trailing: const _RowValue(text: '고르기'),
                                  ),
                                )
                              : _OptionRow(
                                  label: '복용량',
                                  onTap: _showDosagePicker,
                                  trailing: _DosageChip(
                                    label: _dosage!,
                                    onDeleted: () =>
                                        setState(() => _dosage = null),
                                  ),
                                ),
                        ),
                        _OptionRow(
                          inkKey: const Key('end-date-field'),
                          label: '끝나는 날',
                          caption: _endDate == null
                              ? '정하지 않으면 계속 먹는 약이에요'
                              : '이 날까지 먹어요. 다음 날부터는 오늘 목록과 알림에서 빠져요.',
                          onTap: _pickEndDate,
                          trailing: _endDate == null
                              ? const _RowValue(text: '정하지 않음')
                              : Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Flexible(
                                      child: Text(
                                        _endDateLabel(_endDate!),
                                        textAlign: TextAlign.end,
                                        style: renewalStyle(
                                          15,
                                          FontWeight.w600,
                                          RenewalColors.ink,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 6),
                                    _ClearButton(
                                      key: const Key('end-date-clear'),
                                      semanticsLabel: '끝나는 날 지우기',
                                      onTap: () =>
                                          setState(() => _endDate = null),
                                    ),
                                  ],
                                ),
                        ),
                        // 먹을 차례가 되면 홈 「다음 약」 카드에 보인다. (T-261110-031)
                        _MemoRow(controller: _memoCtrl),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
          _SaveBar(
            busy: _isSaving,
            onSave: _isSaving ? null : _save,
            onDelete: widget.isEditing ? _delete : null,
          ),
        ],
      ),
    );
  }
}

/// 위 막대. 뒤로 단추만 두고, 큰 제목이 위로 올라가면 가운데에 작은 제목을 띄운다.
/// (T-261130-006)
class _NavBar extends StatelessWidget {
  const _NavBar({
    required this.top,
    required this.title,
    required this.showTitle,
    required this.onClose,
  });

  final double top;
  final String title;
  final ValueListenable<bool> showTitle;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: RenewalColors.page,
      child: Padding(
        padding: EdgeInsets.fromLTRB(8, top, 8, 0),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Row(
            children: [
              Tooltip(
                message: '취소',
                child: Material(
                  color: Colors.transparent,
                  shape: const CircleBorder(),
                  child: InkWell(
                    customBorder: const CircleBorder(),
                    onTap: onClose,
                    child: const SizedBox(
                      width: 40,
                      height: 40,
                      child: Icon(
                        Icons.arrow_back_ios_new_rounded,
                        size: 20,
                        color: RenewalColors.ink,
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: ValueListenableBuilder<bool>(
                  valueListenable: showTitle,
                  builder: (context, show, _) {
                    if (!show) return const SizedBox.shrink();
                    return Text(
                      title,
                      textAlign: TextAlign.center,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: renewalStyle(
                        17,
                        FontWeight.w600,
                        RenewalColors.ink,
                      ),
                    );
                  },
                ),
              ),
              const SizedBox(width: 48),
            ],
          ),
        ),
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.title});

  final String title;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: renewalStyle(
              26,
              FontWeight.w700,
              RenewalColors.ink,
              height: 1.3,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            '이름과 먹는 시간을 정해 주세요',
            style: renewalStyle(15, FontWeight.w400, RenewalColors.body),
          ),
        ],
      ),
    );
  }
}

/// 필수 칸(약 이름 · 복용 시간 · 복용 요일)을 담는 흰 카드.
class _FormCard extends StatelessWidget {
  const _FormCard({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: renewalCardDecoration(),
      child: Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(RenewalRadius.restCard),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: children,
          ),
        ),
      ),
    );
  }
}

class _FieldLabel extends StatelessWidget {
  const _FieldLabel(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: renewalStyle(13, FontWeight.w600, RenewalColors.body),
    );
  }
}

/// 칸 이름과 오른쪽 단추. 글자가 커지면 오른쪽 단추는 줄을 바꿔 칸 안에 남는다.
/// (T-261111-042)
class _LabelRow extends StatelessWidget {
  const _LabelRow({required this.label, required this.trailing});

  final String label;
  final Widget trailing;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        return Row(
          children: [
            Expanded(child: _FieldLabel(label)),
            const SizedBox(width: 8),
            ConstrainedBox(
              constraints: BoxConstraints(maxWidth: constraints.maxWidth * 0.6),
              child: trailing,
            ),
          ],
        );
      },
    );
  }
}

/// 초록 글자 단추. 예: 「+ 직접 추가」.
class _LinkButton extends StatelessWidget {
  const _LinkButton({
    required this.text,
    required this.semanticsLabel,
    required this.onTap,
  });

  final String text;
  final String semanticsLabel;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      container: true,
      button: true,
      label: semanticsLabel,
      onTap: onTap,
      child: ExcludeSemantics(
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(8),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(6, 2, 0, 2),
            child: Text(
              text,
              textAlign: TextAlign.end,
              style: renewalStyle(14, FontWeight.w600, RenewalColors.greenDeep),
            ),
          ),
        ),
      ),
    );
  }
}

/// 회색 입력칸의 약 이름.
class _NameField extends StatelessWidget {
  const _NameField({required this.controller});

  final TextEditingController controller;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(RenewalRadius.input);
    return TextFormField(
      controller: controller,
      maxLines: 2,
      minLines: 1,
      textInputAction: TextInputAction.done,
      style: renewalStyle(16, FontWeight.w600, RenewalColors.ink),
      cursorColor: RenewalColors.green,
      decoration: InputDecoration(
        hintText: '예: 비타민 D, 혈압약',
        hintStyle: renewalStyle(16, FontWeight.w400, RenewalColors.hush),
        filled: true,
        fillColor: RenewalColors.fill,
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 16,
        ),
        border: OutlineInputBorder(
          borderRadius: radius,
          borderSide: BorderSide.none,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: radius,
          borderSide: BorderSide.none,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: radius,
          borderSide: const BorderSide(color: RenewalColors.green, width: 1.5),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: radius,
          borderSide: BorderSide.none,
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: radius,
          borderSide: const BorderSide(color: RenewalColors.green, width: 1.5),
        ),
        errorStyle: renewalStyle(13, FontWeight.w600, RenewalColors.danger),
      ),
      validator: (v) => (v == null || v.trim().isEmpty) ? '이름을 입력해 주세요.' : null,
    );
  }
}

/// 넣은 복용 시간. 초록 칩에 흰 글자, 「×」로 뺀다.
class _TimeChip extends StatelessWidget {
  const _TimeChip({required this.label, required this.onDeleted});

  final String label;
  final VoidCallback onDeleted;

  @override
  Widget build(BuildContext context) {
    return Chip(
      label: Text(
        label,
        style: renewalStyle(14, FontWeight.w600, Colors.white),
      ),
      deleteIcon: const Icon(
        Icons.close_rounded,
        size: 14,
        color: Color(0xD9FFFFFF),
      ),
      onDeleted: onDeleted,
      backgroundColor: RenewalColors.green,
      side: BorderSide.none,
      shape: const StadiumBorder(),
      padding: const EdgeInsets.fromLTRB(4, 2, 2, 2),
      labelPadding: const EdgeInsets.only(left: 6, right: 1),
      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
      // 회색 「+」 칩과 같은 높이 36. (T-261130-006)
      visualDensity: const VisualDensity(horizontal: -2, vertical: 2),
    );
  }
}

/// 「선택」 카드의 복용량 값. 「1알 ⓧ」.
class _DosageChip extends StatelessWidget {
  const _DosageChip({required this.label, required this.onDeleted});

  final String label;
  final VoidCallback onDeleted;

  @override
  Widget build(BuildContext context) {
    return Chip(
      label: Text(
        label,
        style: renewalStyle(15, FontWeight.w600, RenewalColors.ink),
      ),
      deleteIcon: Container(
        width: 18,
        height: 18,
        alignment: Alignment.center,
        decoration: const BoxDecoration(
          color: RenewalColors.clear,
          shape: BoxShape.circle,
        ),
        child: const Icon(Icons.close_rounded, size: 12, color: Colors.white),
      ),
      onDeleted: onDeleted,
      backgroundColor: Colors.transparent,
      side: BorderSide.none,
      shape: const StadiumBorder(),
      padding: EdgeInsets.zero,
      labelPadding: const EdgeInsets.only(right: 2),
      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
      visualDensity: VisualDensity.compact,
    );
  }
}

class _WeekdayChip extends StatelessWidget {
  final String label;
  final bool selected;
  final double size;
  final VoidCallback onTap;
  const _WeekdayChip({
    required this.label,
    required this.selected,
    required this.size,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      label: '$label요일 선택',
      onTap: onTap,
      child: ExcludeSemantics(
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: onTap,
            customBorder: const CircleBorder(),
            child: Ink(
              width: size,
              height: size,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: selected ? RenewalColors.green : RenewalColors.fill,
              ),
              child: Center(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    label,
                    style: renewalStyle(
                      15,
                      FontWeight.w600,
                      selected ? Colors.white : RenewalColors.body,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 복용 요일 빠른 선택. (T-261203-147)
const List<(String, List<int>)> _weekdayPresets = [
  ('매일', Medicine.allWeekdays),
  ('평일', [1, 2, 3, 4, 5]),
  ('주말', [6, 7]),
];

/// 「+ 직접 추가」 시간 고르기 창의 처음 값. [now] 를 가장 가까운 5분으로 맞춘다.
/// 23:58 처럼 자정을 넘기면 0:00 으로 돌아간다. (T-261203-147)
@visibleForTesting
({int hour, int minute}) pickerStartTime(DateTime now) {
  final rounded = ((now.hour * 60 + now.minute + 2) ~/ 5 * 5) % (24 * 60);
  return (hour: rounded ~/ 60, minute: rounded % 60);
}

/// 「매일」·「평일」·「주말」 알약 단추. 지금 요일과 같으면 초록, 아니면 회색.
/// 누르면 그 요일로 바뀐다. (T-261203-147)
class _WeekdayPresetChip extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;
  const _WeekdayPresetChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      child: Material(
        color: selected ? RenewalColors.green : RenewalColors.fill,
        borderRadius: BorderRadius.circular(999),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(999),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
            child: Text(
              label,
              style: renewalStyle(
                13,
                FontWeight.w600,
                selected ? Colors.white : RenewalColors.body,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 자주 쓰는 복용 시간을 한 번에 넣는 회색 칩. 예: 「+ 아침 8:00」. (T-261110-032)
class _QuickTimeChip extends StatelessWidget {
  const _QuickTimeChip({super.key, required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      container: true,
      button: true,
      label: '$label 추가',
      onTap: onTap,
      child: ExcludeSemantics(
        child: Material(
          color: RenewalColors.fill,
          shape: const StadiumBorder(),
          child: InkWell(
            onTap: onTap,
            customBorder: const StadiumBorder(),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 36),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(10, 6, 12, 6),
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final maxText = (constraints.maxWidth - 16).clamp(
                      0.0,
                      double.infinity,
                    );
                    return Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          Icons.add_rounded,
                          size: 14,
                          color: RenewalColors.body,
                        ),
                        const SizedBox(width: 2),
                        ConstrainedBox(
                          constraints: BoxConstraints(maxWidth: maxText),
                          child: Text(
                            label,
                            style: renewalStyle(
                              14,
                              FontWeight.w600,
                              RenewalColors.body,
                            ),
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 「선택」 묶음 이름.
class _GroupLabel extends StatelessWidget {
  const _GroupLabel(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 16, 4, 8),
      child: Text(
        text,
        style: renewalStyle(13, FontWeight.w600, RenewalColors.faint),
      ),
    );
  }
}

/// 선택 칸(복용량 · 끝나는 날 · 메모)을 줄로 담는 흰 카드.
class _OptionCard extends StatelessWidget {
  const _OptionCard({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: renewalCardDecoration(),
      child: Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(RenewalRadius.restCard),
        clipBehavior: Clip.antiAlias,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: children,
          ),
        ),
      ),
    );
  }
}

/// 선택 카드의 한 줄. 왼쪽 이름(과 작은 설명), 오른쪽 값. 누르면 고르는 창을 연다.
/// 글자가 커지면 오른쪽 값은 줄의 60%까지만 쓰고 줄을 바꾼다.
class _OptionRow extends StatelessWidget {
  const _OptionRow({
    required this.label,
    required this.trailing,
    this.caption,
    this.onTap,
    this.inkKey,
  });

  final String label;
  final String? caption;
  final Widget trailing;
  final VoidCallback? onTap;

  /// 누르는 칸의 열쇠. 시험이 이 줄을 찾을 때 쓴다.
  final Key? inkKey;

  @override
  Widget build(BuildContext context) {
    final content = ConstrainedBox(
      constraints: BoxConstraints(minHeight: caption == null ? 50 : 60),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
        child: LayoutBuilder(
          builder: (context, constraints) {
            return Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        label,
                        style: renewalStyle(
                          16,
                          FontWeight.w600,
                          RenewalColors.ink,
                        ),
                      ),
                      if (caption != null) ...[
                        const SizedBox(height: 2),
                        Text(
                          caption!,
                          style: renewalStyle(
                            12,
                            FontWeight.w400,
                            RenewalColors.faint,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: constraints.maxWidth * 0.6,
                  ),
                  child: trailing,
                ),
              ],
            );
          },
        ),
      ),
    );
    if (onTap == null) return content;
    return InkWell(key: inkKey, onTap: onTap, child: content);
  }
}

/// 아직 고르지 않은 값. 「고르기 ›」「정하지 않음 ›」.
class _RowValue extends StatelessWidget {
  const _RowValue({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Flexible(
          child: Text(
            text,
            textAlign: TextAlign.end,
            style: renewalStyle(15, FontWeight.w400, RenewalColors.faint),
          ),
        ),
        const SizedBox(width: 2),
        const Icon(
          Icons.chevron_right_rounded,
          size: 18,
          color: RenewalColors.hush,
        ),
      ],
    );
  }
}

/// 값 옆의 회색 「ⓧ」 지우기.
class _ClearButton extends StatelessWidget {
  const _ClearButton({
    super.key,
    required this.semanticsLabel,
    required this.onTap,
  });

  final String semanticsLabel;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      container: true,
      button: true,
      label: semanticsLabel,
      onTap: onTap,
      child: ExcludeSemantics(
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(6),
            child: Container(
              width: 18,
              height: 18,
              alignment: Alignment.center,
              decoration: const BoxDecoration(
                color: RenewalColors.clear,
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.close_rounded,
                size: 12,
                color: Colors.white,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 선택 카드의 메모 줄. 오른쪽에 바로 적는다.
class _MemoRow extends StatelessWidget {
  const _MemoRow({required this.controller});

  final TextEditingController controller;

  @override
  Widget build(BuildContext context) {
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 50),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20),
        child: Row(
          children: [
            Text(
              '메모',
              style: renewalStyle(16, FontWeight.w600, RenewalColors.ink),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: TextField(
                key: const Key('medicine-memo-field'),
                controller: controller,
                maxLength: 40,
                textAlign: TextAlign.end,
                textInputAction: TextInputAction.done,
                style: renewalStyle(15, FontWeight.w600, RenewalColors.ink),
                cursorColor: RenewalColors.green,
                decoration: InputDecoration(
                  hintText: '예: 식후 30분, 물과 함께',
                  hintStyle: renewalStyle(
                    15,
                    FontWeight.w400,
                    RenewalColors.faint,
                  ),
                  counterText: '',
                  isDense: true,
                  filled: false,
                  contentPadding: const EdgeInsets.symmetric(vertical: 14),
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SaveBar extends StatelessWidget {
  const _SaveBar({required this.busy, required this.onSave, this.onDelete});

  final bool busy;
  final VoidCallback? onSave;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    final delete = onDelete;
    return ColoredBox(
      color: RenewalColors.page,
      child: SafeArea(
        top: false,
        minimum: const EdgeInsets.only(bottom: 10),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 10, 20, 0),
          child: Row(
            children: [
              if (delete != null) ...[
                Expanded(
                  flex: 10,
                  child: TextButton(
                    onPressed: delete,
                    style: TextButton.styleFrom(
                      backgroundColor: Colors.white,
                      foregroundColor: RenewalColors.danger,
                      minimumSize: const Size.fromHeight(56),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(
                          RenewalRadius.bottomButton,
                        ),
                      ),
                    ),
                    child: Text(
                      '삭제',
                      textAlign: TextAlign.center,
                      style: renewalStyle(
                        17,
                        FontWeight.w600,
                        RenewalColors.danger,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
              ],
              Expanded(
                flex: 22,
                child: _SaveButton(busy: busy, onTap: onSave),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 아래에 붙은 초록 「저장」. 그라데이션·그림자 없음. (T-261130-006)
class _SaveButton extends StatelessWidget {
  const _SaveButton({required this.busy, required this.onTap});

  final bool busy;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(RenewalRadius.bottomButton);
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: radius,
        child: Ink(
          decoration: BoxDecoration(
            color: RenewalColors.green,
            borderRadius: radius,
          ),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 56),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (busy) ...[
                  const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2.4,
                      color: Colors.white,
                    ),
                  ),
                  const SizedBox(width: 8),
                ],
                Flexible(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Text(
                      '저장',
                      textAlign: TextAlign.center,
                      style: renewalStyle(17, FontWeight.w600, Colors.white),
                    ),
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

/// 복용 시간 아래 알림 안내. 기기에서 알림이 꺼져 있으면 발송된다고 말하지 않는다.
/// (T-261110-026)
class _AlarmNote extends StatelessWidget {
  const _AlarmNote();

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool?>(
      valueListenable: NotificationService.enabled,
      builder: (context, enabled, _) {
        final off = enabled == false;
        return Text(
          off ? '알림이 꺼져 있어요. 홈에서 알림을 켜 주세요' : '정한 시간에 알림을 보내드려요',
          style: renewalStyle(
            13,
            off ? FontWeight.w600 : FontWeight.w400,
            off ? RenewalColors.danger : RenewalColors.faint,
          ),
        );
      },
    );
  }
}
