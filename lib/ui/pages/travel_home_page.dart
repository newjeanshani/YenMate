import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../domain/money.dart';
import '../../domain/rational.dart';
import '../../domain/travel.dart';
import '../../state/providers.dart';
import '../format.dart';
import '../i18n.dart';
import '../layout.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/detail_pane.dart';
import 'entry_form_page.dart';
import 'settings_page.dart';
import 'trip_form_page.dart';
import 'wallets_page.dart';

/// 여행자 홈: 오늘 더 써도 되는 돈 → 예산 → 원화로 치면 → 면세 → 어디에 썼나.
class TravelHomePage extends ConsumerWidget {
  const TravelHomePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final view = ref.watch(travelViewProvider);
    final hidden = ref.watch(hideAmountsProvider);
    final today = ref.watch(todayProvider);
    final trip = view.value?.trip;
    return SafeArea(
      child: LayoutBuilder(
        builder: (context, frame) => ListView(
          key: const PageStorageKey('travel-home'),
          padding: framePadding(frame.maxWidth, Frame.body, bottom: Space.xl),
          children: [
            PageHeader(
              title: trip?.title ?? 'YenMate',
              overline: trip == null
                  ? tr('{date} · 도쿄 기준', {'date': fmtDate(today)})
                  : '${fmtRange(trip.start, trip.end)} · ${tripLength(trip)}',
              actions: [
                IconButton(
                  tooltip: hidden ? tr('금액 보이기') : tr('금액 숨기기'),
                  onPressed: () => ref.read(hideAmountsProvider.notifier).toggle(),
                  icon: Icon(hidden ? Icons.visibility_off_outlined : Icons.visibility_outlined),
                ),
                IconButton(
                  tooltip: tr('지갑'),
                  onPressed: () => openPage<void>(context, (_) => const WalletsPage()),
                  icon: const Icon(Icons.account_balance_wallet_outlined),
                ),
                IconButton(
                  key: const ValueKey('open-settings'),
                  tooltip: tr('설정'),
                  onPressed: () => openSettings(context),
                  icon: const Icon(Icons.settings_outlined),
                ),
              ],
            ),
            AsyncBody<TravelView>(
              value: view,
              builder: (v) => v.trip == null ? const _NoTrip() : _TravelBody(view: v),
            ),
          ],
        ),
      ),
    );
  }
}

String tripLength(Trip t) => t.days == 1 ? tr('당일치기') : tr('{n}박 {d}일', {'n': t.days - 1, 'd': t.days});

class _NoTrip extends StatelessWidget {
  const _NoTrip();

  @override
  Widget build(BuildContext context) {
    return StatusNote(
      key: const ValueKey('travel-no-trip'),
      icon: Icons.luggage_outlined,
      title: tr('여행 일정을 먼저 넣어 주세요'),
      body: tr('날짜와 예산을 넣으면 하루에 얼마 써도 되는지 계산해요.'),
      action: FilledButton(
        key: const ValueKey('travel-create-trip'),
        onPressed: () => openPage<void>(context, (_) => const TripFormPage()),
        child: Text(tr('여행 만들기')),
      ),
    );
  }
}

class _TravelBody extends ConsumerWidget {
  const _TravelBody({required this.view});

