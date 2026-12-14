import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/database.dart';
import '../../data/plan_repository.dart';
import '../../data/work_repository.dart';
import '../../domain/forecast.dart';
import '../../domain/ledger.dart';
import '../../domain/local_date.dart';
import '../../domain/money.dart';
import '../../domain/rational.dart';
import '../../domain/scenario.dart';
import '../../domain/worktime.dart';
import '../../i18n/i18n.dart';
import '../../state/providers.dart';
import '../format.dart';
import '../fx_actions.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/fields.dart';
import 'plan_form_page.dart';
import 'scenario_text.dart';
import 'work_page.dart';

/// 조건을 넣거나([initial]이 없을 때) 고치는 아래 시트. 넣은 조건은 비교에만 쓰고,
/// 가계부·근무·예정에는 아무것도 쓰지 않는다.
Future<void> openScenarioEditor(BuildContext context, ScenarioKind kind, {ScenarioCondition? initial}) =>
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      useSafeArea: true,
      builder: (context) => Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
        child: _EditorHost(kind: kind, initial: initial),
      ),
    );

class _EditorHost extends ConsumerWidget {
  const _EditorHost({required this.kind, this.initial});

  final ScenarioKind kind;
  final ScenarioCondition? initial;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final input = ref.watch(scenarioInputProvider);
    final jobs = ref.watch(jobsProvider).value;
    return AsyncBody<ScenarioInput>(
      value: input,
      builder: (i) {
        final c = initial;
        final active = [
          for (final j in jobs ?? const <Job>[])
            if (j.active || (c is ShiftCondition && c.jobId == j.id) || (c is PauseCondition && c.jobId == j.id)) j,
        ];
        return switch (kind) {
          ScenarioKind.fx => _FxEditor(input: i, initial: c as FxCondition?),
          ScenarioKind.shift => _ShiftEditor(input: i, jobs: active, initial: c as ShiftCondition?),
          ScenarioKind.pause => _PauseEditor(input: i, jobs: active, initial: c as PauseCondition?),
          ScenarioKind.cost => _CostEditor(input: i, initial: c as CostCondition?),
          ScenarioKind.income => _IncomeEditor(input: i, initial: c as IncomeCondition?),
          ScenarioKind.tuition => _TuitionEditor(input: i, initial: c as TuitionCondition?),
          ScenarioKind.expense => _ExpenseEditor(input: i, initial: c as ExpenseCondition?),
        };
      },
    );
  }
}

abstract class _Editor extends ConsumerStatefulWidget {
  const _Editor({required this.input});

  final ScenarioInput input;
  String? get initialId;
}

/// 시트 틀(제목·안내·입력칸·오류·넣기 버튼)과 넣기 동작.
abstract class _EditorState<W extends _Editor> extends ConsumerState<W> {
  String? error;
  bool _busy = false;
  late final String id = widget.initialId ?? newId();

  LocalDate get today => widget.input.today;
  ScenarioWords get words => ScenarioWords(input: widget.input, today: today, hidden: ref.watch(hideAmountsProvider));

  /// 입력이 맞으면 조건, 아니면 [fail]로 까닭을 남기고 null.
  ScenarioCondition? condition();

  ScenarioCondition? fail(String message) {
    setState(() => error = message);
    return null;
  }

  Future<void> _apply() async {
    final c = condition();
    if (c == null) return;
    setState(() {
      _busy = true;
      error = null;
    });
    await ref.read(scenarioDraftProvider.notifier).put(c);
    if (mounted) Navigator.of(context).pop();
  }

  Widget sheet(String title, List<Widget> children) {
    final theme = Theme.of(context);
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(Space.side, 0, Space.side, Space.m),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(header: true, child: Text(title, style: theme.textTheme.titleLarge)),
            const SizedBox(height: 4),
            Text(tr('비교용으로만 계산해요. 가계부·근무·예정은 바뀌지 않아요.'), style: theme.textTheme.bodySmall),
            const SizedBox(height: Space.m),
            for (final c in children) ...[c, const SizedBox(height: Space.m)],
            if (error != null) ...[
              StatusNote(tone: Tone.warn, icon: Icons.error_outline, title: tr('확인해 주세요'), body: error),
              const SizedBox(height: Space.m),
            ],
            SaveButton(
              key: const ValueKey('scenario-apply'),
              label: widget.initialId == null ? tr('조건 넣기') : tr('바꾸기'),
              busy: _busy,
              onPressed: _apply,
            ),
          ],
        ),
      ),
    );
  }

  Widget note(String text) => Text(text, style: Theme.of(context).textTheme.bodySmall?.copyWith(height: 1.45));

  Widget preview(String text, {Key? key}) => Text(
    text,
    key: key,
    style: Theme.of(context).textTheme.bodyLarge?.copyWith(fontWeight: FontWeight.w700, height: 1.45),
  );

  /// 엔화·원화 고르기.
  Widget currencyPicker(Currency value, ValueChanged<Currency> onChanged) => SegmentedButton<Currency>(
    segments: [
      ButtonSegment(value: Currency.jpy, label: Text(tr('엔화'))),
      ButtonSegment(value: Currency.krw, label: Text(tr('원화'))),
    ],
    selected: {value},
    onSelectionChanged: (s) => onChanged(s.first),
  );

  /// 처음 입력칸에 넣을 금액 글자(쉼표 포함).
  String amountText(int? minor, Currency c) => minor == null ? '' : formatNumber(minor, c);
}

