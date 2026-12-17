import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/csv_export.dart';
import '../../data/ledger_repository.dart';
import '../../domain/ledger.dart';
import '../../domain/local_date.dart';
import '../../domain/money.dart';
import '../../domain/rational.dart';
import '../../domain/report.dart';
import '../../i18n/i18n.dart';
import '../../state/providers.dart';
import '../format.dart';
import '../layout.dart';
import '../theme.dart';
import '../widgets/charts.dart';
import '../widgets/common.dart';
import '../widgets/detail_pane.dart';
import 'budget_page.dart';

void openReportPage(BuildContext context, {ReportRange range = ReportRange.thisMonth}) =>
    openPage<void>(context, (_) => ReportPage(initial: range));

/// 한 분류의 기간 거래(엔화, 최근 순).
final categoryEntriesProvider = FutureProvider.family<List<EntryView>, (Category, LocalDate, LocalDate)>((
  ref,
  key,
) async {
  ref.watch(dataVersionProvider);
  final (category, from, to) = key;
  final systemKey = category.systemKey(Currency.jpy);
  final entries = await ref.watch(ledgerRepoProvider).entriesBetween(from, to);
  return [
    for (final e in entries)
      if (e.postings.any((p) => p.systemKey == systemKey)) e,
  ];
});

/// 보고서: 기간 → 수입·지출·저축률 → 예산과 실제 → 분류별 지출(누르면 거래) → CSV 내보내기.
class ReportPage extends ConsumerStatefulWidget {
  const ReportPage({super.key, this.initial = ReportRange.thisMonth});

  final ReportRange initial;

  @override
  ConsumerState<ReportPage> createState() => _ReportPageState();
}

class _ReportPageState extends ConsumerState<ReportPage> {
  late ReportRange _range = widget.initial;
  bool _exporting = false;

