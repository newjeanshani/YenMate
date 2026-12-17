import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/database.dart';
import '../../data/ledger_repository.dart';
import '../../data/plan_repository.dart';
import '../../data/scenario_repository.dart';
import '../../data/work_repository.dart';
import '../../domain/forecast.dart';
import '../../domain/local_date.dart';
import '../../domain/money.dart';
import '../../domain/scenario.dart';
import '../../i18n/i18n.dart';
import '../../state/providers.dart';
import '../format.dart';
import '../fx_actions.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/detail_pane.dart';
import 'plan_form_page.dart';
import 'scenario_editor.dart';
import 'scenario_text.dart';
import 'shift_form_page.dart';
import 'work_page.dart';

IconData scenarioIcon(ScenarioKind kind) => switch (kind) {
  ScenarioKind.fx => Icons.swap_horizontal_circle_outlined,
  ScenarioKind.shift => Icons.work_outline,
  ScenarioKind.income => Icons.savings_outlined,
  ScenarioKind.expense => Icons.shopping_bag_outlined,
  ScenarioKind.pause => Icons.event_busy_outlined,
  ScenarioKind.cost => Icons.home_outlined,
  ScenarioKind.tuition => Icons.school_outlined,
};

/// 재무계획의 '이런 일이 생기면': 조건을 넣고 끄고 고치면서 원래 계획과 바꾼 계획을 나란히 본다.
/// 조건은 비교용으로만 저장하고, 가계부·근무·예정은 건드리지 않는다.
class ScenarioSection extends ConsumerWidget {
  const ScenarioSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final input = ref.watch(scenarioInputProvider).value;
    final draft = ref.watch(scenarioDraftProvider).value;
    final outcome = ref.watch(scenarioProvider);
    final saved = ref.watch(savedScenariosProvider).value ?? const <SavedScenario>[];
    final jobs = ref.watch(jobsProvider).value ?? const <Job>[];
    final hidden = ref.watch(hideAmountsProvider);
    if (input == null || draft == null || outcome == null) return const SizedBox.shrink();
    final words = ScenarioWords(input: input, today: input.today, hidden: hidden);
    final theme = Theme.of(context);
    return Column(
      key: const ValueKey('scenario-section'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionTitle(
          tr('조건을 바꿔 계산하기'),
          trailing: saved.isEmpty
              ? null
              : TextButton(
                  key: const ValueKey('scenario-saved'),
                  onPressed: () => _openSaved(context, ref),
                  child: Text(tr('저장한 상황 {n}', {'n': saved.length})),
                ),
        ),
        Text(tr('조건을 넣으면 원래 계획과 나란히 비교해요. 가계부·근무·예정은 바뀌지 않아요.'), style: theme.textTheme.bodyMedium),
        const SizedBox(height: Space.s),
        if (draft.isEmpty)
          ScenarioPresets(input: input, jobs: jobs, onPick: (kind) => openScenarioEditor(context, kind))
        else ...[
          _ResultCard(outcome: outcome, words: words),
          for (final x in outcome.conflicts) ...[
            const SizedBox(height: Space.s),
            StatusNote(
              tone: Tone.warn,
              icon: Icons.warning_amber_rounded,
              title: tr('조건이 겹쳐요'),
              body: words.conflict(x),
            ),
          ],
          const SizedBox(height: Space.m),
          for (final c in draft)
            _ConditionCard(
              key: ValueKey('scenario-condition-${c.id}'),
              condition: c,
              result: outcome.resultOf(c.id),
              conflicted: outcome.conflicts.any((x) => x.second.id == c.id),
              words: words,
              jobs: jobs,
              onRemove: () => _remove(context, ref, c),
            ),
          Wrap(
            spacing: Space.s,
            runSpacing: Space.s,
            children: [
              OutlinedButton.icon(
                key: const ValueKey('scenario-add'),
                onPressed: () => _openAdd(context, input, jobs),
                icon: const Icon(Icons.add),
                label: Text(tr('조건 더하기')),
              ),
              TextButton(
                key: const ValueKey('scenario-save'),
                onPressed: () => _save(context, ref, draft),
                child: Text(tr('이 상황 저장')),
              ),
              TextButton(
                key: const ValueKey('scenario-clear'),
                onPressed: () => _clear(context, ref),
                child: Text(tr('모두 지우기')),
              ),
            ],
          ),
        ],
      ],
    );
  }

  Future<void> _openAdd(BuildContext context, ScenarioInput input, List<Job> jobs) => showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    useSafeArea: true,
    builder: (sheet) => SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(Space.side, 0, Space.side, Space.m),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(tr('조건 더하기'), style: Theme.of(sheet).textTheme.titleLarge),
            const SizedBox(height: Space.s),
            ScenarioPresets(
              input: input,
              jobs: jobs,
              onPick: (kind) {
                Navigator.of(sheet).pop();
                openScenarioEditor(context, kind);
              },
              onSetup: () => Navigator.of(sheet).pop(),
            ),
          ],
        ),
      ),
    ),
  );

  Future<void> _save(BuildContext context, WidgetRef ref, List<ScenarioCondition> draft) async {
    final key = newId();
    String? error;
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialog) => DialogTextController(
        builder: (dialog, name) => StatefulBuilder(
          builder: (dialog, setState) => AlertDialog(
            title: Text(tr('이 상황 저장')),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(tr('넣은 조건 {n}개를 이름을 붙여 저장해요. 가계부·근무·예정은 바뀌지 않아요.', {'n': draft.length})),
                const SizedBox(height: Space.s),
                TextField(
                  key: const ValueKey('scenario-save-name'),
                  controller: name,
                  autofocus: true,
                  maxLength: maxScenarioName,
                  decoration: InputDecoration(labelText: tr('이름'), hintText: tr('예) 환율 오르고 알바 쉬기'), errorText: error),
                ),
              ],
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(dialog, false), child: Text(tr('닫기'))),
              FilledButton(
                key: const ValueKey('scenario-save-confirm'),
                onPressed: () async {
                  final result = await ref
                      .read(scenarioRepoProvider)
                      .save(name: name.text, conditions: draft, key: key);
                  if (!dialog.mounted) return;
                  switch (result) {
                    case Posted():
                      Navigator.pop(dialog, true);
                    case PostInvalid(:final message):
                      setState(() => error = message);
                    case PostConflict(:final message):
                      setState(() => error = message);
                  }
                },
                child: Text(tr('저장')),
              ),
            ],
          ),
        ),
      ),
    );
    if (ok != true) return;
    ref.invalidate(savedScenariosProvider);
    if (context.mounted) showMessage(context, tr('저장했어요. 위의 \'저장한 상황\'에서 다시 불러올 수 있어요.'));
  }

  Future<void> _clear(BuildContext context, WidgetRef ref) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text(tr('조건을 모두 지울까요?')),
        content: Text(tr('넣은 조건이 모두 빠지고 원래 계획만 남아요. 저장한 상황과 가계부·근무·예정은 그대로예요.')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialog, false), child: Text(tr('닫기'))),
          FilledButton(onPressed: () => Navigator.pop(dialog, true), child: Text(tr('모두 지우기'))),
        ],
      ),
    );
    if (ok == true && context.mounted) {
      await _keepTopInView(context, () => ref.read(scenarioDraftProvider.notifier).replace(const []));
    }
  }

  Future<void> _remove(BuildContext context, WidgetRef ref, ScenarioCondition condition) async {
    final notifier = ref.read(scenarioDraftProvider.notifier);
    final messenger = ScaffoldMessenger.of(context);
    final before = [...?ref.read(scenarioDraftProvider).value];
    Future<void> change() => notifier.remove(condition.id);
    // 마지막 조건이면 처음 고르는 목록으로 돌아가므로 이 구역을 화면에 남긴다.
    await (before.length == 1 ? _keepTopInView(context, change) : change());
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(tr('조건을 지웠어요')),
          action: SnackBarAction(label: tr('되돌리기'), onPressed: () => notifier.replace(before)),
        ),
      );
  }

  Future<void> _openSaved(BuildContext context, WidgetRef ref) => showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    useSafeArea: true,
    builder: (sheet) => Consumer(
      builder: (sheet, ref, _) {
        final list = ref.watch(savedScenariosProvider).value ?? const <SavedScenario>[];
        return SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(Space.side, 0, Space.side, Space.m),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(tr('저장한 상황'), style: Theme.of(sheet).textTheme.titleLarge),
                const SizedBox(height: 4),
                Text(tr('누르면 지금 넣은 조건 대신 불러와요.'), style: Theme.of(sheet).textTheme.bodySmall),
                const SizedBox(height: Space.s),
                if (list.isEmpty) Text(tr('저장한 상황이 없어요.')),
                for (final s in list)
                  RowItem(
                    key: ValueKey('scenario-saved-${s.id}'),
                    title: s.name,
                    subtitle: tr('조건 {n}개 · {date} 저장', {
                      'n': s.conditions.length,
                      'date': fmtTokyoDateTime(s.savedAtMs),
                    }),
                    onTap: () => _load(sheet, ref, s),
                    trailing: IconButton(
                      tooltip: tr('{name} 지우기', {'name': s.name}),
                      icon: const Icon(Icons.delete_outline),
                      onPressed: () => _deleteSaved(sheet, ref, s),
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    ),
  );

  Future<void> _load(BuildContext sheet, WidgetRef ref, SavedScenario s) async {
    final now = ref.read(scenarioDraftProvider).value ?? const <ScenarioCondition>[];
    if (now.isNotEmpty) {
      final ok = await showDialog<bool>(
        context: sheet,
        builder: (dialog) => AlertDialog(
          title: Text(tr('저장한 상황을 불러올까요?')),
          content: Text(tr('지금 넣은 조건 대신 \'{name}\' 조건으로 바꿔요. 지금 조건을 저장하지 않았다면 사라져요.', {'name': s.name})),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialog, false), child: Text(tr('닫기'))),
            FilledButton(onPressed: () => Navigator.pop(dialog, true), child: Text(tr('불러오기'))),
          ],
        ),
      );
      if (ok != true) return;
    }
    await ref.read(scenarioDraftProvider.notifier).replace(s.conditions);
    if (!sheet.mounted) return;
    Navigator.of(sheet).pop();
    showMessage(sheet, tr('\'{name}\' 상황을 불러왔어요', {'name': s.name}));
  }

  Future<void> _deleteSaved(BuildContext sheet, WidgetRef ref, SavedScenario s) async {
    final ok = await showDialog<bool>(
      context: sheet,
      builder: (dialog) => AlertDialog(
        title: Text(tr('저장한 상황을 지울까요?')),
        content: Text(tr('\'{name}\' 상황을 지워요. 지금 넣은 조건과 가계부·근무·예정은 그대로예요.', {'name': s.name})),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialog, false), child: Text(tr('닫기'))),
          FilledButton(onPressed: () => Navigator.pop(dialog, true), child: Text(tr('지우기'))),
        ],
      ),
    );
    if (ok != true) return;
    await ref.read(scenarioRepoProvider).delete(s.id);
    ref.invalidate(savedScenariosProvider);
    if (sheet.mounted) showMessage(sheet, tr('저장한 상황을 지웠어요'));
  }
}