// ---------------------------------------------------------------- 환율

class _FxEditor extends _Editor {
  const _FxEditor({required super.input, this.initial});

  final FxCondition? initial;

  @override
  String? get initialId => initial?.id;

  @override
  ConsumerState<_FxEditor> createState() => _FxEditorState();
}

class _FxEditorState extends _EditorState<_FxEditor> {
  final _pct = TextEditingController();
  final _target = TextEditingController();
  bool _down = true;

  /// true면 '100엔이 이만큼 되면' 칸이 기준, false면 비율 칸이 기준.
  bool _byTarget = false;
  late LocalDate _from;

  Rational? get _base => widget.input.basePer100;

  @override
  void initState() {
    super.initState();
    final c = widget.initial;
    _from = c?.from ?? today;
    if (c?.targetPer100 case final t?) {
      _byTarget = true;
      _target.text = fmtPer100(t);
      _syncPercent();
    } else {
      _setPercent(c?.percent ?? Rational.fromInt(-5));
    }
  }

  /// 시트를 연 채로 환율을 불러오거나 직접 넣으면, 그 환율로 반대쪽 칸을 다시 맞춘다.
  @override
  void didUpdateWidget(covariant _FxEditor old) {
    super.didUpdateWidget(old);
    if (old.input.basePer100 == _base) return;
    if (_byTarget) {
      _syncPercent();
    } else {
      _syncTarget();
    }
  }

  @override
  void dispose() {
    _pct.dispose();
    _target.dispose();
    super.dispose();
  }

  void _setPercent(Rational signed) {
    _down = signed.isNegative;
    _pct.text = fmtPercentNumber(signed);
    _byTarget = false;
    _syncTarget();
  }

  Rational? get _signedPercent {
    final p = Rational.tryParseDecimal(_pct.text.trim());
    if (p == null || !p.isPositive || p >= Rational.fromInt(100)) return null;
    return _down ? -p : p;
  }

  Rational? get _targetValue {
    final t = Rational.tryParseDecimal(_target.text.replaceAll(',', '').trim());
    return t == null || !t.isPositive ? null : t;
  }

  FxCondition? get _draft {
    if (_byTarget) {
      final t = _targetValue;
      return t == null ? null : FxCondition(id: id, targetPer100: t, from: _from);
    }
    final p = _signedPercent;
    return p == null ? null : FxCondition(id: id, percent: p, from: _from);
  }

  /// 비율을 바꾸면 '100엔이 이만큼 되면' 칸을 맞춘다(지금 환율이 있을 때).
  void _syncTarget() {
    final base = _base;
    final c = _draft;
    if (base != null && c != null) _target.text = fmtPer100(c.assumedPer100(base));
  }

  /// '100엔이 이만큼 되면'을 바꾸면 비율·방향 칸을 맞춘다.
  void _syncPercent() {
    final base = _base;
    final c = _draft;
    if (base == null || c == null) return;
    final p = c.percentFrom(base);
    _down = p.isNegative;
    _pct.text = fmtPercentNumber(p);
  }

  @override
  ScenarioCondition? condition() {
    final c = _draft;
    if (c != null) return c;
    return fail(_byTarget ? tr('100엔이 몇 원이 되는지 0보다 큰 숫자로 넣어 주세요') : tr('바뀌는 비율을 0보다 크고 100보다 작은 숫자로 넣어 주세요'));
  }

