import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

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
import '../widgets/category_icons.dart';
import '../widgets/common.dart';
import '../widgets/detail_pane.dart';
import '../widgets/fields.dart';
import 'budget_page.dart';
import 'entry_form_page.dart';
import 'report_page.dart';

enum _Kind { all, expense, income, moves }

enum _View { list, calendar }

/// 가계부: 달 고르기 → 이 달 요약 → 예산 → 분류별 → 거래(목록·달력, 찾기·거르기) → 거래 추가.
class LedgerPage extends ConsumerStatefulWidget {
  const LedgerPage({super.key});

  @override
  ConsumerState<LedgerPage> createState() => _LedgerPageState();
}

class _LedgerPageState extends ConsumerState<LedgerPage> {
  _Kind _kind = _Kind.all;
  _View _view = _View.list;

  /// 달력에서 고른 날(null이면 달 전체).
  LocalDate? _day;
  bool _searching = false;
  final _search = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _setMonth(LocalDate month) {
    ref.read(ledgerMonthProvider.notifier).set(month);
    setState(() => _day = null);
  }

  void _toggleSearch() => setState(() {
    _searching = !_searching;
    if (!_searching) {
      _search.clear();
      _query = '';
    }
  });

  bool _matches(EntryView e) {
    final kindOk = switch (_kind) {
      _Kind.all => true,
      _Kind.expense => e.kind == EntryKind.expense,
      _Kind.income => e.kind == EntryKind.income,
      _Kind.moves => e.kind != EntryKind.expense && e.kind != EntryKind.income,
    };
    if (!kindOk) return false;
    if (_view == _View.calendar && _day != null && e.eventDate != _day) return false;
    final q = _query.trim().toLowerCase();
    if (q.isEmpty) return true;
    return [e.title, e.subtitle, e.memo].any((t) => t.toLowerCase().contains(q));
  }

  @override
  Widget build(BuildContext context) {
    final today = ref.watch(todayProvider);
    final month = ref.watch(ledgerMonthProvider) ?? today.firstOfMonth;
    final data = ref.watch(monthLedgerProvider(month));
    return SafeArea(
      child: LayoutBuilder(
        builder: (context, frame) => ListView(
          key: const PageStorageKey('ledger'),
          padding: framePadding(frame.maxWidth, Frame.body, bottom: 96),
          children: [
            PageHeader(
              title: tr('가계부'),
              actions: [
                IconButton(
                  key: const ValueKey('ledger-search'),
                  tooltip: _searching ? tr('찾기 닫기') : tr('거래 찾기'),
                  onPressed: _toggleSearch,
                  icon: Icon(_searching ? Icons.search_off : Icons.search),
                ),
              ],
            ),
            _MonthSwitcher(
              month: month,
              onPrevious: () => _setMonth(month.addMonthsClamped(-1)),
              onNext: month.isBefore(today.firstOfMonth) ? () => _setMonth(month.addMonthsClamped(1)) : null,
            ),
            const SizedBox(height: Space.s),
            AsyncBody<MonthLedger>(value: data, builder: (m) => _body(context, m, today)),
          ],
        ),
      ),
    );
  }