/// 처음 고르는 상황 목록: 자주 쓰는 넷을 먼저, 나머지는 '다른 상황 보기' 안에.
/// 근무처·학비·수입 예정이 없어 계산할 수 없으면 먼저 넣을 것을 알려 주고 그 화면을 연다.
class ScenarioPresets extends StatelessWidget {
  const ScenarioPresets({super.key, required this.input, required this.jobs, required this.onPick, this.onSetup});

  final ScenarioInput input;
  final List<Job> jobs;
  final ValueChanged<ScenarioKind> onPick;

  /// 등록 화면으로 가기 전에 부르는 것(예: 시트 닫기).
  final VoidCallback? onSetup;

  @override
  Widget build(BuildContext context) {
    final hasJob = jobs.any((j) => j.active);
    final hasIncome = input.flows.any((f) => f.source == CashEventSource.plannedIncome);
    final hasTuition = input.flows.any((f) => f.source == CashEventSource.tuition);
    final base = input.basePer100;
    VoidCallback setup(Future<void> Function() open) => () {
      onSetup?.call();
      open();
    };
    Widget row(ScenarioKind kind, String hint, {VoidCallback? needs}) => RowItem(
      key: ValueKey('scenario-preset-${kind.name}'),
      leading: Icon(scenarioIcon(kind)),
      title: kind.title,
      subtitle: hint,
      trailing: Icon(needs == null ? Icons.chevron_right : Icons.add_circle_outline),
      onTap: needs ?? () => onPick(kind),
    );
    final jobSetup = setup(() => openJobForm(context));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        row(
          ScenarioKind.fx,
          base == null ? tr('환율을 불러오거나 직접 넣으면 계산해요') : tr('지금 100엔 = {rate}', {'rate': fmtRate(base)}),
        ),
        row(
          ScenarioKind.shift,
          hasJob ? tr('근무처 시급과 급여일로 계산해요') : tr('근무처를 먼저 등록해 주세요'),
          needs: hasJob ? null : jobSetup,
        ),
        row(
          ScenarioKind.income,
          hasIncome ? tr('금액이 줄거나 늦게 들어올 때') : tr('장학금·가족지원 수입 예정을 먼저 넣어 주세요'),
          needs: hasIncome ? null : setup(() => openPlanForm(context, kind: PlanKind.income)),
        ),
        row(ScenarioKind.expense, tr('엔화나 원화로 넣을 수 있어요')),
        ExpansionTile(
          // 재무계획 목록의 스크롤 위치(PageStorageKey('plan'))와 저장 자리가 겹치지 않게 따로 키를 준다.
          key: const PageStorageKey<String>('scenario-more'),
          tilePadding: EdgeInsets.zero,
          title: Text(tr('다른 상황 보기')),
          children: [
            row(
              ScenarioKind.pause,
              hasJob ? tr('넣어 둔 근무만큼 급여가 빠져요') : tr('근무처를 먼저 등록해 주세요'),
              needs: hasJob ? null : jobSetup,
            ),
            row(ScenarioKind.cost, tr('금액이나 비율로, 한 번 또는 매달')),
            row(
              ScenarioKind.tuition,
              hasTuition ? tr('납부일이나 금액이 바뀔 때') : tr('학비 예정을 먼저 넣어 주세요'),
              needs: hasTuition ? null : setup(() => openPlanForm(context, kind: PlanKind.tuition)),
            ),
          ],
        ),
      ],
    );
  }
}