  final TravelView view;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final trip = view.trip!;
    final b = view.budget!;
    final theme = Theme.of(context);
    final average = view.averageRate;
    final market = view.marketRate?.per100;
    final krwRate = average ?? market;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Hero(budget: b),
        const SizedBox(height: Space.s + 4),
        if (trip.budgetJpy != null)
          InfoCard(
            key: const ValueKey('travel-budget'),
            title: tr('예산 {budget} 중', {'budget': formatMoney(trip.budgetJpy!, Currency.jpy)}),
            value: Money(b.spent, Currency.jpy, style: theme.textTheme.headlineSmall),
            caption: b.overBudget
                ? tr('예산보다 {n} 더 썼어요', {'n': formatMoney(-b.remaining!, Currency.jpy)})
                : tr('{n} 남았어요', {'n': formatMoney(b.remaining!, Currency.jpy)}),
            children: [
              // 진행 막대는 따로 한 칸: 카드 글과 합쳐지면 카드 전체가 "진행 막대 3%"로 읽힌다.
              Semantics(
                container: true,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(99),
                  child: LinearProgressIndicator(
                    minHeight: 8,
                    value: (b.spent / trip.budgetJpy!).clamp(0, 1).toDouble(),
                    color: b.overBudget ? context.colors.danger : context.colors.brand,
                    backgroundColor: context.colors.sunken,
                    semanticsLabel: tr('예산 사용'),
                    semanticsValue: '${(b.spent * 100 ~/ trip.budgetJpy!)}%',
                  ),
                ),
              ),
            ],
          ),
        if (b.projectedTotal != null && trip.budgetJpy != null) ...[
          const SizedBox(height: Space.s + 4),
          _PaceNote(budget: b),
        ],
        if (view.unconverted.isNotEmpty) ...[
          const SizedBox(height: Space.s + 4),
          StatusNote(
            tone: Tone.warn,
            icon: Icons.swap_horiz,
            title: tr('환율이 없어 예산에 넣지 못한 지출이 있어요'),
            body: view.unconverted.entries.map((e) => formatMoney(e.value, e.key)).join(', '),
          ),
        ],
        const SizedBox(height: Space.m),
        Row(
          children: [
            Expanded(
              child: FilledButton.icon(
                key: const ValueKey('travel-add-expense'),
                onPressed: () => openPage<void>(context, (_) => const EntryFormPage()),
                icon: const Icon(Icons.add),
                label: Text(tr('쓴 돈 적기')),
              ),
            ),
            const SizedBox(width: Space.s),
            Expanded(
              child: OutlinedButton.icon(
                key: const ValueKey('travel-add-exchange'),
                onPressed: () => openPage<void>(context, (_) => const EntryFormPage(initialType: EntryType.exchange)),
                icon: const Icon(Icons.swap_horizontal_circle_outlined),
                label: Text(tr('환전 적기')),
              ),
            ),
          ],
        ),
        SectionTitle(tr('한눈에 보기')),
        if (krwRate != null)
          RowItem(
            key: const ValueKey('travel-krw'),
            title: tr('원화로 치면'),
            subtitle: average != null
                ? tr('내가 바꾼 평균 100엔 = {r}원으로 계산', {'r': average.toDecimalString(2)})
                : tr('기준환율 100엔 = {r}원으로 계산', {'r': market!.toDecimalString(2)}),
            trailing: Money(jpyToKrw(b.spent, krwRate), Currency.krw),
          ),
        if (average != null)
          RowItem(
            key: const ValueKey('travel-avg-rate'),
            title: tr('내가 바꾼 평균 환율'),
            subtitle: _rateGap(average, market),
            trailing: Text(tr('{r}원', {'r': average.toDecimalString(2)}), style: numberStyle),
            onTap: () => ref.read(tabIndexProvider.notifier).go(2),
          ),
        RowItem(
          key: const ValueKey('travel-taxfree'),
          title: tr('면세로 돌려받을 세금'),
          subtitle: view.taxFree.groups.isEmpty
              ? tr('면세로 산 것을 적어 두면 계산해요')
              : view.taxFree.earliestLeaveBy == null
              ? tr('아직 5,000엔 기준을 넘은 가게가 없어요')
              : tr('{date}까지 출국하면서 공항에서 확인받아요', {'date': fmtDate(view.taxFree.earliestLeaveBy!, today: view.today)}),
          trailing: Money(view.taxFree.refundableTax, Currency.jpy),
          onTap: () => ref.read(tabIndexProvider.notifier).go(3),
        ),
        if (view.categories.isNotEmpty) ...[
          SectionTitle(tr('어디에 썼나')),
          for (final c in view.categories) RowItem(title: c.name, trailing: Money(c.amount, c.currency)),
        ],
        const SizedBox(height: Space.l),
        TextButton.icon(
          key: const ValueKey('travel-edit-trip'),
          onPressed: () => openPage<void>(context, (_) => TripFormPage(trip: trip)),
          icon: const Icon(Icons.edit_outlined),
          label: Text(tr('여행 날짜·예산 고치기')),
        ),
      ],
    );
  }

  String _rateGap(Rational average, Rational? market) {
    if (market == null) return tr('기준환율을 받아오면 비교해요');
    final gap = average - market;
    final text = (gap.isNegative ? -gap : gap).toDecimalString(2);
    if (gap.isZero) return tr('기준환율과 같아요');
    return gap.isPositive
        ? tr('기준환율보다 100엔당 {n}원 더 냈어요(수수료 포함)', {'n': text})
        : tr('기준환율보다 100엔당 {n}원 싸게 바꿨어요', {'n': text});
  }
}

