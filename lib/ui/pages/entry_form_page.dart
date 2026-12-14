import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/database.dart';
import '../../data/ledger_repository.dart';
import '../../data/settings_repository.dart';
import '../../domain/ledger.dart';
import '../../domain/local_date.dart';
import '../../domain/money.dart';
import '../../domain/rational.dart';
import '../../i18n/i18n.dart';
import '../../state/providers.dart';
import '../format.dart';
import '../theme.dart';
import '../widgets/category_icons.dart';
import '../widgets/common.dart';
import '../widgets/fields.dart';
import 'wallets_page.dart';

enum EntryType {
  expense('지출'), // i18n-ok: 번역 키(label getter)
  income('수입'), // i18n-ok: 번역 키(label getter)
  transfer('이체'), // i18n-ok: 번역 키(label getter)
  exchange('환전'); // i18n-ok: 번역 키(label getter)

  const EntryType(this.koLabel);

  final String koLabel;
  String get label => tr(koLabel);
}

/// 거래 입력: 종류 → 금액(열자마자 바로 입력) → 분류 → 지갑 → 날짜·메모 → 미리보기 → 저장(중복 저장 잠금).
/// 지출 하나는 '금액 치기 → 분류 누르기 → 저장' 세 번이면 끝난다.
class EntryFormPage extends ConsumerStatefulWidget {
  const EntryFormPage({super.key, this.initialType = EntryType.expense});

  final EntryType initialType;

  @override
  ConsumerState<EntryFormPage> createState() => _EntryFormPageState();
}

class _EntryFormPageState extends ConsumerState<EntryFormPage> {
  /// 폼을 연 순간 정한 저장 키. 더블탭·재시도는 같은 키라 한 번만 저장된다.
  final String _key = newId();
  late EntryType _type = widget.initialType;
  final _amount = TextEditingController();
  final _amount2 = TextEditingController();
  final _memo = TextEditingController();
  Category _expenseCategory = Category.food;

  /// 여행자 모드면 여행용 분류(숙박·쇼핑·관광, 면세 환급)를 보여 준다.
  bool get _travel => ref.read(settingsProvider).value?.mode == AppMode.traveler;
  late Category _incomeCategory = _travel ? Category.taxRefund : Category.salary;
  String? _fromId;
  String? _toId;
  late LocalDate _date = ref.read(todayProvider);
  String? _amountError;
  String? _amount2Error;
  String? _formError;
  bool _busy = false;

  @override
  void dispose() {
    _amount.dispose();
    _amount2.dispose();
    _memo.dispose();
    super.dispose();
  }

  AccountBalance? _find(List<AccountBalance> all, String? id) =>
      id == null ? null : all.where((a) => a.id == id).firstOrNull;

  /// 고른 지갑. 아직 안 골랐어도 고를 수 있는 것이 하나뿐이면 그것으로 둔다
  /// (엔화 지갑 하나로 여행하는 사람이 쓸 때마다 같은 지갑을 고르지 않게).
  AccountBalance? _chosen(List<AccountBalance> options, String? id) =>
      _find(options, id) ?? (options.length == 1 ? options.single : null);

  AccountBalance? _from(List<AccountBalance> all) => _chosen(_fromOptions(all), _fromId);

  AccountBalance? _to(List<AccountBalance> all) => _chosen(_toOptions(all, _from(all)), _toId);

  List<AccountBalance> _fromOptions(List<AccountBalance> all) => switch (_type) {
    EntryType.expense => all.where((a) => a.type.liquid || a.type == AccountType.card).toList(),
    EntryType.income => all.where((a) => a.type.kind == AccountKind.asset).toList(),
    EntryType.transfer => all.where((a) => a.type.kind == AccountKind.asset).toList(),
    EntryType.exchange => all.where((a) => a.type.kind == AccountKind.asset).toList(),
  };

