import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/database.dart';
import '../../data/ledger_repository.dart';
import '../../data/plan_repository.dart';
import '../../data/work_repository.dart';
import '../../domain/local_date.dart';
import '../../domain/money.dart';
import '../../domain/work_rules.dart';
import '../../domain/worktime.dart';
import '../../state/providers.dart';
import '../format.dart';
import '../i18n.dart';
import '../layout.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/fields.dart';
import '../widgets/detail_pane.dart';
import 'plan_form_page.dart';
import 'shift_form_page.dart';
import 'tax_page.dart';
import 'work_rules_widgets.dart';

/// 근무·급여: 근무허가 28시간 → 이번 주 근무 → 근무처·예상 급여 → 방학 기간 → 세금·보험 바로가기.
class WorkPage extends ConsumerWidget {
  const WorkPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final today = ref.watch(todayProvider);
    final monday = ref.watch(workMondayProvider) ?? today.mondayOfWeek;
    final week = ref.watch(workWeekProvider(monday));
    return SafeArea(
      child: LayoutBuilder(
        builder: (context, frame) => ListView(
          key: const PageStorageKey('work'),
          padding: framePadding(frame.maxWidth, Frame.body, bottom: 96),
          children: [
            PageHeader(
              title: tr('근무·급여'),
              overline: tr('{range} · 도쿄 날짜로 7일', {'range': fmtRange(monday, monday.addDays(6))}),
              actions: [
                IconButton(
                  tooltip: tr('이전 주'),
                  onPressed: () => ref.read(workMondayProvider.notifier).set(monday.addDays(-7)),
                  icon: const Icon(Icons.chevron_left),
                ),
                IconButton(
                  tooltip: tr('다음 주'),
                  onPressed: () => ref.read(workMondayProvider.notifier).set(monday.addDays(7)),
                  icon: const Icon(Icons.chevron_right),
                ),
              ],
            ),
            AsyncBody<WorkWeek>(
              value: week,
              builder: (w) => _WeekBody(week: w, today: today),
            ),
          ],
        ),
      ),
    );
  }
}

/// 알바 탭의 + 버튼(근무처가 없으면 근무처부터).
class WorkFab extends ConsumerWidget {
  const WorkFab({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final today = ref.watch(todayProvider);
    final monday = ref.watch(workMondayProvider) ?? today.mondayOfWeek;
    final jobs = ref.watch(jobsProvider).value ?? const <Job>[];
    return FloatingActionButton.extended(
      heroTag: 'work-fab',
      key: const ValueKey('add-shift'),
      onPressed: () => jobs.isEmpty
          ? openJobForm(context)
          : openPage<void>(
              context,
              (_) => ShiftFormPage(
                initialDate: today.isBefore(monday) || !today.isBefore(monday.addDays(7)) ? monday : today,
              ),
            ),
      icon: const Icon(Icons.add),
      // 근무처가 없으면 근무처 추가가 유일한 행동, 있으면 근무 기록이 핵심 행동.
      label: Text(jobs.isEmpty ? tr('근무처 추가') : tr('근무 기록')),
    );
  }
}

class _WeekBody extends ConsumerWidget {
  const _WeekBody({required this.week, required this.today});

