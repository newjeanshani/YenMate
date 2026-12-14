import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/fx_repository.dart';
import '../../data/plan_repository.dart';
import '../../data/work_repository.dart';
import '../../domain/forecast.dart';
import '../../domain/fx.dart';
import '../../domain/ledger.dart';
import '../../domain/local_date.dart';
import '../../domain/money.dart';
import '../../domain/rational.dart';
import '../../domain/report.dart';
import '../../domain/worktime.dart';
import '../../i18n/i18n.dart';
import '../../state/providers.dart';
import '../format.dart';
import '../tabs.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/detail_pane.dart';
import 'budget_page.dart';
import 'entry_form_page.dart';
import 'fx_page.dart';
import 'ledger_page.dart';
import 'plan_form_page.dart';
import 'scenario_text.dart';
import 'settings_page.dart';
import 'shift_form_page.dart';
import 'wallets_page.dart';
import 'work_page.dart';

/// 홈: 지금 쓸 수 있는 돈 → 이번 달 지출 → 바로 기록 → 다가오는 학비·급여 → 한눈에 보기 → 최근 거래.
class HomePage extends ConsumerWidget {
  const HomePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final today = ref.watch(todayProvider);
    final overview = ref.watch(overviewProvider);
    final hidden = ref.watch(hideAmountsProvider);
    return SafeArea(
      child: ListView(
        key: const PageStorageKey('home'),
        padding: const EdgeInsets.fromLTRB(Space.side, 0, Space.side, Space.xl),
        children: [
          PageHeader(
            title: fmtDate(today),
            overline: tr('오늘 · 도쿄 시간'),
            actions: [
              IconButton(
                tooltip: hidden ? tr('금액 보이기') : tr('금액 숨기기'),
                onPressed: () => ref.read(hideAmountsProvider.notifier).toggle(),
                icon: Icon(hidden ? Icons.visibility_off_outlined : Icons.visibility_outlined),
              ),
              IconButton(
                key: const ValueKey('open-settings'),
                tooltip: tr('설정'),
                onPressed: () => openSettings(context),
                icon: const Icon(Icons.settings_outlined),
              ),
            ],
          ),
          AsyncBody<PlanOverview>(
            value: overview,
            builder: (o) => _HomeBody(overview: o, today: today),
          ),
        ],
      ),
    );
  }
}

class _HomeBody extends ConsumerWidget {
  const _HomeBody({required this.overview, required this.today});

  final PlanOverview overview;
  final LocalDate today;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // 환율 줄과 환산은 환율 화면에서 고른 통화(기본 원화)를 따른다.
    final fx = ref.watch(fxQuoteViewProvider).value;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _AvailableCard(overview: overview, fx: fx),
        const SizedBox(height: Space.m),
        _QuickActions(today: today),
        const SizedBox(height: Space.l),
        _MonthCard(today: today),
        AppSectionHeader(tr('다가오는 일')),
        _TuitionCard(overview: overview, today: today, fx: fx),
        const SizedBox(height: Space.sm),
        _PaydayCard(overview: overview, today: today),
        AppSectionHeader(tr('한눈에 보기')),
        AppCard(
          padding: const EdgeInsets.symmetric(horizontal: Space.m),
          child: Column(
            children: [
              _WeekRow(today: today),
              _FxRow(fx: fx),
              for (final entry in overview.foreignLiquid.entries)
                RowItem(
                  title: tr('{currency} 지갑', {'currency': entry.key == Currency.krw ? tr('원화') : entry.key.code}),
                  subtitle: tr('환전 전이라 엔화 예측에는 넣지 않아요'),
                  trailing: MoneyText(entry.value, entry.key),
                  onTap: () => openPage<void>(context, (_) => const WalletsPage()),
                ),
              _NetWorthRow(overview: overview),
            ],
          ),
        ),
        _RecentEntries(today: today),
      ],
    );
  }
}

