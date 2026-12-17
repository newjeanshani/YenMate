// 잔액 미입력과 0엔 구분(스키마 v6): 지갑 만들기, 잔액 넣기·맞추기, 합계, 백업.
import 'package:flutter_test/flutter_test.dart';
import 'package:yenmate/data/backup.dart';
import 'package:yenmate/data/ledger_repository.dart';
import 'package:yenmate/domain/available.dart';
import 'package:yenmate/domain/ledger.dart';
import 'package:yenmate/domain/local_date.dart';
import 'package:yenmate/domain/money.dart';

import '../support/harness.dart';

/// 테스트용 가벼운 키 유도 설정(실제 앱은 19 MiB·2회).
const _light = KdfParams(memoryKiB: 64, iterations: 1, parallelism: 1);

BackupService _service(Harness h) =>
    BackupService(h.db, clock: h.clock, ledgerHash: h.ledger.ledgerHash, params: _light);

void main() {
  final today = LocalDate(2027, 4, 19);

  Future<String> make(
    Harness h,
    String name,
    AccountType type,
    int? opening, {
    Currency currency = Currency.jpy,
  }) async {
    final r = await h.ledger.createWallet(
      name: name,
      type: type,
      currency: currency,
      openingMinor: opening,
      key: h.key('wallet'),
    );
    expect(r, isA<Posted>());
    return (r as Posted).entryId;
  }

  Future<AccountBalance> walletOf(Harness h, String id) async =>
      (await h.ledger.walletBalances()).firstWhere((w) => w.id == id);

  /// 그 지갑의 기초잔액 분개(날짜, 지갑 쪽 금액, 메모).
  Future<List<(String, int, String)>> openings(Harness h, String id) async => [
    for (final r in await h.db.query(
      'SELECT e.event_date AS d, p.signed_minor AS s, e.memo AS m FROM entry e JOIN posting p ON p.entry_id = e.id '
      "WHERE e.kind = 'opening' AND p.account_id = ? ORDER BY e.event_date",
      [id],
    ))
      (r.read<String>('d'), r.read<int>('s'), r.read<String>('m')),
  ];

  test('잔액 칸을 비운 지갑은 잔액 미입력, 0엔을 넣은 지갑은 0엔으로 따로 저장한다(카드는 비우면 안 낸 돈 0)', () async {
    final h = Harness.memory(today: today);
    addTearDown(h.close);
    final blank = await make(h, '현금', AccountType.cash, null);
    final zero = await make(h, '은행', AccountType.bank, 0);
    final card = await make(h, '카드', AccountType.card, null);

    expect((await walletOf(h, blank)).balanceUnset, isTrue);
    expect((await walletOf(h, zero)).balanceUnset, isFalse);
    expect((await walletOf(h, card)).balanceUnset, isFalse);
    expect(await h.ledger.entryCount(), 0, reason: '0엔도, 미입력도 분개를 만들지 않는다');

    final status = AvailableStatus.of(await h.ledger.walletBalances());
    expect(status.kind, AvailableKind.needsBalance, reason: '합계를 0엔으로 보여 주지 않고 잔액을 먼저 묻는다');
    expect(status.unset.map((w) => w.name), ['현금']);
  });

  test('0엔을 넣은 엔화 지갑만 있으면 지금 쓸 수 있는 돈은 0엔으로 계산한다', () async {
    final h = Harness.memory(today: today);
    addTearDown(h.close);
    await make(h, '은행', AccountType.bank, 0);
    final status = AvailableStatus.of(await h.ledger.walletBalances());
    expect((status.kind, status.jpy), (AvailableKind.ready, 0));
    expect(status.unset, isEmpty);
  });

  test('잔액 미입력 지갑에 잔액을 넣으면 기록한 거래는 그대로 두고, 차이를 지갑을 만든 날의 기초잔액으로 남긴다', () async {
    final h = Harness.memory(today: LocalDate(2027, 4, 1));
    addTearDown(h.close);
    final cash = await make(h, '현금', AccountType.cash, null);
    h.clock.advance(const Duration(days: 18)); // 4월 19일
    final food = await h.ledger.recordExpense(
      category: Category.food,
      payFromId: cash,
      amount: 800,
      date: LocalDate(2027, 4, 5),
      key: 'food',
    );
    expect(food, isA<Posted>());
    expect((await walletOf(h, cash)).balance, -800, reason: '잔액을 넣기 전에는 기록한 거래 합계일 뿐');

    expect(await h.ledger.setWalletBalance(accountId: cash, balanceMinor: 50000, key: 'set'), isA<Posted>());
    final wallet = await walletOf(h, cash);
    expect((wallet.balance, wallet.balanceUnset), (50000, false));
    expect(await openings(h, cash), [('2027-04-01', 50800, '현금 기초잔액')]);
    final status = AvailableStatus.of(await h.ledger.walletBalances());
    expect((status.kind, status.jpy), (AvailableKind.ready, 50000));
    await h.db.checkIntegrity();

    // 같은 화면에서 다시 눌러도(같은 키·같은 금액) 두 번 기록하지 않는다.
    expect(await h.ledger.setWalletBalance(accountId: cash, balanceMinor: 50000, key: 'set'), isA<Posted>());
    expect(await openings(h, cash), hasLength(1));
    expect((await walletOf(h, cash)).balance, 50000);
  });

  test('이미 잔액을 넣은 지갑은 오늘 날짜로 차이만 맞추고, 차이가 없으면 아무것도 기록하지 않는다', () async {
    final h = Harness.memory(today: today);
    addTearDown(h.close);
    final bank = await make(h, '은행', AccountType.bank, 10000);
    await h.ledger.recordExpense(category: Category.food, payFromId: bank, amount: 800, date: today, key: 'food');

    expect(await h.ledger.setWalletBalance(accountId: bank, balanceMinor: 9000, key: 'fix'), isA<Posted>());
    expect(await h.balanceOf(bank), 9000);
    expect(await openings(h, bank), [('2027-04-19', 10000, '은행 기초잔액'), ('2027-04-19', -200, '은행 잔액 맞추기')]);

    final before = await h.ledger.entryCount();
    expect(await h.ledger.setWalletBalance(accountId: bank, balanceMinor: 9000, key: 'again'), isA<Posted>());
    expect(await h.ledger.entryCount(), before);
    await h.db.checkIntegrity();
  });

  test('잔액 미입력 지갑에 0엔을 넣으면 분개 없이 0엔으로 바뀐다', () async {
    final h = Harness.memory(today: today);
    addTearDown(h.close);
    final cash = await make(h, '현금', AccountType.cash, null);
    expect(await h.ledger.setWalletBalance(accountId: cash, balanceMinor: 0, key: 'zero'), isA<Posted>());
    expect(((await walletOf(h, cash)).balanceUnset, await h.ledger.entryCount()), (false, 0));
    final status = AvailableStatus.of(await h.ledger.walletBalances());
    expect((status.kind, status.jpy), (AvailableKind.ready, 0));
  });

  test('카드·닫은 지갑·음수 잔액은 맞추지 않고, 실패하면 표시도 그대로 둔다', () async {
    final h = Harness.memory(today: today);
    addTearDown(h.close);
    final card = await make(h, '카드', AccountType.card, 0);
    expect(await h.ledger.setWalletBalance(accountId: card, balanceMinor: 1000, key: 'card'), isA<PostInvalid>());
    final cash = await make(h, '현금', AccountType.cash, null);
    expect(await h.ledger.setWalletBalance(accountId: cash, balanceMinor: -1, key: 'minus'), isA<PostInvalid>());
    await h.ledger.closeAccount(cash);
    expect(await h.ledger.setWalletBalance(accountId: cash, balanceMinor: 1000, key: 'closed'), isA<PostInvalid>());
    expect((await walletOf(h, cash)).balanceUnset, isTrue);
    expect(await h.ledger.entryCount(), 0);
  });

  test('순자산·외화 합계에서 잔액 미입력 지갑은 빼고 따로 센다(원화 미입력도 0원으로 보여 주지 않음)', () async {
    final h = Harness.memory(today: today);
    addTearDown(h.close);
    await make(h, '은행', AccountType.bank, 30000);
    final cash = await make(h, '현금', AccountType.cash, null);
    await h.ledger.recordExpense(category: Category.food, payFromId: cash, amount: 500, date: today, key: 'food');
    await make(h, '원화', AccountType.bank, null, currency: Currency.krw);

    final wallets = await h.ledger.walletBalances();
    final summary = BalanceSummary(wallets);
    expect(summary.netWorth[Currency.jpy], 30000, reason: '현금의 −500엔(기록 합계)은 넣지 않는다');
    expect(summary.unset.map((w) => w.name), unorderedEquals(['현금', '원화']));
    final status = AvailableStatus.of(wallets);
    expect(status.kind, AvailableKind.needsBalance);
    expect(status.foreign, isEmpty);
  });

  test('백업은 잔액 미입력 표시를 그대로 옮기고, 표시 칸이 없는 예전 백업 행은 잔액을 넣은 지갑으로 복원한다', () async {
    final source = Harness.memory(today: today);
    addTearDown(source.close);
    await make(source, '현금', AccountType.cash, null);
    await make(source, '은행', AccountType.bank, 0);
    final bytes = await _service(source).create('correct horse');

    final target = Harness.memory(today: today);
    addTearDown(target.close);
    final contents = await _service(target).open(bytes, 'correct horse');
    expect(contents.schemaVersion, 6);
    await _service(target).restore(contents);
    expect({for (final w in await target.ledger.walletBalances()) w.name: w.balanceUnset}, {'현금': true, '은행': false});
    expect(await target.ledger.ledgerHash(), await source.ledger.ledgerHash());

    // 1.2.0(스키마 v5) 이전 백업에는 balance_unset 칸이 없다. 짐작하지 않고 기본값(넣은 것)으로 복원한다.
    final old = await _service(target).open(bytes, 'correct horse');
    for (final row in old.tables['account']!) {
      row.remove('balance_unset');
    }
    final third = Harness.memory(today: today);
    addTearDown(third.close);
    await _service(third).restore(old);
    expect([for (final w in await third.ledger.walletBalances()) w.balanceUnset], [false, false]);
  });
}