  List<AccountBalance> _toOptions(List<AccountBalance> all, AccountBalance? from) => switch (_type) {
    EntryType.transfer =>
      all
          .where(
            (a) =>
                a.id != from?.id &&
                (from == null || a.currency == from.currency) &&
                (a.type.kind == AccountKind.asset || a.type == AccountType.card),
          )
          .toList(),
    EntryType.exchange =>
      all.where((a) => a.type.kind == AccountKind.asset && (from == null || a.currency != from.currency)).toList(),
    _ => const [],
  };

  Future<void> _save(List<AccountBalance> all) async {
    final from = _from(all);
    final to = _to(all);
    final currency = from?.currency ?? Currency.jpy;
    final parsed = parseAmountInput(_amount.text, currency);
    final parsed2 = _type == EntryType.exchange && to != null ? parseAmountInput(_amount2.text, to.currency) : null;
    setState(() {
      _amountError = parsed.error;
      _amount2Error = parsed2?.error;
      _formError = null;
    });
    if (from == null) {
      return setState(() => _formError = _type == EntryType.income ? tr('받은 지갑을 골라 주세요') : tr('지갑이나 카드를 골라 주세요'));
    }
    if ((_type == EntryType.transfer || _type == EntryType.exchange) && to == null) {
      return setState(() => _formError = tr('받는 곳을 골라 주세요'));
    }
    if (!parsed.isOk || (parsed2 != null && !parsed2.isOk)) return;

    setState(() => _busy = true);
    final ledger = ref.read(ledgerRepoProvider);
    final result = switch (_type) {
      EntryType.expense => await ledger.recordExpense(
        category: _expenseCategory,
        payFromId: from.id,
        amount: parsed.minor!,
        date: _date,
        memo: _memo.text,
        key: _key,
      ),
      EntryType.income => await ledger.recordIncome(
        category: _incomeCategory,
        receiveToId: from.id,
        amount: parsed.minor!,
        date: _date,
        memo: _memo.text,
        key: _key,
      ),
      EntryType.transfer => await ledger.recordTransfer(
        fromId: from.id,
        toId: to!.id,
        amount: parsed.minor!,
        date: _date,
        memo: _memo.text,
        key: _key,
      ),
      EntryType.exchange => await ledger.recordExchange(
        fromId: from.id,
        fromAmount: parsed.minor!,
        toId: to!.id,
        toAmount: parsed2!.minor!,
        date: _date,
        memo: _memo.text,
        key: _key,
      ),
    };
    if (!mounted) return;
    setState(() => _busy = false);
    switch (result) {
      case Posted():
        ref.read(dataVersionProvider.notifier).bump();
        Navigator.of(context).pop();
        showMessage(context, tr('{kind}{josa} 저장했어요', {'kind': _type.label, 'josa': josa(_type.label, '을', '를')}));
      case PostInvalid(:final message):
        setState(() => _formError = message);
      case PostConflict(:final message):
        setState(() => _formError = message);
    }
  }

