// UI 개편 기획서(2판)의 확인 시나리오 중 거래·예산과 환율. 실제 SQLite 위에서 계산한다.
// (시나리오를 계산·저장해도 원장이 그대로인지는 scenario_repository_test.dart에서 확인한다.)
import 'package:flutter_test/flutter_test.dart';
import 'package:yenmate/data/budget_repository.dart';
import 'package:yenmate/data/ledger_repository.dart';
import 'package:yenmate/domain/available.dart';
import 'package:yenmate/domain/fx.dart';
import 'package:yenmate/domain/ledger.dart';
import 'package:yenmate/domain/local_date.dart';
import 'package:yenmate/domain/money.dart';
import 'package:yenmate/domain/rational.dart';

import '../support/harness.dart';

void main() {
  final today = LocalDate(2027, 4, 19);
  final month = today.firstOfMonth;
  final nextMonth = month.addMonthsClamped(1);

  test('현금 1만 엔·월 예산 5천 엔에서 식비 800엔 한 번 → 잔액 9,200엔·월 지출 800엔·예산 잔여 4,200엔, 이체는 지출로 세지 않는다', () async {
    final h = Harness.memory(today: today);
    addTearDown(h.close);
    final cash = await h.wallet('현금', AccountType.cash, opening: 10000);
    final budgets = BudgetRepository(h.db, clock: h.clock);
    expect(await budgets.setBudget(Category.food, 5000), isNull);

    // 홈과 같은 계산: 쓸 수 있는 돈(공통 판정), 이번 달 지출, 예산이 있는 분류에서 남은 돈.
    Future<(int, int, int)> home() async {
      final available = AvailableStatus.of(await h.ledger.walletBalances());
      final report = await h.ledger.report(from: month, toExclusive: nextMonth, budgets: await budgets.budgets());
      final spentInBudget = report.budgets.keys.fold(0, (s, c) => s + (report.expenses[c] ?? 0));
      return (available.jpy, report.expenseTotal, report.budgetTotal - spentInBudget);
    }

    expect(await home(), (10000, 0, 5000));
    final food = await h.ledger.recordExpense(
      category: Category.food,
      payFromId: cash,
      amount: 800,
      date: today,
      key: 'food',
    );
    expect(food, isA<Posted>());
    expect(await home(), (9200, 800, 4200));
    expect(await h.balanceOf(cash), 9200);

    // 내 지갑 사이의 이체는 돈이 옮겨 갈 뿐이라 지출·예산·쓸 수 있는 돈이 그대로다.
    final bank = await h.wallet('은행', AccountType.bank);
    final move = await h.ledger.recordTransfer(fromId: cash, toId: bank, amount: 3000, date: today, key: 'move');
    expect(move, isA<Posted>());
    expect(await home(), (9200, 800, 4200), reason: '이체를 지출로 두 번 세지 않는다');
    expect((await h.balanceOf(cash), await h.balanceOf(bank)), (6200, 3000));
  });

  test('수수료 0·100엔 900원: 1,000엔을 사려면 9,000원, 1,000엔을 팔면 9,000원. 수수료가 붙으면 사는 쪽은 더 내고 파는 쪽은 덜 받는다', () {
    final per100 = Rational.fromInt(900);
    // 환율 계산기의 '엔화를 사려면'(원화를 내고 엔화를 받는다, 올림)과 '엔화를 팔면'(엔화를 내고 원화를 받는다, 내림).
    FxQuoteResult buy(Rational spread) => requiredSend(
      targetReceiveMinor: 1000,
      send: Currency.krw,
      receive: Currency.jpy,
      rate: Rational.fromInt(100) / per100,
      spread: spread,
    );
    FxQuoteResult sell(Rational spread) => quoteReceive(
      sendMinor: 1000,
      send: Currency.jpy,
      receive: Currency.krw,
      rate: per100 / Rational.fromInt(100),
      spread: spread,
    );

    expect((buy(Rational.zero).minor, sell(Rational.zero).minor), (9000, 9000));
    final onePercent = Rational.of(1, 100);
    expect(buy(onePercent).minor, 9091, reason: '9,000 ÷ 0.99 = 9,090.9… → 올림');
    expect(sell(onePercent).minor, 8910, reason: '9,000 × 0.99');
  });
}
