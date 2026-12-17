import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/database.dart';
import '../../data/ledger_repository.dart';
import '../../data/plan_repository.dart';
import '../../domain/available.dart';
import '../../domain/forecast.dart';
import '../../domain/ledger.dart';
import '../../domain/local_date.dart';
import '../../domain/money.dart';
import '../../domain/scenario.dart';
import '../../i18n/i18n.dart';
import '../../state/providers.dart';
import '../format.dart';
import '../layout.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/detail_pane.dart';
import '../widgets/fields.dart';
import 'living_cost_section.dart';
import 'plan_form_page.dart';
import 'plan_outlook.dart';
import 'scenario_text.dart';
import 'wallets_page.dart';

/// 재무계획: 최소 추가 필요액 → 날짜별 잔액 → 예정 목록(실제 전환).
class PlanPage extends ConsumerWidget {
  const PlanPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final overview = ref.watch(overviewProvider);
    final today = ref.watch(todayProvider);
    return SafeArea(
      child: LayoutBuilder(
        builder: (context, frame) => ListView(
          key: const PageStorageKey('plan'),
          padding: framePadding(frame.maxWidth, Frame.body, bottom: 96),
          children: [
            AsyncBody<PlanOverview>(
              value: overview,
              builder: (o) => _PlanBody(overview: o, today: today),
            ),
            const LivingCostSection(),
          ],
        ),
      ),
    );
  }
}

/// 재무계획 탭의 + 버튼.
class PlanFab extends StatelessWidget {
  const PlanFab({super.key});

  @override
  Widget build(BuildContext context) {
    return FloatingActionButton.extended(
      heroTag: 'plan-fab',
      onPressed: () => openPlanForm(context),
      icon: const Icon(Icons.add),
      label: Text(tr('예정 추가')),
    );
  }
}

class _PlanBody extends ConsumerWidget {
  const _PlanBody({required this.overview, required this.today});

