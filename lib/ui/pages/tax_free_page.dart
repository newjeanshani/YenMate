import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/database.dart';
import '../../data/ledger_repository.dart';
import '../../domain/ledger.dart';
import '../../domain/local_date.dart';
import '../../domain/money.dart';
import '../../domain/rules.dart';
import '../../domain/travel.dart';
import '../../state/providers.dart';
import '../format.dart';
import '../i18n.dart';
import '../layout.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/fields.dart';
import '../widgets/detail_pane.dart';
import 'tax_page.dart' show RuleRow;
import 'trip_form_page.dart';

/// 면세: 돌려받을 세금 → 가게별 5,000엔 기준 → 받는 법 → 기준(출처).
class TaxFreePage extends ConsumerWidget {
  const TaxFreePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final view = ref.watch(travelViewProvider);
    return SafeArea(
      child: LayoutBuilder(
        builder: (context, frame) => ListView(
          key: const PageStorageKey('tax-free'),
          padding: framePadding(frame.maxWidth, Frame.body, bottom: Space.xl),
          children: [
            PageHeader(title: tr('면세'), overline: view.value?.trip?.title ?? tr('여행 일정이 없어요')),
            AsyncBody<TravelView>(
              value: view,
              builder: (v) => v.trip == null
                  ? StatusNote(
                      icon: Icons.luggage_outlined,
                      title: tr('여행 일정을 먼저 넣어 주세요'),
                      body: tr('면세 기록은 여행별로 모아요.'),
                      action: AppButton(
                        label: tr('여행 만들기'),
                        icon: Icons.add,
                        onPressed: () => openPage<void>(context, (_) => const TripFormPage()),
                      ),
                    )
                  : _TaxFreeBody(view: v),
            ),
            SectionTitle(tr('면세 받는 법')),
            const _HowTo(),
            const SizedBox(height: Space.l),
            Builder(
              builder: (context) {
                final rules = rulesIn(RuleArea.travel).toList();
                return Disclosure(
                  key: const ValueKey('tax-free-rules'),
                  title: tr('계산 기준'),
                  subtitle: tr('어떤 규칙과 공식 자료로 계산했는지 볼 수 있어요'),
                  children: [for (final (i, rule) in rules.indexed) RuleRow(rule, divider: i < rules.length - 1)],
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _TaxFreeBody extends StatelessWidget {
  const _TaxFreeBody({required this.view});

  final TravelView view;

  @override
  Widget build(BuildContext context) {
    final trip = view.trip!;
    final s = view.taxFree;
    final late = s.lateFor(trip.end);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        HeroCard(
          key: const ValueKey('taxfree-hero'),
          label: tr('돌려받을 수 있는 세금'),
          minor: s.refundableTax,
          currency: Currency.jpy,
          caption: s.groups.isEmpty
              ? tr('같은 가게에서 하루에 세금 빼고 5,000엔 이상 사면 면세가 돼요.')
              : tr('가게 {all}곳 중 {ok}곳이 기준을 넘었어요 · 가게·대행사 수수료 빼기 전', {
                  'all': s.groups.length,
                  'ok': s.qualifying.length,
                }),
        ),
        if (late.isNotEmpty) ...[
          const SizedBox(height: Space.s + 4),
          StatusNote(
            key: const ValueKey('taxfree-late'),
            tone: Tone.warn,
            icon: Icons.event_busy_outlined,
            title: tr('돌아오는 날이 출국 기한보다 늦어요'),
            body: tr('{stores}은 {date}까지 출국해야 세금을 돌려받아요.', {
              'stores': late.map((g) => g.store).join(', '),
              'date': fmtDate(late.first.leaveBy, today: view.today),
            }),
          ),
        ],
        const SizedBox(height: Space.m),
        AppButton(
          key: const ValueKey('add-taxfree'),
          label: tr('면세로 산 것 적기'),
          icon: Icons.add,
          expand: true,
          onPressed: () => openPage<void>(context, (_) => TaxFreeFormPage(trip: trip)),
        ),
        if (s.groups.isNotEmpty) ...[
          SectionTitle(tr('가게별')),
          RowCard(
            children: [
              for (final (i, g) in s.groups.indexed)
                _GroupRow(group: g, today: view.today, divider: i < s.groups.length - 1),
            ],
          ),
        ],
      ],
    );
  }
}

class _GroupRow extends ConsumerWidget {
  const _GroupRow({required this.group, required this.today, this.divider = true});

  final TaxFreeGroup group;
  final LocalDate today;
  final bool divider;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final g = group;
    return RowItem(
      key: ValueKey('taxfree-${g.date.toIso()}-${g.store}'),
      title: g.store,
      subtitle: tr('{date} · 세금 빼고 {without} · 세금 {tax}', {
        'date': fmtDate(g.date, today: today),
        'without': formatMoney(g.withoutTax, Currency.jpy),
        'tax': formatMoney(g.tax, Currency.jpy),
      }),
      badges: [
        g.meetsMinimum
            ? StatusChip(tr('면세 가능'), tone: Tone.ok, icon: Icons.check)
            : StatusChip(tr('{n} 더 사면 면세', {'n': formatMoney(g.shortBy, Currency.jpy)}), tone: Tone.warn),
        if (g.meetsMinimum) StatusChip(tr('{date}까지 출국', {'date': fmtDate(g.leaveBy, today: today, weekday: false)})),
      ],
      onTap: () => _showItems(context, ref),
      divider: divider,
    );
  }

  void _showItems(BuildContext context, WidgetRef ref) {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheet) => SafeArea(
        child: LayoutBuilder(
          builder: (context, frame) => ListView(
            shrinkWrap: true,
            padding: framePadding(frame.maxWidth, Frame.body, bottom: Space.l),
            children: [
              Text(group.store, style: Theme.of(sheet).textTheme.titleLarge),
              const SizedBox(height: Space.s),
              for (final p in group.items)
                RowItem(
                  title: formatMoney(p.priceWithTax, Currency.jpy),
                  subtitle: tr('{rate}% · 세금 {tax}{memo}', {
                    'rate': p.rate.percent,
                    'tax': formatMoney(p.tax, Currency.jpy),
                    'memo': p.memo.isEmpty ? '' : ' · ${p.memo}',
                  }),
                  trailing: IconButton(
                    key: ValueKey('taxfree-delete-${p.id}'),
                    tooltip: tr('지우기'),
                    icon: const Icon(Icons.delete_outline),
                    onPressed: () async {
                      await ref.read(tripRepoProvider).deleteTaxFreePurchase(p.id);
                      ref.read(dataVersionProvider.notifier).bump();
                      if (sheet.mounted) Navigator.of(sheet).pop();
                      if (context.mounted) {
                        showMessage(context, tr('면세 기록을 지웠어요. 가계부 지출은 가계부에서 따로 취소해요.'));
                      }
                    },
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _HowTo extends StatelessWidget {
  const _HowTo();

  @override
  Widget build(BuildContext context) {
    Widget gap() => const SizedBox(height: Space.s);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        StatusNote(
          icon: Icons.badge_outlined,
          title: tr('누가 받을 수 있나요'),
          body: tr(
            '일본 국적이 아니고, 단기체재(무비자 관광 포함)로 들어와 6개월이 안 된 사람이에요. '
            '유학·취업 같은 체류자격이면 받을 수 없어요. 살 때 여권을 보여 줘요.',
          ),
        ),
        gap(),
        StatusNote(
          icon: Icons.shopping_bag_outlined,
          title: tr('가게에서'),
          body: tr(
            '2026년 11월부터는 세금까지 낸 가격으로 사요. '
            '같은 가게에서 하루에 세금 빼고 5,000엔 이상이면 면세 수속을 해 줘요.',
          ),
        ),
        gap(),
        StatusNote(
          icon: Icons.flight_takeoff,
          title: tr('공항에서'),
          body: tr(
            '짐을 부치기 전에 면세 키오스크에 여권을 대고 세관 확인을 받아요. '
            '초록 화면이면 끝, 빨간 화면이면 세관에 물건을 보여 줘요. 구매일부터 90일 안에 출국해야 해요.',
          ),
        ),
        gap(),
        StatusNote(
          icon: Icons.payments_outlined,
          title: tr('돌려받기'),
          body: tr(
            '확인이 끝나면 가게나 대행사가 세금만큼 돌려줘요. '
            '계좌·카드·앱·현금 중 무엇으로, 언제, 수수료를 얼마 떼는지는 가게마다 달라요.',
          ),
        ),
        gap(),
        StatusNote(
          tone: Tone.warn,
          icon: Icons.warning_amber_outlined,
          title: tr('이러면 못 돌려받아요'),
          body: tr(
            '· 한 영수증에 있는 물건 중 하나라도 없을 때(그 영수증 전체)\n'
            '· 일본에서 먹거나 쓴 식품·화장품(세관 창구에 미리 말해요)\n'
            '· 구매일부터 90일이 지나서 출국할 때',
          ),
        ),
      ],
    );
  }
}

/// 면세로 산 것 적기. 가계부에도 쇼핑 지출로 함께 남길 수 있다.
class TaxFreeFormPage extends ConsumerStatefulWidget {
  const TaxFreeFormPage({super.key, required this.trip});

  final Trip trip;

  @override
  ConsumerState<TaxFreeFormPage> createState() => _TaxFreeFormPageState();
}

class _TaxFreeFormPageState extends ConsumerState<TaxFreeFormPage> {
  final String _key = newId();
  final _store = TextEditingController();
  final _amount = TextEditingController();
  final _memo = TextEditingController();
  late LocalDate _date = ref.read(todayProvider);
  ConsumptionTaxRate _rate = ConsumptionTaxRate.standard;
  bool _toLedger = true;
  String? _walletId;
  List<String> _errors = const [];
  String? _amountError;
  bool _busy = false;

  @override
  void dispose() {
    _store.dispose();
    _amount.dispose();
    _memo.dispose();
    super.dispose();
  }

  List<AccountBalance> _wallets(List<AccountBalance> all) => all
      .where((a) => a.active && a.currency == Currency.jpy && (a.type.liquid || a.type == AccountType.card))
      .toList();

  Future<void> _save(List<AccountBalance> wallets) async {
    final parsed = parseAmountInput(_amount.text, Currency.jpy);
    setState(() {
      _amountError = parsed.error;
      _errors = const [];
    });
    if (!parsed.isOk) return;
    final payFrom = _toLedger && wallets.isNotEmpty ? (_walletId ?? wallets.first.id) : null;
    setState(() => _busy = true);
    final result = await ref
        .read(tripRepoProvider)
        .addTaxFreePurchase(
          tripId: widget.trip.id,
          store: _store.text,
          date: _date,
          priceWithTax: parsed.minor!,
          rate: _rate,
          memo: _memo.text.trim(),
          payFromId: payFrom,
          key: _key,
        );
    if (!mounted) return;
    setState(() => _busy = false);
    switch (result) {
      case Posted():
        ref.read(dataVersionProvider.notifier).bump();
        Navigator.of(context).pop();
      case PostInvalid(:final errors):
        setState(() => _errors = errors);
      case PostConflict(:final message):
        setState(() => _errors = [message]);
    }
  }

  @override
  Widget build(BuildContext context) {
    final today = ref.watch(todayProvider);
    final wallets = _wallets(ref.watch(walletsProvider).value ?? const []);
    final groups = ref.watch(travelViewProvider).value?.taxFree.groups ?? const <TaxFreeGroup>[];
    final parsed = _amount.text.trim().isEmpty ? null : parseAmountInput(_amount.text, Currency.jpy);
    final draft = parsed?.minor == null
        ? null
        : TaxFreePurchase(id: '', store: _store.text, date: _date, priceWithTax: parsed!.minor!, rate: _rate);
    final sameDay = draft == null || _store.text.trim().isEmpty
        ? null
        : groupTaxFree([draft, for (final g in groups) ...g.items])
              .where((g) => g.date == _date && g.items.contains(draft))
              .firstOrNull;
    return FormScaffold(
      title: tr('면세로 산 것'),
      bottom: SaveButton(
        key: const ValueKey('taxfree-save'),
        label: tr('저장'),
        busy: _busy,
        onPressed: () => _save(wallets),
      ),
      children: [
        TextField(
          key: const ValueKey('taxfree-store'),
          controller: _store,
          maxLength: 40,
          decoration: InputDecoration(labelText: tr('가게 이름'), hintText: tr('예) 빅카메라 신주쿠')),
          onChanged: (_) => setState(() {}),
        ),
        DateField(
          label: tr('산 날'),
          value: _date,
          today: today,
          last: today,
          onChanged: (d) => setState(() => _date = d),
        ),
        AmountField(
          fieldKey: const ValueKey('taxfree-amount'),
          controller: _amount,
          currency: Currency.jpy,
          label: tr('낸 금액(세금 포함)'),
          errorText: _amountError,
          onChanged: (_) => setState(() {}),
        ),
        SegmentedButton<ConsumptionTaxRate>(
          segments: [
            ButtonSegment(value: ConsumptionTaxRate.standard, label: Text(tr('10% 물건'))),
            ButtonSegment(value: ConsumptionTaxRate.reduced, label: Text(tr('8% 먹을 것'))),
          ],
          selected: {_rate},
          showSelectedIcon: false,
          onSelectionChanged: (s) => setState(() => _rate = s.first),
        ),
        Text(tr('술과 가게 안에서 먹는 음식은 10%예요.'), style: Theme.of(context).textTheme.bodySmall),
        if (draft != null && _rate.knownOn(_date))
          StatusNote(
            key: const ValueKey('taxfree-preview'),
            tone: sameDay != null && sameDay.meetsMinimum ? Tone.ok : Tone.neutral,
            icon: Icons.receipt_long_outlined,
            title: tr('세금 {tax} · 세금 빼고 {without}', {
              'tax': formatMoney(draft.tax, Currency.jpy),
              'without': formatMoney(draft.priceWithoutTax, Currency.jpy),
            }),
            body: sameDay == null
                ? null
                : sameDay.meetsMinimum
                ? tr('이 가게에서 이날 산 것 합계가 세금 빼고 {n}이라 면세 기준을 넘어요.', {'n': formatMoney(sameDay.withoutTax, Currency.jpy)})
                : tr('이 가게에서 이날 {n} 더 사면 면세 기준(세금 빼고 5,000엔)을 넘어요.', {'n': formatMoney(sameDay.shortBy, Currency.jpy)}),
          ),
        if (!_rate.knownOn(_date))
          StatusNote(
            tone: Tone.warn,
            icon: Icons.info_outline,
            title: tr('2027년 4월부터 먹을 것 세율이 바뀌어요'),
            body: tr('새 세율을 확인하기 전이라 이날 산 8% 품목은 계산하지 않아요.'),
          ),
        if (wallets.isNotEmpty) ...[
          SwitchListTile(
            key: const ValueKey('taxfree-ledger'),
            contentPadding: EdgeInsets.zero,
            title: Text(tr('가계부에도 쇼핑으로 적기')),
            subtitle: Text(tr('따로 적었다면 끄세요. 두 번 빠지지 않게요.')),
            value: _toLedger,
            onChanged: (v) => setState(() => _toLedger = v),
          ),
          if (_toLedger)
            Picker<String>(
              label: tr('낸 지갑·카드'),
              value: _walletId ?? wallets.first.id,
              items: [for (final w in wallets) (w.id, '${w.name} · ${w.type.label}')],
              onChanged: (v) => setState(() => _walletId = v),
            ),
        ],
        TextField(
          controller: _memo,
          maxLength: 60,
          decoration: InputDecoration(labelText: tr('메모(선택)')),
        ),
        if (_errors.isNotEmpty)
          StatusNote(
            tone: Tone.warn,
            icon: Icons.error_outline,
            title: tr('저장하지 못했어요'),
            body: _errors.map(tr).join('\n'),
          ),
      ],
    );
  }
}