  Future<void> _export(LocalDate from, LocalDate toExclusive, Rect? origin) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(tr('CSV 파일로 내보낼까요?')),
        content: Text(tr('파일에는 이 기간 거래의 날짜, 분류, 지갑 이름, 금액, 메모가 그대로 들어가요. 암호가 걸리지 않으니 어디로 보낼지 확인해 주세요.')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: Text(tr('닫기'))),
          FilledButton(
            key: const ValueKey('csv-confirm'),
            onPressed: () => Navigator.pop(context, true),
            child: Text(tr('내보내기')),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _exporting = true);
    try {
      final entries = await ref.read(ledgerRepoProvider).entriesBetween(from, toExclusive);
      if (!mounted) return;
      if (entries.isEmpty) {
        showMessage(context, tr('이 기간에는 내보낼 거래가 없어요'));
        return;
      }
      final last = toExclusive.addDays(-1);
      final shared = await ref
          .read(fileGatewayProvider)
          .export(
            fileName: 'yenmate-${from.toIso()}_${last.toIso()}.csv',
            bytes: entriesCsv(entries),
            mimeType: 'text/csv',
            origin: origin,
          );
      if (!mounted) return;
      showMessage(context, shared ? tr('거래 {n}건을 CSV로 내보냈어요', {'n': entries.length}) : tr('내보내기를 그만뒀어요'));
    } catch (e) {
      if (mounted) showMessage(context, tr('파일을 만들지 못했어요. 잠시 뒤 다시 해 주세요.'));
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final today = ref.watch(todayProvider);
    final (from, toExclusive) = _range.bounds(today);
    final report = ref.watch(reportProvider(_range));
    return Scaffold(
      appBar: AppBar(
        title: Text(tr('보고서')),
        actions: [
          Builder(
            builder: (button) => IconButton(
              key: const ValueKey('report-export'),
              tooltip: tr('CSV로 내보내기'),
              onPressed: _exporting ? null : () => _export(from, toExclusive, globalRectOf(button)),
              icon: const Icon(Icons.ios_share),
            ),
          ),
        ],
      ),
      body: LayoutBuilder(
        builder: (context, frame) => ListView(
          padding: framePadding(frame.maxWidth, Frame.body, bottom: Space.xl),
          children: [
            Wrap(
              spacing: Space.s,
              runSpacing: Space.s,
              children: [
                for (final r in ReportRange.values)
                  ChoiceChip(
                    key: ValueKey('range-${r.name}'),
                    label: Text(r.label),
                    selected: r == _range,
                    onSelected: (_) => setState(() => _range = r),
                  ),
              ],
            ),
            const SizedBox(height: Space.s),
            Text(fmtRange(from, toExclusive.addDays(-1)), style: Theme.of(context).textTheme.bodySmall),
            AsyncBody<PeriodReport>(
              value: report,
              builder: (r) => _ReportBody(report: r, today: today),
            ),
            const SizedBox(height: Space.l),
            Builder(
              builder: (button) => AppButton(
                label: tr('이 기간 거래를 CSV로 내보내기'),
                icon: Icons.table_view_outlined,
                kind: AppButtonKind.neutral,
                expand: true,
                busy: _exporting,
                onPressed: () => _export(from, toExclusive, globalRectOf(button)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ReportBody extends ConsumerWidget {
  const _ReportBody({required this.report, required this.today});

  final PeriodReport report;
  final LocalDate today;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final hidden = ref.watch(hideAmountsProvider);
    final textTheme = Theme.of(context).textTheme;
    final colors = context.colors;
    String money(int v) => hidden ? tr('숨김') : formatMoney(v, Currency.jpy);
    final rate = report.savingsRate;
    final ranked = report.rankedExpenses;
    final budgeted = [
      for (final c in Category.values)
        if (report.budgets.containsKey(c)) c,
    ];
    final divider = Divider(height: 1, thickness: 1, color: colors.line);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: Space.m),
        AppCard(
          padding: const EdgeInsets.all(Space.m),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: _Figure(label: tr('수입'), value: money(report.incomeTotal)),
                  ),
                  const SizedBox(width: Space.sm),
                  Expanded(
                    child: _Figure(label: tr('지출'), value: money(report.expenseTotal)),
                  ),
                ],
              ),
              Padding(
                padding: const EdgeInsets.symmetric(vertical: Space.sm),
                child: divider,
              ),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: _Figure(
                      key: const ValueKey('report-savings'),
                      label: tr('남은 돈'),
                      value: hidden ? tr('숨김') : formatMoney(report.savings, Currency.jpy, signed: true),
                    ),
                  ),
                  const SizedBox(width: Space.sm),
                  Expanded(
                    child: _Figure(
                      key: const ValueKey('report-rate'),
                      label: tr('저축률'),
                      value: rate == null ? tr('알 수 없어요') : (hidden ? tr('숨김') : formatPercent(rate)),
                    ),
                  ),
                ],
              ),
              // 반 칸에 두면 글이 좁아져 낱글자로 끊기므로 카드 너비로 둔다.
              if (rate == null) ...[
                const SizedBox(height: Space.s),
                Text(tr('이 기간 수입이 없어서 저축률은 계산하지 않아요'), style: textTheme.bodySmall),
              ],
            ],
          ),
        ),
        if (report.otherCurrencyExpense.isNotEmpty) ...[
          const SizedBox(height: Space.m),
          Text(
            tr('엔화가 아닌 지출은 합계에 넣지 않았어요: {list}', {
              'list': [
                for (final e in report.otherCurrencyExpense.entries) hidden ? e.key.code : formatMoney(e.value, e.key),
              ].join(', '),
            }),
            style: textTheme.bodySmall,
          ),
        ],
        SectionTitle(
          tr('예산과 실제 지출'),
          trailing: TextButton(onPressed: () => openBudgetPage(context), child: Text(tr('예산 정하기'))),
        ),
        if (budgeted.isEmpty)
          EmptyState(
            dense: true,
            icon: Icons.savings_outlined,
            title: tr('정해 둔 예산이 없어요'),
            body: tr('분류마다 한 달 예산을 정하면 여기서 비교해요.'),
          )
        else ...[
          if (report.months > 1)
            Padding(
              padding: const EdgeInsets.only(bottom: Space.s),
              child: Text(tr('월 예산 × {n}개월로 비교해요.', {'n': report.months}), style: textTheme.bodySmall),
            ),
          AppCard(
            padding: const EdgeInsets.symmetric(horizontal: Space.m, vertical: Space.xs),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final (i, c) in budgeted.indexed) ...[
                  if (i > 0) divider,
                  BudgetRow(category: c, spent: report.expenses[c] ?? 0, limit: report.budgetFor(c)!, hidden: hidden),
                ],
              ],
            ),
          ),
        ],
        SectionTitle(tr('분류별 지출')),
        if (ranked.isEmpty)
          EmptyState(dense: true, icon: Icons.donut_large_outlined, title: tr('이 기간에 엔화 지출이 없어요.'))
        else
          AppCard(
            padding: const EdgeInsets.symmetric(horizontal: Space.m, vertical: Space.xs),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final (i, e) in ranked.indexed) ...[
                  if (i > 0) divider,
                  RankedBar(
                    key: ValueKey('report-cat-${e.key.code}'),
                    name: e.key.label,
                    valueText: money(e.value),
                    value: e.value,
                    maxValue: ranked.first.value,
                    budget: report.budgetFor(e.key),
                    caption: [
                      tr('지출의 {share}', {'share': formatPercent(Rational.of(e.value, report.expenseTotal))}),
                      if (report.budgetFor(e.key) case final b?) tr('예산 {amount}', {'amount': money(b)}),
                    ].join(' · '),
                    badge: (report.budgetFor(e.key) ?? e.value + 1) < e.value
                        ? StatusChip(tr('넘음'), tone: Tone.warn, icon: Icons.warning_amber_rounded)
                        : null,
                    onTap: () => openPage<void>(
                      context,
                      (_) => CategoryEntriesPage(category: e.key, from: report.from, toExclusive: report.toExclusive),
                    ),
                  ),
                ],
              ],
            ),
          ),
        if (ranked.any((e) => report.budgets.containsKey(e.key))) ...[
          const SizedBox(height: Space.s),
          Text(tr('막대 위 세로선이 예산이에요.'), style: textTheme.bodySmall),
        ],
      ],
    );
  }
}