  final PlanOverview overview;
  final LocalDate today;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final f = overview.forecast;
    final per100 = ref.watch(fxViewProvider).value?.latest?.per100;
    final topUp = f.requiredTopUp;
    final firstShort = f.firstShortDate;
    final hidden = ref.watch(hideAmountsProvider);
    final status = AvailableStatus.of(overview.wallets);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PageHeader(
          title: tr('재무계획'),
          overline: f.days.isEmpty
              ? tr('아직 넣은 예정이 없어요')
              : tr('오늘부터 {date}까지 예상', {'date': fmtDate(f.horizonEnd, today: today, weekday: false)}),
        ),
        // 지금 쓸 수 있는 돈: 홈과 같은 판정(지갑 없음·엔화 지갑 필요·잔액 미입력·금액).
        PlanAvailable(status: status),
        // 예측 금액은 계산에 필요한 엔화 지갑이 있을 때만 보여 준다.
        if (status.ready) ...[
          const SizedBox(height: Space.m),
          if (topUp > 0)
            HeroCard(
              key: const ValueKey('plan-topup'),
              label: tr('모자라는 돈'),
              minor: topUp,
              currency: Currency.jpy,
              // 홈의 '다가오는 일'과 같은 표시: 색만이 아니라 아이콘·글자로도 알린다.
              trailing: StatusChip(tr('모자라요'), tone: Tone.danger, icon: Icons.warning_amber_rounded),
              caption: _reason(f, today, hidden),
              footer: switch (per100 == null || hidden ? null : krwToCover(f, (_) => per100)) {
                final krw? => Text(
                  tr('원화로는 약 {krw} · 100엔 {rate} 기준, 환전 수수료 제외', {
                    'krw': formatMoneyWords(krw, Currency.krw),
                    'rate': fmtRate(per100!),
                  }),
                  style: context.textStyles.bodySmall,
                ),
                null => null,
              },
            )
          // 부족한 날이 없으면 큰 숫자를 하나 더 두지 않고 한 줄로 알린다(맨 위 숫자는 지금 쓸 수 있는 돈 하나).
          else if (f.days.isNotEmpty)
            StatusNote(
              key: const ValueKey('plan-lowest'),
              tone: Tone.ok,
              icon: Icons.check_circle_outline,
              title: tr('넣어 둔 예정대로라면 부족한 날이 없어요.'),
              body: tr('가장 적을 때 {amount} · {date}', {
                'amount': hidden ? maskedMoney(Currency.jpy) : formatMoney(f.minEndBalance, Currency.jpy),
                'date': fmtDate(f.minEndDate ?? today, today: today, weekday: false),
              }),
            ),
          if (f.intradayOnlyShortDates.isNotEmpty) ...[
            const SizedBox(height: Space.m),
            StatusNote(
              tone: Tone.warn,
              icon: Icons.swap_vert,
              title: tr('같은 날 순서에 따라 잠깐 부족할 수 있어요'),
              body: tr('{dates}: 입금보다 지출이 먼저 나가면 그날 중 잔액이 0 아래로 내려가요. 하루가 끝날 때 잔액은 부족하지 않아요.', {
                'dates': f.intradayOnlyShortDates.map((d) => fmtDate(d, today: today)).join(', '),
              }),
            ),
          ],
        ],
        SectionTitle(tr('다가오는 일정')),
        if (overview.openItems.isEmpty)
          EmptyState(
            dense: true,
            icon: Icons.event_note_outlined,
            title: tr('등록된 예정이 없어요'),
            body: tr('아래 예정 추가에서 학비 납부일과 급여일을 넣어 보세요.'),
          )
        else
          RowCard(
            children: [
              for (final (i, item) in overview.openItems.indexed)
                RowItem(
                  key: ValueKey('plan-item-${item.occurrenceId}'),
                  title: item.title,
                  subtitle: [
                    item.kind.label,
                    fmtDate(item.dueDate, today: today),
                    if (item.recurring) tr('{n}/{total}회', {'n': item.ordinal, 'total': item.repeatCount}),
                    if (item.matched > 0)
                      tr('{expected} 중 {matched} 처리했어요', {
                        'expected': hidden ? tr('숨김') : formatMoney(item.expected, item.currency),
                        'matched': hidden ? tr('일부') : formatMoney(item.matched, item.currency),
                      }),
                  ].join(' · '),
                  badges: [
                    if (item.dueDate.isBefore(today)) StatusChip(tr('날짜 지남'), tone: Tone.warn, icon: Icons.schedule),
                  ],
                  trailing: Money(item.signedRemaining, item.currency, signed: true),
                  onTap: () => _itemActions(context, ref, item),
                  divider: i < overview.openItems.length - 1,
                ),
            ],
          ),
        if (status.ready) ...[
          SectionTitle(tr('날짜별 예상 잔액')),
          RowCard(
            children: [
              RowItem(
                title: tr('오늘 · {date}', {'date': fmtDate(today)}),
                subtitle: tr('지금 쓸 수 있는 돈'),
                trailing: Money(f.startBalance, Currency.jpy),
                divider: f.days.isNotEmpty,
              ),
              for (final (i, day) in f.days.indexed)
                RowItem(
                  key: ValueKey('plan-day-${day.date.toIso()}'),
                  title: fmtDate(day.date, today: today),
                  subtitle: [
                    for (final e in day.events)
                      '${e.overdue ? '(${tr('날짜 지남')}) ' : ''}${e.label} ${hidden ? '' : formatMoney(e.signedMinor, Currency.jpy, signed: true)}',
                  ].join('\n'),
                  badges: [
                    if (day.endBalance < 0)
                      StatusChip(tr('모자라요'), tone: Tone.danger, icon: Icons.warning_amber_rounded),
                    if (firstShort == day.date) StatusChip(tr('처음 부족한 날'), tone: Tone.danger),
                  ],
                  trailing: Money(day.endBalance, Currency.jpy),
                  divider: i < f.days.length - 1,
                ),
            ],
          ),
          BalanceOutlook(key: const ValueKey('plan-outlook'), overview: overview, today: today),
        ],
        if (f.notes.isNotEmpty) ...[
          SectionTitle(tr('재무계획에 넣지 않은 것')),
          for (final n in f.notes)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Padding(padding: EdgeInsets.only(top: 2, right: 8), child: Icon(Icons.info_outline, size: 18)),
                  Expanded(child: Text(n, style: Theme.of(context).textTheme.bodyMedium)),
                ],
              ),
            ),
        ],
        if (overview.settledItems.isNotEmpty)
          ExpansionTile(
            // 펼침 상태를 목록 스크롤 위치(PageStorageKey('plan'))와 다른 자리에 저장한다.
            key: const PageStorageKey<String>('plan-settled'),
            tilePadding: EdgeInsets.zero,
            title: Text(tr('처리한 예정 {n}건', {'n': overview.settledItems.length})),
            children: [
              for (final item in overview.settledItems)
                RowItem(
                  title: item.title,
                  subtitle: item.cancelled
                      ? tr('{kind} · {date} · 일부만 처리하고 뺐어요', {
                          'kind': item.kind.label,
                          'date': fmtDate(item.dueDate, today: today),
                        })
                      : item.kind.inflow
                      ? tr('{kind} · {date} · 받았어요', {
                          'kind': item.kind.label,
                          'date': fmtDate(item.dueDate, today: today),
                        })
                      : tr('{kind} · {date} · 냈어요', {
                          'kind': item.kind.label,
                          'date': fmtDate(item.dueDate, today: today),
                        }),
                  trailing: Money(item.matched, item.currency),
                ),
            ],
          ),
      ],
    );
  }

  String _reason(ForecastResult f, LocalDate today, bool hidden) {
    final short = f.firstShortDate!;
    final cause = mainOutflowOn(f, short);
    final deficit = -f.balanceOn(short);
    final base = shortfallSentence(
      date: fmtDate(short, today: today, weekday: false),
      amount: hidden ? maskedMoney(Currency.jpy) : formatMoneyWords(deficit, Currency.jpy),
      cause: cause?.label,
      source: cause?.source,
    );
    final nextIn = f.days
        .where((d) => d.date.isAfter(short) && d.inflow > 0)
        .map((d) => d.events.firstWhere((e) => e.signedMinor > 0))
        .firstOrNull;
    if (nextIn == null) return tr('{base} 그 뒤로 들어올 돈이 없어요.', {'base': base});
    return tr('{base} {income}{josa} {n}일 뒤({date})에 들어와요.', {
      'base': base,
      'income': nextIn.label,
      'josa': josa(nextIn.label, '은', '는'),
      'n': nextIn.date.daysSince(short),
      'date': fmtDate(nextIn.date, today: today, weekday: false),
    });
  }

  Future<void> _itemActions(BuildContext context, WidgetRef ref, PlanItem item) async {
    final action = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: Icon(item.kind.inflow ? Icons.savings_outlined : Icons.payments_outlined),
              title: Text(item.kind.inflow ? tr('받았어요') : tr('냈어요')),
              subtitle: Text(tr('실제 거래로 기록하고 예정에서 빼요')),
              onTap: () => Navigator.of(context).pop('settle'),
            ),
            if (item.recurring) ...[
              ListTile(
                key: const ValueKey('plan-skip-one'),
                leading: const Icon(Icons.event_busy_outlined),
                title: Text(tr('이번 회차만 빼기')),
                subtitle: Text(tr('{date} 한 번만 재무계획에서 빠져요', {'date': fmtDate(item.dueDate, weekday: false)})),
                onTap: () => Navigator.of(context).pop('skip'),
              ),
              ListTile(
                key: const ValueKey('plan-skip-rest'),
                leading: const Icon(Icons.event_repeat_outlined),
                title: Text(tr('이번 회차부터 모두 빼기')),
                subtitle: Text(tr('{n}/{total}회부터 끝까지 재무계획에서 빠져요', {'n': item.ordinal, 'total': item.repeatCount})),
                onTap: () => Navigator.of(context).pop('skipRest'),
              ),
            ] else
              ListTile(
                leading: const Icon(Icons.event_busy_outlined),
                title: Text(tr('예정 취소')),
                subtitle: Text(tr('재무계획에서 빠져요. 이미 처리한 거래는 그대로예요')),
                onTap: () => Navigator.of(context).pop('cancel'),
              ),
          ],
        ),
      ),
    );
    if (!context.mounted || action == null) return;
    if (action == 'settle') {
      await showSettleSheet(context, item);
    } else if (action == 'skip' || action == 'skipRest') {
      final rest = action == 'skipRest';
      final ok = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(rest ? tr('남은 회차를 모두 뺄까요?') : tr('이번 회차를 뺄까요?')),
          content: Text(
            rest
                ? tr('{title} {date}부터 남은 예정이 재무계획에서 빠져요. 이미 처리한 거래는 그대로예요.', {
                    'title': item.title,
                    'date': fmtDate(item.dueDate, weekday: false),
                  })
                : tr('{title} {date} 예정이 재무계획에서 빠져요. 이미 처리한 거래는 그대로예요.', {
                    'title': item.title,
                    'date': fmtDate(item.dueDate, weekday: false),
                  }),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context, false), child: Text(tr('닫기'))),
            FilledButton(onPressed: () => Navigator.pop(context, true), child: Text(tr('빼기'))),
          ],
        ),
      );
      if (ok == true) {
        await ref.read(planRepoProvider).cancelOccurrence(item.occurrenceId, andLater: rest);
        ref.read(dataVersionProvider.notifier).bump();
      }
    } else if (action == 'cancel') {
      final ok = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(tr('예정을 취소할까요?')),
          content: Text(tr('{title} 예정이 재무계획에서 빠져요.', {'title': item.title})),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context, false), child: Text(tr('닫기'))),
            FilledButton(onPressed: () => Navigator.pop(context, true), child: Text(tr('예정 취소'))),
          ],
        ),
      );
      if (ok == true) {
        await ref.read(planRepoProvider).cancelPlan(item.planId);
        ref.read(dataVersionProvider.notifier).bump();
      }
    }
  }
}