  String? _preview(List<AccountBalance> all) {
    final from = _from(all);
    final to = _to(all);
    if (from == null) return null;
    final parsed = parseAmountInput(_amount.text, from.currency);
    if (!parsed.isOk) return null;
    final a = parsed.minor!;
    final m = formatMoney(a, from.currency);
    switch (_type) {
      case EntryType.expense:
        return from.type == AccountType.card
            ? tr(
                '{category} {amount} · {wallet}(카드)로 결제\n→ 낼 카드값이 {amount} 늘고, 지갑 잔액은 그대로예요. 나중에 카드값을 내도 {category}{josa} 다시 늘지 않아요.',
                {
                  'category': _expenseCategory.label,
                  'amount': m,
                  'wallet': from.name,
                  'josa': josa(_expenseCategory.label, '은', '는'),
                },
              )
            : tr('{category} {amount} · {wallet}에서 {amount} 줄어요.', {
                'category': _expenseCategory.label,
                'amount': m,
                'wallet': from.name,
              });
      case EntryType.income:
        return tr('{category} {amount} · {wallet}에 {amount} 늘어요.', {
          'category': _incomeCategory.label,
          'amount': m,
          'wallet': from.name,
        });
      case EntryType.transfer:
        if (to == null) return null;
        return to.type == AccountType.card
            ? tr('카드값 결제 · {from} −{amount}, {to} 낼 돈 −{amount}\n지출이 아니라 카드값을 갚는 이체예요.', {
                'from': from.name,
                'to': to.name,
                'amount': m,
              })
            : tr('{from} → {to} {amount} · 쓸 수 있는 돈 합계는 그대로예요.', {'from': from.name, 'to': to.name, 'amount': m});
      case EntryType.exchange:
        if (to == null) return null;
        final received = parseAmountInput(_amount2.text, to.currency);
        if (!received.isOk) return null;
        final r = formatMoney(received.minor!, to.currency);
        final rateNote = from.currency == Currency.krw && to.currency == Currency.jpy
            ? tr(' · 100엔당 {rate}원에 바꾼 셈', {'rate': (Rational.of(a * 100, received.minor!)).toDecimalString(2)})
            : '';
        return '${from.name} −$m → ${to.name} +$r$rateNote';
    }
  }

