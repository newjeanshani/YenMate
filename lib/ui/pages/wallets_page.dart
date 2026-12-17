import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/database.dart';
import '../../data/ledger_repository.dart';
import '../../domain/ledger.dart';
import '../../domain/money.dart';
import '../../i18n/i18n.dart';
import '../format.dart';
import '../../state/providers.dart';
import '../layout.dart';
import '../theme.dart';
import '../widgets/category_icons.dart';
import '../widgets/common.dart';
import '../widgets/fields.dart';
import '../widgets/detail_pane.dart';

/// 지갑 추가 양식을 바로 연다. 만들면 새 지갑 id를, 취소하면 null을 돌려준다(아무것도 저장하지 않음).
/// [hint]는 거래 입력 중에 열었을 때 그 거래에 쓸 수 있는 지갑 종류 안내.
Future<String?> openWalletForm(BuildContext context, {Currency currency = Currency.jpy, String? hint}) =>
    openPage<String>(context, (_) => WalletFormPage(initialCurrency: currency, hint: hint));

/// '잔액을 알려주세요' 아래 설명. 홈과 재무계획이 같이 쓴다.
String unsetBalanceBody(List<AccountBalance> unset) => unset.length == 1
    ? tr('{name} 잔액을 넣으면 지금 쓸 수 있는 돈을 계산해요.', {'name': unset.single.name})
    : tr('잔액을 넣지 않은 지갑이 {count}개 있어요. 넣으면 지금 쓸 수 있는 돈을 계산해요.', {'count': unset.length});

/// 지갑의 지금 잔액을 넣거나 맞추는 양식을 연다. 저장하면 true, 취소하면 null.
Future<bool?> openBalanceForm(BuildContext context, AccountBalance wallet) =>
    openPage<bool>(context, (_) => WalletBalancePage(wallet: wallet));