/// 1) 지금 쓸 수 있는 돈. 엔화 지갑만 더하고, 원화(환율 화면에서 고른 통화)로 치면 얼마인지 함께 보인다.
class _AvailableCard extends ConsumerWidget {
  const _AvailableCard({required this.overview, required this.fx});

  final PlanOverview overview;
  final FxView? fx;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    void openWallets() => openPage<void>(context, (_) => const WalletsPage());
    if (overview.wallets.isEmpty) {
      return HeroCard(
        label: tr('지금 쓸 수 있는 돈'),
        valueText: tr('지갑이 없어요'),
        caption: tr('엔화 지갑을 추가하면 바로 계산해요.'),
        footer: AppButton(label: tr('첫 지갑 추가'), icon: Icons.add, onPressed: openWallets),
      );
    }
    final jpyWallets = overview.wallets.where((w) => w.currency == Currency.jpy && w.type.liquid && w.active).toList();
    final hidden = ref.watch(hideAmountsProvider);
    final per100 = fx?.latest?.per100;
    final quote = fx?.quote ?? Currency.krw;
    final available = overview.availableJpy;
    final converted = !hidden && per100 != null && available > 0 ? quoteToBuyJpy(available, per100, quote) : null;
    return HeroCard(
      key: const ValueKey('home-available'),
      label: tr('지금 쓸 수 있는 돈'),
      minor: available,
      currency: Currency.jpy,
      onTap: openWallets,
      // 무엇을 넣고 뺐는지는 눌러서 여는 지갑 화면에 있다. 여기에는 숫자와 환산(기본 원화)만 둔다.
      caption: jpyWallets.isEmpty
          ? tr('엔화 지갑이 없어요. 원화는 환전 전이라 포함하지 않아요.')
          : converted == null
          ? null
          : tr('{currency}로 약 {amount} · 100엔 {rate} 기준', {
              'currency': currencyName(quote),
              'amount': formatMoneyWords(converted, quote),
              'rate': fmtRate(per100!, quote: quote),
            }),
    );
  }
}

/// 2) 이번 달 지출: 예산을 정했으면 얼마나 썼는지, 지난달 같은 날짜까지와 비교.
class _MonthCard extends ConsumerWidget {
  const _MonthCard({required this.today});

  final LocalDate today;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final text = context.textStyles;
    final month = today.firstOfMonth;
    final report = ref.watch(periodReportProvider((month, month.addMonthsClamped(1)))).value;
    if (report == null) return const SizedBox.shrink();
    // 지난달과는 같은 날짜까지 비교한다(지난달이 짧으면 그 달 끝까지).
    final soFar = ref.watch(periodReportProvider((month, today.addDays(1)))).value;
    final lastStart = month.addMonthsClamped(-1);
    final lastEnd = lastStart.addDays(today.day).isAfter(month) ? month : lastStart.addDays(today.day);
    final last = ref.watch(periodReportProvider((lastStart, lastEnd))).value;
    final hidden = ref.watch(hideAmountsProvider);
    String money(int v) => hidden ? tr('숨김') : formatMoney(v, Currency.jpy);

    final budget = report.budgetTotal;
    final budgetedSpent = report.budgets.keys.fold(0, (s, cat) => s + (report.expenses[cat] ?? 0));
    final over = budget > 0 && budgetedSpent > budget;
    final near = budget > 0 && !over && budgetedSpent * 10 >= budget * 8;

