// 실제 SQLite(메모리·파일) 위에서 원장·예정·저장 유지 규칙을 확인한다.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:yenmate/data/ledger_repository.dart';
import 'package:yenmate/data/plan_repository.dart';
import 'package:yenmate/domain/clock.dart';
import 'package:yenmate/domain/ledger.dart';
import 'package:yenmate/domain/local_date.dart';
import 'package:yenmate/domain/money.dart';

import '../support/harness.dart';

void main() {
  final april = LocalDate(2027, 4, 1);
  final may = LocalDate(2027, 5, 1);
  final today = LocalDate(2027, 4, 19);

  late Harness h;
  setUp(() => h = Harness.memory(today: today));
  tearDown(() => h.close());

  Future<int> expenseTotal() async => (await h.ledger.categoryTotals(
    from: april,
    toExclusive: may,
    income: false,
  )).fold<int>(0, (s, t) => s + t.amount);

  Future<int> available() async => BalanceSummary(await h.ledger.walletBalances()).availableJpy;

  test('Q01 대차가 맞지 않으면 분개·전기 모두 rollback', () async {
    final bank = await h.wallet('은행', AccountType.bank, opening: 5000);
    final food = await h.ledger.categoryAccount(Category.food, Currency.jpy);
    final entriesBefore = await h.ledger.entryCount();
    final postingsBefore = await h.ledger.postingCount();

    final result = await h.ledger.postEntry(
      EntryCommand(
        kind: EntryKind.expense,
        eventDate: today,
        postings: [PostingDraft(food.id, Currency.jpy, 1000), PostingDraft(bank, Currency.jpy, -999)],
      ),
      'unbalanced',
      skipPreValidation: true, // 도메인 검증을 건너뛰어도 commit 직전 DB 질의가 막는다
    );

    expect(result, isA<PostInvalid>());
    expect(await h.ledger.entryCount(), entriesBefore);
    expect(await h.ledger.postingCount(), postingsBefore);
    expect(await h.balanceOf(bank), 5000);
  });

  test('Q02 같은 키 동시 저장은 1건, 같은 키·다른 금액은 conflict', () async {
    final bank = await h.wallet('은행', AccountType.bank, opening: 10000);
    final before = await h.ledger.entryCount();

    Future<PostResult> save(int amount) =>
        h.ledger.recordExpense(category: Category.food, payFromId: bank, amount: amount, date: today, key: 'same-key');

    final results = await Future.wait([save(1200), save(1200), save(1200)]);
    expect(results, everyElement(isA<Posted>()));
    expect(results.map((r) => (r as Posted).entryId).toSet().length, 1);
    expect(results.where((r) => !(r as Posted).duplicate).length, 1);
    expect(await h.ledger.entryCount(), before + 1);
    expect(await h.balanceOf(bank), 8800);

    final conflict = await save(1300);
    expect(conflict, isA<PostConflict>());
    expect(await h.ledger.entryCount(), before + 1);
    expect(await h.balanceOf(bank), 8800);
  });

  test('Q03 은행→현금 30,000 이체: 사용가능 금액 불변, 지출 0', () async {
    final bank = await h.wallet('은행', AccountType.bank, opening: 100000);
    final cash = await h.wallet('현금', AccountType.cash);
    final before = await available();

    final r = await h.ledger.recordTransfer(fromId: bank, toId: cash, amount: 30000, date: today, key: 'atm');
    expect(r, isA<Posted>());
    expect(await h.balanceOf(bank), 70000);
    expect(await h.balanceOf(cash), 30000);
    expect(await available(), before);
    expect(await expenseTotal(), 0);
  });

  test('Q37 예정 100,000에 현금 40,000 연결 → 남은 예정 60,000, 재시도 1회 반영, 초과 연결 차단', () async {
    final cash = await h.wallet('현금', AccountType.cash, opening: 50000);
    final plan = await h.plans.addPlan(
      kind: PlanKind.expense,
      title: '교재비',
      amount: 100000,
      dueDate: LocalDate(2027, 4, 30),
      category: Category.otherExpense,
      key: 'plan-books',
    );
    expect(plan, isA<Posted>());
    final occ = (await h.plans.items()).single;

    Future<PostResult> pay(int amount, String key) =>
        h.plans.settle(occurrenceId: occ.occurrenceId, accountId: cash, amount: amount, date: today, key: key);

    expect(await pay(40000, 'settle-1'), isA<Posted>());
    final retry = await pay(40000, 'settle-1');
    expect(retry, isA<Posted>());
    expect((retry as Posted).duplicate, isTrue);

    final after = (await h.plans.items()).single;
    expect(after.matched, 40000);
    expect(after.remaining, 60000);
    expect(await h.balanceOf(cash), 10000, reason: '현금 −40,000');

    final entriesBefore = await h.ledger.entryCount();
    final over = await pay(70000, 'settle-2');
    expect(over, isA<PostInvalid>(), reason: '남은 60,000보다 많이 연결할 수 없다');
    expect(await h.ledger.entryCount(), entriesBefore, reason: '분개도 같이 rollback');

    final o = await h.plans.overview();
    final event = o.forecast.days.expand((d) => d.events).single;
    expect(event.signedMinor, -60000, reason: '예측에는 남은 금액만');
  });

  test('거래 취소는 반대분개로 남고, 두 번 취소하거나 취소를 취소할 수 없다', () async {
    final bank = await h.wallet('은행', AccountType.bank, opening: 20000);
    final spend = await h.ledger.recordExpense(
      category: Category.food,
      payFromId: bank,
      amount: 3000,
      date: LocalDate(2027, 4, 10),
      key: 'lunch',
    ) as Posted;
    final entries = await h.ledger.entryCount();

    final reversal = await h.ledger.reverseEntry(spend.entryId, key: 'reverse:${spend.entryId}');
    expect(reversal, isA<Posted>());
    expect(await h.ledger.entryCount(), entries + 1, reason: '원 거래는 지우지 않는다');
    expect(await h.balanceOf(bank), 20000);
    expect(await expenseTotal(), 0);

    final month = await h.ledger.month(april);
    final original = month.entries.firstWhere((e) => e.id == spend.entryId);
    final rev = month.entries.firstWhere((e) => e.kind == EntryKind.reversal);
    expect(original.isReversed, isTrue);
    expect(rev.eventDate, original.eventDate, reason: '원 거래와 같은 날짜');

    expect(await h.ledger.reverseEntry(spend.entryId, key: 'again'), isA<PostInvalid>());
    expect(await h.ledger.reverseEntry((reversal as Posted).entryId, key: 'rev-rev'), isA<PostInvalid>());
    expect((await h.ledger.trialBalance()).values.every((v) => v == 0), isTrue);
  });

  test('예정에 연결된 거래를 취소하면 예정 남은 금액이 되돌아온다', () async {
    final bank = await h.wallet('은행', AccountType.bank, opening: 400000);
    await h.plans.addPlan(
      kind: PlanKind.tuition,
      title: '학비',
      amount: 350000,
      dueDate: LocalDate(2027, 4, 20),
      key: 't',
    );
    final occ = (await h.plans.items()).single;
    final paid = await h.plans.settle(
      occurrenceId: occ.occurrenceId,
      accountId: bank,
      amount: 350000,
      date: today,
      key: 'pay',
    ) as Posted;
    expect((await h.plans.items()).single.settled, isTrue);

    await h.ledger.reverseEntry(paid.entryId, key: 'undo');
    final again = (await h.plans.items()).single;
    expect(again.settled, isFalse);
    expect(again.remaining, 350000);
    expect(await h.balanceOf(bank), 400000);
  });

  test('환전(원→엔)은 통화별로 대차가 맞고 지출로 잡히지 않는다', () async {
    final krw = await h.wallet('원화 지갑', AccountType.bank, currency: Currency.krw, opening: 1000000);
    final jpy = await h.wallet('엔화 지갑', AccountType.bank);
    final r = await h.ledger.recordExchange(
      fromId: krw,
      fromAmount: 100000,
      toId: jpy,
      toAmount: 10800,
      date: today,
      key: 'fx-1',
    );
    expect(r, isA<Posted>());
    expect(await h.balanceOf(krw), 900000);
    expect(await h.balanceOf(jpy), 10800);
    expect(await available(), 10800, reason: '원화는 사용가능 금액(엔)에 넣지 않는다');
    expect(await expenseTotal(), 0);
    final tb = await h.ledger.trialBalance();
    expect(tb[Currency.krw], 0);
    expect(tb[Currency.jpy], 0);
  });

  test('카드 결제일을 넣으면 미납액이 다음 결제일 유출로 예측된다', () async {
    await h.wallet('은행', AccountType.bank, opening: 50000);
    final card = await h.wallet('카드', AccountType.card, cardPayDay: 27);
    await h.ledger.recordExpense(category: Category.daily, payFromId: card, amount: 8000, date: today, key: 'card');
    final o = await h.plans.overview();
    expect(o.availableJpy, 50000, reason: '카드 사용만으로는 현금이 줄지 않는다');
    expect(o.forecast.balanceOn(LocalDate(2027, 4, 26)), 50000);
    expect(o.forecast.balanceOn(LocalDate(2027, 4, 27)), 42000);
  });

  test('미래 날짜의 실제 거래·0 이하 금액·다른 통화 이체는 저장하지 않는다', () async {
    final bank = await h.wallet('은행', AccountType.bank, opening: 1000);
    final krw = await h.wallet('원화', AccountType.bank, currency: Currency.krw);
    final before = await h.ledger.entryCount();
    expect(
      await h.ledger.recordExpense(
        category: Category.food,
        payFromId: bank,
        amount: 100,
        date: today.addDays(1),
        key: 'f',
      ),
      isA<PostInvalid>(),
    );
    expect(
      await h.ledger.recordExpense(category: Category.food, payFromId: bank, amount: 0, date: today, key: 'z'),
      isA<PostInvalid>(),
    );
    expect(
      await h.ledger.recordTransfer(fromId: bank, toId: krw, amount: 100, date: today, key: 'x'),
      isA<PostInvalid>(),
    );
    expect(await h.ledger.entryCount(), before);
  });

  test('닫힌 지갑에는 기록할 수 없고 지갑 생성은 같은 키로 한 번만', () async {
    final r1 = await h.ledger.createWallet(
      name: '현금',
      type: AccountType.cash,
      currency: Currency.jpy,
      openingMinor: 500,
      key: 'w',
    );
    final r2 = await h.ledger.createWallet(
      name: '현금',
      type: AccountType.cash,
      currency: Currency.jpy,
      openingMinor: 500,
      key: 'w',
    );
    expect((r2 as Posted).duplicate, isTrue);
    expect(r2.entryId, (r1 as Posted).entryId);
    expect(await h.balanceOf(r1.entryId), 500, reason: '기초잔액도 한 번만');

    await h.ledger.closeAccount(r1.entryId);
    expect(
      await h.ledger.recordExpense(
        category: Category.food,
        payFromId: r1.entryId,
        amount: 100,
        date: today,
        key: 'closed',
      ),
      isA<PostInvalid>(),
    );
  });

  test('DB 제약: 계정 통화 불일치·전기 수정·분개 삭제·계정 삭제는 DB가 거부', () async {
    final bank = await h.wallet('은행', AccountType.bank, opening: 1000);
    final fk = await h.db.queryOne('PRAGMA foreign_keys');
    expect(fk!.data.values.first, 1);

    final entry = (await h.db.queryOne('SELECT id FROM entry LIMIT 1'))!.read<String>('id');
    await expectLater(
      h.db.exec(
        "INSERT INTO posting (id, entry_id, account_id, currency, signed_minor) VALUES ('p-x', ?, ?, 'KRW', 5)",
        [entry, bank],
      ),
      throwsA(anything),
    );
    await expectLater(h.db.exec('UPDATE posting SET signed_minor = 1'), throwsA(anything));
    await expectLater(h.db.exec('DELETE FROM posting'), throwsA(anything));
    await expectLater(h.db.exec('DELETE FROM entry'), throwsA(anything));
    await expectLater(h.db.exec('DELETE FROM account WHERE id = ?', [bank]), throwsA(anything));
    expect(await h.balanceOf(bank), 1000);
  });

  test('학비 전에 부족분을 채우고 학비를 낸 뒤에는 이중 계산하지 않는다', () async {
    final bank = await h.wallet('엔화 지갑', AccountType.bank, opening: 320000);
    await h.plans.addPlan(
      kind: PlanKind.tuition,
      title: '학비',
      amount: 350000,
      dueDate: LocalDate(2027, 4, 20),
      key: 't',
    );
    await h.plans.addPlan(kind: PlanKind.salary, title: '급여', amount: 60000, dueDate: LocalDate(2027, 4, 25), key: 's');
    await h.ledger.recordIncome(category: Category.family, receiveToId: bank, amount: 30000, date: today, key: 'topup');

    var o = await h.plans.overview();
    expect(o.forecast.firstShortDate, isNull);
    expect(o.balanceAfterNextTuition, 0);

    h.clock.advance(const Duration(days: 1)); // 4월 20일
    final occ = (await h.plans.items()).firstWhere((i) => i.kind == PlanKind.tuition);
    final paid = await h.plans.settle(
      occurrenceId: occ.occurrenceId,
      accountId: bank,
      amount: 350000,
      date: h.today,
      key: 'pay',
    );
    expect(paid, isA<Posted>());

    o = await h.plans.overview();
    expect(o.availableJpy, 0);
    expect(o.nextTuition, isNull);
    expect(o.forecast.requiredTopUp, 0);
    expect(o.forecast.balanceOn(LocalDate(2027, 4, 25)), 60000);
  });

  test('앱을 닫았다 다시 열어도 지갑·거래·예정·시작 완료 상태가 남는다', () async {
    final dir = await Directory.systemTemp.createTemp('yenmate-test');
    addTearDown(() => dir.delete(recursive: true));
    final file = File('${dir.path}/yenmate.sqlite');
    final clock = FixedClock.tokyoNoon(today);

    final first = Harness(openFileDb(file), clock);
    final bank = await first.wallet('엔화 지갑', AccountType.bank, opening: 320000);
    final card = await first.wallet('카드', AccountType.card);
    await first.ledger.recordExpense(category: Category.food, payFromId: card, amount: 3000, date: today, key: 'food');
    await first.plans.addPlan(
      kind: PlanKind.tuition,
      title: '학비',
      amount: 350000,
      dueDate: LocalDate(2027, 4, 20),
      key: 't',
    );
    await first.ledger.markOnboarded();
    await first.close();

    final second = Harness(openFileDb(file), clock);
    addTearDown(second.close);
    expect(await second.ledger.isOnboarded(), isTrue);
    expect(await second.balanceOf(bank), 320000);
    expect(await second.balanceOf(card), 3000);
    final o = await second.plans.overview();
    expect(o.nextTuition!.expected, 350000);
    expect(o.balanceAfterNextTuition, -30000);
    final totals = await second.ledger.categoryTotals(from: april, toExclusive: may, income: false);
    expect(totals.single.amount, 3000);
  });

  test('새 DB에는 예시 잔액이 하나도 없다', () async {
    expect(await h.ledger.hasAnyWallet(), isFalse);
    expect(await h.ledger.isOnboarded(), isFalse);
    expect(await h.ledger.entryCount(), 0);
    expect(await h.plans.items(), isEmpty);
    final o = await h.plans.overview();
    expect(o.availableJpy, 0);
    expect(o.nextTuition, isNull);
  });
}