class _Hero extends StatelessWidget {
  const _Hero({required this.budget});

  final TripBudget budget;

  @override
  Widget build(BuildContext context) {
    final b = budget;
    final trip = b.trip;
    const key = ValueKey('travel-hero');
    if (trip.budgetJpy == null) {
      return switch (b.phase) {
        TripPhase.during => HeroCard(
          key: key,
          label: tr('오늘 쓴 돈'),
          minor: b.spentToday,
          currency: Currency.jpy,
          caption: tr('{n}일째 · 예산을 넣으면 오늘 더 써도 되는 돈을 계산해요', {'n': b.dayNumber}),
        ),
        TripPhase.before => HeroCard(
          key: key,
          label: tr('출발까지'),
          valueText: tr('{n}일', {'n': trip.start.daysSince(b.today)}),
          caption: tr('예산을 넣으면 하루에 얼마 써도 되는지 알려 드려요.'),
        ),
        TripPhase.after => HeroCard(
          key: key,
          label: tr('여행에서 쓴 돈'),
          minor: b.spent,
          currency: Currency.jpy,
          caption: tr('하루 평균 {n}', {'n': formatMoney(b.spent ~/ trip.days, Currency.jpy)}),
        ),
      };
    }
    switch (b.phase) {
      case TripPhase.before:
        return HeroCard(
          key: key,
          label: tr('하루에 쓸 수 있는 돈'),
          minor: b.dailyShare,
          currency: Currency.jpy,
          caption: tr('출발까지 {d}일 · 예산을 {n}일로 나눴어요', {'d': trip.start.daysSince(b.today), 'n': trip.days}),
        );
      case TripPhase.during:
        final left = b.todayLeft!;
        if (b.dailyShare == 0) {
          return HeroCard(
            key: key,
            label: tr('예산을 넘었어요'),
            minor: -b.remaining!,
            currency: Currency.jpy,
            caption: tr('{n}일째 · 남은 날은 예산 없이 쓰는 셈이에요', {'n': b.dayNumber}),
          );
        }
        return HeroCard(
          key: key,
          label: left >= 0 ? tr('오늘 더 써도 되는 돈') : tr('오늘 몫보다 더 쓴 돈'),
          minor: left.abs(),
          currency: Currency.jpy,
          caption: left >= 0
              ? tr('{n}일째 · 오늘 몫 {share} 중 {spent} 썼어요', {
                  'n': b.dayNumber,
                  'share': formatMoney(b.dailyShare!, Currency.jpy),
                  'spent': formatMoney(b.spentToday, Currency.jpy),
                })
              : tr('{n}일째 · 내일부터 하루 몫이 조금 줄어요', {'n': b.dayNumber}),
        );
      case TripPhase.after:
        final over = b.overBudget;
        return HeroCard(
          key: key,
          label: over ? tr('예산보다 더 쓴 돈') : tr('예산에서 남은 돈'),
          minor: b.remaining!.abs(),
          currency: Currency.jpy,
          caption: tr('모두 {spent} 썼어요 · 하루 평균 {avg}', {
            'spent': formatMoney(b.spent, Currency.jpy),
            'avg': formatMoney(b.spent ~/ trip.days, Currency.jpy),
          }),
        );
    }
  }
}

class _PaceNote extends StatelessWidget {
  const _PaceNote({required this.budget});

  final TripBudget budget;

  @override
  Widget build(BuildContext context) {
    final b = budget;
    final gap = b.projectedTotal! - b.trip.budgetJpy!;
    final avg = b.spentBeforeToday ~/ (b.dayNumber - 1);
    return StatusNote(
      key: const ValueKey('travel-pace'),
      tone: gap > 0 ? Tone.warn : Tone.ok,
      icon: gap > 0 ? Icons.trending_up : Icons.trending_flat,
      title: gap > 0
          ? tr('이대로 쓰면 예산보다 {n} 더 들어요', {'n': formatMoney(gap, Currency.jpy)})
          : tr('이대로 쓰면 {n} 남아요', {'n': formatMoney(-gap, Currency.jpy)}),
      body: tr('어제까지 하루 평균 {n}을 썼어요.', {'n': formatMoney(avg, Currency.jpy)}),
    );
  }
}