  Widget _body(BuildContext context, MonthLedger m, LocalDate today) {
    final hidden = ref.watch(hideAmountsProvider);
    final shown = m.entries.where(_matches).toList();
    final byDate = <LocalDate, List<EntryView>>{};
    for (final e in shown) {
      byDate.putIfAbsent(e.eventDate, () => []).add(e);
    }
    final filtered = _kind != _Kind.all || _query.trim().isNotEmpty || (_view == _View.calendar && _day != null);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Summary(month: m, today: today),
        _MonthBudget(month: m.month),
        _CategoryTotals(month: m),
        AppSectionHeader(
          tr('거래'),
          // 거래가 하나도 없으면 보기 전환·필터 없이 '첫 거래 기록하기' 하나만 둔다.
          trailing: m.entries.isEmpty
              ? null
              : SegmentedButton<_View>(
                  showSelectedIcon: false,
                  segments: [
                    ButtonSegment(
                      value: _View.list,
                      icon: const Icon(Icons.view_list_outlined),
                      tooltip: tr('목록으로 보기'),
                    ),
                    ButtonSegment(
                      value: _View.calendar,
                      icon: const Icon(Icons.calendar_month_outlined),
                      tooltip: tr('달력으로 보기'),
                    ),
                  ],
                  selected: {_view},
                  onSelectionChanged: (v) => setState(() {
                    _view = v.single;
                    _day = null;
                  }),
                ),
        ),
        if (_searching) ...[
          const SizedBox(height: Space.xs),
          SearchField(
            fieldKey: const ValueKey('ledger-search-field'),
            controller: _search,
            hint: tr('분류·지갑·메모로 찾기'),
            onChanged: (v) => setState(() => _query = v),
          ),
        ],
        if (m.entries.isNotEmpty) ...[
          const SizedBox(height: Space.s),
          Wrap(
            spacing: Space.s,
            runSpacing: Space.xs,
            children: [
              for (final (kind, label) in [
                (_Kind.all, tr('전체')),
                (_Kind.expense, tr('지출')),
                (_Kind.income, tr('수입')),
                (_Kind.moves, tr('이체·환전')),
              ])
                ChoiceChip(
                  key: ValueKey('ledger-filter-${kind.name}'),
                  label: Text(label),
                  selected: _kind == kind,
                  onSelected: (_) => setState(() => _kind = kind),
                ),
            ],
          ),
        ],
        if (_view == _View.calendar && m.entries.isNotEmpty) ...[
          const SizedBox(height: Space.sm),
          _MonthCalendar(
            month: m,
            today: today,
            selected: _day,
            hidden: hidden,
            onSelect: (d) => setState(() => _day = _day == d ? null : d),
          ),
        ],
        if (m.entries.isEmpty)
          EmptyState(
            key: const ValueKey('ledger-empty'),
            dense: true,
            icon: Icons.receipt_long_outlined,
            title: tr('이 달에 기록한 거래가 없어요.'),
            action: AppButton(
              key: const ValueKey('ledger-first-entry'),
              label: tr('첫 거래 기록하기'),
              icon: Icons.add,
              onPressed: () => openPage<void>(context, (_) => const EntryFormPage()),
            ),
          )
        else if (shown.isEmpty)
          EmptyState(
            dense: true,
            icon: Icons.search_off,
            title: tr('조건에 맞는 거래가 없어요'),
            action: filtered
                ? TextButton(
                    onPressed: () => setState(() {
                      _kind = _Kind.all;
                      _day = null;
                      _search.clear();
                      _query = '';
                    }),
                    key: const ValueKey('ledger-filter-reset'),
                    child: Text(tr('필터 초기화')),
                  )
                : null,
          ),
        for (final date in byDate.keys) ...[
          LedgerDayHeader(
            label: fmtDate(date, today: today),
            trailing: _dayTotal(byDate[date]!, hidden),
          ),
          AppCard(
            padding: const EdgeInsets.symmetric(horizontal: Space.m),
            child: Column(
              children: [
                for (var i = 0; i < byDate[date]!.length; i++)
                  LedgerEntryRow(entry: byDate[date]![i], today: today, divider: i < byDate[date]!.length - 1),
              ],
            ),
          ),
        ],
      ],
    );
  }

  /// 그날 엔화 지출 합계(취소분 제외). 없으면 표시하지 않는다.
  Widget? _dayTotal(List<EntryView> entries, bool hidden) {
    if (hidden) return null;
    var spent = 0;
    for (final e in entries) {
      if (e.kind != EntryKind.expense || e.isReversed) continue;
      final (amount, currency) = e.headline;
      if (currency == Currency.jpy) spent += amount;
    }
    if (spent == 0) return null;
    return Text(
      formatMoney(-spent, Currency.jpy),
      semanticsLabel: tr('이날 지출 {amount}', {'amount': formatMoney(spent, Currency.jpy)}),
    );
  }
}

/// 가운데 달 이름, 양옆 이전·다음.
class _MonthSwitcher extends StatelessWidget {
  const _MonthSwitcher({required this.month, required this.onPrevious, required this.onNext});

