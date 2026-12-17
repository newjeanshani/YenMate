import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/fx_repository.dart';
import '../../data/plan_repository.dart';
import '../../data/work_repository.dart';
import '../../domain/available.dart';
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
import '../layout.dart';
import '../tabs.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/detail_pane.dart';
import 'backup_page.dart';
import 'budget_page.dart';
import 'entry_form_page.dart';
import 'fx_page.dart';
import 'ledger_page.dart';
import 'plan_form_page.dart';
import 'settings_page.dart';
import 'shift_form_page.dart';
import 'wallets_page.dart';
import 'work_page.dart';

/// 홈. 읽는 순서: 도쿄 날짜·금액 숨기기·설정 → 지금 쓸 수 있는 돈 → 지출·수입·근무·환율 →
/// 다가오는 일정 → 이번 달 지출 → 최근 거래 → 필요할 때 설정해요 → 한눈에 보기.
/// 흰 면은 지금 쓸 수 있는 돈 하나뿐이고, 나머지 구역은 바탕 위에서 가는 선으로 나눈다.
/// 넓은 창(960 이상)은 최대 1,080에 두 열(1.15 : 1): 왼쪽 가용액·이번 달 지출·최근 거래, 오른쪽 일정·설정·한눈에 보기.
class HomePage extends ConsumerWidget {
  const HomePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final today = ref.watch(todayProvider);
    final overview = ref.watch(overviewProvider);
    return SafeArea(
      child: LayoutBuilder(
        builder: (context, box) {
          final twoColumns = box.maxWidth >= Frame.twoColumns;
          return ListView(
            key: const PageStorageKey('home'),
            padding: framePadding(box.maxWidth, twoColumns ? Frame.home : Frame.body, bottom: Space.xl),
            children: [
              _HomeHeader(today: today, compact: box.maxWidth < 560),
              const SizedBox(height: Space.sm),
              // 다시 읽는 동안에는 이전 값을 그대로 둔다(0엔이나 빈 화면이 깜빡이지 않게).
              if (overview.hasValue)
                _HomeBody(overview: overview.requireValue, today: today, twoColumns: twoColumns)
              else if (overview.hasError)
                _HeroSurface(child: _BalanceError(detail: '${overview.error}'))
              else
                const _HeroSurface(child: _BalanceLoading()),
            ],
          );
        },
      ),
    );
  }
}

class _HomeHeader extends ConsumerWidget {
  const _HomeHeader({required this.today, required this.compact});

  final LocalDate today;

  /// 좁은 창은 날짜를 로고 아래 줄로 내린다.
  final bool compact;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final hidden = ref.watch(hideAmountsProvider);
    final date = Text(
      tr('{date} · 도쿄', {'date': fmtDate(today)}),
      key: const ValueKey('home-date'),
      style: context.textStyles.bodySmall?.copyWith(fontWeight: FontWeight.w500, fontSize: compact ? 13 : 14),
    );
    return Padding(
      padding: const EdgeInsets.only(top: Space.sm),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              // 글자를 크게 키워도 아이콘 버튼이 밀려나지 않게, 로고는 남는 칸 안에서 줄인다.
              const Expanded(
                child: Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: FittedBox(fit: BoxFit.scaleDown, child: YenLogo()),
                ),
              ),
              if (!compact) ...[date, const SizedBox(width: Space.xs)],
              IconButton(
                tooltip: hidden ? tr('금액 보이기') : tr('금액 숨기기'),
                color: c.subInk,
                onPressed: () => ref.read(hideAmountsProvider.notifier).toggle(),
                icon: Icon(hidden ? Icons.visibility_off_outlined : Icons.visibility_outlined),
              ),
              IconButton(
                key: const ValueKey('open-settings'),
                tooltip: tr('설정'),
                color: c.subInk,
                onPressed: () => openSettings(context),
                icon: const Icon(Icons.settings_outlined),
              ),
            ],
          ),
          if (compact) date,
        ],
      ),
    );
  }
}

class _HomeBody extends ConsumerWidget {
  const _HomeBody({required this.overview, required this.today, required this.twoColumns});

  final PlanOverview overview;
  final LocalDate today;
  final bool twoColumns;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // 환율 줄과 환산은 환율 화면에서 고른 통화(기본 원화)를 따른다.
    final fx = ref.watch(fxQuoteViewProvider).value;
    final status = AvailableStatus.of(overview.wallets);
    final upcoming = _upcomingItems(overview);
    final hasUpcoming = upcoming.isNotEmpty;
    // 지갑이 없으면 지출도 없다. 이번 달 지출 대신 '필요할 때 설정해요'에 예산 행을 둔다.
    final hasMonth = status.kind != AvailableKind.noWallet;
    final hero = _AvailableHero(overview: overview, status: status, fx: fx);