  @override
  Widget build(BuildContext context) {
    final today = ref.watch(todayProvider);
    final wallets = ref.watch(walletsProvider);
    if (!wallets.hasValue) {
      // 지갑 목록을 처음 읽는 동안에는 "먼저 지갑이 필요해요"를 띄우지 않는다. 웹은 DB를 작업자(worker)에서
      // 열어 1초쯤 걸리는데, 그사이 지갑이 없다는 안내가 깜빡였다.
      return Scaffold(
        appBar: AppBar(title: Text(tr('거래 입력'))),
        body: wallets.hasError ? ErrorState(detail: '${wallets.error}') : const LoadingState(),
      );
    }
    final all = wallets.requireValue.where((a) => a.active).toList();
    final fromOptions = _fromOptions(all);
    final from = _chosen(fromOptions, _fromId);
    final toOptions = _toOptions(all, from);
    final to = _chosen(toOptions, _toId);
    final currency = from?.currency ?? Currency.jpy;
    final preview = _preview(all);
    final travel = ref.watch(settingsProvider).value?.mode == AppMode.traveler;

    if (all.isEmpty) {
      return Scaffold(
        appBar: AppBar(title: Text(tr('거래 입력'))),
        body: Padding(
          padding: const EdgeInsets.all(Space.side),
          child: StatusNote(
            title: tr('먼저 지갑이 필요해요'),
            body: tr('엔화·원화 지갑이나 카드를 추가하면 거래를 기록할 수 있어요.'),
            action: AppButton(
              label: tr('지갑 추가'),
              icon: Icons.add,
              onPressed: () =>
                  Navigator.of(context).pushReplacement(MaterialPageRoute<void>(builder: (_) => const WalletsPage())),
            ),
          ),
        ),
      );
    }

    return FormScaffold(
      title: tr('거래 입력'),
      bottom: SaveButton(key: const ValueKey('entry-save'), label: tr('저장'), busy: _busy, onPressed: () => _save(all)),
      children: [
        SegmentedButton<EntryType>(
          segments: [for (final t in EntryType.values) ButtonSegment(value: t, label: Text(t.label))],
          selected: {_type},
          showSelectedIcon: false,
          onSelectionChanged: (s) => setState(() {
            _type = s.first;
            _toId = null;
            if (!_fromOptions(all).any((a) => a.id == _fromId)) _fromId = null;
          }),
        ),
        AmountField(
          fieldKey: const ValueKey('entry-amount'),
          controller: _amount,
          currency: currency,
          label: _type == EntryType.exchange ? tr('보낸 금액') : tr('금액'),
          errorText: _amountError,
          autofocus: true,
          large: true,
          onChanged: (_) => setState(() {}),
        ),
        if (_type == EntryType.expense)
          _CategoryChips(
            categories: travel ? Category.travelExpenses : Category.expenses,
            selected: _expenseCategory,
            onSelected: (c) => setState(() => _expenseCategory = c),
          ),
        if (_type == EntryType.income)
          _CategoryChips(
            categories: travel ? Category.travelIncomes : Category.incomes,
            selected: _incomeCategory,
            onSelected: (c) => setState(() => _incomeCategory = c),
          ),
        Picker<String>(
          label: switch (_type) {
            EntryType.expense => tr('결제 수단(지갑·카드)'),
            EntryType.income => tr('받은 지갑'),
            EntryType.transfer => tr('보내는 지갑'),
            EntryType.exchange => tr('바꾸기 전 지갑'),
          },
          value: from?.id,
          items: [for (final a in fromOptions) (a.id, '${a.name} · ${a.type.label} · ${a.currency.code}')],
          onChanged: (v) => setState(() {
            _fromId = v;
            _toId = null;
          }),
        ),
        if (_type == EntryType.transfer || _type == EntryType.exchange)
          Picker<String>(
            label: _type == EntryType.transfer ? tr('받는 곳(카드를 고르면 카드값 결제)') : tr('바꾼 뒤 지갑'),
            value: to?.id,
            items: [for (final a in toOptions) (a.id, '${a.name} · ${a.type.label} · ${a.currency.code}')],
            onChanged: (v) => setState(() => _toId = v),
            helperText: from != null && toOptions.isEmpty
                ? (_type == EntryType.exchange ? tr('통화가 다른 지갑이 없어요.') : tr('같은 통화의 다른 지갑·카드가 없어요.'))
                : null,
          ),
        if (_type == EntryType.exchange && to != null)
          AmountField(
            fieldKey: const ValueKey('entry-amount2'),
            controller: _amount2,
            currency: to.currency,
            label: tr('실제로 받은 금액'),
            errorText: _amount2Error,
            helperText: tr('송금·환전 앱에 찍힌 금액을 그대로 넣으면 수수료까지 맞게 들어가요.'),
            onChanged: (_) => setState(() {}),
          ),
        DateField(
          label: tr('날짜'),
          value: _date,
          today: today,
          last: today,
          onChanged: (d) => setState(() => _date = d),
        ),
        TextField(
          controller: _memo,
          maxLength: 80,
          decoration: InputDecoration(labelText: tr('메모(선택)')),
        ),
        if (preview != null)
          StatusNote(
            key: const ValueKey('entry-preview'),
            tone: Tone.ok,
            icon: Icons.visibility_outlined,
            title: tr('저장하면'),
            body: preview,
          ),
        if (_formError != null)
          StatusNote(tone: Tone.warn, icon: Icons.error_outline, title: tr('저장하지 못했어요'), body: _formError),
      ],
    );
  }
}

class _CategoryChips extends StatelessWidget {
  const _CategoryChips({required this.categories, required this.selected, required this.onSelected});

  final List<Category> categories;
  final Category selected;
  final ValueChanged<Category> onSelected;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          header: true,
          child: Text(tr('분류'), style: context.textStyles.labelMedium?.copyWith(color: context.colors.subInk)),
        ),
        const SizedBox(height: Space.s),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final c in categories)
              ChoiceChip(
                key: ValueKey('cat-chip-${c.code}'),
                // 고르면 아이콘 자리에 체크가 들어가 색 말고도 구분된다.
                avatar: Icon(c == selected ? Icons.check : categoryIcon(c), size: 18),
                showCheckmark: false,
                label: Text(c.label),
                selected: c == selected,
                onSelected: (_) => onSelected(c),
              ),
          ],
        ),
      ],
    );
  }
}