  final LocalDate month;
  final VoidCallback onPrevious;
  final VoidCallback? onNext;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        IconButton(tooltip: tr('이전 달'), onPressed: onPrevious, icon: const Icon(Icons.chevron_left)),
        // 글자를 아주 크게 키워도 넘치지 않게 남는 폭 안에서 줄을 바꾼다.
        Flexible(
          child: ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 140),
            child: Semantics(
              liveRegion: true,
              child: Text(
                fmtMonth(month),
                key: const ValueKey('ledger-month'),
                textAlign: TextAlign.center,
                style: context.textStyles.titleMedium?.merge(numberStyle),
              ),
            ),
          ),
        ),
        IconButton(tooltip: tr('다음 달'), onPressed: onNext, icon: const Icon(Icons.chevron_right)),
      ],
    );
  }
}

/// 이 달 요약: 지출(크게) → 수입 · 수입 − 지출 → 예산·보고서.
class _Summary extends ConsumerWidget {
  const _Summary({required this.month, required this.today});

  final MonthLedger month;
  final LocalDate today;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final text = context.textStyles;
    final expense = month.expenseTotal(Currency.jpy);
    final income = month.incomeTotal(Currency.jpy);
    final thisMonth = month.month == today.firstOfMonth;
    final otherCurrencies = {
      for (final t in [...month.expenseByCategory, ...month.incomeByCategory])
        if (t.currency != Currency.jpy) t.currency,
    };
    final usesCard = month.entries.any((e) => e.isCardSpend || e.isCardPayment);
    Widget figure(String label, Widget value) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: text.bodySmall),
        const SizedBox(height: 2),
        DefaultTextStyle.merge(
          style: rowAmountStyle.copyWith(color: c.ink),
          child: value,
        ),
      ],
    );
    return HeroCard(
      key: const ValueKey('ledger-expense'),
      label: thisMonth ? tr('이번 달 지출') : tr('{month} 지출', {'month': fmtMonthName(month.month)}),
      minor: expense,
      currency: Currency.jpy,
      caption: usesCard ? tr('카드로 쓴 돈은 쓴 날 지출로 한 번만 세고, 카드값을 낸 건 이체로 따로 보여 줘요.') : null,
      footer: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // 거래가 없는 달은 수입·수입 − 지출이 모두 0이라 빼고, 아래 '첫 거래 기록하기'를 작은 화면에서도 첫 화면에 둔다.
          if (month.entries.isNotEmpty) ...[
            Row(
              children: [
                Expanded(
                  child: figure(
                    tr('수입'),
                    MoneyText(income, Currency.jpy, signed: true, style: TextStyle(color: c.income)),
                  ),
                ),
                Expanded(child: figure(tr('수입 − 지출'), MoneyText(income - expense, Currency.jpy, signed: true))),
              ],
            ),
            if (otherCurrencies.isNotEmpty) ...[
              const SizedBox(height: Space.s),
              Text(tr('원화처럼 엔화가 아닌 거래는 분류별 합계에서 통화마다 따로 보여 줘요.'), style: text.bodySmall),
            ],
            const SizedBox(height: Space.sm),
          ],
          const Divider(),
          Row(
            children: [
              Expanded(
                child: TextButton.icon(
                  key: const ValueKey('open-budget'),
                  onPressed: () => openBudgetPage(context),
                  icon: const Icon(Icons.savings_outlined, size: 20),
                  label: Text(tr('예산')),
                ),
              ),
              Container(width: 1, height: 24, color: c.line),
              Expanded(
                child: TextButton.icon(
                  key: const ValueKey('open-report'),
                  onPressed: () => openReportPage(context),
                  icon: const Icon(Icons.bar_chart, size: 20),
                  label: Text(tr('보고서')),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// 이 달 예산 진행(예산을 정한 분류만). 넘은 분류는 아이콘과 글자로 알린다.
class _MonthBudget extends ConsumerWidget {
  const _MonthBudget({required this.month});

  final LocalDate month;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final report = ref.watch(periodReportProvider((month, month.addMonthsClamped(1)))).value;
    if (report == null || report.budgets.isEmpty) return const SizedBox.shrink();
    final hidden = ref.watch(hideAmountsProvider);
    final rows =
        [
          for (final c in Category.values)
            if (report.budgets.containsKey(c)) c,
        ]..sort((a, b) {
          // 많이 쓴 비율 순서(넘은 분류가 위로).
          final ra = (report.expenses[a] ?? 0) * report.budgets[b]!;
          final rb = (report.expenses[b] ?? 0) * report.budgets[a]!;
          return rb.compareTo(ra);
        });
    return Column(
      key: const ValueKey('ledger-budget'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppSectionHeader(
          tr('{month} 예산', {'month': fmtMonthName(month)}),
          trailing: TextButton(onPressed: () => openBudgetPage(context), child: Text(tr('고치기'))),
        ),
        AppCard(
          padding: const EdgeInsets.fromLTRB(Space.m, Space.sm, Space.m, Space.s),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (report.overBudget.isNotEmpty) ...[
                const SizedBox(height: Space.xs),
                StatusNote(
                  plain: true,
                  tone: Tone.danger,
                  icon: Icons.warning_amber_rounded,
                  title: tr('예산을 넘은 분류가 {n}개 있어요', {'n': report.overBudget.length}),
                  body: report.overBudget.map((c) => c.label).join(', '),
                ),
                const SizedBox(height: Space.sm),
                const Divider(),
              ],
              for (final c in rows)
                BudgetRow(category: c, spent: report.expenses[c] ?? 0, limit: report.budgetFor(c)!, hidden: hidden),
            ],
          ),
        ),
      ],
    );
  }
}

/// 분류별 합계. 지출은 이 달 지출에서 차지하는 몫을 가는 막대로 보인다(같은 통화끼리).
class _CategoryTotals extends StatelessWidget {
  const _CategoryTotals({required this.month});

  final MonthLedger month;

  @override
  Widget build(BuildContext context) {
    if (month.expenseByCategory.isEmpty && month.incomeByCategory.isEmpty) return const SizedBox.shrink();
    final totals = <Currency, int>{};
    for (final t in month.expenseByCategory) {
      totals[t.currency] = (totals[t.currency] ?? 0) + t.amount;
    }
    final sorted = [...month.expenseByCategory]..sort((a, b) => b.amount.compareTo(a.amount));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (sorted.isNotEmpty) ...[
          AppSectionHeader(tr('분류별 지출')),
          AppCard(
            padding: const EdgeInsets.symmetric(horizontal: Space.m),
            child: Column(
              children: [
                for (var i = 0; i < sorted.length; i++)
                  _CategoryRow(
                    key: ValueKey('cat-${sorted[i].name}-${sorted[i].currency.code}'),
                    total: sorted[i],
                    share: totals[sorted[i].currency]! <= 0 ? 0 : sorted[i].amount / totals[sorted[i].currency]!,
                    showShare: true,
                    divider: i < sorted.length - 1,
                  ),
              ],
            ),
          ),
        ],
        if (month.incomeByCategory.isNotEmpty) ...[
          AppSectionHeader(tr('분류별 수입')),
          AppCard(
            padding: const EdgeInsets.symmetric(horizontal: Space.m),
            child: Column(
              children: [
                for (var i = 0; i < month.incomeByCategory.length; i++)
                  _CategoryRow(
                    total: month.incomeByCategory[i],
                    share: 0,
                    showShare: false,
                    divider: i < month.incomeByCategory.length - 1,
                  ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

class _CategoryRow extends ConsumerWidget {
  const _CategoryRow({
    super.key,
    required this.total,
    required this.share,
    required this.showShare,
    this.divider = true,
  });

  final CategoryTotal total;
  final double share;
  final bool showShare;
  final bool divider;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final text = context.textStyles;
    final hidden = ref.watch(hideAmountsProvider);
    final category = Category.values.where((x) => x.label == total.name).firstOrNull;
    final percent = formatPercent(Rational.of((share * 1000).round(), 1000));
    final name = total.currency == Currency.jpy ? total.name : '${total.name} · ${total.currency.code}';
    // 행 하나를 한 번에 읽는다: "식비, 1,000엔, 이 달 지출의 40%".
    final spoken = [
      name,
      hidden ? tr('금액 숨김') : formatMoney(total.amount, total.currency),
      if (showShare) tr('이 달 지출의 {percent}', {'percent': percent}),
    ].join(', ');
    return Semantics(
      container: true,
      label: spoken,
      child: ExcludeSemantics(
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: Space.sm),
          decoration: divider
              ? BoxDecoration(
                  border: Border(bottom: BorderSide(color: c.line)),
                )
              : null,
          child: Row(
            children: [
              IconBadge(category == null ? Icons.label_outline : categoryIcon(category), size: 36),
              const SizedBox(width: Space.sm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(name, style: text.bodyLarge?.copyWith(fontWeight: FontWeight.w500, height: 1.35)),
                        ),
                        MoneyText(total.amount, total.currency, style: rowAmountStyle.copyWith(color: c.ink)),
                      ],
                    ),
                    if (showShare) ...[
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          Expanded(child: AppProgressBar(value: share, height: 4)),
                          const SizedBox(width: Space.s),
                          ConstrainedBox(
                            constraints: const BoxConstraints(minWidth: 52),
                            child: Text(
                              percent,
                              textAlign: TextAlign.end,
                              softWrap: false,
                              style: text.bodySmall?.merge(numberStyle),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 달력: 날마다 엔화 지출(위)·수입(아래, +)을 짧게 적는다. 날을 누르면 그날 거래만 아래에 보인다.
class _MonthCalendar extends StatelessWidget {
  const _MonthCalendar({
    required this.month,
    required this.today,
    required this.selected,
    required this.hidden,
    required this.onSelect,
  });

  final MonthLedger month;
  final LocalDate today;
  final LocalDate? selected;
  final bool hidden;
  final ValueChanged<LocalDate> onSelect;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final text = context.textStyles;
    final first = month.month.firstOfMonth;
    final days = LocalDate.daysInMonth(first.year, first.month);
    final lead = first.weekday % 7; // 일요일부터
    final weeks = ((lead + days) / 7).ceil();
    final spent = <LocalDate, int>{};
    final earned = <LocalDate, int>{};
    for (final e in month.entries) {
      if (e.isReversed || e.kind == EntryKind.reversal) continue;
      final (amount, currency) = e.headline;
      if (currency != Currency.jpy) continue;
      if (e.kind == EntryKind.expense) spent[e.eventDate] = (spent[e.eventDate] ?? 0) + amount;
      if (e.kind == EntryKind.income) earned[e.eventDate] = (earned[e.eventDate] ?? 0) + amount;
    }
    final small = text.labelSmall?.copyWith(fontSize: 11, fontWeight: FontWeight.w500).merge(numberStyle);
    return AppCard(
      key: const ValueKey('ledger-calendar'),
      padding: const EdgeInsets.fromLTRB(Space.s, Space.sm, Space.s, Space.s),
      child: Column(
        children: [
          ExcludeSemantics(
            child: Row(
              children: [
                for (var i = 0; i < 7; i++)
                  Expanded(
                    child: Text(
                      weekdayName(first.addDays(i - lead)),
                      textAlign: TextAlign.center,
                      style: text.labelSmall?.copyWith(color: c.subInk),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: Space.xs),
          for (var w = 0; w < weeks; w++)
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (var i = 0; i < 7; i++)
                  Expanded(
                    child: Builder(
                      builder: (context) {
                        final n = w * 7 + i - lead + 1;
                        if (n < 1 || n > days) return const SizedBox(height: 56);
                        final d = LocalDate(first.year, first.month, n);
                        final out = spent[d] ?? 0;
                        final into = earned[d] ?? 0;
                        final isSelected = d == selected;
                        final spoken = [
                          fmtDate(d),
                          if (out > 0)
                            tr('지출 {amount}', {'amount': hidden ? tr('숨김') : formatMoney(out, Currency.jpy)}),
                          if (into > 0)
                            tr('수입 {amount}', {'amount': hidden ? tr('숨김') : formatMoney(into, Currency.jpy)}),
                        ].join(', ');
                        return Semantics(
                          button: true,
                          selected: isSelected,
                          label: spoken,
                          onTap: () => onSelect(d),
                          child: ExcludeSemantics(
                            child: InkWell(
                              borderRadius: BorderRadius.circular(Radii.small + 2),
                              onTap: () => onSelect(d),
                              child: Container(
                                constraints: const BoxConstraints(minHeight: 56),
                                margin: const EdgeInsets.all(1),
                                padding: const EdgeInsets.symmetric(vertical: 4),
                                decoration: BoxDecoration(
                                  color: isSelected ? c.brandSoft : null,
                                  borderRadius: BorderRadius.circular(Radii.small + 2),
                                  border: d == today && !isSelected ? Border.all(color: c.brand) : null,
                                ),
                                child: Column(
                                  children: [
                                    Text(
                                      '$n',
                                      style: text.labelMedium?.copyWith(
                                        color: isSelected ? c.onBrandSoft : c.ink,
                                        fontWeight: d == today || isSelected ? FontWeight.w700 : FontWeight.w500,
                                      ),
                                    ),
                                    if (!hidden && out > 0)
                                      FittedBox(
                                        fit: BoxFit.scaleDown,
                                        child: Text(compactYen(out), style: small?.copyWith(color: c.ink)),
                                      ),
                                    if (!hidden && into > 0)
                                      FittedBox(
                                        fit: BoxFit.scaleDown,
                                        child: Text('+${compactYen(into)}', style: small?.copyWith(color: c.income)),
                                      ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
              ],
            ),
        ],
      ),
    );
  }
}

/// 가계부 탭의 + 버튼.
class LedgerFab extends ConsumerWidget {
  const LedgerFab({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final month = ref.watch(ledgerMonthProvider) ?? ref.watch(todayProvider).firstOfMonth;
    // 보고 있는 달에 거래가 하나도 없으면 목록 가운데의 '첫 거래 기록하기' 하나만 둔다.
    if (ref.watch(monthLedgerProvider(month)).value?.entries.isEmpty ?? false) return const SizedBox.shrink();
    return FloatingActionButton.extended(
      heroTag: 'ledger-fab',
      key: const ValueKey('add-entry'),
      onPressed: () => openPage<void>(context, (_) => const EntryFormPage()),
      icon: const Icon(Icons.add),
      label: Text(tr('거래 추가')),
    );
  }
}

/// 거래 한 줄(가계부·홈 최근 거래). 메모가 있으면 메모를 제목으로, 분류는 아래 줄에.
/// 지출은 본문색 −, 수입은 초록 +, 이체·환전은 부호 없이 흐린 색.
class LedgerEntryRow extends ConsumerWidget {
  const LedgerEntryRow({
    super.key,
    required this.entry,
    required this.today,
    this.showDate = false,
    this.divider = true,
  });

  final EntryView entry;
  final LocalDate today;
  final bool showDate;
  final bool divider;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final (amount, currency) = entry.headline;
    final (minor, signed, color) = switch (entry.kind) {
      EntryKind.expense => (-amount, false, c.ink),
      EntryKind.income => (amount, true, c.income),
      _ => (amount, false, c.subInk),
    };
    final hasMemo = entry.memo.isNotEmpty;
    final details = [
      if (showDate) fmtDate(entry.eventDate, today: today, weekday: false),
      if (hasMemo) entry.title,
      entry.subtitle,
    ].where((s) => s.isNotEmpty).join(' · ');
    return LedgerTransactionRow(
      key: ValueKey('entry-${entry.id}'),
      icon: entryIcon(entry),
      title: hasMemo ? entry.memo : entry.title,
      subtitle: details,
      badges: [
        if (entry.isCardSpend) StatusChip(tr('카드'), icon: Icons.credit_card),
        if (entry.isReversed) StatusChip(tr('취소됨'), tone: Tone.off),
        if (entry.kind == EntryKind.reversal) StatusChip(tr('취소 기록'), tone: Tone.off),
      ],
      amount: MoneyText(
        minor,
        currency,
        signed: signed,
        style: TextStyle(color: color),
      ),
      dimmed: entry.isReversed || entry.kind == EntryKind.reversal,
      divider: divider,
      onTap: () => showEntryDetail(context, ref, entry),
    );
  }
}

/// 거래 영수증: 무엇을 언제 얼마 → 돈이 오간 곳 → 취소.
Future<void> showEntryDetail(BuildContext context, WidgetRef ref, EntryView entry) async {
  final reverse = await showAppSheet<bool>(context, builder: (context) => _Receipt(entry: entry));
  if (reverse != true || !context.mounted) return;
  final ok = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(tr('이 거래를 취소할까요?')),
      content: Text(tr('이 거래는 지우지 않고, 같은 날짜에 반대 기록을 하나 더 남겨요. 잔액과 합계는 이 거래 전으로 돌아가요.')),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: Text(tr('닫기'))),
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: AppColors.of(context).danger,
            foregroundColor: Theme.of(context).colorScheme.onError,
          ),
          onPressed: () => Navigator.pop(context, true),
          child: Text(tr('거래 취소')),
        ),
      ],
    ),
  );
  if (ok != true) return;
  // 같은 거래의 취소는 항상 같은 키라 두 번 눌러도 한 번만 반영된다.
  final result = await ref.read(ledgerRepoProvider).reverseEntry(entry.id, key: 'reverse:${entry.id}');
  ref.read(dataVersionProvider.notifier).bump();
  if (!context.mounted) return;
  showMessage(context, switch (result) {
    Posted() => tr('거래를 취소했어요'),
    PostInvalid(:final message) => message,
    PostConflict(:final message) => message,
  });
}

class _Receipt extends StatelessWidget {
  const _Receipt({required this.entry});

  final EntryView entry;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final text = context.textStyles;
    final (amount, currency) = entry.headline;
    final (minor, signed, color) = switch (entry.kind) {
      EntryKind.expense => (-amount, false, c.ink),
      EntryKind.income => (amount, true, c.income),
      _ => (amount, false, c.ink),
    };
    final canReverse = !entry.isReversed && entry.kind != EntryKind.reversal;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            IconBadge(entryIcon(entry), size: 44),
            const SizedBox(width: Space.sm),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Semantics(header: true, child: Text(entry.title, style: text.titleLarge)),
                  Text('${fmtDate(entry.eventDate)} · ${entry.kind.label}', style: text.bodySmall),
                ],
              ),
            ),
          ],
        ),
        if (entry.memo.isNotEmpty) ...[const SizedBox(height: Space.sm), Text(entry.memo, style: text.bodyLarge)],
        const SizedBox(height: Space.m),
        MoneyText(
          minor,
          currency,
          signed: signed,
          style: amountStyle.copyWith(fontSize: 30, color: color),
        ),
        const SizedBox(height: Space.m),
        const DashedRule(),
        const SizedBox(height: Space.sm),
        Text(tr('돈이 오간 곳(+ 들어간 곳, − 나온 곳)'), style: text.labelMedium?.copyWith(color: c.subInk)),
        const SizedBox(height: Space.xs),
        for (final p in entry.postings)
          Semantics(
            container: true,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(p.accountName, style: text.bodyLarge?.copyWith(fontWeight: FontWeight.w500)),
                        Text(p.type.label, style: text.bodySmall),
                      ],
                    ),
                  ),
                  MoneyText(p.signedMinor, p.currency, signed: true, style: rowAmountStyle.copyWith(color: c.ink)),
                ],
              ),
            ),
          ),
        const SizedBox(height: Space.xs),
        const DoubleRule(),
        const SizedBox(height: Space.l),
        if (canReverse)
          AppButton(
            label: tr('이 거래 취소하기'),
            icon: Icons.undo,
            kind: AppButtonKind.neutral,
            expand: true,
            onPressed: () => Navigator.of(context).pop(true),
          )
        else
          StatusNote(title: tr('취소 이력'), body: tr('처음 기록과 취소 기록이 함께 남아 있어서 합계에는 들어가지 않아요.')),
      ],
    );
  }
}