    if (twoColumns) {
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            flex: 115,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                hero,
                if (hasMonth) _MonthSection(today: today, first: true),
                _RecentSection(today: today, first: !hasMonth),
              ],
            ),
          ),
          const SizedBox(width: Frame.gutter),
          Expanded(
            flex: 100,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (hasUpcoming)
                  _UpcomingSection(items: upcoming, overview: overview, status: status, fx: fx, first: true),
                _SetupSection(overview: overview, status: status, first: !hasUpcoming),
                _GlanceSection(overview: overview, status: status, today: today, fx: fx),
              ],
            ),
          ),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        hero,
        const SizedBox(height: Space.xs),
        if (hasUpcoming) _UpcomingSection(items: upcoming, overview: overview, status: status, fx: fx, first: true),
        if (hasMonth) _MonthSection(today: today, first: !hasUpcoming),
        _RecentSection(today: today, first: false),
        _SetupSection(overview: overview, status: status, first: !hasUpcoming && !hasMonth),
        _GlanceSection(overview: overview, status: status, today: today, fx: fx),
      ],
    );
  }
}

/// 엔화 예정 중 아직 처리하지 않은 것, 날짜순.
List<PlanItem> _upcomingItems(PlanOverview o) =>
    [...o.openItems.where((i) => i.currency == Currency.jpy)]..sort((a, b) => a.dueDate.compareTo(b.dueDate));

// ------------------------------------------------------------------ 지금 쓸 수 있는 돈

/// 홈에서 하나뿐인 흰 면.
class _HeroSurface extends StatelessWidget {
  const _HeroSurface({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final narrow = MediaQuery.sizeOf(context).width < 360;
    return Material(
      key: const ValueKey('home-hero'),
      color: context.colors.paper,
      shape: smooth(Radii.card),
      clipBehavior: Clip.antiAlias,
      child: Padding(padding: EdgeInsets.all(narrow ? Space.m : Space.ml), child: child),
    );
  }
}

class _HeroLabel extends StatelessWidget {
  const _HeroLabel();

  @override
  Widget build(BuildContext context) =>
      Text(tr('지금 쓸 수 있는 돈'), style: context.textStyles.bodySmall?.copyWith(fontWeight: FontWeight.w600));
}

class _BalanceLoading extends StatelessWidget {
  const _BalanceLoading();

  @override
  Widget build(BuildContext context) {
    // 읽는 동안: 금액 자리만 비워 둔다(0엔이나 지갑 추가 안내를 보이지 않는다).
    return Semantics(
      container: true,
      label: tr('잔액을 읽는 중이에요'),
      child: ExcludeSemantics(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const _HeroLabel(),
            const SizedBox(height: Space.s),
            Container(
              key: const ValueKey('home-loading'),
              width: 180,
              height: 40,
              decoration: BoxDecoration(color: context.colors.sunken, borderRadius: BorderRadius.circular(Radii.small)),
            ),
            const SizedBox(height: Space.s),
          ],
        ),
      ),
    );
  }
}

class _BalanceError extends ConsumerWidget {
  const _BalanceError({required this.detail});

  final String detail;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final text = context.textStyles;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const _HeroLabel(),
        const SizedBox(height: Space.s),
        Text(tr('잔액을 불러오지 못했어요'), style: text.headlineMedium),
        const SizedBox(height: Space.xs),
        // 저장된 기록은 그대로 두고 다시 읽기만 한다.
        Text(tr('기록은 그대로 있어요. 다시 읽어 볼게요.'), style: text.bodySmall),
        const SizedBox(height: Space.m),
        AppButton(
          key: const ValueKey('home-retry'),
          label: tr('다시 시도'),
          icon: Icons.refresh,
          expand: true,
          onPressed: () => ref.invalidate(overviewProvider),
        ),
        const SizedBox(height: Space.s),
        Text(detail, maxLines: 2, overflow: TextOverflow.ellipsis, style: text.bodySmall?.copyWith(fontSize: 12)),
      ],
    );
  }
}

class _AvailableHero extends ConsumerWidget {
  const _AvailableHero({required this.overview, required this.status, required this.fx});

  final PlanOverview overview;
  final AvailableStatus status;
  final FxView? fx;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final hidden = ref.watch(hideAmountsProvider);
    final text = context.textStyles;
    void openWallets() => openPage<void>(context, (_) => const WalletsPage());