  @override
  Widget build(BuildContext context) {
    final base = _base;
    final theme = Theme.of(context);
    final draft = _draft;
    final quick = [(-5, tr('5% 내려가면')), (5, tr('5% 오르면'))];
    String? result;
    if (base != null && draft != null) {
      final to = fmtRate(draft.assumedPer100(base));
      result = tr('100엔이 {from}에서 {to}{josa} 돼요 ({change}).', {
        'from': fmtRate(base),
        'to': to,
        'josa': josa(to, '이', '가'),
        'change': words.change(draft.percentFrom(base)),
      });
    }
    return sheet(ScenarioKind.fx.title, [
      if (base == null)
        StatusNote(
          tone: Tone.warn,
          icon: Icons.cloud_off_outlined,
          title: tr('아직 환율이 없어요'),
          body: tr('환율을 불러오거나 직접 넣으면 원화가 얼마나 달라지는지 계산해요. 지금 조건을 넣어 두어도 돼요.'),
          action: Wrap(
            spacing: Space.s,
            runSpacing: Space.s,
            children: [
              FilledButton.tonal(onPressed: () => refreshFxRate(context, ref), child: Text(tr('다시 불러오기'))),
              OutlinedButton(onPressed: () => enterFxRate(context, ref), child: Text(tr('환율 직접 입력'))),
            ],
          ),
        )
      else
        Text(
          tr('지금 환율은 100엔 = {rate}이에요 ({date} 기준).', {
            'rate': fmtRate(base),
            'date': words.day(widget.input.rateDate!),
          }),
          key: const ValueKey('scenario-fx-base'),
          style: theme.textTheme.bodyLarge,
        ),
      Wrap(
        spacing: Space.s,
        runSpacing: Space.s,
        children: [
          for (final (p, label) in quick)
            ChoiceChip(
              key: ValueKey('scenario-fx-chip-$p'),
              label: Text(label),
              selected: !_byTarget && _signedPercent == Rational.fromInt(p),
              onSelected: (_) => setState(() => _setPercent(Rational.fromInt(p))),
            ),
        ],
      ),
      SegmentedButton<bool>(
        segments: [
          ButtonSegment(value: true, label: Text(tr('내려가면'))),
          ButtonSegment(value: false, label: Text(tr('오르면'))),
        ],
        selected: {_down},
        onSelectionChanged: (s) => setState(() {
          _down = s.first;
          _byTarget = false;
          _syncTarget();
        }),
      ),
      TextField(
        key: const ValueKey('scenario-fx-percent'),
        controller: _pct,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        decoration: InputDecoration(labelText: tr('얼마나 바뀌나요'), suffixText: '%', hintText: tr('예) 3 또는 7.5')),
        onChanged: (_) => setState(() {
          _byTarget = false;
          _syncTarget();
        }),
      ),
      TextField(
        key: const ValueKey('scenario-fx-target'),
        controller: _target,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        decoration: InputDecoration(
          labelText: tr('100엔이 몇 원이 되면'),
          prefixText: tr('100엔 = '),
          suffixText: tr('원'),
          hintText: tr('예) 950'),
        ),
        onChanged: (_) => setState(() {
          _byTarget = true;
          _syncPercent();
        }),
      ),
      DateField(
        label: tr('언제부터'),
        value: _from,
        today: today,
        first: today,
        onChanged: (d) => setState(() => _from = d),
      ),
      if (result != null) preview(result, key: const ValueKey('scenario-fx-preview')),
      note(tr('가진 엔화, 이미 낸 돈, 지난 환전은 그대로예요. 고른 날부터 원화를 엔화로 새로 바꾸는 돈에만 이 환율을 써요. 환전 수수료는 빼고 계산해요.')),
    ]);
  }
}

// ---------------------------------------------------------------- 알바 하루 더·덜

/// 시급·급여일이 없는 근무처를 고칠 수 있게 알려 준다.
Widget _jobSetup(BuildContext context, Job job) => StatusNote(
  tone: Tone.warn,
  icon: Icons.badge_outlined,
  title: job.hourlyWage == null ? tr('{job}에 시급이 없어요', {'job': job.name}) : tr('{job}에 급여일이 없어요', {'job': job.name}),
  body: tr('근무처에 시급과 급여일을 넣으면 얼마가 언제 들어오는지 계산해요.'),
  action: TextButton(
    onPressed: () => openJobForm(context, job: job),
    child: Text(tr('근무처 고치기')),
  ),
);

Widget _noJob(BuildContext context) => StatusNote(
  tone: Tone.warn,
  icon: Icons.badge_outlined,
  title: tr('근무처가 없어요'),
  body: tr('알바 조건은 근무처의 시급과 급여일로 계산해요. 근무처를 먼저 등록해 주세요.'),
  action: TextButton(onPressed: () => openJobForm(context), child: Text(tr('근무처 등록'))),
);