/// 예정 → 실제 전환 시트.
Future<void> showSettleSheet(BuildContext context, PlanItem item) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  showDragHandle: true,
  builder: (context) => Padding(
    padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
    child: _SettleForm(item: item),
  ),
);

class _SettleForm extends ConsumerStatefulWidget {
  const _SettleForm({required this.item});

  final PlanItem item;

  @override
  ConsumerState<_SettleForm> createState() => _SettleFormState();
}

class _SettleFormState extends ConsumerState<_SettleForm> {
  final _key = newId();
  late final _amount = TextEditingController(text: formatNumber(widget.item.remaining, widget.item.currency));
  late LocalDate _date;
  String? _accountId;
  String? _error;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    final today = ref.read(todayProvider);
    _date = widget.item.dueDate.isAfter(today) ? today : widget.item.dueDate;
  }

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final parsed = parseAmountInput(_amount.text, widget.item.currency);
    if (!parsed.isOk) return setState(() => _error = parsed.error);
    if (_accountId == null) return setState(() => _error = tr('지갑을 골라 주세요'));
    setState(() {
      _busy = true;
      _error = null;
    });
    final result = await ref
        .read(planRepoProvider)
        .settle(
          occurrenceId: widget.item.occurrenceId,
          accountId: _accountId!,
          amount: parsed.minor!,
          date: _date,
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
          tr('실제 거래로 바꿨어요. 예정에서 {amount}이 빠졌어요', {'amount': formatMoney(parsed.minor!, widget.item.currency)}),
        );
      case PostInvalid(:final message):
        setState(() => _error = message);
      case PostConflict(:final message):
        setState(() => _error = message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final today = ref.watch(todayProvider);
    final wallets = (ref.watch(walletsProvider).value ?? const <AccountBalance>[])
        .where(
          (w) =>
              w.active && w.currency == item.currency && (item.kind.inflow ? w.type.kind == AccountKind.asset : true),
        )
        .toList();
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(Space.side, 0, Space.side, Space.m),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(item.kind.inflow ? tr('받은 돈 기록하기') : tr('낸 돈 기록하기'), style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 4),
            Text(
              tr('{title} · 남은 금액 {amount}', {
                'title': item.title,
                'amount': formatMoney(item.remaining, item.currency),
              }),
            ),
            const SizedBox(height: Space.m),
            Picker<String>(
              label: item.kind.inflow ? tr('받은 지갑') : tr('낸 지갑·카드'),
              value: _accountId,
              items: [for (final w in wallets) (w.id, '${w.name} · ${w.type.label}')],
              onChanged: (v) => setState(() => _accountId = v),
              helperText: wallets.isEmpty ? tr('{code} 지갑이 없어요. 지갑을 먼저 추가해 주세요.', {'code': item.currency.code}) : null,
            ),
            const SizedBox(height: Space.m),
            AmountField(
              fieldKey: const ValueKey('settle-amount'),
              controller: _amount,
              currency: item.currency,
              label: tr('실제 금액'),
              helperText: tr('일부만 냈다면 낸 금액만 넣어 주세요. 나머지는 예정에 남아요.'),
            ),
            const SizedBox(height: Space.m),
            DateField(
              label: tr('실제 날짜'),
              value: _date,
              today: today,
              last: today,
              onChanged: (d) => setState(() => _date = d),
            ),
            if (_error != null) ...[
              const SizedBox(height: Space.m),
              StatusNote(tone: Tone.warn, icon: Icons.error_outline, title: tr('저장하지 못했어요'), body: _error),
            ],
            const SizedBox(height: Space.m),
            SaveButton(label: tr('저장'), busy: _busy, onPressed: _save),
          ],
        ),
      ),
    );
  }
}