    // 잔액을 아직 넣지 않은 엔화 지갑이 있으면 합계(0엔·기록 합계)를 보이지 않고 잔액부터 묻는다.
    if (status.kind == AvailableKind.needsBalance) {
      return _HeroSurface(
        child: Column(
          key: const ValueKey('home-available'),
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const _HeroLabel(),
            const SizedBox(height: Space.s),
            Semantics(container: true, header: true, child: Text(tr('잔액을 알려주세요'), style: text.headlineMedium)),
            const SizedBox(height: Space.xs),
            Text(unsetBalanceBody(status.unset), style: text.bodySmall),
            const SizedBox(height: Space.m),
            AppButton(
              key: const ValueKey('home-set-balance'),
              label: tr('잔액 입력'),
              icon: Icons.edit_outlined,
              expand: true,
              onPressed: () => openBalanceForm(context, status.unset.first),
            ),
            const SizedBox(height: Space.s),
            const _HomeActions(primaryExpense: false),
          ],
        ),
      );
    }

    if (!status.ready) {
      final noWallet = status.kind == AvailableKind.noWallet;
      final foreign = status.foreign.entries
          .map((e) => hidden ? maskedMoney(e.key) : formatMoney(e.value, e.key))
          .join(' · ');
      return _HeroSurface(
        child: Column(
          key: const ValueKey('home-available'),
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const _HeroLabel(),
            const SizedBox(height: Space.s),
            Semantics(
              container: true,
              header: true,
              child: Text(noWallet ? tr('엔화 지갑이 없어요') : tr('엔화 지갑이 필요해요'), style: text.headlineMedium),
            ),
            const SizedBox(height: Space.xs),
            Text(
              noWallet
                  ? tr('잔액은 나중에 입력해도 돼요.')
                  : foreign.isEmpty
                  ? tr('은행·현금·전자지갑 중 엔화 지갑이 있어야 계산해요.')
                  : tr('{amount}은 엔화 예상 잔액에 넣지 않아요.', {'amount': foreign}),
              style: text.bodySmall,
            ),
            const SizedBox(height: Space.m),
            AppButton(
              key: const ValueKey('home-add-wallet'),
              label: noWallet ? tr('첫 지갑 추가') : tr('엔화 지갑 추가'),
              icon: Icons.add,
              expand: true,
              onPressed: () => openWalletForm(context),
            ),
            const SizedBox(height: Space.s),
            const _HomeActions(primaryExpense: false),
          ],
        ),
      );
    }

    final c = context.colors;
    final available = status.jpy;
    final per100 = fx?.latest?.per100;
    final quote = fx?.quote ?? Currency.krw;
    final converted = !hidden && per100 != null && available > 0 ? quoteToBuyJpy(available, per100, quote) : null;
    final negative = available < 0;
    final big = MediaQuery.sizeOf(context).width < 400 ? 36.0 : 40.0;
    final figure = heroAmountStyle.copyWith(fontSize: big, color: negative ? c.danger : c.ink);
    final spoken = hidden ? tr('금액 숨김') : formatMoney(available, Currency.jpy);
    final caption = hidden
        ? tr('금액 숨김')
        : negative
        ? tr('{amount} 부족해요', {'amount': formatMoney(-available, Currency.jpy)})
        : available == 0
        ? tr('지갑에 기록한 금액 기준이에요.')
        : converted == null
        ? null
        : tr('{currency}로 약 {amount} · 100엔 {rate} 기준', {
            'currency': currencyName(quote),
            'amount': formatMoneyWords(converted, quote),
            'rate': fmtRate(per100!, quote: quote),
          });
    return _HeroSurface(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // 이름·금액·설명을 '지금 쓸 수 있는 돈, 128,450엔. 원화로 약 …'으로 한 번에 읽는다. 누르면 지갑 목록.
          Semantics(
            container: true,
            button: true,
            label: [tr('지금 쓸 수 있는 돈'), spoken].join(', ') + (caption == null || hidden ? '' : '. $caption'),
            onTap: openWallets,
            child: ExcludeSemantics(
              child: InkWell(
                key: const ValueKey('home-available'),
                customBorder: smooth(Radii.control),
                onTap: openWallets,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Flexible(child: _HeroLabel()),
                        Icon(Icons.chevron_right, size: 18, color: c.subInk),
                      ],
                    ),
                    const SizedBox(height: Space.xs),
                    // 긴 금액도 자르지 않는다. 칸보다 길면 한 줄 안에서 작게 줄인다. 단위는 숫자보다 작게, 같은 기준선에.
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: AlignmentDirectional.centerStart,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.baseline,
                        textBaseline: TextBaseline.alphabetic,
                        children: [
                          Text(hidden ? '••••' : formatNumber(available, Currency.jpy), style: figure, maxLines: 1),
                          if (!hidden) ...[
                            const SizedBox(width: 4),
                            Text(
                              unitName(Currency.jpy),
                              style: figure.copyWith(fontSize: big * 0.62, letterSpacing: 0),
                              maxLines: 1,
                            ),
                          ],
                        ],
                      ),
                    ),
                    if (caption != null) ...[
                      const SizedBox(height: Space.xs),
                      Text(
                        caption,
                        style: text.bodySmall?.copyWith(
                          color: negative && !hidden ? c.danger : null,
                          fontWeight: negative && !hidden ? FontWeight.w600 : null,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
          Wrap(
            spacing: Space.xs,
            children: [
              SmallLink(
                key: const ValueKey('home-basis'),
                label: tr('계산 기준'),
                onPressed: () => _showBasis(context, overview),
              ),
              if (available == 0 && !hidden) SmallLink(label: tr('잔액 확인'), onPressed: openWallets),
            ],
          ),
          const SizedBox(height: Space.xs),
          const _HomeActions(primaryExpense: true),
        ],
      ),
    );
  }
}

