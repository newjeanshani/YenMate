import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/database.dart';
import '../../data/work_repository.dart';
import '../../domain/local_date.dart';
import '../../domain/work_rules.dart';
import '../../domain/worktime.dart';
import '../../state/providers.dart';
import '../format.dart';
import '../i18n.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/fields.dart';

/// 근무 기록: 근무처 · 실제/예정 · 날짜 · 시작/종료 · 실제 휴게 구간.
class ShiftFormPage extends ConsumerStatefulWidget {
  const ShiftFormPage({super.key, required this.initialDate});

  final LocalDate initialDate;

  @override
  ConsumerState<ShiftFormPage> createState() => _ShiftFormPageState();
}

class _ShiftFormPageState extends ConsumerState<ShiftFormPage> {
  final _key = newId();
  String? _jobId;
  ShiftStatus _status = ShiftStatus.actual;
  late LocalDate _date = widget.initialDate;
  int _start = 10 * 60;
  int _end = 14 * 60;
  bool _hasBreak = false;
  bool _legalHoliday = false;
  int _breakStart = 12 * 60;
  int _breakEnd = 12 * 60 + 30;
  String? _error;
  bool _busy = false;

  int get _endAdj => _end <= _start ? _end + 24 * 60 : _end;

  int get _breakMinutes {
    if (!_hasBreak) return 0;
    final bs = _breakStart < _start ? _breakStart + 24 * 60 : _breakStart;
    var be = _breakEnd < _start ? _breakEnd + 24 * 60 : _breakEnd;
    if (be <= bs) be += 24 * 60;
    return be - bs;
  }

  Future<void> _save() async {
    if (_jobId == null) return setState(() => _error = tr('근무처를 골라 주세요'));
    setState(() {
      _busy = true;
      _error = null;
    });
    final result = await ref
        .read(workRepoProvider)
        .saveShift(
          jobId: _jobId!,
          status: _status,
          workDate: _date,
          startMinute: _start,
          endMinute: _end,
          breaks: _hasBreak ? [(_breakStart, _breakEnd)] : const [],
          legalHoliday: _legalHoliday,
          key: _key,
        );
    if (!mounted) return;
    setState(() => _busy = false);
    final jobs = ref.read(jobsProvider).value ?? const <Job>[];
    switch (result) {
      case ShiftSaved():
        ref.read(dataVersionProvider.notifier).bump();
        Navigator.of(context).pop();
        showMessage(context, tr('근무를 저장했어요'));
      case ShiftRejected(:final errors):
        setState(() => _error = errors.join('\n'));
      case ShiftOverlaps(:final conflicts):
        setState(
          () => _error = [
            for (final c in conflicts)
              tr('{job} {date} 실제 근무와 {n}분 겹쳐요.', {
                'job': jobs.where((j) => j.id == c.other.jobId).firstOrNull?.name ?? tr('다른 근무'),
                'date': fmtDate(c.other.workDate),
                'n': c.minutes,
              }),
            tr('두 기록 중 틀린 쪽을 먼저 고쳐 주세요. 끝과 시작이 같은 시각인 것은 괜찮아요.'),
          ].join('\n'),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final jobs = ref.watch(jobsProvider).value ?? const <Job>[];
    final today = ref.watch(todayProvider);
    _jobId ??= jobs.isEmpty ? null : jobs.first.id;
    final net = _endAdj - _start - _breakMinutes;
    return FormScaffold(
      title: tr('근무 추가'),
      bottom: SaveButton(label: tr('저장'), busy: _busy, onPressed: _save),
      children: [
        Picker<String>(
          label: tr('근무처'),
          value: _jobId,
          items: [for (final j in jobs) (j.id, j.name)],
          onChanged: (v) => setState(() => _jobId = v),
        ),
        SegmentedButton<ShiftStatus>(
          segments: [
            ButtonSegment(value: ShiftStatus.actual, label: Text(tr('실제로 일함'))),
            ButtonSegment(value: ShiftStatus.planned, label: Text(tr('예정'))),
          ],
          selected: {_status},
          showSelectedIcon: false,
          onSelectionChanged: (s) => setState(() => _status = s.first),
        ),
        DateField(label: tr('근무 시작일'), value: _date, today: today, onChanged: (d) => setState(() => _date = d)),
        Row(
          children: [
            Expanded(
              child: TimeField(label: tr('시작'), minuteOfDay: _start, onChanged: (m) => setState(() => _start = m)),
            ),
            const SizedBox(width: Space.s),
            Expanded(
              child: TimeField(
                label: tr('종료'),
                minuteOfDay: _end,
                suffix: _end <= _start ? tr('(다음날)') : null,
                onChanged: (m) => setState(() => _end = m),
              ),
            ),
          ],
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(tr('쉬는 시간 있음')),
          subtitle: Text(tr('쉰 시각을 그대로 넣어 주세요')),
          value: _hasBreak,
          onChanged: (v) => setState(() => _hasBreak = v),
        ),
        if (_hasBreak)
          Row(
            children: [
              Expanded(
                child: TimeField(
                  label: tr('휴게 시작'),
                  minuteOfDay: _breakStart,
                  onChanged: (m) => setState(() => _breakStart = m),
                ),
              ),
              const SizedBox(width: Space.s),
              Expanded(
                child: TimeField(
                  label: tr('휴게 종료'),
                  minuteOfDay: _breakEnd,
                  onChanged: (m) => setState(() => _breakEnd = m),
                ),
              ),
            ],
          ),
        SwitchListTile(
          key: const ValueKey('shift-legal-holiday'),
          contentPadding: EdgeInsets.zero,
          title: Text(tr('법정휴일에 일함')),
          subtitle: Text(tr('회사가 정한 법정휴일(보통 주 1일)에 일한 경우만 켜 주세요. 그냥 쉬는 날(소정휴일)은 해당하지 않아요.')),
          value: _legalHoliday,
          onChanged: (v) => setState(() => _legalHoliday = v),
        ),
        if (net > 0 && requiredBreakMinutes(net) > _breakMinutes)
          StatusNote(
            tone: Tone.warn,
            icon: Icons.free_breakfast_outlined,
            title: tr('휴게가 {n} 모자라요', {'n': formatMinutes(requiredBreakMinutes(net) - _breakMinutes)}),
            body: tr('6시간을 넘게 일하면 45분, 8시간을 넘으면 60분 이상 쉬어야 해요. 실제로 쉰 시간을 넣어 주세요.'),
          ),
        StatusNote(
          tone: net > 0 ? Tone.ok : Tone.warn,
          icon: Icons.timer_outlined,
          title: net > 0 ? tr('일한 시간 {time}', {'time': formatMinutes(net)}) : tr('쉬는 시간을 빼면 일한 시간이 없어요'),
          body: tr('{start} – {end}{rest} · 도쿄 시각 기준', {
            'start': formatClock(_start),
            'end': formatClock(_endAdj),
            'rest': _hasBreak ? tr(' · 휴게 {time}', {'time': formatMinutes(_breakMinutes)}) : '',
          }),
        ),
        if (_error != null)
          StatusNote(tone: Tone.warn, icon: Icons.error_outline, title: tr('저장하지 못했어요'), body: _error),
      ],
    );
  }
}
