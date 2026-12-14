import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/database.dart';
import '../../data/ledger_repository.dart';
import '../../data/plan_repository.dart';
import '../../data/work_repository.dart';
import '../../domain/ledger.dart';
import '../../domain/local_date.dart';
import '../../domain/money.dart';
import '../../i18n/i18n.dart';
import '../../state/providers.dart';
import '../format.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/fields.dart';
import '../widgets/detail_pane.dart';

Future<void> openPlanForm(BuildContext context, {PlanKind kind = PlanKind.tuition, Job? job}) =>
    openPage<void>(context, (_) => PlanFormPage(initialKind: kind, initialJob: job));

/// 예정 등록: 학비·급여·기타 지출·기타 수입. 원액과 날짜만 저장하고 원장에는 쓰지 않는다.
class PlanFormPage extends ConsumerStatefulWidget {
  const PlanFormPage({super.key, this.initialKind = PlanKind.tuition, this.initialJob});

  final PlanKind initialKind;
  final Job? initialJob;

  @override
  ConsumerState<PlanFormPage> createState() => _PlanFormPageState();
}

class _PlanFormPageState extends ConsumerState<PlanFormPage> {
  final _key = newId();
  late PlanKind _kind = widget.initialKind;
  final _title = TextEditingController();
  final _amount = TextEditingController();
  late LocalDate _due;
  String? _jobId;
  Category? _category;
  String? _amountError;
  String? _formError;
  bool _busy = false;
  String? _estimateNote;
  bool _repeat = false;
  int _repeatCount = 12;

  @override
  void initState() {
    super.initState();
    final today = ref.read(todayProvider);
    _jobId = widget.initialJob?.id;
    _due = widget.initialJob?.payDay != null ? today.nextDayOfMonth(widget.initialJob!.payDay!) : today.addDays(1);
    _title.text = _defaultTitle();
  }

  String _defaultTitle() => switch (_kind) {
    PlanKind.tuition => tr('학비'),
    PlanKind.salary => tr('{job} 급여', {'job': widget.initialJob?.name ?? tr('알바')}),
    PlanKind.income => '',
    PlanKind.expense => '',
  };

  @override
  void dispose() {
    _title.dispose();
    _amount.dispose();
    super.dispose();
  }

  Future<void> _fillFromShifts(Job job) async {
    // 급여일이 속한 달의 전월 1일~말일 근무를 기본급으로 환산(참고용).
    final from = _due.firstOfMonth.addMonthsClamped(-1);
    final to = _due.firstOfMonth;
    final pay = await ref.read(workRepoProvider).basicPayFor(job.id, from, to);
    if (!mounted) return;
    setState(() {
      if (pay == null) {
        _estimateNote = tr('시급이 없어 계산할 수 없어요. 금액을 직접 넣어 주세요.');
      } else {
        _amount.text = formatNumber(pay, Currency.jpy);
        _estimateNote = tr('{month}에 일했거나 일할 근무로 셈한 기본급이에요. 수당·교통비·공제는 넣지 않았어요.', {'month': fmtMonthName(from)});
      }
    });
  }