/// '계산 기준': 지금 쓸 수 있는 돈에 넣은 것과 넣지 않은 것.
void _showBasis(BuildContext context, PlanOverview overview) {
  final active = overview.wallets.where((w) => w.active).toList();
  final included = active.where((w) => w.currency == Currency.jpy && w.type.liquid).toList();
  final excluded = active.where((w) => !(w.currency == Currency.jpy && w.type.liquid)).toList();
  showAppSheet<void>(
    context,
    title: tr('계산 기준'),
    builder: (context) {
      final text = context.textStyles;
      Widget wallet(AccountBalance w) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(
          children: [
            Expanded(child: Text('${w.name} · ${w.type.label}', style: text.bodyMedium)),
            if (w.balanceUnset)
              Text(tr('잔액 미입력'), style: text.bodyMedium?.copyWith(color: context.colors.subInk))
            else
              MoneyText(w.balance, w.currency, style: text.bodyMedium),
          ],
        ),
      );
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(tr('은행·현금·전자지갑에 있는 엔화를 더해요.'), style: text.bodyMedium),
          ...included.map(wallet),
          const SizedBox(height: Space.m),
          Text(tr('보증금, 아직 안 낸 카드값, 원화 지갑은 넣지 않아요.'), style: text.bodyMedium),
          ...excluded.map(wallet),
          const SizedBox(height: Space.m),
          Text(tr('앞으로 받을 급여와 낼 학비도 넣지 않아요. 날짜별로 남는 돈은 재무계획에서 봐요.'), style: text.bodySmall),
          const SizedBox(height: Space.m),
          AppButton(
            label: tr('지갑 보기'),
            kind: AppButtonKind.neutral,
            expand: true,
            onPressed: () {
              Navigator.of(context).pop();
              openPage<void>(context, (_) => const WalletsPage());
            },
          ),
        ],
      );
    },
  );
}

/// 지출 기록(채운 버튼) · 수입 · 근무 · 환율. 글자를 크게 키우거나 칸이 좁으면 2×2로 나눈다.
class _HomeActions extends ConsumerWidget {
  const _HomeActions({required this.primaryExpense});

  /// 지갑이 있어 '지출 기록'이 이 영역의 주 행동일 때만 채운다(지갑이 없으면 '첫 지갑 추가'가 주 행동).
  final bool primaryExpense;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final today = ref.watch(todayProvider);
    final jobs = ref.watch(jobsProvider).value ?? const <Job>[];
    final actions = [
      _HomeAction(
        key: const ValueKey('quick-expense'),
        icon: Icons.east,
        label: tr('지출 기록'),
        semanticsLabel: tr('지출 기록'),
        primary: primaryExpense,
        onTap: () => openPage<void>(context, (_) => const EntryFormPage()),
      ),
      _HomeAction(
        key: const ValueKey('quick-income'),
        icon: Icons.south,
        label: tr('수입'),
        semanticsLabel: tr('수입 기록'),
        onTap: () => openPage<void>(context, (_) => const EntryFormPage(initialType: EntryType.income)),
      ),
      _HomeAction(
        key: const ValueKey('quick-shift'),
        icon: Icons.schedule_outlined,
        label: tr('근무'),
        semanticsLabel: jobs.isEmpty ? tr('근무처 추가') : tr('근무 기록'),
        onTap: () =>
            jobs.isEmpty ? openJobForm(context) : openPage<void>(context, (_) => ShiftFormPage(initialDate: today)),
      ),
      _HomeAction(
        key: const ValueKey('quick-fx'),
        icon: Icons.swap_horiz,
        label: tr('환율'),
        semanticsLabel: tr('환율 보기'),
        onTap: () => openPage<void>(context, (_) => const FxPage()),
      ),
    ];
    return LayoutBuilder(
      builder: (context, box) {
        final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
        if (box.maxWidth < 240 || scale >= 1.3) {
          return Column(
            children: [
              for (var row = 0; row < 2; row++)
                Row(
                  children: [
                    Expanded(child: actions[row * 2]),
                    const SizedBox(width: Space.xs),
                    Expanded(child: actions[row * 2 + 1]),
                  ],
                ),
            ],
          );
        }
        return IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(flex: 3, child: actions[0]),
              for (final a in actions.skip(1)) ...[const SizedBox(width: Space.xs), Expanded(flex: 2, child: a)],
            ],
          ),
        );
      },
    );
  }
}