class _ShiftEditor extends _Editor {
  const _ShiftEditor({required super.input, required this.jobs, this.initial});

  final List<Job> jobs;
  final ShiftCondition? initial;

  @override
  String? get initialId => initial?.id;

  @override
  ConsumerState<_ShiftEditor> createState() => _ShiftEditorState();
}

class _ShiftEditorState extends _EditorState<_ShiftEditor> {
  late bool _more = widget.initial?.more ?? true;
  late String? _jobId = widget.initial?.jobId ?? widget.jobs.firstOrNull?.id;
  late LocalDate _date = widget.initial?.date ?? today.addDays(1);
  late final _hours = TextEditingController(
    text: widget.initial == null ? '5' : fmtPer100(Rational.of(widget.initial!.minutes, 60)),
  );

  @override
  void dispose() {
    _hours.dispose();
    super.dispose();
  }

  Job? get _job => widget.jobs.where((j) => j.id == _jobId).firstOrNull;

  int? get _minutes {
    final h = Rational.tryParseDecimal(_hours.text.trim());
    if (h == null || !h.isPositive) return null;
    final m = (h * Rational.fromInt(60)).roundHalfAwayFromZero().toInt();
    return m < 1 || m > 24 * 60 ? null : m;
  }

  @override
  ScenarioCondition? condition() {
    if (_job == null) return fail(tr('근무처를 골라 주세요'));
    final m = _minutes;
    if (m == null) return fail(tr('일하는 시간을 24시간 안에서 넣어 주세요'));
    return ShiftCondition(id: id, jobId: _jobId!, date: _date, minutes: m, more: _more);
  }

  @override
  Widget build(BuildContext context) {
    final job = _job;
    final m = _minutes;
    Widget? result;
    if (job != null && m != null) {
      if (job.hourlyWage == null || job.payDay == null) {
        result = _jobSetup(context, job);
      } else {
        final args = {
          'wage': words.money(job.hourlyWage!),
          'hours': formatMinutes(m),
          'pay': words.money(basicPayEstimate(minutes: m, hourlyWage: job.hourlyWage!)),
          'date': words.day(payDateFor(_date, job.payDay!)),
        };
        result = preview(
          _more
              ? tr('시급 {wage} × {hours} = {pay}. {date} 급여에 더해져요.', args)
              : tr('시급 {wage} × {hours} = {pay}. {date} 급여에서 빠져요.', args),
          key: const ValueKey('scenario-shift-preview'),
        );
      }
    }
    return sheet(tr('알바를 하루 더·덜 하면'), [
      SegmentedButton<bool>(
        segments: [
          ButtonSegment(value: true, label: Text(tr('하루 더'))),
          ButtonSegment(value: false, label: Text(tr('하루 덜'))),
        ],
        selected: {_more},
        onSelectionChanged: (s) => setState(() => _more = s.first),
      ),
      if (widget.jobs.isEmpty)
        _noJob(context)
      else
        Picker<String>(
          label: tr('근무처'),
          value: _jobId,
          items: [for (final j in widget.jobs) (j.id, j.name)],
          onChanged: (v) => setState(() => _jobId = v),
        ),
      DateField(
        label: _more ? tr('일하는 날') : tr('빠지는 날'),
        value: _date,
        today: today,
        first: today,
        onChanged: (d) => setState(() => _date = d),
      ),
      TextField(
        key: const ValueKey('scenario-shift-hours'),
        controller: _hours,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        decoration: InputDecoration(labelText: tr('몇 시간'), suffixText: tr('시간'), hintText: tr('예) 5 또는 4.5')),
        onChanged: (_) => setState(() {}),
      ),
      ?result,
      note(tr('기본급만 계산해요. 말일에 마감하고 다음 달 급여일에 들어온다고 봐요. 야근·교통비 같은 수당은 넣지 않아요.')),
    ]);
  }
}

// ---------------------------------------------------------------- 알바 쉬기

class _PauseEditor extends _Editor {
  const _PauseEditor({required super.input, required this.jobs, this.initial});

  final List<Job> jobs;
  final PauseCondition? initial;

  @override
  String? get initialId => initial?.id;

  @override
  ConsumerState<_PauseEditor> createState() => _PauseEditorState();
}

class _PauseEditorState extends _EditorState<_PauseEditor> {
  late String? _jobId = widget.initial?.jobId ?? widget.jobs.firstOrNull?.id;
  late LocalDate _start = widget.initial?.start ?? today;
  late LocalDate _end = widget.initial?.end ?? today.addDays(13);

  Job? get _job => widget.jobs.where((j) => j.id == _jobId).firstOrNull;