class _Figure extends StatelessWidget {
  const _Figure({super.key, required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Semantics(
      container: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: textTheme.bodySmall?.copyWith(fontWeight: FontWeight.w700)),
          const SizedBox(height: 2),
          Text(value, style: textTheme.titleLarge?.merge(numberStyle)),
        ],
      ),
    );
  }
}

/// 보고서에서 분류를 누르면 나오는 그 기간 거래 목록.
class CategoryEntriesPage extends ConsumerWidget {
  const CategoryEntriesPage({super.key, required this.category, required this.from, required this.toExclusive});

  final Category category;
  final LocalDate from;
  final LocalDate toExclusive;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final entries = ref.watch(categoryEntriesProvider((category, from, toExclusive)));
    final today = ref.watch(todayProvider);
    final systemKey = category.systemKey(Currency.jpy);
    return Scaffold(
      appBar: AppBar(title: Text(category.label)),
      body: AsyncBody<List<EntryView>>(
        value: entries,
        builder: (list) => LayoutBuilder(
          builder: (context, frame) => ListView(
            padding: framePadding(frame.maxWidth, Frame.body, bottom: Space.xl),
            children: [
              Text(
                tr('{range} · {n}건', {'range': fmtRange(from, toExclusive.addDays(-1)), 'n': list.length}),
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: Space.s),
              if (list.isEmpty)
                EmptyState(dense: true, icon: Icons.receipt_long_outlined, title: tr('이 기간에 이 분류 거래가 없어요.'))
              else
                RowCard(
                  children: [
                    for (final (i, e) in list.indexed)
                      Opacity(
                        opacity: e.isReversed || e.kind == EntryKind.reversal ? 0.55 : 1,
                        child: RowItem(
                          key: ValueKey('cat-entry-${e.id}'),
                          divider: i < list.length - 1,
                          title: e.memo.isEmpty ? e.subtitle : e.memo,
                          subtitle: [fmtDate(e.eventDate, today: today), if (e.memo.isNotEmpty) e.subtitle].join(' · '),
                          badges: [
                            if (e.isReversed) StatusChip(tr('취소됨'), tone: Tone.off),
                            if (e.kind == EntryKind.reversal) StatusChip(tr('취소 기록'), tone: Tone.off),
                          ],
                          trailing: Money(
                            e.postings.where((p) => p.systemKey == systemKey).fold(0, (s, p) => s + p.signedMinor) *
                                (category.isIncome ? -1 : 1),
                            Currency.jpy,
                          ),
                        ),
                      ),
                  ],
                ),
            ],
          ),
        ),
      ),
    );
  }
}