class _HomeAction extends StatelessWidget {
  const _HomeAction({
    super.key,
    required this.icon,
    required this.label,
    required this.semanticsLabel,
    required this.onTap,
    this.primary = false,
  });

  final IconData icon;
  final String label;
  final String semanticsLabel;
  final VoidCallback onTap;
  final bool primary;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final fg = primary ? c.onBrand : Color.lerp(c.subInk, c.ink, 0.45)!;
    return Semantics(
      container: true,
      button: true,
      label: semanticsLabel,
      onTap: onTap,
      child: ExcludeSemantics(
        child: Material(
          color: primary ? c.brand : Colors.transparent,
          shape: smooth(Radii.control),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: Container(
              constraints: const BoxConstraints(minHeight: 64),
              padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 2),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(icon, size: 23, color: fg),
                  const SizedBox(height: 6),
                  Text(
                    label,
                    maxLines: 2,
                    textAlign: TextAlign.center,
                    style: context.textStyles.labelMedium?.copyWith(color: fg),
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

// ------------------------------------------------------------------ 바탕 위 구역

/// 흰 면 없이 바탕 위에 놓는 구역. 첫 구역이 아니면 위에 가는 선을 긋는다.
class _Section extends StatelessWidget {
  const _Section({super.key, required this.title, this.link, required this.first, required this.children});

  final String title;
  final Widget? link;
  final bool first;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Container(
      padding: EdgeInsets.fromLTRB(Space.xs, first ? Space.sm : Space.ml, Space.xs, Space.sm),
      decoration: first
          ? null
          : BoxDecoration(
              border: Border(top: BorderSide(color: sectionRule(c))),
            ),
      child: Semantics(
        container: true,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  flex: 3,
                  child: Semantics(
                    container: true,
                    header: true,
                    child: Text(title, style: context.textStyles.titleMedium),
                  ),
                ),
                if (link != null)
                  Flexible(
                    flex: 2,
                    child: Align(alignment: AlignmentDirectional.centerEnd, child: link),
                  ),
              ],
            ),
            const SizedBox(height: Space.xs),
            ...children,
          ],
        ),
      ),
    );
  }
}

/// 다가오는 일정. 학비가 있으면 학비에 맞춰 '학비 납부 전후'로, 없으면 가장 가까운 두 건에 맞춘다.
/// 보이는 일정은 최대 2건이고, 맞춘 날짜까지 생략한 일정은 '그 외 n건 포함'으로 알린다.
/// 그날 예상 잔액은 기존 예측(엔화 지갑 기준)으로만 계산하고, 엔화 지갑이 없으면 빠진 입력과 연결 버튼만 둔다.
class _UpcomingSection extends ConsumerWidget {
  const _UpcomingSection({
    required this.items,
    required this.overview,
    required this.status,
    required this.fx,
    required this.first,
  });

  final List<PlanItem> items;
  final PlanOverview overview;
  final AvailableStatus status;
  final FxView? fx;
  final bool first;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final text = context.textStyles;
    final hidden = ref.watch(hideAmountsProvider);
    final today = overview.asOf;
    final tuition = items.where((i) => i.kind == PlanKind.tuition).firstOrNull;
    final shown = tuition == null ? items.take(2).toList() : [if (items.first != tuition) items.first, tuition];
    final anchor = tuition ?? shown.last;
    final others = items.where((i) => !i.dueDate.isAfter(anchor.dueDate)).length - shown.length;
    final when = anchor.dueDate.isBefore(today) ? today : anchor.dueDate;
    final after = status.ready ? overview.forecast.balanceOn(when) : null;
    // 실제로 처음 모자라는 날(맞춘 날짜 뒤일 수도 있다). 기존 경고를 설정 아래로 숨기지 않는다.
    final shortDate = status.ready ? overview.forecast.firstShortDate : null;
    final per100 = fx?.latest?.per100;
    final quote = fx?.quote ?? Currency.krw;
    final rule = BorderSide(color: sectionRule(c));