    Widget? comparison;
    if (soFar != null && last != null && (soFar.expenseTotal > 0 || last.expenseTotal > 0)) {
      final diff = soFar.expenseTotal - last.expenseTotal;
      comparison = Row(
        children: [
          Icon(
            diff > 0 ? Icons.trending_up : (diff < 0 ? Icons.trending_down : Icons.trending_flat),
            size: 18,
            color: c.subInk,
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              diff == 0
                  ? tr('지난달 같은 날까지와 똑같이 썼어요')
                  : diff > 0
                  ? tr('지난달 같은 날까지보다 {amount} 더 썼어요', {'amount': money(diff)})
                  : tr('지난달 같은 날까지보다 {amount} 덜 썼어요', {'amount': money(-diff)}),
              style: text.bodySmall,
            ),
          ),
        ],
      );
    }

    return AppCard(
      key: const ValueKey('home-month'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  tr('{month} 지출', {'month': fmtMonthName(month)}),
                  style: text.bodyMedium?.copyWith(color: c.subInk, fontWeight: FontWeight.w600),
                ),
              ),
              TextButton(
                onPressed: () => goToTab(ref, TabId.ledger),
                child: Text(tr('자세히'), semanticsLabel: tr('가계부 열기')),
              ),
            ],
          ),
          BigMoney(report.expenseTotal, Currency.jpy),
          const SizedBox(height: Space.sm),
          if (budget > 0) ...[
            AppProgressBar(
              value: budgetedSpent / budget,
              tone: over ? Tone.danger : (near ? Tone.warn : Tone.ok),
              semanticsLabel: tr('예산'),
              semanticsValue: '${money(budgetedSpent)} / ${money(budget)}',
            ),
            const SizedBox(height: Space.s),
            Row(
              children: [
                if (over || near) ...[
                  Icon(
                    over ? Icons.warning_amber_rounded : Icons.error_outline,
                    size: 16,
                    color: over ? c.danger : c.warnInk,
                  ),
                  const SizedBox(width: 4),
                ],
                Expanded(
                  child: Text(
                    tr('예산 {budget} 중 {percent} 썼어요', {
                      'budget': money(budget),
                      'percent': formatPercent(Rational.of(budgetedSpent, budget)),
                    }),
                    style: text.bodySmall?.copyWith(
                      color: over ? c.danger : (near ? c.warnInk : c.subInk),
                      fontWeight: over || near ? FontWeight.w600 : null,
                    ),
                  ),
                ),
                Text(
                  over
                      ? tr('{amount} 넘었어요', {'amount': money(budgetedSpent - budget)})
                      : tr('{amount} 남았어요', {'amount': money(budget - budgetedSpent)}),
                  style: text.bodySmall?.merge(numberStyle),
                ),
              ],
            ),
          ] else ...[
            // 안내 글과 버튼을 한 줄에 두면 글이 좁아져 끝 글자만 다음 줄로 떨어진다. 위아래로 둔다.
            Text(tr('예산을 정하면 남은 돈도 보여 줘요.'), style: text.bodySmall),
            const SizedBox(height: Space.s),
            Align(
              alignment: Alignment.centerLeft,
              child: AppButton(
                label: tr('예산 정하기'),
                icon: Icons.add,
                kind: AppButtonKind.inline,
                onPressed: () => openBudgetPage(context),
              ),
            ),
          ],
          if (comparison != null) ...[const SizedBox(height: Space.s), comparison],
        ],
      ),
    );
  }
}

/// 3) 바로 기록: 지출·수입·근무·환율.
class _QuickActions extends ConsumerWidget {
  const _QuickActions({required this.today});

  final LocalDate today;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final jobs = ref.watch(jobsProvider).value ?? const <Job>[];
    return Row(
      children: [
        _QuickAction(
          key: const ValueKey('quick-expense'),
          icon: Icons.payments_outlined,
          label: tr('지출'),
          semanticsLabel: tr('지출 기록'),
          onTap: () => openPage<void>(context, (_) => const EntryFormPage()),
        ),
        _QuickAction(
          key: const ValueKey('quick-income'),
          icon: Icons.savings_outlined,
          label: tr('수입'),
          semanticsLabel: tr('수입 기록'),
          onTap: () => openPage<void>(context, (_) => const EntryFormPage(initialType: EntryType.income)),
        ),
        _QuickAction(
          key: const ValueKey('quick-shift'),
          icon: Icons.schedule_outlined,
          label: tr('근무'),
          semanticsLabel: jobs.isEmpty ? tr('근무처 추가') : tr('근무 추가'),
          onTap: () =>
              jobs.isEmpty ? openJobForm(context) : openPage<void>(context, (_) => ShiftFormPage(initialDate: today)),
        ),
        _QuickAction(
          key: const ValueKey('quick-fx'),
          icon: Icons.swap_horiz,
          label: tr('환율'),
          semanticsLabel: tr('환율 보기'),
          onTap: () => openPage<void>(context, (_) => const FxPage()),
        ),
      ],
    );
  }
}