/// 지갑·카드 목록(자산 → 부채). 사용 후 계정은 닫을 수 있지만 삭제하지 않는다.
class WalletsPage extends ConsumerWidget {
  const WalletsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final wallets = ref.watch(walletsProvider);
    return Scaffold(
      appBar: AppBar(title: Text(tr('지갑'))),
      floatingActionButton: FloatingActionButton.extended(
        heroTag: 'wallet-fab',
        onPressed: () => openWalletForm(context),
        icon: const Icon(Icons.add),
        label: Text(tr('지갑 추가')),
      ),
      body: AsyncBody<List<AccountBalance>>(
        value: wallets,
        builder: (all) {
          if (all.isEmpty) {
            return EmptyState(
              icon: Icons.account_balance_wallet_outlined,
              title: tr('아직 지갑이 없어요'),
              body: tr('엔화 은행·현금 지갑을 먼저 만들어 주세요. 한국 계좌는 원화 지갑으로 넣으면 돼요.'),
            );
          }
          final groups = <String, List<AccountBalance>>{
            tr('바로 쓸 수 있는 엔화'): all.where((a) => a.type.liquid && a.currency == Currency.jpy).toList(),
            tr('원화·외화 지갑'): all.where((a) => a.type.liquid && a.currency != Currency.jpy).toList(),
            tr('보증금'): all.where((a) => a.type == AccountType.deposit).toList(),
            tr('카드(낼 돈)'): all.where((a) => a.type == AccountType.card).toList(),
          };
          return LayoutBuilder(
            builder: (context, frame) => ListView(
              padding: framePadding(frame.maxWidth, Frame.body, bottom: 96),
              children: [
                for (final g in groups.entries)
                  if (g.value.isNotEmpty) ...[
                    SectionTitle(g.key),
                    RowCard(
                      children: [
                        for (final (i, a) in g.value.indexed)
                          RowItem(
                            key: ValueKey('wallet-${a.name}'),
                            leading: IconBadge(walletIcon(a.type), size: 36),
                            title: a.name,
                            subtitle: _subtitle(a),
                            badges: [if (!a.active) StatusChip(tr('닫힘'), tone: Tone.off)],
                            // 잔액을 아직 넣지 않은 지갑은 기록한 거래 합계 대신 '잔액 미입력'.
                            trailing: a.balanceUnset
                                ? Text(
                                    tr('잔액 미입력'),
                                    style: context.textStyles.bodyMedium?.copyWith(color: context.colors.subInk),
                                  )
                                : Money(a.balance, a.currency),
                            onTap: () => _actions(context, ref, a),
                            divider: i < g.value.length - 1,
                          ),
                      ],
                    ),
                  ],
                const SizedBox(height: Space.m),
                Text(
                  tr(
                    '보증금은 나중에 돌려받는 돈이라 전체 자산에는 넣지만, 지금 쓸 수 있는 돈에는 넣지 않아요. '
                    '카드로 쓴 돈은 쓴 날 지출이 되고, 아직 안 낸 카드값은 결제일에 나가는 돈으로 재무계획에 들어가요.',
                  ),
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  String _subtitle(AccountBalance a) {
    final parts = [a.type.label, a.currency.code];
    if (a.type == AccountType.card) {
      parts.add(
        a.cardPayDay == null ? tr('결제일 없음 · 재무계획에 안 넣어요') : tr('매월 {day} 결제', {'day': dayOfMonthLabel(a.cardPayDay!)}),
      );
    }
    return parts.join(' · ');
  }

  Future<void> _actions(BuildContext context, WidgetRef ref, AccountBalance a) async {
    final action = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (a.active && a.type.kind == AccountKind.asset)
              ListTile(
                key: const ValueKey('wallet-action-balance'),
                leading: const Icon(Icons.edit_outlined),
                title: Text(a.balanceUnset ? tr('잔액 입력') : tr('잔액 맞추기')),
                subtitle: Text(tr('지금 잔액을 넣으면 기록과의 차이를 기초잔액으로 남겨요')),
                onTap: () => Navigator.pop(context, 'balance'),
              ),
            if (a.type == AccountType.card)
              ListTile(
                leading: const Icon(Icons.event_outlined),
                title: Text(tr('결제일 바꾸기')),
                onTap: () => Navigator.pop(context, 'payday'),
              ),
            if (a.active)
              ListTile(
                leading: const Icon(Icons.lock_outline),
                title: Text(tr('지갑 닫기')),
                subtitle: Text(tr('기록은 남고, 새 거래만 막아요')),
                onTap: () => Navigator.pop(context, 'close'),
              ),
          ],
        ),
      ),
    );
    if (!context.mounted || action == null) return;
    if (action == 'balance') {
      await openBalanceForm(context, a);
      return;
    }
    final ledger = ref.read(ledgerRepoProvider);
    if (action == 'close') {
      if (a.balance != 0) {
        showMessage(context, tr('잔액이 0일 때만 닫을 수 있어요'));
        return;
      }
      await ledger.closeAccount(a.id);
    } else if (action == 'payday') {
      final day = await showDialog<int?>(
        context: context,
        builder: (context) => SimpleDialog(
          title: Text(tr('매월 결제일')),
          children: [
            SizedBox(
              height: 320,
              width: 280,
              child: ListView(
                children: [
                  for (var d = 1; d <= 31; d++)
                    ListTile(title: Text(dayOfMonthLabel(d)), onTap: () => Navigator.pop(context, d)),
                ],
              ),
            ),
          ],
        ),
      );
      if (day == null) return;
      await ledger.setCardPayDay(a.id, day);
    }
    ref.read(dataVersionProvider.notifier).bump();
  }
}

/// 지갑 개설: 이름 → 종류 → 통화 → 기초잔액(모르면 비워 둠).
class WalletFormPage extends ConsumerStatefulWidget {
  const WalletFormPage({super.key, this.initialCurrency = Currency.jpy, this.hint});

  final Currency initialCurrency;

  /// 거래 입력 중에 열었을 때 그 거래에 쓸 수 있는 지갑 종류.
  final String? hint;

  @override
  ConsumerState<WalletFormPage> createState() => _WalletFormPageState();
}

class _WalletFormPageState extends ConsumerState<WalletFormPage> {
  final _key = newId();
  final _name = TextEditingController();
  final _opening = TextEditingController();
  AccountType _type = AccountType.bank;
  late Currency _currency = widget.initialCurrency;
  int? _payDay;
  String? _error;
  String? _amountError;
  bool _busy = false;

  @override
  void dispose() {
    _name.dispose();
    _opening.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    // 비워 두면 '잔액 미입력'(카드는 0). 0엔도 넣을 수 있다.
    int? opening;
    if (_opening.text.trim().isNotEmpty) {
      final parsed = parseAmountInput(_opening.text, _currency, allowZero: true);
      if (!parsed.isOk) return setState(() => _amountError = parsed.error);
      opening = parsed.minor!;
    }
    setState(() {
      _amountError = null;
      _error = null;
      _busy = true;
    });
    final name = _name.text.trim().isEmpty
        ? (_currency == Currency.jpy ? tr('엔화 {type}', {'type': _type.label}) : tr('원화 {type}', {'type': _type.label}))
        : _name.text;
    final result = await ref
        .read(ledgerRepoProvider)
        .createWallet(
          name: name,
          type: _type,
          currency: _currency,
          openingMinor: opening,
          cardPayDay: _type == AccountType.card ? _payDay : null,
          key: _key,
        );
    if (!mounted) return;
    setState(() => _busy = false);
    switch (result) {
      case Posted(:final entryId):
        ref.read(dataVersionProvider.notifier).bump();
        // 만든 곳(홈·지갑 목록·거래 입력)으로 돌아가며 새 지갑 id를 넘긴다.
        Navigator.of(context).pop(entryId);
        showMessage(context, tr('{name}{josa} 만들었어요', {'name': name, 'josa': josa(name, '을', '를')}));
      case PostInvalid(:final message):
        setState(() => _error = message);
      case PostConflict(:final message):
        setState(() => _error = message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isCard = _type == AccountType.card;
    return FormScaffold(
      title: tr('지갑 추가'),
      bottom: SaveButton(label: tr('지갑 만들기'), busy: _busy, onPressed: _save),
      children: [
        if (widget.hint != null) StatusNote(icon: Icons.info_outline, title: widget.hint!),
        // 지금 잔액을 먼저, 크게. 모르면 비워 두고 나중에 맞춘다.
        AmountField(
          fieldKey: const ValueKey('wallet-opening'),
          controller: _opening,
          currency: _currency,
          large: true,
          label: isCard ? tr('아직 안 낸 카드값(선택)') : tr('지금 잔액(선택)'),
          errorText: _amountError,
          helperText: isCard
              ? tr('비워 두면 아직 안 낸 카드값 없이 시작해요. 앱은 예시 금액을 미리 넣지 않아요.')
              : tr('모르면 비워 두세요. 나중에 지갑 화면에서 넣을 수 있어요. 앱은 예시 잔액을 미리 넣지 않아요.'),
        ),
        TextField(
          key: const ValueKey('wallet-name'),
          controller: _name,
          decoration: InputDecoration(labelText: tr('이름'), hintText: tr('예) 유초은행, 지갑 현금, 신한은행')),
        ),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final t in AccountType.values.where((t) => t.userCreatable))
              ChoiceChip(label: Text(t.label), selected: _type == t, onSelected: (_) => setState(() => _type = t)),
          ],
        ),
        SegmentedButton<Currency>(
          segments: [
            ButtonSegment(value: Currency.jpy, label: Text(tr('엔화 JPY'))),
            ButtonSegment(value: Currency.krw, label: Text(tr('원화 KRW'))),
          ],
          selected: {_currency},
          showSelectedIcon: false,
          onSelectionChanged: (s) => setState(() => _currency = s.first),
        ),
        if (isCard)
          Picker<int?>(
            label: tr('매월 결제일'),
            value: _payDay,
            items: [(null, tr('모름')), for (var d = 1; d <= 31; d++) (d, dayOfMonthLabel(d))],
            onChanged: (v) => setState(() => _payDay = v),
            helperText: tr('결제일을 넣으면 아직 안 낸 카드값이 그날 나가는 돈으로 재무계획에 들어가요.'),
          ),
        if (_currency != Currency.jpy)
          StatusNote(title: tr('엔화 예상 잔액에는 포함되지 않아요'), body: tr('원화가 있어도 엔화로 바꾸기 전에는 일본에서 낼 수 있는 돈으로 계산하지 않아요.')),
        if (_error != null) StatusNote(tone: Tone.warn, icon: Icons.error_outline, title: tr('만들지 못했어요'), body: _error),
      ],
    );
  }
}

/// 지금 잔액 입력('잔액 미입력' 지갑)과 잔액 맞추기(이미 넣은 지갑). 기록한 거래는 그대로 두고 차이만 기초잔액으로 남긴다.
class WalletBalancePage extends ConsumerStatefulWidget {
  const WalletBalancePage({super.key, required this.wallet});

  final AccountBalance wallet;

  @override
  ConsumerState<WalletBalancePage> createState() => _WalletBalancePageState();
}

class _WalletBalancePageState extends ConsumerState<WalletBalancePage> {
  final _key = newId();
  final _amount = TextEditingController();
  String? _error;
  String? _amountError;
  bool _busy = false;

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final w = widget.wallet;
    if (_amount.text.trim().isEmpty) return setState(() => _amountError = tr('잔액을 입력해 주세요'));
    final parsed = parseAmountInput(_amount.text, w.currency, allowZero: true);
    if (!parsed.isOk) return setState(() => _amountError = parsed.error);
    setState(() {
      _amountError = null;
      _error = null;
      _busy = true;
    });
    final result = await ref
        .read(ledgerRepoProvider)
        .setWalletBalance(accountId: w.id, balanceMinor: parsed.minor!, key: _key);
    if (!mounted) return;
    setState(() => _busy = false);
    switch (result) {
      case Posted():
        ref.read(dataVersionProvider.notifier).bump();
        Navigator.of(context).pop(true);
        showMessage(context, tr('{name} 잔액을 저장했어요', {'name': w.name}));
      case PostInvalid(:final message):
        setState(() => _error = message);
      case PostConflict(:final message):
        setState(() => _error = message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final w = widget.wallet;
    final hidden = ref.watch(hideAmountsProvider);
    final recorded = hidden ? maskedMoney(w.currency) : formatMoney(w.balance, w.currency);
    return FormScaffold(
      title: w.balanceUnset ? tr('잔액 입력') : tr('잔액 맞추기'),
      bottom: SaveButton(key: const ValueKey('wallet-balance-save'), label: tr('잔액 저장'), busy: _busy, onPressed: _save),
      children: [
        Text(
          w.balanceUnset
              ? tr('{name}에 지금 있는 돈을 넣어 주세요.', {'name': w.name})
              : tr('기록한 금액은 {amount}이에요. 실제 잔액을 넣으면 차이를 기록해요.', {'amount': recorded}),
          style: context.textStyles.bodyMedium,
        ),
        AmountField(
          fieldKey: const ValueKey('wallet-balance'),
          controller: _amount,
          currency: w.currency,
          large: true,
          label: tr('지금 잔액'),
          errorText: _amountError,
          helperText: tr('이 지갑에 기록한 거래는 그대로 두고, 차이만 기초잔액으로 남겨요.'),
        ),
        if (_error != null)
          StatusNote(tone: Tone.warn, icon: Icons.error_outline, title: tr('저장하지 못했어요'), body: _error),
      ],
    );
  }
}