    Widget event(PlanItem item) {
      final overdue = item.dueDate.isBefore(today);
      final amount = item.signedRemaining;
      return InkWell(
        key: ValueKey('home-event-${item.occurrenceId}'),
        onTap: () => goToTab(ref, TabId.plan),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: minTouch),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: Space.s),
            child: Row(
              children: [
                SizedBox(
                  width: 54,
                  child: Text(
                    fmtShortDate(item.dueDate),
                    semanticsLabel: fmtDate(item.dueDate, weekday: false),
                    style: text.bodySmall?.merge(numberStyle).copyWith(color: overdue ? c.warnInk : null),
                  ),
                ),
                Expanded(
                  child: Text(
                    overdue ? tr('{title} · 날짜 지남', {'title': item.title}) : item.title,
                    style: text.bodyLarge?.copyWith(fontWeight: FontWeight.w500),
                  ),
                ),
                const SizedBox(width: Space.s),
                MoneyText(
                  amount,
                  Currency.jpy,
                  signed: true,
                  style: rowAmountStyle.copyWith(color: amount > 0 ? c.income : c.ink),
                ),
              ],
            ),
          ),
        ),
      );
    }

    final Widget result = after == null
        ? Column(
            key: const ValueKey('home-after-missing'),
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(tr('엔화 지갑이 있어야 그날 남는 돈을 계산해요.'), style: text.bodySmall),
              AppButton(
                label: tr('엔화 지갑 추가'),
                icon: Icons.add,
                kind: AppButtonKind.inline,
                onPressed: () => openWalletForm(context),
              ),
            ],
          )
        : Row(
            key: const ValueKey('home-after'),
            children: [
              Expanded(
                child: Text(
                  tuition != null
                      ? tr('{date} 학비 납부 후 예상', {'date': fmtShortDate(anchor.dueDate)})
                      : tr('{date} {title} 후 예상', {'date': fmtShortDate(anchor.dueDate), 'title': anchor.title}),
                  style: text.bodySmall?.copyWith(fontWeight: FontWeight.w600),
                ),
              ),
              const SizedBox(width: Space.s),
              MoneyText(after, Currency.jpy, style: amountMediumStyle.copyWith(color: after < 0 ? c.danger : c.ink)),
            ],
          );

    final shortAmount = shortDate == null ? null : -overview.forecast.balanceOn(shortDate);
    final needed = shortAmount == null || hidden || per100 == null ? null : quoteToBuyJpy(shortAmount, per100, quote);

    return _Section(
      key: const ValueKey('home-upcoming'),
      first: first,
      title: tuition != null ? tr('학비 납부 전후') : tr('다가오는 일정'),
      link: SmallLink(label: tr('일정 전체 보기'), onPressed: () => goToTab(ref, TabId.plan)),
      children: [
        ...shown.map(event),
        Container(
          margin: const EdgeInsets.only(top: Space.xs),
          padding: const EdgeInsets.only(top: Space.sm),
          decoration: BoxDecoration(border: Border(top: rule)),
          child: result,
        ),
        if (others > 0) ...[
          const SizedBox(height: Space.xs),
          Text(tr('그 외 {n}건 포함', {'n': others}), style: text.bodySmall),
        ],
        if (shortDate != null && shortAmount != null && shortAmount > 0) ...[
          const SizedBox(height: Space.sm),
          StatusNote(
            key: const ValueKey('home-shortfall'),
            plain: true,
            tone: Tone.danger,
            icon: Icons.warning_amber_rounded,
            // 금액을 숨기면 문장 속 숫자도 가린다.
            title: tr('{date}에 {amount}이 부족할 수 있어요', {
              'date': fmtDate(shortDate, today: today, weekday: false),
              'amount': hidden ? maskedMoney(Currency.jpy) : formatMoney(shortAmount, Currency.jpy),
            }),
            body: needed == null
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

/// 이번 달 지출: 예산을 정했으면 사용액 / 예산과 막대 하나. 정하지 않았으면 지출액과 '예산 정하기'만.
class _MonthSection extends ConsumerWidget {
  const _MonthSection({required this.today, required this.first});

  final LocalDate today;
  final bool first;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final text = context.textStyles;
    final month = today.firstOfMonth;
    final report = ref.watch(periodReportProvider((month, month.addMonthsClamped(1)))).value;
    if (report == null) return const SizedBox.shrink();
    // 지난달과는 같은 날짜까지 비교한다(지난달이 짧으면 그 달 끝까지). 기록이 있을 때만.
    final soFar = ref.watch(periodReportProvider((month, today.addDays(1)))).value;
    final lastStart = month.addMonthsClamped(-1);
    final lastEnd = lastStart.addDays(today.day).isAfter(month) ? month : lastStart.addDays(today.day);
    final last = ref.watch(periodReportProvider((lastStart, lastEnd))).value;
    final hidden = ref.watch(hideAmountsProvider);
    String money(int v) => hidden ? maskedMoney(Currency.jpy) : formatMoney(v, Currency.jpy);

    final budget = report.budgetTotal;
    final spent = report.budgets.keys.fold(0, (s, cat) => s + (report.expenses[cat] ?? 0));
    final over = budget > 0 && spent > budget;
    final near = budget > 0 && !over && spent * 10 >= budget * 8;

    String? comparison;
    if (!hidden && soFar != null && last != null && (soFar.expenseTotal > 0 || last.expenseTotal > 0)) {
      final diff = soFar.expenseTotal - last.expenseTotal;
      comparison = diff == 0
          ? tr('지난달 같은 날까지와 똑같이 썼어요')
          : diff > 0
          ? tr('지난달 같은 날까지보다 {amount} 더 썼어요', {'amount': money(diff)})
          : tr('지난달 같은 날까지보다 {amount} 덜 썼어요', {'amount': money(-diff)});
    }

    return _Section(
      key: const ValueKey('home-month'),
      first: first,
      title: tr('{month} 지출', {'month': fmtMonthName(month)}),
      link: SmallLink(label: tr('가계부'), semanticsLabel: tr('가계부 열기'), onPressed: () => goToTab(ref, TabId.ledger)),
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Expanded(
              child: MoneyText(report.expenseTotal, Currency.jpy, style: amountStyle.copyWith(color: c.ink)),
            ),
            if (budget > 0)
              Text(tr('예산 {amount}', {'amount': money(budget)}), style: text.bodySmall?.merge(numberStyle)),
          ],
        ),
        if (budget > 0 && !hidden) ...[
          const SizedBox(height: Space.sm),
          AppProgressBar(
            value: spent / budget,
            height: 7,
            tone: over ? Tone.danger : (near ? Tone.warn : Tone.ok),
            semanticsLabel: tr('예산'),
            semanticsValue: '${money(spent)} / ${money(budget)}',
          ),
          const SizedBox(height: Space.s),
          Row(
            children: [
              if (over) ...[Icon(Icons.warning_amber_rounded, size: 16, color: c.danger), const SizedBox(width: 4)],
              Expanded(
                child: Text(
                  over
                      ? tr('{amount} 넘었어요', {'amount': money(spent - budget)})
                      : tr('{amount} 남았어요', {'amount': money(budget - spent)}),
                  style: text.bodySmall?.copyWith(
                    color: over ? c.danger : (near ? c.warnInk : null),
                    fontWeight: over || near ? FontWeight.w600 : null,
                  ),
                ),
              ),
              Text(
                formatPercent(Rational.of(spent, budget)),
                style: text.bodySmall?.merge(numberStyle).copyWith(fontWeight: FontWeight.w700),
              ),
            ],
          ),
        ] else if (budget <= 0)
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: AppButton(
              key: const ValueKey('home-set-budget'),
              label: tr('예산 정하기'),
              icon: Icons.add,
              kind: AppButtonKind.inline,
              onPressed: () => openBudgetPage(context),
            ),
          ),
        if (comparison != null) ...[const SizedBox(height: Space.xs), Text(comparison, style: text.bodySmall)],
      ],
    );
  }
}

