// 반복 예정·예산·기간 보고서·환율 기간 조회. 기대값은 손으로 계산한 숫자다.
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:yenmate/data/budget_repository.dart';
import 'package:yenmate/data/fx_repository.dart';
import 'package:yenmate/data/ledger_repository.dart';
import 'package:yenmate/data/plan_repository.dart';
import 'package:yenmate/domain/ledger.dart';
import 'package:yenmate/domain/local_date.dart';
import 'package:yenmate/domain/money.dart';
import 'package:yenmate/domain/rational.dart';
import 'package:yenmate/domain/report.dart';

import '../support/harness.dart';

void main() {
  final today = LocalDate(2027, 4, 19);

  group('매월 반복 예정', () {
    test('1월 31일부터 4번: 2월은 28일, 3월 31일, 4월 30일(그 달에 없는 날은 말일)', () {
      expect(repeatDates(LocalDate(2027, 1, 31), 4), [
        LocalDate(2027, 1, 31),
        LocalDate(2027, 2, 28),
        LocalDate(2027, 3, 31),
        LocalDate(2027, 4, 30),
      ]);
      expect(repeatDates(LocalDate(2028, 1, 31), 2)[1], LocalDate(2028, 2, 29), reason: '윤년');
      expect(repeatDates(LocalDate(2027, 11, 15), 3).last, LocalDate(2028, 1, 15), reason: '해 넘김');
    });

    test('월세 3회를 넣으면 회차가 따로 잡히고, 이번 회차만 또는 이후 모두 뺄 수 있다', () async {
      final h = Harness.memory(today: today);
      addTearDown(h.close);
      await h.wallet('은행', AccountType.bank, opening: 300000);
      final r = await h.plans.addPlan(
        kind: PlanKind.expense,
        title: '월세',
        amount: 70000,
        dueDate: LocalDate(2027, 4, 30),
        category: Category.housing,
        repeatCount: 3,
        key: 'rent',
      );
      expect(r, isA<Posted>());
      var items = await h.plans.items();
      expect(items.map((i) => (i.dueDate, i.ordinal, i.repeatCount)), [
        (LocalDate(2027, 4, 30), 1, 3),
        (LocalDate(2027, 5, 30), 2, 3),
        (LocalDate(2027, 6, 30), 3, 3),
      ]);
      expect(items.every((i) => i.recurring && i.category == Category.housing), isTrue);

      // 예측: 300,000 → 230,000 → 160,000 → 90,000
      var f = (await h.plans.overview()).forecast;
      expect(f.days.map((d) => d.endBalance), [230000, 160000, 90000]);

      await h.plans.cancelOccurrence(items[1].occurrenceId);
      items = await h.plans.items();
      expect(items.map((i) => i.ordinal), [1, 3]);
      f = (await h.plans.overview()).forecast;
      expect(f.days.map((d) => d.endBalance), [230000, 160000]);

      await h.plans.cancelOccurrence(items.first.occurrenceId, andLater: true);
      expect(await h.plans.items(), isEmpty);
      expect((await h.plans.overview()).forecast.days, isEmpty);
    });

    test('일부만 처리한 회차를 빼면 처리한 금액만 완료로 남고 예측에서는 빠진다', () async {
      final h = Harness.memory(today: today);
      addTearDown(h.close);
      final bank = await h.wallet('은행', AccountType.bank, opening: 300000);
      await h.plans.addPlan(
        kind: PlanKind.tuition,
        title: '학비',
        amount: 100000,
        dueDate: LocalDate(2027, 4, 20),
        repeatCount: 2,
        key: 'tuition',
      );
      final first = (await h.plans.items()).first;
      await h.plans.settle(occurrenceId: first.occurrenceId, accountId: bank, amount: 40000, date: today, key: 's1');
      await h.plans.cancelOccurrence(first.occurrenceId);
      final o = await h.plans.overview();
      final done = o.settledItems.single;
      expect((done.cancelled, done.matched, done.remaining), (true, 40000, 0));
      expect(o.openItems.single.ordinal, 2);
      // 260,000(낸 뒤 잔액) − 2회차 100,000
      expect(o.forecast.days.single.endBalance, 160000);
    });

    test('반복은 1~24회만, 같은 키로 두 번 저장해도 한 번만 들어간다', () async {
      final h = Harness.memory(today: today);
      addTearDown(h.close);
      Future<PostResult> add(int n, String key) => h.plans.addPlan(
        kind: PlanKind.salary,
        title: '급여',
        amount: 80000,
        dueDate: LocalDate(2027, 4, 25),
        repeatCount: n,
        key: key,
      );
      expect(await add(25, 'a'), isA<PostInvalid>());
      expect(await add(0, 'b'), isA<PostInvalid>());
      expect(await add(24, 'c'), isA<Posted>());
      expect(((await add(24, 'c')) as Posted).duplicate, isTrue);
      final items = await h.plans.items();
      expect(items.length, 24);
      expect(items.last.dueDate, LocalDate(2029, 3, 25));
    });
  });

  group('예산', () {
    test('정하기·바꾸기·지우기, 수입 분류와 0엔은 거절', () async {
      final h = Harness.memory(today: today);
      addTearDown(h.close);
      final budgets = BudgetRepository(h.db, clock: h.clock);
      expect(await budgets.setBudget(Category.food, 40000), isNull);
      expect(await budgets.setBudget(Category.food, 45000), isNull);
      expect(await budgets.setBudget(Category.housing, 70000), isNull);
      expect(await budgets.budgets(), {Category.food: 45000, Category.housing: 70000});
      expect(await budgets.setBudget(Category.salary, 1000), isNotNull);
      expect(await budgets.setBudget(Category.food, 0), isNotNull);
      expect(await budgets.setBudget(Category.food, null), isNull);
      expect(await budgets.budgets(), {Category.housing: 70000});
    });
  });

  group('기간 보고서', () {
    test('기간 끝은 모두 이번 달 말: 이번 달·지난달·최근 3개월·올해', () {
      expect(ReportRange.thisMonth.bounds(today), (LocalDate(2027, 4, 1), LocalDate(2027, 5, 1)));
      expect(ReportRange.lastMonth.bounds(today), (LocalDate(2027, 3, 1), LocalDate(2027, 4, 1)));
      expect(ReportRange.last3Months.bounds(today), (LocalDate(2027, 2, 1), LocalDate(2027, 5, 1)));
      expect(ReportRange.thisYear.bounds(today), (LocalDate(2027, 1, 1), LocalDate(2027, 5, 1)));
      expect(ReportRange.lastMonth.bounds(LocalDate(2027, 1, 5)), (LocalDate(2026, 12, 1), LocalDate(2027, 1, 1)));
    });

    test('수입이 없으면 저축률은 계산하지 않는다(0%로 만들지 않음)', () async {
      final h = Harness.memory(today: today);
      addTearDown(h.close);
      final cash = await h.wallet('현금', AccountType.cash, opening: 50000);
      await h.ledger.recordExpense(category: Category.food, payFromId: cash, amount: 3000, date: today, key: 'e1');
      final (from, to) = ReportRange.thisMonth.bounds(today);
      final r = await h.ledger.report(from: from, toExclusive: to, budgets: const {});
      expect((r.incomeTotal, r.expenseTotal, r.savings), (0, 3000, -3000));
      expect(r.savingsRate, isNull);
    });

    test('수입 200,000·지출 식비 45,000·주거비 70,000(취소한 5,000 제외) → 남은 돈 85,000, 저축률 42.5%', () async {
      final h = Harness.memory(today: today);
      addTearDown(h.close);
      final bank = await h.wallet('은행', AccountType.bank, opening: 100000);
      final krw = await h.wallet('원화', AccountType.bank, currency: Currency.krw, opening: 100000);
      await h.ledger.recordIncome(
        category: Category.salary,
        receiveToId: bank,
        amount: 200000,
        date: LocalDate(2027, 4, 10),
        key: 'i',
      );
      await h.ledger.recordExpense(
        category: Category.food,
        payFromId: bank,
        amount: 45000,
        date: LocalDate(2027, 4, 11),
        key: 'f',
      );
      await h.ledger.recordExpense(
        category: Category.housing,
        payFromId: bank,
        amount: 70000,
        date: LocalDate(2027, 4, 1),
        key: 'h',
      );
      final wrong = await h.ledger.recordExpense(
        category: Category.leisure,
        payFromId: bank,
        amount: 5000,
        date: LocalDate(2027, 4, 12),
        key: 'x',
      );
      await h.ledger.reverseEntry((wrong as Posted).entryId, key: 'rx');
      await h.ledger.recordExpense(category: Category.food, payFromId: krw, amount: 12000, date: today, key: 'k');
      // 3월 지출은 이번 달 보고서에 들어가지 않는다.
      await h.ledger.recordExpense(
        category: Category.food,
        payFromId: bank,
        amount: 9999,
        date: LocalDate(2027, 3, 31),
        key: 'm',
      );

      final (from, to) = ReportRange.thisMonth.bounds(today);
      final r = await h.ledger.report(
        from: from,
        toExclusive: to,
        budgets: {Category.food: 40000, Category.housing: 80000},
      );
      expect(r.expenses, {Category.food: 45000, Category.housing: 70000});
      expect(r.incomes, {Category.salary: 200000});
      expect(r.savings, 85000);
      expect(formatPercent(r.savingsRate!), '42.5%');
      expect(r.rankedExpenses.map((e) => e.key), [Category.housing, Category.food]);
      expect(r.overBudget, [Category.food]);
      expect(r.otherCurrencyExpense, {Currency.krw: 12000});
      expect(r.months, 1);

      // 최근 3개월은 월 예산 × 3
      final (f3, t3) = ReportRange.last3Months.bounds(today);
      final r3 = await h.ledger.report(from: f3, toExclusive: t3, budgets: {Category.food: 40000});
      expect(r3.months, 3);
      expect(r3.budgetFor(Category.food), 120000);
      expect(r3.expenses[Category.food], 45000 + 9999);
      expect(r3.overBudget, isEmpty);
    });

    test('백분율: 0.1% 단위 반올림, 음수는 마이너스 기호', () {
      expect(formatPercent(Rational.of(1, 8)), '12.5%');
      expect(formatPercent(Rational.of(2, 3)), '66.7%');
      expect(formatPercent(Rational.of(-3000, 2000)), '−150.0%');
      expect(formatPercent(Rational.zero), '0.0%');
    });
  });

  group('환율 기간', () {
    http.Response range(List<(String, String)> rows) => http.Response(
      '[${rows.map((r) => '{"date":"${r.$1}","base":"JPY","quote":"KRW","rate":${r.$2}}').join(',')}]',
      200,
      headers: {'content-type': 'application/json'},
    );

    test('기간을 한 번 받아 날짜별로 하나씩 오래된 순으로 주고, 같은 날 다시 열면 받지 않는다', () async {
      final requests = <Uri>[];
      final h = Harness.memory(
        today: today,
        httpClient: MockClient((req) async {
          requests.add(req.url);
          return range([('2027-04-15', '9.21'), ('2027-04-16', '9.26'), ('2027-04-19', '9.3')]);
        }),
      );
      addTearDown(h.close);
      expect((await h.fx.fetchHistory(7)).status, FxRefreshStatus.updated);
      expect(requests.single.path, '/v2/rates');
      expect(requests.single.queryParameters, {
        'base': 'JPY',
        'quotes': 'KRW',
        'from': '2027-04-12',
        'to': '2027-04-19',
      });
      final obs = await h.fx.history(today.addDays(-7), today);
      expect(obs.map((o) => (o.rateDate.toIso(), o.per100.toDecimalString(2))), [
        ('2027-04-15', '921.00'),
        ('2027-04-16', '926.00'),
        ('2027-04-19', '930.00'),
      ]);
      expect((await h.fx.fetchHistory(7)).status, FxRefreshStatus.skippedFresh);
      expect(requests, hasLength(1));
    });

    test('받은 값이 이상하면(0 이하) 저장하지 않는다', () async {
      final h = Harness.memory(today: today, httpClient: MockClient((_) async => range([('2027-04-16', '0')])));
      addTearDown(h.close);
      expect((await h.fx.fetchHistory(30)).status, FxRefreshStatus.rejected);
      expect(await h.fx.history(today.addDays(-30), today), isEmpty);
    });
  });
}