  @override
  ScenarioCondition? condition() {
    if (_job == null) return fail(tr('근무처를 골라 주세요'));
    if (_end.isBefore(_start)) return fail(tr('끝나는 날을 시작하는 날과 같거나 뒤로 골라 주세요'));
    if (_end.daysSince(_start) > maxPauseDays) return fail(tr('쉬는 기간은 1년까지 넣을 수 있어요'));
    return PauseCondition(id: id, jobId: _jobId!, start: _start, end: _end);
  }

  @override
  Widget build(BuildContext context) {
    final job = _job;
    Widget? result;
    if (job != null && !_end.isBefore(_start)) {
      final pay = widget.input.job(job.id);
      if (job.hourlyWage == null || job.payDay == null || pay == null) {
        result = _jobSetup(context, job);
      } else {
        final loss = pauseLoss(widget.input.shifts, pay, _start, _end);
        result = loss.isEmpty
            ? StatusNote(
                icon: Icons.event_busy_outlined,
                title: tr('이 기간에 넣어 둔 근무가 없어요'),
                body: tr('쉬는 동안 빠지는 급여는 넣어 둔 근무로 계산해요. 근무를 먼저 넣어 주세요.'),
              )
            : Column(
                key: const ValueKey('scenario-pause-preview'),
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  preview(
                    tr('넣어 둔 근무 {hours}만큼 기본급 {pay}이 빠져요.', {
                      'hours': formatMinutes(loss.fold<int>(0, (s, l) => s + l.minutes)),
                      'pay': words.money(loss.fold<int>(0, (s, l) => s + l.pay)),
                    }),
                  ),
                  for (final l in loss)
                    Text(
                      tr('{date} 급여에서 {pay}', {'date': words.day(l.payDate), 'pay': words.money(l.pay)}),
                      style: Theme.of(context).textTheme.bodyMedium?.merge(numberStyle),
                    ),
                ],
              );
      }
    }
    return sheet(ScenarioKind.pause.title, [
      if (widget.jobs.isEmpty)
        _noJob(context)
      else
        Picker<String>(
          label: tr('근무처'),
          value: _jobId,
          items: [for (final j in widget.jobs) (j.id, j.name)],
          onChanged: (v) => setState(() => _jobId = v),
        ),
      DateField(
        label: tr('쉬기 시작하는 날'),
        value: _start,
        today: today,
        first: today,
        onChanged: (d) => setState(() => _start = d),
      ),
      DateField(
        label: tr('다시 일하기 전날'),
        value: _end,
        today: today,
        first: today,
        onChanged: (d) => setState(() => _end = d),
      ),
      ?result,
    ]);
  }
}

// ---------------------------------------------------------------- 월세·생활비

const _costCategories = [
  Category.housing,
  Category.food,
  Category.utilities,
  Category.phone,
  Category.transport,
  Category.insurance,
  Category.daily,
  Category.medical,
  Category.study,
  Category.leisure,
  Category.otherExpense,
];

class _CostEditor extends _Editor {
  const _CostEditor({required super.input, this.initial});

  final CostCondition? initial;

  @override
  String? get initialId => initial?.id;

  @override
  ConsumerState<_CostEditor> createState() => _CostEditorState();
}

class _CostEditorState extends _EditorState<_CostEditor> {
  late Category _category = widget.initial?.category ?? Category.housing;
  late bool _byPercent = widget.initial?.percent != null;
  late bool _up = switch (widget.initial) {
    null => true,
    final c => c.amount != null ? c.amount! > 0 : c.percent!.isPositive,
  };
  late final _amount = TextEditingController(text: amountText(widget.initial?.amount?.abs(), Currency.jpy));
  late final _pct = TextEditingController(
    text: widget.initial?.percent == null ? '10' : fmtPercentNumber(widget.initial!.percent!),
  );
  late LocalDate _month = widget.initial?.month ?? today.firstOfMonth;
  late bool _monthly = widget.initial?.monthly ?? true;

  @override
  void dispose() {
    _amount.dispose();
    _pct.dispose();
    super.dispose();
  }

  @override
  ScenarioCondition? condition() {
    if (_byPercent) {
      final p = Rational.tryParseDecimal(_pct.text.trim());
      if (p == null || !p.isPositive) return fail(tr('비율을 0보다 큰 숫자로 넣어 주세요'));
      if (!_up && p > Rational.fromInt(100)) return fail(tr('줄어드는 비율은 100%까지 넣을 수 있어요'));
      if (p > Rational.fromInt(1000)) return fail(tr('비율이 너무 커요'));
      return CostCondition(id: id, category: _category, percent: _up ? p : -p, month: _month, monthly: _monthly);
    }
    final parsed = parseAmountInput(_amount.text, Currency.jpy);
    if (!parsed.isOk) return fail(parsed.error!);
    final a = parsed.minor!;
    return CostCondition(id: id, category: _category, amount: _up ? a : -a, month: _month, monthly: _monthly);
  }