/// 최근 거래 세 건(취소한 거래·시작 잔액은 빼고). 없으면 구역을 두지 않는다.
class _RecentSection extends ConsumerWidget {
  const _RecentSection({required this.today, required this.first});

  final LocalDate today;
  final bool first;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ledger = ref.watch(monthLedgerProvider(today.firstOfMonth)).value;
    if (ledger == null) return const SizedBox.shrink();
    final recent =
        ledger.entries
            .where((e) => !e.isReversed && e.kind != EntryKind.reversal && e.kind != EntryKind.opening)
            .toList()
          ..sort((a, b) {
            final byDate = b.eventDate.compareTo(a.eventDate);
            return byDate != 0 ? byDate : b.createdAtMs.compareTo(a.createdAtMs);
          });
    if (recent.isEmpty) return const SizedBox.shrink();
    final shown = recent.take(3).toList();
    return _Section(
      key: const ValueKey('home-recent'),
      first: first,
      title: tr('최근 거래'),
      link: SmallLink(label: tr('거래 전체 보기'), onPressed: () => goToTab(ref, TabId.ledger)),
      children: [
        for (var i = 0; i < shown.length; i++)
          LedgerEntryRow(entry: shown[i], today: today, showDate: true, divider: i < shown.length - 1),
      ],
    );
  }
}

typedef _SetupSpec = ({Key key, IconData icon, String title, String subtitle, VoidCallback onTap});

/// 아직 넣지 않은 선택 설정(예산·학비·급여일)을 짧은 행으로 모은다. 넣은 항목은 빠진다.
class _SetupSection extends ConsumerWidget {
  const _SetupSection({required this.overview, required this.status, required this.first});