class _QuickAction extends StatelessWidget {
  const _QuickAction({
    super.key,
    required this.icon,
    required this.label,
    required this.semanticsLabel,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final String semanticsLabel;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Expanded(
      child: Semantics(
        container: true,
        button: true,
        label: semanticsLabel,
        onTap: onTap,
        child: ExcludeSemantics(
          child: InkWell(
            customBorder: smooth(Radii.control),
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: Space.s),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // 바탕 위에 놓인 흰 동그라미 단추. 누를 수 있는 것만 녹색으로 칠한다.
                  Container(
                    width: 52,
                    height: 52,
                    decoration: BoxDecoration(color: c.paper, shape: BoxShape.circle),
                    child: Icon(icon, size: 24, color: c.brand),
                  ),
                  const SizedBox(height: Space.s),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      label,
                      maxLines: 1,
                      style: context.textStyles.labelMedium?.copyWith(fontSize: 13, fontWeight: FontWeight.w500),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _TuitionCard extends ConsumerWidget {
  const _TuitionCard({required this.overview, required this.today, required this.fx});

  final PlanOverview overview;
  final LocalDate today;
  final FxView? fx;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tuition = overview.nextTuition;
    if (tuition == null) {
      return InfoCard(
        key: const ValueKey('home-tuition'),
        title: tr('다음 학비를 내고 남는 돈'),
        value: Text(tr('다음 학비를 언제, 얼마나 내나요?'), style: context.textStyles.titleSmall?.copyWith(fontSize: 17)),
        caption: tr('넣어 두면 그날 남는 돈을 계산해요.'),
        action: AppButton(
          label: tr('학비 추가'),
          icon: Icons.add,
          kind: AppButtonKind.inline,
          onPressed: () => openPlanForm(context, kind: PlanKind.tuition),
        ),
      );
    }
    final c = context.colors;
    final after = overview.balanceAfterNextTuition!;
    final short = after < 0;
    final dueLabel = fmtDate(tuition.dueDate, today: today);
    final overdue = tuition.dueDate.isBefore(today);
    final hidden = ref.watch(hideAmountsProvider);
    final per100 = fx?.latest?.per100;
    final quote = fx?.quote ?? Currency.krw;
    final needed = short && per100 != null ? quoteToBuyJpy(-after, per100, quote) : null;
    return InfoCard(
      key: const ValueKey('home-tuition'),
      title: tr('다음 학비를 내고 남는 돈'),
      chip: short
          ? StatusChip(tr('모자라요'), tone: Tone.danger, icon: Icons.warning_amber_rounded)
          : StatusChip(tr('낼 수 있어요'), tone: Tone.ok, icon: Icons.check_circle_outline),
      value: MoneyText(after, Currency.jpy, style: TextStyle(color: short ? c.danger : c.ink)),
      caption: tr('{overdue}{due} {title} {amount} 낸 뒤 예상 잔액', {
        'overdue': overdue ? tr('납부일 지남 · ') : '',
        'due': dueLabel,
        'title': tuition.title,
        'amount': hidden ? '' : formatMoney(tuition.remaining, Currency.jpy),
      }),
      onTap: () => goToTab(ref, TabId.plan),
      children: [
        if (short) ...[
          const SizedBox(height: Space.sm),
          const Divider(),
          const SizedBox(height: Space.sm),
          StatusNote(
            plain: true,
            tone: Tone.danger,
            icon: Icons.warning_amber_rounded,
            title: shortfallSentence(
              date: fmtDate(tuition.dueDate, today: today, weekday: false),
              amount: hidden ? maskedMoney(Currency.jpy) : formatMoneyWords(-after, Currency.jpy),
              cause: tuition.title,
              source: CashEventSource.tuition,
            ),
            body: needed == null || hidden
                ? tr('재무계획에서 날짜별로 남는 돈을 볼 수 있어요.')
                : tr('{currency}로는 약 {amount} · 100엔 {rate} 기준, 환전 수수료 제외', {
                    'currency': currencyName(quote),
                    'amount': formatMoneyWords(needed, quote),
                    'rate': fmtRate(per100!, quote: quote),
                  }),
          ),
        ],
      ],
    );
  }
}

class _PaydayCard extends ConsumerWidget {
  const _PaydayCard({required this.overview, required this.today});

  final PlanOverview overview;
  final LocalDate today;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final salary = overview.nextSalary;
    if (salary != null) {
      final after = overview.balanceAfterNextSalary!;
      return InfoCard(
        key: const ValueKey('home-payday'),
        title: tr('다음 급여일'),
        chip: salary.dueDate.isBefore(today)
            ? StatusChip(tr('입금 확인해 주세요'), tone: Tone.warn, icon: Icons.schedule)
            : null,
        value: Text(fmtDate(salary.dueDate, today: today), style: numberStyle),
        caption: ref.watch(hideAmountsProvider)
            ? tr('{job} 급여가 들어올 예정이에요', {'job': salary.jobName ?? salary.title})
            : tr('{job} 예상 {amount} · 받은 뒤 예상 잔액 {after}', {
                'job': salary.jobName ?? salary.title,
                'amount': formatMoney(salary.remaining, Currency.jpy),
                'after': formatMoney(after, Currency.jpy),
              }),
        onTap: () => goToTab(ref, TabId.plan),
      );
    }
    final jobs = ref.watch(jobsProvider).value ?? const <Job>[];
    final withPayDay = jobs.where((j) => j.payDay != null).toList();
    return InfoCard(
      key: const ValueKey('home-payday'),
      title: tr('다음 급여일'),
      value: withPayDay.isEmpty
          ? Text(tr('아직 몰라요'), style: context.textStyles.titleSmall?.copyWith(fontSize: 17))
          : Text(fmtDate(today.nextDayOfMonth(withPayDay.first.payDay!), today: today), style: numberStyle),
      caption: withPayDay.isEmpty
          ? tr('근무·급여 탭에서 근무처와 급여일을 넣어 주세요.')
          : tr('{job} 매달 {day} · 금액을 넣으면 예측에 들어가요', {
              'job': withPayDay.first.name,
              'day': dayOfMonthLabel(withPayDay.first.payDay!),
            }),
      action: AppButton(
        kind: AppButtonKind.inline,
        icon: withPayDay.isEmpty ? Icons.arrow_forward : Icons.add,
        onPressed: () => withPayDay.isEmpty
            ? goToTab(ref, TabId.work)
            : openPlanForm(context, kind: PlanKind.salary, job: withPayDay.first),
        label: withPayDay.isEmpty ? tr('근무·급여 열기') : tr('급여 예정 추가'),
      ),
    );
  }
}

class _WeekRow extends ConsumerWidget {
  const _WeekRow({required this.today});

  final LocalDate today;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final monday = today.mondayOfWeek;
    final week = ref.watch(workWeekProvider(monday)).value;
    final actual = week?.summary.actualMinutes ?? 0;
    final planned = week?.summary.plannedMinutes ?? 0;
    return RowItem(
      title: tr('이번 주 근무'),
      subtitle: tr('{range} · 예정 {time} 별도', {
        'range': fmtRange(monday, monday.addDays(6)),
        'time': formatMinutes(planned),
      }),
      trailing: Text(tr('실제 {time}', {'time': formatMinutes(actual)}), style: numberStyle),
      onTap: () => goToTab(ref, TabId.work),
    );
  }
}

class _FxRow extends StatelessWidget {
  const _FxRow({required this.fx});

  final FxView? fx;

  @override
  Widget build(BuildContext context) {
    final latest = fx?.latest;
    return RowItem(
      title: tr('100엔 기준환율'),
      subtitle: latest == null
          ? tr('아직 환율을 불러오지 못했어요')
          : tr('{date} 기준 · {source}', {
              'date': fmtDate(latest.rateDate, weekday: false),
              'source': latest.isManual ? tr('직접 입력') : 'Frankfurter',
            }),
      badges: [
        if (fx?.freshness == FxFreshness.stale) StatusChip(tr('며칠 지난 환율'), tone: Tone.warn, icon: Icons.history),
      ],
      trailing: Text(latest == null ? tr('없음') : fmtRate(latest.per100, quote: fx!.quote), style: numberStyle),
      onTap: () => openPage<void>(context, (_) => const FxPage()),
    );
  }
}

class _NetWorthRow extends StatefulWidget {
  const _NetWorthRow({required this.overview});

  final PlanOverview overview;

  @override
  State<_NetWorthRow> createState() => _NetWorthRowState();
}

class _NetWorthRowState extends State<_NetWorthRow> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final summary = BalanceSummary(widget.overview.wallets);
    final net = summary.netWorth;
    final jpy = net[Currency.jpy] ?? 0;
    final others = net.entries.where((e) => e.key != Currency.jpy && e.value != 0).toList();
    final text = context.textStyles;
    return Column(
      children: [
        RowItem(
          title: tr('순자산'),
          subtitle: others.isEmpty ? tr('자산 − 부채 · 펼치면 통화별') : tr('엔화 · 원화는 따로 표시(환산하지 않음)'),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              MoneyText(jpy, Currency.jpy),
              const SizedBox(width: 2),
              Icon(_open ? Icons.expand_less : Icons.expand_more, color: context.colors.subInk),
            ],
          ),
          onTap: () => setState(() => _open = !_open),
          divider: false,
        ),
        if (_open)
          Padding(
            padding: const EdgeInsets.only(bottom: Space.sm),
            child: Column(
              children: [
                for (final c in {...summary.assets.keys, ...summary.liabilities.keys})
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Row(
                      children: [
                        Expanded(child: Text(tr('{code} 자산 / 부채', {'code': c.code}), style: text.bodySmall)),
                        MoneyText(summary.assets[c] ?? 0, c, style: text.bodyMedium),
                        Text(' / ', style: text.bodyMedium),
                        MoneyText(summary.liabilities[c] ?? 0, c, style: text.bodyMedium),
                      ],
                    ),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}

/// 6) 최근 거래 다섯 건(취소한 거래는 빼고). 전체는 가계부에서.
class _RecentEntries extends ConsumerWidget {
  const _RecentEntries({required this.today});

  final LocalDate today;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ledger = ref.watch(monthLedgerProvider(today.firstOfMonth)).value;
    if (ledger == null) return const SizedBox.shrink();
    final recent =
        ledger.entries
            // 시작 잔액·취소 기록은 '거래'가 아니라 숨긴다.
            .where((e) => !e.isReversed && e.kind != EntryKind.reversal && e.kind != EntryKind.opening)
            .toList()
          ..sort((a, b) {
            final byDate = b.eventDate.compareTo(a.eventDate);
            return byDate != 0 ? byDate : b.createdAtMs.compareTo(a.createdAtMs);
          });
    final shown = recent.take(5).toList();
    return Column(
      key: const ValueKey('home-recent'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppSectionHeader(
          tr('최근 거래'),
          trailing: TextButton(onPressed: () => goToTab(ref, TabId.ledger), child: Text(tr('전체 보기'))),
        ),
        AppCard(
          padding: const EdgeInsets.symmetric(horizontal: Space.m),
          child: shown.isEmpty
              ? EmptyState(
                  dense: true,
                  icon: Icons.receipt_long_outlined,
                  title: tr('이번 달 거래가 아직 없어요'),
                  body: tr('위의 지출·수입을 누르면 바로 적을 수 있어요.'),
                )
              : Column(
                  children: [
                    for (var i = 0; i < shown.length; i++)
                      LedgerEntryRow(entry: shown[i], today: today, showDate: true, divider: i < shown.length - 1),
                  ],
                ),
        ),
      ],
    );
  }
}