/// 넣은 조건 한 장: 켜고 끄기 → 요약 → 달라진 것·못 넣은 까닭 → 바꾸기·지우기.
class _ConditionCard extends ConsumerWidget {
  const _ConditionCard({
    super.key,
    required this.condition,
    required this.result,
    required this.conflicted,
    required this.words,
    required this.jobs,
    required this.onRemove,
  });

  final ScenarioCondition condition;
  final ConditionResult? result;
  final bool conflicted;
  final ScenarioWords words;
  final List<Job> jobs;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final kind = ScenarioKind.of(condition);
    final title = words.title(condition);
    final r = result;
    final effect = r == null ? null : words.effect(r);
    final missing = r?.missing == null ? null : words.missing(r!);
    final id = condition.id;
    // 켜고 끄는 줄(ListTile)의 물결이 보이도록 카드 바탕은 Material로 칠한다.
    return Padding(
      padding: const EdgeInsets.only(bottom: Space.s),
      child: Material(
        color: context.colors.paper,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(Radii.card),
          side: BorderSide(color: conflicted ? context.colors.warn : context.colors.line, width: conflicted ? 1.5 : 1),
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SwitchListTile(
              key: ValueKey('scenario-toggle-$id'),
              value: condition.on,
              onChanged: (v) => ref.read(scenarioDraftProvider.notifier).toggle(id, v),
              secondary: Icon(scenarioIcon(kind)),
              title: Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
              subtitle: Text(words.summary(condition)),
            ),
            if (condition.on && (conflicted || effect != null || missing != null))
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (conflicted) StatusChip(tr('다른 조건과 겹쳐요'), tone: Tone.warn, icon: Icons.warning_amber_rounded),
                    if (effect != null)
                      Text(
                        effect,
                        key: ValueKey('scenario-effect-$id'),
                        style: theme.textTheme.bodyMedium?.merge(numberStyle).copyWith(fontWeight: FontWeight.w600),
                      ),
                    if (missing != null)
                      StatusNote(
                        key: ValueKey('scenario-missing-$id'),
                        tone: Tone.warn,
                        icon: Icons.info_outline,
                        title: tr('계산에 넣지 못했어요'),
                        body: missing,
                        action: _fix(context, ref, r!),
                      ),
                  ],
                ),
              ),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(
                  key: ValueKey('scenario-edit-$id'),
                  onPressed: () => openScenarioEditor(context, kind, initial: condition),
                  child: Text(tr('바꾸기'), semanticsLabel: tr('{title} 조건 바꾸기', {'title': title})),
                ),
                TextButton(
                  key: ValueKey('scenario-remove-$id'),
                  onPressed: onRemove,
                  child: Text(tr('지우기'), semanticsLabel: tr('{title} 조건 지우기', {'title': title})),
                ),
                const SizedBox(width: 4),
              ],
            ),
          ],
        ),
      ),
    );
  }

  /// 못 넣은 까닭을 바로 고칠 수 있는 버튼.
  Widget? _fix(BuildContext context, WidgetRef ref, ConditionResult r) {
    final c = r.condition;
    final jobId = switch (c) {
      ShiftCondition(:final jobId) || PauseCondition(:final jobId) => jobId,
      _ => null,
    };
    final job = jobs.where((j) => j.id == jobId).firstOrNull;
    return switch (r.missing!) {
      ScenarioMissing.fxRate => Wrap(
        spacing: Space.s,
        children: [
          TextButton(onPressed: () => refreshFxRate(context, ref), child: Text(tr('다시 불러오기'))),
          TextButton(onPressed: () => enterFxRate(context, ref), child: Text(tr('환율 직접 입력'))),
        ],
      ),
      ScenarioMissing.wage || ScenarioMissing.payDay when job != null => TextButton(
        onPressed: () => openJobForm(context, job: job),
        child: Text(tr('근무처 고치기')),
      ),
      ScenarioMissing.salaryPlan => TextButton(
        onPressed: () => openPlanForm(context, kind: PlanKind.salary, job: job),
        child: Text(tr('급여 예정 추가')),
      ),
      ScenarioMissing.noShifts when c is PauseCondition => TextButton(
        onPressed: () => openPage<void>(context, (_) => ShiftFormPage(initialDate: c.start)),
        child: Text(tr('근무 추가')),
      ),
      ScenarioMissing.costPlan => TextButton(
        onPressed: () => openPlanForm(context, kind: PlanKind.expense),
        child: Text(tr('예정 지출 추가')),
      ),
      _ => null,
    };
  }
}