  @override
  Widget build(BuildContext context) {
    final first = today.firstOfMonth;
    final months = [
      for (var i = 0; i < 12; i++) first.addMonthsClamped(i),
      if (_month.isBefore(first) || !_month.isBefore(first.addMonthsClamped(12))) _month,
    ];
    final hasPlan = widget.input.flows.any(
      (f) => f.source == CashEventSource.plannedExpense && f.category == _category,
    );
    return sheet(ScenarioKind.cost.title, [
      Picker<Category>(
        label: tr('무엇이 바뀌나요'),
        value: _category,
        items: [for (final c in _costCategories) (c, c.label)],
        onChanged: (v) => setState(() => _category = v ?? _category),
      ),
      SegmentedButton<bool>(
        segments: [
          ButtonSegment(value: true, label: Text(tr('늘어나면'))),
          ButtonSegment(value: false, label: Text(tr('줄어들면'))),
        ],
        selected: {_up},
        onSelectionChanged: (s) => setState(() => _up = s.first),
      ),
      SegmentedButton<bool>(
        segments: [
          ButtonSegment(value: false, label: Text(tr('금액으로'))),
          ButtonSegment(value: true, label: Text(tr('비율로'))),
        ],
        selected: {_byPercent},
        onSelectionChanged: (s) => setState(() => _byPercent = s.first),
      ),
      if (_byPercent)
        TextField(
          key: const ValueKey('scenario-cost-percent'),
          controller: _pct,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(labelText: tr('얼마나 바뀌나요'), suffixText: '%', hintText: tr('예) 10')),
        )
      else
        AmountField(
          fieldKey: const ValueKey('scenario-cost-amount'),
          controller: _amount,
          currency: Currency.jpy,
          label: _monthly ? tr('한 달에 얼마나') : tr('얼마나'),
        ),
      Picker<LocalDate>(
        label: tr('언제부터'),
        value: _month,
        items: [for (final m in months) (m, words.month(m))],
        onChanged: (v) => setState(() => _month = v ?? _month),
      ),
      SegmentedButton<bool>(
        segments: [
          ButtonSegment(value: true, label: Text(tr('매달'))),
          ButtonSegment(value: false, label: Text(tr('그달 한 번만'))),
        ],
        selected: {_monthly},
        onSelectionChanged: (s) => setState(() => _monthly = s.first),
      ),
      if (!hasPlan && (_byPercent || !_up))
        StatusNote(
          tone: Tone.warn,
          title: tr('{category} 예정 지출이 없어요', {'category': _category.label}),
          body: tr('줄이거나 비율로 바꾸려면 예정 지출이 있어야 해요. 늘어나는 금액으로 넣거나, 예정 지출을 먼저 넣어 주세요.'),
          action: TextButton(
            onPressed: () => openPlanForm(context, kind: PlanKind.expense),
            child: Text(tr('예정 지출 추가')),
          ),
        )
      else if (!hasPlan)
        note(tr('{category} 예정 지출이 없는 달은 그달 1일에 늘어난 금액이 나간다고 보고 계산해요.', {'category': _category.label})),
    ]);
  }
}

// ---------------------------------------------------------------- 장학금·지원금

class _IncomeEditor extends _Editor {
  const _IncomeEditor({required super.input, this.initial});

  final IncomeCondition? initial;

  @override
  String? get initialId => initial?.id;

  @override
  ConsumerState<_IncomeEditor> createState() => _IncomeEditorState();
}

class _IncomeEditorState extends _EditorState<_IncomeEditor> {
  late final List<PlannedFlow> _flows = [
    for (final f in widget.input.flows)
      if (f.source == CashEventSource.plannedIncome) f,
  ];
  late String? _target = widget.initial?.occurrenceId ?? _flows.firstOrNull?.id;
  late bool _cut = widget.initial == null || widget.initial!.cut != null;
  late bool _delay = widget.initial?.delayTo != null;
  late Currency _currency = widget.initial?.cutCurrency ?? Currency.jpy;
  late final _amount = TextEditingController(text: amountText(widget.initial?.cut, _currency));
  late LocalDate _delayTo =
      widget.initial?.delayTo ?? (_flow?.date.isAfter(today) == true ? _flow!.date : today).addDays(30);