  Future<void> _save() async {
    final parsed = parseAmountInput(_amount.text, Currency.jpy);
    setState(() {
      _amountError = parsed.error;
      _formError = null;
    });
    if (!parsed.isOk) return;
    setState(() => _busy = true);
    final result = await ref
        .read(planRepoProvider)
        .addPlan(
          kind: _kind,
          title: _title.text.trim().isEmpty ? _kind.label : _title.text,
          amount: parsed.minor!,
          dueDate: _due,
          category: _category,
          jobId: _kind == PlanKind.salary ? _jobId : null,
          repeatCount: _repeat ? _repeatCount : 1,
          key: _key,
        );
    if (!mounted) return;
    setState(() => _busy = false);
    switch (result) {
      case Posted():
        ref.read(dataVersionProvider.notifier).bump();
        Navigator.of(context).pop();
        showMessage(
          context,
          _repeat
              ? tr('{title} {n}번을 예정에 넣었어요', {
                  'title': _title.text.trim().isEmpty ? _kind.label : _title.text.trim(),
                  'n': _repeatCount,
                })
              : tr('{kind} 예정을 저장했어요', {'kind': _kind.label}),
        );
      case PostInvalid(:final message):
        setState(() => _formError = message);
      case PostConflict(:final message):
        setState(() => _formError = message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final today = ref.watch(todayProvider);
    final jobs = ref.watch(jobsProvider).value ?? const <Job>[];
    final job = jobs.where((j) => j.id == _jobId).firstOrNull;
    final categories = _kind.inflow ? Category.incomes : Category.expenses;
    return FormScaffold(
      title: tr('예정 추가'),
      bottom: SaveButton(label: tr('예정 저장'), busy: _busy, onPressed: _save),
      children: [
        SegmentedButton<PlanKind>(
          segments: [
            ButtonSegment(value: PlanKind.tuition, label: Text(tr('학비'))),
            ButtonSegment(value: PlanKind.salary, label: Text(tr('급여'))),
            ButtonSegment(value: PlanKind.expense, label: Text(tr('지출'))),
            ButtonSegment(value: PlanKind.income, label: Text(tr('수입'))),
          ],
          selected: {_kind},
          showSelectedIcon: false,
          onSelectionChanged: (s) => setState(() {
            _kind = s.first;
            _category = null;
            _title.text = _defaultTitle();
          }),
        ),
        TextField(
          key: const ValueKey('plan-title'),
          controller: _title,
          decoration: InputDecoration(labelText: tr('이름'), hintText: tr('예) 봄학기 학비')),
        ),
        AmountField(
          fieldKey: const ValueKey('plan-amount'),
          controller: _amount,
          currency: Currency.jpy,
          label: _kind.inflow ? tr('들어올 금액') : tr('낼 금액'),
          errorText: _amountError,
          helperText: _estimateNote,
        ),
        DateField(
          label: _kind.inflow ? tr('입금 예정일') : tr('납부일'),
          value: _due,
          today: today,
          first: today.addDays(-366),
          onChanged: (d) => setState(() => _due = d),
        ),
        SwitchListTile(
          key: const ValueKey('plan-repeat'),
          contentPadding: EdgeInsets.zero,
          title: Text(tr('매월 반복')),
          subtitle: Text(tr('월세·급여처럼 매달 같은 날 생기는 예정')),
          value: _repeat,
          onChanged: (v) => setState(() => _repeat = v),
        ),
        if (_repeat) ...[
          _RepeatCount(value: _repeatCount, onChanged: (v) => setState(() => _repeatCount = v)),
          _RepeatPreview(first: _due, count: _repeatCount, today: today),
        ],
        if (_kind == PlanKind.salary) ...[
          Picker<String?>(
            label: tr('근무처(선택)'),
            value: _jobId,
            items: [(null, tr('선택 안 함')), for (final j in jobs) (j.id, j.name)],
            onChanged: (v) => setState(() => _jobId = v),
          ),
          if (job != null && job.hourlyWage != null)
            OutlinedButton.icon(
              onPressed: () => _fillFromShifts(job),
              icon: const Icon(Icons.calculate_outlined),
              label: Text(tr('기록된 근무로 기본급 채우기')),
            ),
        ],
        if (_kind == PlanKind.expense || _kind == PlanKind.income)
          Picker<Category>(
            label: tr('분류'),
            value: _category ?? _kind.defaultCategory,
            items: [for (final c in categories) (c, c.label)],
            onChanged: (v) => setState(() => _category = v),
          ),
        StatusNote(
          icon: Icons.info_outline,
          title: tr('예정은 가계부에 기록되지 않아요'),
          body: tr('실제로 내거나 받았으면 재무계획 탭의 예정 목록에서 \'냈어요\'나 \'받았어요\'를 눌러 주세요. 그래야 같은 돈이 두 번 계산되지 않아요.'),
        ),
        if (_formError != null)
          StatusNote(tone: Tone.warn, icon: Icons.error_outline, title: tr('저장하지 못했어요'), body: _formError),
        const SizedBox(height: Space.s),
      ],
    );
  }
}

/// 반복 횟수(2~24회). 드롭다운보다 손가락으로 고르기 쉬운 −/+ 버튼.
class _RepeatCount extends StatelessWidget {
  const _RepeatCount({required this.value, required this.onChanged});

  final int value;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Row(
      children: [
        Expanded(child: Text(tr('몇 번'), style: textTheme.bodyLarge)),
        IconButton.outlined(
          key: const ValueKey('plan-repeat-minus'),
          tooltip: tr('한 번 줄이기'),
          onPressed: value > 2 ? () => onChanged(value - 1) : null,
          icon: const Icon(Icons.remove),
        ),
        SizedBox(
          width: 72,
          child: Text(
            tr('{n}회', {'n': value}),
            key: const ValueKey('plan-repeat-count'),
            textAlign: TextAlign.center,
            style: textTheme.titleMedium?.merge(numberStyle),
          ),
        ),
        IconButton.outlined(
          key: const ValueKey('plan-repeat-plus'),
          tooltip: tr('한 번 늘리기'),
          onPressed: value < maxRepeat ? () => onChanged(value + 1) : null,
          icon: const Icon(Icons.add),
        ),
      ],
    );
  }
}

/// 반복 예정이 들어갈 날짜 미리 보기. 그 달에 없는 날(31일 등)은 말일로 맞춘다.
class _RepeatPreview extends StatelessWidget {
  const _RepeatPreview({required this.first, required this.count, required this.today});

  final LocalDate first;
  final int count;
  final LocalDate today;

  @override
  Widget build(BuildContext context) {
    final dates = repeatDates(first, count);
    final moved = dates.where((d) => d.day != first.day).toList();
    final style = Theme.of(context).textTheme.bodyMedium;
    return Column(
      key: const ValueKey('plan-repeat-preview'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          tr('{first}부터 {last}까지 {n}번 들어가요.', {
            'first': fmtDate(dates.first, today: today, weekday: false),
            'last': fmtDate(dates.last, today: today, weekday: false),
            'n': count,
          }),
          style: style,
        ),
        if (moved.isNotEmpty) ...[
          const SizedBox(height: 4),
          Text(
            tr('그 달에 {day}일이 없으면 마지막 날로 넣어요: {dates}', {'day': first.day, 'dates': moved.map(fmtShortDate).join(', ')}),
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
      ],
    );
  }
}
