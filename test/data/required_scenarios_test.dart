// 사용자가 반드시 확인하라고 지정한 두 시나리오. 실제 SQLite 트랜잭션 위에서 검증한다.
import 'package:flutter_test/flutter_test.dart';
import 'package:yenmate/data/ledger_repository.dart';
import 'package:yenmate/data/plan_repository.dart';
import 'package:yenmate/domain/ledger.dart';
import 'package:yenmate/domain/local_date.dart';
import 'package:yenmate/domain/money.dart';

import '../support/harness.dart';

void main() {
  test('① 카드로 식비 3,000엔을 쓰고 카드대금을 납부해도 식비 합계는 3,000엔 (Q04)', () async {
    final h = Harness.memory(today: LocalDate(2027, 4, 19));
    addTearDown(h.close);
    final bank = await h.wallet('은행', AccountType.bank, opening: 100000);
    final card = await h.wallet('카드', AccountType.card);
    final april = LocalDate(2027, 4, 1);
    final may = LocalDate(2027, 5, 1);

    Future<int> foodTotal() async {
      final totals = await h.ledger.categoryTotals(from: april, toExclusive: may, income: false);
      return totals.where((t) => t.name == '식비').fold<int>(0, (s, t) => s + t.amount);
    }

    final spend = await h.ledger.recordExpense(
      category: Category.food,
      payFromId: card,
      amount: 3000,
      date: LocalDate(2027, 4, 12),
      key: 'card-food',
    );
    expect(spend, isA<Posted>());
    expect(await foodTotal(), 3000);
    expect(await h.balanceOf(card), 3000, reason: '카드 미납액 3,000엔');
    expect(await h.balanceOf(bank), 100000, reason: '카드 사용 시점에는 현금 이동 없음');

    final pay = await h.ledger.recordTransfer(
      fromId: bank,
      toId: card,
      amount: 3000,
      date: LocalDate(2027, 4, 18),
      key: 'card-payment',
    );
    expect(pay, isA<Posted>());

    expect(await foodTotal(), 3000, reason: '카드대금 납부는 비용이 아니다');
    final allExpenses = await h.ledger.categoryTotals(from: april, toExclusive: may, income: false);
    expect(allExpenses.fold<int>(0, (s, t) => s + t.amount), 3000);
    expect(await h.balanceOf(card), 0, reason: '채무 0');
    expect(await h.balanceOf(bank), 97000, reason: '현금 −3,000');
    expect((await h.ledger.trialBalance()).values.every((v) => v == 0), isTrue);

    final month = await h.ledger.month(april);
    final payment = month.entries.firstWhere((e) => e.kind == EntryKind.transfer);
    expect(payment.isCardPayment, isTrue, reason: '카드 납부는 이체 배지로 표시');
  });

  test('② 잔액 32만·4/20 학비 35만·4/25 급여 6만 → 20일 부족 3만, 25일 예상 잔액 3만 (Q38)', () async {
    final h = Harness.memory(today: LocalDate(2027, 4, 19));
    addTearDown(h.close);
    await h.wallet('엔화 지갑', AccountType.bank, opening: 320000);
    final tuition = await h.plans.addPlan(
      kind: PlanKind.tuition,
      title: '봄학기 학비',
      amount: 350000,
      dueDate: LocalDate(2027, 4, 20),
      key: 'tuition',
    );
    final salary = await h.plans.addPlan(
      kind: PlanKind.salary,
      title: '카페 급여',
      amount: 60000,
      dueDate: LocalDate(2027, 4, 25),
      key: 'salary',
    );
    expect(tuition, isA<Posted>());
    expect(salary, isA<Posted>());

    final o = await h.plans.overview();
    expect(o.availableJpy, 320000);
    expect(o.forecast.firstShortDate, LocalDate(2027, 4, 20));
    expect(o.forecast.balanceOn(LocalDate(2027, 4, 20)), -30000);
    expect(o.forecast.requiredTopUp, 30000, reason: '20일 부족액 3만 엔');
    expect(o.forecast.balanceOn(LocalDate(2027, 4, 25)), 30000, reason: '25일 예상 잔액 3만 엔');
    expect(o.balanceAfterNextTuition, -30000);
    expect(o.nextSalary!.dueDate, LocalDate(2027, 4, 25));
    expect(o.balanceAfterNextSalary, 30000);
    // 월말 합계만 보면 +30,000이라 부족을 놓친다. 일별 최저잔액이 그 차이를 잡는다.
    expect(o.forecast.minEndBalance, -30000);
    expect(formatMoney(o.forecast.requiredTopUp, Currency.jpy), '30,000엔');
  });
}