/// 재무계획 맨 위의 지금 쓸 수 있는 돈. 홈과 같은 [AvailableStatus]를 쓴다.
class PlanAvailable extends StatelessWidget {
  const PlanAvailable({super.key, required this.status});

  final AvailableStatus status;

  @override
  Widget build(BuildContext context) {
    if (status.ready) {
      return HeroCard(
        key: const ValueKey('plan-available'),
        label: tr('지금 쓸 수 있는 돈'),
        minor: status.jpy,
        currency: Currency.jpy,
        caption: tr('은행·현금·전자지갑에 있는 엔화를 더해요.'),
        onTap: () => openPage<void>(context, (_) => const WalletsPage()),
      );
    }
    if (status.kind == AvailableKind.needsBalance) {
      return AppCard(
        key: const ValueKey('plan-available'),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(tr('지금 쓸 수 있는 돈'), style: context.textStyles.bodySmall?.copyWith(fontWeight: FontWeight.w600)),
            const SizedBox(height: Space.s),
            Semantics(
              container: true,
              header: true,
              child: Text(tr('잔액을 알려주세요'), style: context.textStyles.headlineSmall),
            ),
            const SizedBox(height: Space.xs),
            Text(unsetBalanceBody(status.unset), style: context.textStyles.bodySmall),
            const SizedBox(height: Space.m),
            AppButton(
              key: const ValueKey('plan-set-balance'),
              label: tr('잔액 입력'),
              icon: Icons.edit_outlined,
              kind: AppButtonKind.tonal,
              expand: true,
              onPressed: () => openBalanceForm(context, status.unset.first),
            ),
          ],
        ),
      );
    }
    final noWallet = status.kind == AvailableKind.noWallet;
    return AppCard(
      key: const ValueKey('plan-available'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(tr('지금 쓸 수 있는 돈'), style: context.textStyles.bodySmall?.copyWith(fontWeight: FontWeight.w600)),
          const SizedBox(height: Space.s),
          Semantics(
            container: true,
            header: true,
            child: Text(noWallet ? tr('엔화 지갑이 없어요') : tr('엔화 지갑이 필요해요'), style: context.textStyles.headlineSmall),
          ),
          const SizedBox(height: Space.xs),
          Text(tr('엔화 지갑이 있어야 그날 남는 돈을 계산해요.'), style: context.textStyles.bodySmall),
          const SizedBox(height: Space.m),
          AppButton(
            label: noWallet ? tr('첫 지갑 추가') : tr('엔화 지갑 추가'),
            icon: Icons.add,
            kind: AppButtonKind.tonal,
            expand: true,
            onPressed: () => openWalletForm(context),
          ),
        ],
      ),
    );
  }
}