  final WorkWeek week;
  final LocalDate today;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = week.summary;
    final byDate = <LocalDate, List<Shift>>{};
    for (final shift in week.shifts) {
      byDate.putIfAbsent(shift.workDate, () => []).add(shift);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        HeroCard(
          key: const ValueKey('work-hours'),
          label: tr('기록한 실제 근무시간'),
          valueText: formatMinutes(s.actualMinutes),
          unitText: '',
          caption: s.plannedMinutes == 0
              ? tr('이번 주 예정 근무는 없어요.')
              : tr('예정 {time}은 따로 세요(실제로 일하면 합쳐져요).', {'time': formatMinutes(s.plannedMinutes)}),
        ),
        const SizedBox(height: Space.m),
        const PermitCard(),
        // 근무처가 없으면 아래 + 버튼(근무처 추가) 한 곳만 둔다. 있으면 두 번째 근무처를 여기서 더한다.
        SectionTitle(
          tr('근무처'),
          trailing: week.jobs.isEmpty
              ? null
              : TextButton.icon(
                  onPressed: () => openJobForm(context),
                  icon: const Icon(Icons.add),
                  label: Text(tr('근무처'), semanticsLabel: tr('근무처 추가')),
                ),
        ),
        if (week.jobs.isEmpty)
          EmptyState(
            dense: true,
            icon: Icons.storefront_outlined,
            title: tr('근무처를 먼저 넣어 주세요'),
            body: tr('아래 근무처 추가에서 시급과 매달 급여일도 같이 넣을 수 있어요.'),
          ),
        if (week.jobs.isNotEmpty)
          RowCard(
            children: [
              for (final (i, job) in week.jobs.indexed)
                RowItem(
                  key: ValueKey('job-${job.name}'),
                  title: job.name,
                  subtitle:
                      '${formatWage(job.hourlyWage)} · '
                      '${job.payDay == null ? tr('급여일 없음') : tr('매월 {day} 급여', {'day': dayOfMonthLabel(job.payDay!)})}',
                  trailing: Text(
                    tr('실제 {time}', {'time': formatMinutes(s.byJob[job.id]?.actual ?? 0)}) +
                        ((s.byJob[job.id]?.planned ?? 0) > 0
                            ? '\n${tr('예정 {time}', {'time': formatMinutes(s.byJob[job.id]!.planned)})}'
                            : ''),
                    style: numberStyle,
                  ),
                  onTap: () => openJobForm(context, job: job),
                  divider: i < week.jobs.length - 1,
                ),
            ],
          ),
        if (week.jobs.isNotEmpty) ...[
          const SizedBox(height: Space.s),
          AppButton(
            key: const ValueKey('add-payday'),
            label: tr('급여 예정 추가'),
            icon: Icons.event_available_outlined,
            kind: AppButtonKind.tonal,
            expand: true,
            onPressed: () => openPlanForm(
              context,
              kind: PlanKind.salary,
              job: week.jobs.firstWhere((j) => j.payDay != null, orElse: () => week.jobs.first),
            ),
          ),
        ],
        const PaySection(),
        SectionTitle(tr('이번 주 근무')),
        if (week.shifts.isEmpty)
          EmptyState(dense: true, icon: Icons.event_available_outlined, title: tr('이 주에 기록한 근무가 없어요')),
        for (final date in byDate.keys) ...[
          LedgerDayHeader(label: fmtDate(date, today: today)),
          RowCard(
            children: [
              for (final (i, shift) in byDate[date]!.indexed)
                _ShiftRow(shift: shift, week: week, divider: i < byDate[date]!.length - 1),
            ],
          ),
        ],
        const VacationSection(),
        // 세금·보험은 더보기로 옮겼지만, 급여명세서를 넣는 곳이라 여기서도 바로 간다.
        SectionTitle(tr('세금·보험')),
        RowCard(
          children: [
            RowItem(
              key: const ValueKey('work-open-tax'),
              leading: const IconBadge(Icons.account_balance_outlined, size: 36),
              title: tr('급여명세서·연말정산'),
              subtitle: tr('명세서를 넣으면 돌려받을 세금을 미리 계산해요'),
              onTap: () => openTaxPage(context),
              divider: false,
            ),
          ],
        ),
      ],
    );
  }
}

class _ShiftRow extends ConsumerWidget {
  const _ShiftRow({required this.shift, required this.week, this.divider = true});

  final Shift shift;
  final WorkWeek week;
  final bool divider;

  String _clock(int utcMs) {
    final t = TokyoWallTime.fromUtcMs(utcMs);
    final minute = t.date == shift.workDate ? t.minuteOfDay : t.minuteOfDay + 24 * 60;
    return formatClock(minute);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final replaced = week.shifts.any((s) => s.replacesPlannedId == shift.id);
    final jobName = week.job(shift.jobId)?.name ?? tr('근무처');
    return Opacity(
      opacity: replaced ? 0.5 : 1,
      child: RowItem(
        key: ValueKey('shift-${shift.id}'),
        title: '$jobName · ${shift.status.label}',
        subtitle:
            '${_clock(shift.span.startUtcMs)}–${_clock(shift.span.endUtcMs)}'
            '${shift.breakMinutes > 0 ? tr(' · 휴게 {time}', {'time': formatMinutes(shift.breakMinutes)}) : ''}',
        badges: [
          if (shift.status == ShiftStatus.planned && !replaced) StatusChip(tr('예정'), tone: Tone.off),
          if (replaced) StatusChip(tr('실제로 일함'), tone: Tone.off),
          ...shiftRuleBadges(shift),
        ],
        trailing: Text(formatMinutes(shift.netMinutes), style: numberStyle),
        onTap: () => _actions(context, ref, replaced),
        divider: divider,
      ),
    );
  }

  Future<void> _actions(BuildContext context, WidgetRef ref, bool replaced) async {
    final action = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (shift.status == ShiftStatus.planned && !replaced)
              ListTile(
                leading: const Icon(Icons.task_alt),
                title: Text(tr('예정대로 일했어요')),
                onTap: () => Navigator.pop(context, 'confirm'),
              ),
            ListTile(
              leading: const Icon(Icons.delete_outline),
              title: Text(tr('이 근무 지우기')),
              subtitle: Text(tr('근무 기록은 가계부와 달리 바로 지워져요')),
              onTap: () => Navigator.pop(context, 'delete'),
            ),
          ],
        ),
      ),
    );
    if (action == null || !context.mounted) return;
    final repo = ref.read(workRepoProvider);
    if (action == 'confirm') {
      final result = await repo.confirmPlanned(shift.id, key: 'confirm:${shift.id}');
      if (context.mounted) {
        showMessage(context, switch (result) {
          ShiftSaved() => tr('실제로 일한 근무로 바꿨어요'),
          ShiftRejected(:final errors) => errors.join('\n'),
          ShiftOverlaps(:final conflicts) => tr('다른 실제 근무와 {n}분 겹쳐요. 원래 기록을 먼저 고쳐 주세요', {'n': conflicts.first.minutes}),
        });
      }
    } else {
      await repo.deleteShift(shift.id);
    }
    ref.read(dataVersionProvider.notifier).bump();
  }
}