  PlannedFlow? get _flow => _flows.where((f) => f.id == _target).firstOrNull;

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  @override
  ScenarioCondition? condition() {
    if (_flow == null) return fail(tr('바뀌는 수입 예정을 골라 주세요'));
    if (!_cut && !_delay) return fail(tr('줄어드는 금액이나 늦어지는 날짜 중 하나는 넣어 주세요'));
    int? cut;
    if (_cut) {
      final parsed = parseAmountInput(_amount.text, _currency);
      if (!parsed.isOk) return fail(parsed.error!);
      cut = parsed.minor;
    }
    return IncomeCondition(
      id: id,
      occurrenceId: _target!,
      cut: cut,
      cutCurrency: _currency,
      delayTo: _delay ? _delayTo : null,
    );
  }

  @override
  Widget build(BuildContext context) {
    final f = _flow;
    return sheet(ScenarioKind.income.title, [
      if (_flows.isEmpty)
        StatusNote(
          tone: Tone.warn,
          title: tr('수입 예정이 없어요'),
          body: tr('장학금·가족지원 같은 수입 예정을 먼저 넣으면 줄거나 늦어질 때를 비교할 수 있어요.'),
          action: TextButton(
            onPressed: () => openPlanForm(context, kind: PlanKind.income),
            child: Text(tr('수입 예정 추가')),
          ),
        )
      else
        Picker<String>(
          label: tr('어떤 수입이 바뀌나요'),
          value: _target,
          items: [for (final x in _flows) (x.id, '${x.title} · ${words.day(x.date)} · ${words.money(x.remaining)}')],
          onChanged: (v) => setState(() => _target = v),
        ),
      SwitchListTile(
        key: const ValueKey('scenario-income-cut'),
        contentPadding: EdgeInsets.zero,
        title: Text(tr('금액이 줄어들면')),
        value: _cut,
        onChanged: (v) => setState(() => _cut = v),
      ),
      if (_cut) ...[
        currencyPicker(_currency, (c) => setState(() => _currency = c)),
        AmountField(
          fieldKey: const ValueKey('scenario-income-amount'),
          controller: _amount,
          currency: _currency,
          label: tr('줄어드는 금액'),
          helperText: _currency == Currency.krw ? tr('원화는 들어오는 날 환율로 엔화로 바꿔서 빼요.') : null,
        ),
      ],
      SwitchListTile(
        key: const ValueKey('scenario-income-delay'),
        contentPadding: EdgeInsets.zero,
        title: Text(tr('늦게 들어오면')),
        subtitle: f == null ? null : Text(tr('원래 {date}', {'date': words.day(f.date)})),
        value: _delay,
        onChanged: (v) => setState(() => _delay = v),
      ),
      if (_delay)
        DateField(
          label: tr('새 입금일'),
          value: _delayTo,
          today: today,
          first: today,
          onChanged: (d) => setState(() => _delayTo = d),
        ),
    ]);
  }
}

// ---------------------------------------------------------------- 학비 일정

class _TuitionEditor extends _Editor {
  const _TuitionEditor({required super.input, this.initial});

  final TuitionCondition? initial;

  @override
  String? get initialId => initial?.id;

  @override
  ConsumerState<_TuitionEditor> createState() => _TuitionEditorState();
}

class _TuitionEditorState extends _EditorState<_TuitionEditor> {
  late final List<PlannedFlow> _flows = [
    for (final f in widget.input.flows)
      if (f.source == CashEventSource.tuition) f,
  ];
  late String? _target = widget.initial?.occurrenceId ?? _flows.firstOrNull?.id;
  late bool _move = widget.initial == null || widget.initial!.dueDate != null;
  late bool _change = widget.initial?.amount != null;
  late LocalDate _due = widget.initial?.dueDate ?? _defaultDue(_flow);
  late final _amount = TextEditingController(
    text: amountText(widget.initial?.amount ?? _flow?.remaining, Currency.jpy),
  );

  PlannedFlow? get _flow => _flows.where((f) => f.id == _target).firstOrNull;

  LocalDate _defaultDue(PlannedFlow? f) => (f == null || f.date.isBefore(today) ? today : f.date).addDays(14);

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  @override
  ScenarioCondition? condition() {
    if (_flow == null) return fail(tr('바뀌는 학비 예정을 골라 주세요'));
    if (!_move && !_change) return fail(tr('새 납부일이나 새 금액 중 하나는 넣어 주세요'));
    int? amount;
    if (_change) {
      final parsed = parseAmountInput(_amount.text, Currency.jpy);
      if (!parsed.isOk) return fail(parsed.error!);
      amount = parsed.minor;
    }
    return TuitionCondition(id: id, occurrenceId: _target!, dueDate: _move ? _due : null, amount: amount);
  }