  final PlanOverview overview;
  final AvailableStatus status;
  final bool first;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final budgets = ref.watch(budgetsProvider).value;
    final jobs = ref.watch(jobsProvider).value;
    if (budgets == null || jobs == null) return const SizedBox.shrink();
    final withPayDay = jobs.where((j) => j.payDay != null).toList();
    final rows = <_SetupSpec>[
      // 지갑이 있으면 이번 달 지출 구역에 '예산 정하기'가 있으므로 여기서는 빼고 한 곳에만 둔다.
      if (budgets.isEmpty && status.kind == AvailableKind.noWallet)
        (
          key: const ValueKey('home-setup-budget'),
          icon: Icons.donut_large_outlined,
          title: tr('월 예산'),
          subtitle: tr('정하면 이번 달 남은 예산을 보여 줘요'),
          onTap: () => openBudgetPage(context),
        ),
      if (overview.nextTuition == null)
        (
          key: const ValueKey('home-setup-tuition'),
          icon: Icons.school_outlined,
          title: tr('학비 납부일'),
          subtitle: tr('넣으면 납부 후 남는 돈을 계산해요'),
          onTap: () => openPlanForm(context, kind: PlanKind.tuition),
        ),
      if (overview.nextSalary == null)
        (
          key: const ValueKey('home-setup-payday'),
          icon: Icons.payments_outlined,
          title: tr('급여일'),
          subtitle: withPayDay.isEmpty
              ? tr('급여일 미등록')
              : tr('{job} 매달 {day} · 금액을 넣으면 예측에 들어가요', {
                  'job': withPayDay.first.name,
                  'day': dayOfMonthLabel(withPayDay.first.payDay!),
                }),
          onTap: () => withPayDay.isEmpty
              ? goToTab(ref, TabId.work)
              : openPlanForm(context, kind: PlanKind.salary, job: withPayDay.first),
        ),
    ];
    if (rows.isEmpty) return const SizedBox.shrink();
    return _Section(
      key: const ValueKey('home-setup'),
      first: first,
      title: tr('필요할 때 설정해요'),
      children: [
        for (final (i, r) in rows.indexed)
          RowItem(
            key: r.key,
            leading: _glanceIcon(context, r.icon),
            title: r.title,
            subtitle: r.subtitle,
            onTap: r.onTap,
            divider: i < rows.length - 1,
          ),
      ],
    );
  }
}

class _GlanceSection extends StatelessWidget {
  const _GlanceSection({required this.overview, required this.status, required this.today, required this.fx});

  final PlanOverview overview;
  final AvailableStatus status;
  final LocalDate today;
  final FxView? fx;

  @override
  Widget build(BuildContext context) {
    final noWallet = status.kind == AvailableKind.noWallet;
    return _Section(
      key: const ValueKey('home-glance'),
      first: false,
      title: tr('한눈에 보기'),
      children: [
        _FxRow(fx: fx),
        _WeekRow(today: today),
        for (final entry in overview.foreignLiquid.entries)
          RowItem(
            leading: _glanceIcon(context, Icons.account_balance_wallet_outlined),
            title: tr('{currency} 지갑', {'currency': entry.key == Currency.krw ? tr('원화') : entry.key.code}),
            subtitle: tr('환전 전이라 엔화 예측에는 넣지 않아요'),
            trailing: MoneyText(entry.value, entry.key),
            onTap: () => openPage<void>(context, (_) => const WalletsPage()),
          ),
        if (noWallet)
          RowItem(
            leading: _glanceIcon(context, Icons.restore_outlined),
            title: tr('백업·복원'),
            subtitle: tr('기록 이어서 쓰기'),
            onTap: () => openBackupPage(context),
            divider: false,
          )
        else
          _NetWorthRow(overview: overview),
      ],
    );
  }
}

Widget _glanceIcon(BuildContext context, IconData icon) =>
    ExcludeSemantics(child: Icon(icon, size: 22, color: context.colors.subInk));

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
      leading: _glanceIcon(context, Icons.schedule_outlined),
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
      leading: _glanceIcon(context, Icons.swap_horiz),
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
          leading: _glanceIcon(context, Icons.account_balance_outlined),
          title: tr('순자산'),
          subtitle: summary.unset.isNotEmpty
              ? tr('잔액 미입력 지갑 {count}개는 빼고 계산해요', {'count': summary.unset.length})
              : others.isEmpty
              ? tr('자산 − 부채 · 펼치면 통화별')
              : tr('엔화 · 원화는 따로 표시(환산하지 않음)'),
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
            padding: const EdgeInsets.only(bottom: Space.sm, left: 34),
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