Future<void> openJobForm(BuildContext context, {Job? job}) => openPage<void>(context, (_) => JobFormPage(job: job));

/// 근무처: 이름 · 시급 · 매월 급여일 · 지역(최저임금 비교). [job]이 있으면 고치기.
class JobFormPage extends ConsumerStatefulWidget {
  const JobFormPage({super.key, this.job});

  final Job? job;

  @override
  ConsumerState<JobFormPage> createState() => _JobFormPageState();
}

class _JobFormPageState extends ConsumerState<JobFormPage> {
  final _key = newId();
  late final _name = TextEditingController(text: widget.job?.name ?? '');
  late final _wage = TextEditingController(
    text: widget.job?.hourlyWage == null ? '' : formatNumber(widget.job!.hourlyWage!, Currency.jpy),
  );
  late int? _payDay = widget.job?.payDay;
  late String? _prefecture = widget.job?.prefecture;
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    _name.dispose();
    _wage.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    int? wage;
    if (_wage.text.trim().isNotEmpty) {
      wage = int.tryParse(_wage.text.replaceAll(',', ''));
      if (wage == null) return setState(() => _error = tr('시급은 숫자로 넣어 주세요'));
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    final repo = ref.read(workRepoProvider);
    final job = widget.job;
    final result = job == null
        ? await repo.addJob(name: _name.text, hourlyWage: wage, payDay: _payDay, prefecture: _prefecture, key: _key)
        : await repo.updateJob(job.id, name: _name.text, hourlyWage: wage, payDay: _payDay, prefecture: _prefecture);
    if (!mounted) return;
    setState(() => _busy = false);
    switch (result) {
      case Posted():
        ref.read(dataVersionProvider.notifier).bump();
        Navigator.of(context).pop();
        showMessage(context, tr('근무처를 저장했어요'));
      case PostInvalid(:final message):
        setState(() => _error = message);
      case PostConflict(:final message):
        setState(() => _error = message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final today = ref.watch(todayProvider);
    final wage = int.tryParse(_wage.text.replaceAll(',', ''));
    final pref = MinWage.byCode(_prefecture);
    final minimum = pref?.on(today);
    return FormScaffold(
      title: widget.job == null ? tr('근무처 추가') : tr('근무처 고치기'),
      bottom: SaveButton(key: const ValueKey('job-save'), label: tr('저장'), busy: _busy, onPressed: _save),
      children: [
        TextField(
          key: const ValueKey('job-name'),
          controller: _name,
          decoration: InputDecoration(labelText: tr('근무처 이름'), hintText: tr('예) 카페, 서점')),
        ),
        TextField(
          key: const ValueKey('job-wage'),
          controller: _wage,
          keyboardType: TextInputType.number,
          inputFormatters: const [ThousandsFormatter()],
          decoration: InputDecoration(labelText: tr('시급(선택)'), suffixText: tr('엔')),
          onChanged: (_) => setState(() {}),
        ),
        Picker<String?>(
          label: tr('일하는 곳(도도부현)'),
          value: _prefecture,
          items: [(null, tr('모름')), for (final w in minimumWages2026) (w.code, prefectureName(w))],
          onChanged: (v) => setState(() => _prefecture = v),
          helperText: minimum == null
              ? tr('지역을 고르면 그 지역 최저임금과 시급을 비교해요.')
              : tr('{name} 최저임금은 오늘 기준 시간당 {n}이에요.', {
                  'name': prefectureName(pref!),
                  'n': formatMoney(minimum, Currency.jpy),
                }),
        ),
        if (minimum != null && wage != null && wage < minimum)
          StatusNote(
            tone: Tone.warn,
            icon: Icons.warning_amber,
            title: tr('최저임금보다 시간당 {n} 낮아요', {'n': formatMoney(minimum - wage, Currency.jpy)}),
            body: tr('계약서의 시급을 다시 확인해 보세요. 지역 최저임금보다 낮게 줄 수는 없어요.'),
          ),
        Picker<int?>(
          label: tr('매월 급여일(선택)'),
          value: _payDay,
          items: [(null, tr('모름')), for (var d = 1; d <= 31; d++) (d, dayOfMonthLabel(d))],
          onChanged: (v) => setState(() => _payDay = v),
          helperText: tr('급여일만 넣으면 금액은 생기지 않아요. 받을 금액은 급여 예정으로 따로 넣어 주세요.'),
        ),
        if (_error != null)
          StatusNote(tone: Tone.warn, icon: Icons.error_outline, title: tr('저장하지 못했어요'), body: _error),
      ],
    );
  }
}