  @override
  Widget build(BuildContext context) {
    final f = _flow;
    return sheet(ScenarioKind.tuition.title, [
      if (_flows.isEmpty)
        StatusNote(
          tone: Tone.warn,
          title: tr('학비 예정이 없어요'),
          body: tr('다음 학비를 언제, 얼마나 내는지 먼저 넣어 주세요.'),
          action: TextButton(
            onPressed: () => openPlanForm(context, kind: PlanKind.tuition),
            child: Text(tr('학비 추가')),
          ),
        )
      else
        Picker<String>(
          label: tr('어떤 학비가 바뀌나요'),
          value: _target,
          items: [for (final x in _flows) (x.id, '${x.title} · ${words.day(x.date)} · ${words.money(x.remaining)}')],
          onChanged: (v) => setState(() {
            _target = v;
            _due = _defaultDue(_flow);
            _amount.text = amountText(_flow?.remaining, Currency.jpy);
          }),
        ),
      SwitchListTile(
        key: const ValueKey('scenario-tuition-move'),
        contentPadding: EdgeInsets.zero,
        title: Text(tr('납부일이 바뀌면')),
        subtitle: f == null ? null : Text(tr('원래 {date}', {'date': words.day(f.date)})),
        value: _move,
        onChanged: (v) => setState(() => _move = v),
      ),
      if (_move)
        DateField(
          label: tr('새 납부일'),
          value: _due,
          today: today,
          first: today,
          onChanged: (d) => setState(() => _due = d),
        ),
      SwitchListTile(
        key: const ValueKey('scenario-tuition-change'),
        contentPadding: EdgeInsets.zero,
        title: Text(tr('금액이 바뀌면')),
        subtitle: f == null ? null : Text(tr('지금 낼 금액 {amount}', {'amount': words.money(f.remaining)})),
        value: _change,
        onChanged: (v) => setState(() => _change = v),
      ),
      if (_change)
        AmountField(
          fieldKey: const ValueKey('scenario-tuition-amount'),
          controller: _amount,
          currency: Currency.jpy,
          label: tr('새로 낼 금액'),
        ),
    ]);
  }
}

// ---------------------------------------------------------------- 큰 지출

class _ExpenseEditor extends _Editor {
  const _ExpenseEditor({required super.input, this.initial});

  final ExpenseCondition? initial;

  @override
  String? get initialId => initial?.id;

  @override
  ConsumerState<_ExpenseEditor> createState() => _ExpenseEditorState();
}

class _ExpenseEditorState extends _EditorState<_ExpenseEditor> {
  late final _name = TextEditingController(text: widget.initial?.name ?? '');
  late Currency _currency = widget.initial?.currency ?? Currency.jpy;
  late final _amount = TextEditingController(text: amountText(widget.initial?.amount, _currency));
  late LocalDate _date = widget.initial?.date ?? today.addDays(7);

  @override
  void dispose() {
    _name.dispose();
    _amount.dispose();
    super.dispose();
  }

  @override
  ScenarioCondition? condition() {
    final name = _name.text.trim();
    if (name.isEmpty) return fail(tr('어디에 쓰는 돈인지 적어 주세요'));
    final parsed = parseAmountInput(_amount.text, _currency);
    if (!parsed.isOk) return fail(parsed.error!);
    return ExpenseCondition(id: id, name: name, amount: parsed.minor!, currency: _currency, date: _date);
  }

  @override
  Widget build(BuildContext context) {
    return sheet(ScenarioKind.expense.title, [
      TextField(
        key: const ValueKey('scenario-expense-name'),
        controller: _name,
        maxLength: 40,
        decoration: InputDecoration(labelText: tr('무엇에 쓰나요'), hintText: tr('예) 노트북 수리')),
      ),
      currencyPicker(_currency, (c) => setState(() => _currency = c)),
      AmountField(
        fieldKey: const ValueKey('scenario-expense-amount'),
        controller: _amount,
        currency: _currency,
        helperText: _currency == Currency.krw ? tr('원화로 내는 돈은 그날 환율로 엔화로 바꿔서 계산해요.') : null,
      ),
      DateField(
        label: tr('언제 나가나요'),
        value: _date,
        today: today,
        first: today,
        onChanged: (d) => setState(() => _date = d),
      ),
    ]);
  }
}