/// 결과 카드: 첫 줄에 가장 크게 달라지는 것, 그 아래 원래 계획과 바꾼 계획.
class _ResultCard extends StatelessWidget {
  const _ResultCard({required this.outcome, required this.words});

  final ScenarioOutcome outcome;
  final ScenarioWords words;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final b = outcome.before;
    final a = outcome.after;
    final hidden = words.hidden;
    String money(int v, [Currency c = Currency.jpy]) => hidden ? maskedMoney(c) : formatMoney(v, c);
    String day(LocalDate d) => words.day(d);
    final bf = b.focus;
    final af = a.focus;
    final krw = b.krw != null && a.krw != null;
    final rows = <_Row>[
      if (bf != null)
        _Row(
          label: tr('{label} 낸 뒤 잔액 · {date}', {'label': bf.label, 'date': day(bf.date)}),
          before: money(bf.balanceAfter),
          after: af == null ? tr('없어요') : money(af.balanceAfter),
          afterNote: af != null && af.date != bf.date ? day(af.date) : null,
        )
      else
        _Row(label: tr('가장 적을 때 잔액'), before: money(b.lowest), after: money(a.lowest)),
      _Row(
        label: tr('처음 부족한 날'),
        before: b.firstShort == null ? tr('없어요') : day(b.firstShort!),
        after: a.firstShort == null ? tr('없어요') : day(a.firstShort!),
      ),
      if (krw)
        _Row(
          label: tr('원화로 준비할 돈'),
          before: b.krw == 0 ? tr('필요 없어요') : money(b.krw!, Currency.krw),
          after: a.krw == 0 ? tr('필요 없어요') : money(a.krw!, Currency.krw),
        )
      else
        _Row(
          label: tr('모자라는 엔화'),
          before: b.topUp == 0 ? tr('없어요') : money(b.topUp),
          after: a.topUp == 0 ? tr('없어요') : money(a.topUp),
        ),
    ];
    return Semantics(
      container: true,
      child: Container(
        key: const ValueKey('scenario-result'),
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(color: context.colors.brandSoft, borderRadius: BorderRadius.circular(Radii.card)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // 계산만 해 본 결과라는 표시. 가계부·근무·예정은 그대로다.
            const Align(alignment: AlignmentDirectional.centerStart, child: _PreviewChip()),
            const SizedBox(height: Space.s),
            Semantics(
              liveRegion: true,
              child: Text(
                words.headline(outcome),
                key: const ValueKey('scenario-headline'),
                style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800, height: 1.45),
              ),
            ),
            if (outcome.comparable) ...[
              const SizedBox(height: Space.m),
              LayoutBuilder(
                builder: (context, box) => box.maxWidth >= 360 ? _table(context, rows) : _stacked(context, rows),
              ),
              const SizedBox(height: Space.s),
              Text(
                krw ? tr('모자라는 엔화를 그날 환율로 원화에서 바꾼다고 보고 계산했어요. 환전 수수료는 빼고 계산했어요.') : tr('환율이 없어서 원화로는 계산하지 않았어요.'),
                style: theme.textTheme.bodySmall,
              ),
            ],
          ],
        ),
      ),
    );
  }

  /// 넓은 화면: 항목 | 원래 계획 | 바꾼 계획.
  Widget _table(BuildContext context, List<_Row> rows) {
    final theme = Theme.of(context);
    final head = theme.textTheme.bodySmall?.copyWith(fontWeight: FontWeight.w700);
    final cell = theme.textTheme.bodyMedium?.merge(numberStyle);
    return Table(
      key: const ValueKey('scenario-compare'),
      columnWidths: const {0: FlexColumnWidth(1.3), 1: FlexColumnWidth(), 2: FlexColumnWidth()},
      defaultVerticalAlignment: TableCellVerticalAlignment.middle,
      border: TableBorder(horizontalInside: BorderSide(color: theme.colorScheme.outlineVariant)),
      children: [
        TableRow(
          children: [
            const SizedBox.shrink(),
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Text(tr('원래 계획'), style: head, textAlign: TextAlign.end),
            ),
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Text(tr('바꾼 계획'), style: head, textAlign: TextAlign.end),
            ),
          ],
        ),
        for (final r in rows)
          TableRow(
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 10),
                child: Text(r.label, style: theme.textTheme.bodyMedium),
              ),
              Text(r.before, style: cell, textAlign: TextAlign.end),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    r.after,
                    style: cell?.copyWith(fontWeight: FontWeight.w800),
                    textAlign: TextAlign.end,
                  ),
                  if (r.afterNote != null) Text(r.afterNote!, style: theme.textTheme.bodySmall),
                ],
              ),
            ],
          ),
      ],
    );
  }

  /// 좁은 화면: 금액·날짜를 먼저(원래 → 바꾼), 항목 이름은 그 아래 작게.
  Widget _stacked(BuildContext context, List<_Row> rows) {
    final theme = Theme.of(context);
    final cell = theme.textTheme.bodyLarge?.merge(numberStyle);
    return Column(
      key: const ValueKey('scenario-compare'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // 줄마다 화면 읽기 이름에 '원래 계획·바꾼 계획'을 넣었으니, 머리줄은 눈으로만 본다.
        ExcludeSemantics(
          child: Text(tr('원래 계획 → 바꾼 계획'), style: theme.textTheme.bodySmall?.copyWith(fontWeight: FontWeight.w700)),
        ),
        for (final r in rows)
          Semantics(
            container: true,
            label: tr('{label}: 원래 계획 {before}, 바꾼 계획 {after}', {
              'label': r.label,
              'before': r.before,
              'after': r.afterNote == null ? r.after : '${r.after} (${r.afterNote})',
            }),
            child: ExcludeSemantics(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 6,
                      children: [
                        Text(r.before, style: cell),
                        const Icon(Icons.arrow_forward, size: 16),
                        Text(r.after, style: cell?.copyWith(fontWeight: FontWeight.w800)),
                        if (r.afterNote != null) Text('(${r.afterNote})', style: theme.textTheme.bodySmall),
                      ],
                    ),
                    Text(r.label, style: theme.textTheme.bodySmall),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _Row {
  const _Row({required this.label, required this.before, required this.after, this.afterNote});

  final String label;
  final String before;
  final String after;
  final String? afterNote;
}

class _PreviewChip extends StatelessWidget {
  const _PreviewChip();

  @override
  Widget build(BuildContext context) => Semantics(
    label: tr('미리보기: 가계부·근무·예정은 바뀌지 않아요'),
    child: ExcludeSemantics(
      child: StatusChip(tr('미리보기'), key: const ValueKey('scenario-preview'), icon: Icons.visibility_outlined),
    ),
  );
}

/// 조건이 모두 빠지면 결과·조건 카드가 사라지면서 아래 구역(생활비 예상)이 화면으로 올라와,
/// 처음 고르는 목록이 화면 위로 밀려난다. 바꾸기 전에 [section] 맨 위의 스크롤 위치를 재 두고,
/// 바뀐 뒤 화면이 그보다 아래에 있으면 거기로 돌아간다. 구역 위쪽 내용은 그대로라 그 위치는 바뀌지 않고,
/// 긴 목록이 화면 밖 항목을 다시 만들어도 스크롤 위치는 남는다.
Future<void> _keepTopInView(BuildContext section, Future<void> Function() change) {
  final scrollable = Scrollable.maybeOf(section);
  final box = section.findRenderObject();
  final viewport = scrollable?.context.findRenderObject();
  double? top;
  if (scrollable != null && box is RenderBox && box.attached && viewport is RenderBox && viewport.attached) {
    top = scrollable.position.pixels + box.localToGlobal(Offset.zero).dy - viewport.localToGlobal(Offset.zero).dy;
  }
  // 상태는 change() 첫머리에서 바로 바뀌므로, 다음 화면을 그린 직후에 위치를 맞춘다.
  final done = change();
  final position = scrollable?.position;
  if (top != null && position != null) {
    final target = top;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (position.hasPixels && position.pixels > target) {
        position.jumpTo(target.clamp(position.minScrollExtent, position.maxScrollExtent).toDouble());
      }
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }
  return done;
}
