// 재무계획 '이런 일이 생기면': 켠 조건만 반영하고, 같은 입력이면 같은 결과. 기대값은 손으로 계산했다.
import 'package:flutter_test/flutter_test.dart';
import 'package:yenmate/domain/forecast.dart';
import 'package:yenmate/domain/fx.dart';
import 'package:yenmate/domain/ledger.dart';
import 'package:yenmate/domain/local_date.dart';
import 'package:yenmate/domain/money.dart';
import 'package:yenmate/domain/rational.dart';
import 'package:yenmate/domain/scenario.dart';
import 'package:yenmate/domain/worktime.dart';

LocalDate d(int month, int day, [int year = 2027]) => LocalDate(year, month, day);

CashEvent ev(LocalDate date, int amount, String ref, CashEventSource source) =>
    CashEvent(date: date, signedMinor: amount, label: ref, source: source, refId: ref);

List<int> balances(ForecastResult f) => [for (final x in f.days) x.endBalance];

PlannedFlow flow(String id, CashEventSource source, Category category, LocalDate date, int remaining, {String? job}) =>
    PlannedFlow(id: id, source: source, category: category, title: id, date: date, remaining: remaining, jobId: job);

Shift planned(String job, LocalDate day, int hours) => Shift(
  id: '$job-${day.toIso()}',
  jobId: job,
  status: ShiftStatus.planned,
  workDate: day,
  span: TimeSpan(day.tokyoWallToUtcMs(10 * 60), day.tokyoWallToUtcMs((10 + hours) * 60)),
);

void main() {
  final per100 = Rational.of(900);

  group('원화로 준비하기(수수료 없음)', () {
    test('엔화를 사는 원화는 올림, 원화를 엔화로 바꾸면 내림', () {
      expect(krwToBuyJpy(100000, per100), 900000);
      expect(krwToBuyJpy(100000, Rational.of(855)), 855000);
      expect(krwToBuyJpy(0, per100), 0);
      expect(krwToBuyJpy(1, Rational.of(90001, 100)), 10, reason: '9.0001원 → 10원');
      expect(jpyFromKrw(300000, per100), 33333, reason: '33,333.3엔 → 내림');
      expect(jpyToPayKrw(200000, per100), 22223, reason: '22,222.2엔 → 올림');
    });

    test('급여일: 말일에 마감하고 다음 달 급여일(그 달에 없으면 말일)', () {
      expect(payDateFor(d(3, 10), 25), d(4, 25));
      expect(payDateFor(d(1, 15), 31), d(2, 28));
      expect(payDateFor(d(12, 5), 10), LocalDate(2028, 1, 10));
    });
  });

  group('환율이 바뀌면', () {
    final asOf = d(4, 1);
    ScenarioInput tuitionOnly(int held) => ScenarioInput(
      base: projectCash(asOf: asOf, startBalance: held, events: [ev(d(4, 20), -100000, '학비', CashEventSource.tuition)]),
      flows: [flow('학비', CashEventSource.tuition, Category.tuition, d(4, 20), 100000)],
      basePer100: per100,
    );

    test('100엔당 900원 → 855원: 학비 10만 엔에 드는 원화가 90만 원 → 85만 5천 원', () {
      final input = tuitionOnly(0);
      final o = simulate(input, [FxCondition(id: 'fx', percent: Rational.of(-5), from: asOf)]);
      expect(o.fx!.assumedPer100(per100), Rational.of(855));
      expect((o.before.krw, o.after.krw), (900000, 855000));
      final h = o.headline as KrwChanges;
      expect(
        (h.fromPer100, h.toPer100, h.yen, h.cause, h.causeAmount),
        (per100, Rational.of(855), 100000, '학비', 100000),
      );
      expect(balances(o.adjusted), balances(input.base), reason: '엔화 잔액은 그대로');
      expect(o.comparable, isTrue);

      // 100엔이 855원이 되면(목표 환율로 넣어도) 같은 결과이고, 변화율은 −5%.
      final byTarget = FxCondition(id: 'fx', targetPer100: Rational.of(855), from: asOf);
      expect(byTarget.percentFrom(per100), Rational.of(-5));
      expect(simulate(input, [byTarget]).after.krw, 855000);
    });

    test('6만 엔을 이미 가지고 있으면 남은 4만 엔만 바꾸므로 차이는 1만 8천 원', () {
      final o = simulate(tuitionOnly(60000), [FxCondition(id: 'fx', percent: Rational.of(-5), from: asOf)]);
      expect((o.before.krw, o.after.krw), (360000, 342000));
      expect(o.before.krw! - o.after.krw!, 18000);
      expect((o.headline as KrwChanges).yen, 40000);
    });

    test('가진 엔화로 충분하거나, 바꿀 날이 가정한 날보다 앞이면 원화가 달라지지 않는다', () {
      final enough = simulate(tuitionOnly(100000), [FxCondition(id: 'fx', percent: Rational.of(5), from: asOf)]);
      expect((enough.before.krw, enough.after.krw), (0, 0));
      expect(enough.headline, isA<FxNoEffect>().having((h) => h.enoughYen, 'enoughYen', isTrue));

      final later = simulate(tuitionOnly(0), [FxCondition(id: 'fx', percent: Rational.of(5), from: d(4, 21))]);
      expect((later.before.krw, later.after.krw), (900000, 900000));
      expect(later.headline, isA<FxNoEffect>().having((h) => h.enoughYen, 'enoughYen', isFalse));
    });

    test('환율이 없으면 원화는 셀 수 없다고 두고(0이 아님), 환율 조건은 계산에서 뺀다', () {
      final input = ScenarioInput(base: tuitionOnly(0).base, flows: tuitionOnly(0).flows);
      final o = simulate(input, [FxCondition(id: 'fx', percent: Rational.of(-5), from: asOf)]);
      expect(o.before.krw, isNull);
      expect(o.after.krw, isNull);
      expect(o.results.single.missing, ScenarioMissing.fxRate);
      expect(o.comparable, isFalse);
    });
  });

  group('알바 하루 더·덜', () {
    // 시작 80,000 → 4/20 학비 −100,000 = −20,000.
    final asOf = d(3, 1);
    final base = projectCash(
      asOf: asOf,
      startBalance: 80000,
      events: [ev(d(4, 20), -100000, '학비', CashEventSource.tuition)],
    );
    const early = PayJob(id: 'a', name: '편의점', hourlyWage: 1000, payDay: 15);
    const late = PayJob(id: 'b', name: '카페', hourlyWage: 1000, payDay: 25);
    final input = ScenarioInput(
      base: base,
      flows: [flow('학비', CashEventSource.tuition, Category.tuition, d(4, 20), 100000)],
      jobs: const [early, late],
    );

    test('급여일이 학비 전이면 학비 내는 날 잔액이 달라지고, 뒤면 그대로다', () {
      // 3/10에 5시간 더: 5 × 1,000 = 5,000엔.
      final before = simulate(input, [ShiftCondition(id: 's', jobId: 'a', date: d(3, 10), minutes: 300)]);
      final after = simulate(input, [ShiftCondition(id: 's', jobId: 'b', date: d(3, 10), minutes: 300)]);
      expect((before.results.single.pay, before.results.single.payDate), (5000, d(4, 15)));
      expect((after.results.single.pay, after.results.single.payDate), (5000, d(4, 25)));

      // 4/15 +5,000 = 85,000 → 4/20 −100,000 = −15,000
      expect(balances(before.adjusted), [85000, -15000]);
      expect(before.after.focus!.balanceAfter, -15000);
      expect(before.headline, isA<ShortfallChanges>().having((h) => (h.before, h.after), 'topUp', (20000, 15000)));

      // 4/20 −20,000 → 4/25 +5,000 = −15,000. 학비 내는 날은 그대로 −20,000.
      expect(balances(after.adjusted), [-20000, -15000]);
      expect(after.after.focus!.balanceAfter, -20000);
      expect(after.before.focus!.balanceAfter, -20000);
      final h = after.headline as LaterThanFocus;
      expect((h.kind, h.amount, h.date, h.focus.label, h.focusShort), (LaterKind.earnMore, 5000, d(4, 25), '학비', true));
    });

    test('하루 덜 하면 그 달 급여 예정에서 빼고, 급여 예정이 없으면 계산하지 않는다', () {
      final withPay = ScenarioInput(
        base: projectCash(asOf: asOf, startBalance: 0, events: [ev(d(4, 24), 60000, '카페 급여', CashEventSource.salary)]),
        flows: [flow('카페 급여', CashEventSource.salary, Category.salary, d(4, 24), 60000, job: 'b')],
        jobs: const [late],
      );
      // 급여일이 일요일(4/25)이라 하루 당겨 넣은 4/24 예정에서 4,000엔을 뺀다.
      final less = simulate(withPay, [ShiftCondition(id: 's', jobId: 'b', date: d(3, 12), minutes: 240, more: false)]);
      expect(less.results.single.changes.map((c) => (c.before, c.after)), [(60000, 56000)]);
      expect(balances(less.adjusted), [56000]);

      final none = simulate(input, [ShiftCondition(id: 's', jobId: 'b', date: d(3, 12), minutes: 240, more: false)]);
      expect((none.results.single.missing, none.results.single.missingDate), (ScenarioMissing.salaryPlan, d(4, 25)));
      expect(balances(none.adjusted), balances(base));
    });

    test('시급·급여일이 없거나 근무처가 없으면 무엇이 빠졌는지 알려 준다', () {
      final jobs = ScenarioInput(
        base: base,
        jobs: const [
          PayJob(id: 'w', name: '시급 없음', payDay: 25),
          PayJob(id: 'p', name: '급여일 없음', hourlyWage: 1100),
        ],
      );
      ScenarioMissing? missing(String job) =>
          simulate(jobs, [ShiftCondition(id: 's', jobId: job, date: d(3, 3), minutes: 60)]).results.single.missing;
      expect(
        [missing('w'), missing('p'), missing('없는 곳')],
        [ScenarioMissing.wage, ScenarioMissing.payDay, ScenarioMissing.job],
      );
    });
  });

  test('알바를 쉬면 넣어 둔 근무만큼 급여일마다 빠진다(근무가 없으면 계산하지 않음)', () {
    const job = PayJob(id: 'c', name: '카페', hourlyWage: 1200, payDay: 25);
    final input = ScenarioInput(
      base: projectCash(
        asOf: d(4, 1),
        startBalance: 0,
        events: [ev(d(5, 25), 30000, 'p5', CashEventSource.salary), ev(d(6, 25), 30000, 'p6', CashEventSource.salary)],
      ),
      flows: [
        flow('p5', CashEventSource.salary, Category.salary, d(5, 25), 30000, job: 'c'),
        flow('p6', CashEventSource.salary, Category.salary, d(6, 25), 30000, job: 'c'),
      ],
      jobs: const [job],
      shifts: [planned('c', d(4, 5), 5), planned('c', d(4, 12), 4), planned('c', d(5, 3), 3)],
    );
    // 4/10~5/5 쉼: 4월 4/12 4시간 = 4,800엔(5/25에서 뺌), 5월 5/3 3시간 = 3,600엔(6/25에서 뺌). 4/5는 그대로.
    expect(pauseLoss(input.shifts, job, d(4, 10), d(5, 5)), [
      (payDate: d(5, 25), minutes: 240, pay: 4800),
      (payDate: d(6, 25), minutes: 180, pay: 3600),
    ]);
    final o = simulate(input, [PauseCondition(id: 'p', jobId: 'c', start: d(4, 10), end: d(5, 5))]);
    expect(balances(o.adjusted), [25200, 51600]);
    expect(o.results.single.pay, 8400);

    final empty = simulate(input, [PauseCondition(id: 'p', jobId: 'c', start: d(6, 1), end: d(6, 30))]);
    expect(empty.results.single.missing, ScenarioMissing.noShifts);
  });

  group('지출·수입·학비', () {
    final asOf = d(4, 1);
    // 시작 200,000 · 4/20 장학금 +50,000 · 4/25 월세 −70,000 · 5/20 학비 −300,000 · 5/25 월세 −70,000
    final base = projectCash(
      asOf: asOf,
      startBalance: 200000,
      events: [
        ev(d(4, 20), 50000, 'scholar', CashEventSource.plannedIncome),
        ev(d(4, 25), -70000, 'rent4', CashEventSource.plannedExpense),
        ev(d(5, 20), -300000, 'tuition', CashEventSource.tuition),
        ev(d(5, 25), -70000, 'rent5', CashEventSource.plannedExpense),
      ],
    );
    final input = ScenarioInput(
      base: base,
      flows: [
        flow('scholar', CashEventSource.plannedIncome, Category.scholarship, d(4, 20), 50000),
        flow('rent4', CashEventSource.plannedExpense, Category.housing, d(4, 25), 70000),
        flow('tuition', CashEventSource.tuition, Category.tuition, d(5, 20), 300000),
        flow('rent5', CashEventSource.plannedExpense, Category.housing, d(5, 25), 70000),
      ],
      basePer100: per100,
    );

    test('기본(손계산)', () {
      expect(balances(base), [250000, 180000, -120000, -190000]);
      expect((base.firstShortDate, base.requiredTopUp), (d(5, 20), 190000));
    });

    test('월세가 4월부터 매달 5,000엔 오르면, 10% 오르면, 4월 한 번만 오르면', () {
      final amount = simulate(input, [
        CostCondition(id: 'c', category: Category.housing, amount: 5000, month: d(4, 1)),
      ]);
      expect(balances(amount.adjusted), [250000, 175000, -125000, -200000]);
      final percent = simulate(input, [
        CostCondition(id: 'c', category: Category.housing, percent: Rational.of(10), month: d(4, 1)),
      ]);
      expect(balances(percent.adjusted), [250000, 173000, -127000, -204000]);
      final once = simulate(input, [
        CostCondition(id: 'c', category: Category.housing, amount: 5000, month: d(4, 1), monthly: false),
      ]);
      expect(balances(once.adjusted), [250000, 175000, -125000, -195000]);
    });

    test('예정이 없는 생활비가 늘면 그달 1일(이번 달이면 오늘)에 나간다고 보고, 비율이나 줄이기는 계산하지 않는다', () {
      final food = simulate(input, [CostCondition(id: 'f', category: Category.food, amount: 10000, month: d(4, 1))]);
      expect(food.adjusted.days.map((x) => (x.date, x.endBalance)).take(2), [(d(4, 1), 190000), (d(4, 20), 240000)]);
      expect(food.adjusted.dayOf(d(5, 1))!.endBalance, 160000);
      for (final c in [
        CostCondition(id: 'f', category: Category.food, percent: Rational.of(10), month: d(4, 1)),
        CostCondition(id: 'f', category: Category.food, amount: -3000, month: d(4, 1)),
      ]) {
        expect(simulate(input, [c]).results.single.missing, ScenarioMissing.costPlan);
      }
    });

    test('장학금이 5/20으로 늦어지고 30만 원 줄면(100엔 900원 → 33,333엔)', () {
      final o = simulate(input, [
        IncomeCondition(id: 'i', occurrenceId: 'scholar', cut: 300000, cutCurrency: Currency.krw, delayTo: d(5, 20)),
      ]);
      // 4/25 −70,000 = 130,000 → 5/20 −300,000 +16,667 = −153,333 → 5/25 −70,000 = −223,333
      expect(balances(o.adjusted), [130000, -153333, -223333]);
      expect(o.results.single.changes.single.after, 16667);
      expect(o.headline, isA<ShortfallChanges>().having((h) => (h.before, h.after), 'topUp', (190000, 223333)));
    });

    test('학비 날짜·금액이 바뀌면, 큰 지출(원화)이 생기면', () {
      final tuition = simulate(input, [
        TuitionCondition(id: 't', occurrenceId: 'tuition', dueDate: d(4, 30), amount: 250000),
      ]);
      expect(balances(tuition.adjusted), [250000, 180000, -70000, -140000]);
      expect(tuition.after.focus!.date, d(4, 30));
      expect(
        tuition.headline,
        isA<ShortfallAppears>().having((h) => (h.date, h.deficit, h.cause), 'h', (d(4, 30), 70000, 'tuition')),
      );

      final flight = simulate(input, [
        ExpenseCondition(id: 'e', name: '항공권', amount: 200000, currency: Currency.krw, date: d(4, 10)),
      ]);
      // 20만 원 ÷ 9 = 22,222.2 → 22,223엔(올림)
      expect(balances(flight.adjusted), [177777, 227777, 157777, -142223, -212223]);
      // 엔화가 5% 내려가면(855원) 같은 20만 원이 23,392엔.
      final both = simulate(input, [
        FxCondition(id: 'fx', percent: Rational.of(-5), from: asOf),
        ExpenseCondition(id: 'e', name: '항공권', amount: 200000, currency: Currency.krw, date: d(4, 10)),
      ]);
      expect(both.results.last.changes.single.after, -23392);
    });
  });

  group('조건 다루기', () {
    final asOf = d(4, 1);
    final base = projectCash(
      asOf: asOf,
      startBalance: 0,
      events: [ev(d(4, 20), -100000, '학비', CashEventSource.tuition)],
    );
    final input = ScenarioInput(
      base: base,
      flows: [flow('학비', CashEventSource.tuition, Category.tuition, d(4, 20), 100000)],
      jobs: const [PayJob(id: 'j', name: '카페', hourlyWage: 1000, payDay: 25)],
      basePer100: per100,
    );

    test('모두 끄면 원래 계획과 같고, 입력도 바뀌지 않는다', () {
      final before = balances(base);
      final o = simulate(input, [
        FxCondition(id: 'fx', on: false, percent: Rational.of(-5), from: asOf),
        TuitionCondition(id: 't', on: false, occurrenceId: '학비', amount: 1),
        ExpenseCondition(id: 'e', on: false, name: '이사', amount: 80000, date: d(4, 5)),
      ]);
      expect(o.results, isEmpty);
      expect(o.comparable, isFalse);
      expect(balances(o.adjusted), before);
      expect((o.after.krw, o.after.topUp, o.after.firstShort), (o.before.krw, o.before.topUp, o.before.firstShort));
      expect(o.headline, isA<NoChange>());

      // 켜서 계산해도 기본 예측은 그대로다.
      simulate(input, [ExpenseCondition(id: 'e', name: '이사', amount: 80000, date: d(4, 5))]);
      expect(balances(base), before);
      expect(simulate(input, const []).adjusted.days.length, base.days.length);
    });

    test('같은 것을 다르게 바꾸는 두 조건은 계산하지 않고, 나중에 넣은 조건을 알려 준다', () {
      final o = simulate(input, [
        FxCondition(id: 'fx1', percent: Rational.of(-5), from: asOf),
        TuitionCondition(id: 't1', occurrenceId: '학비', dueDate: d(4, 25)),
        TuitionCondition(id: 't2', occurrenceId: '학비', amount: 90000),
        FxCondition(id: 'fx2', targetPer100: Rational.of(950), from: asOf),
        ShiftCondition(id: 's', jobId: 'j', date: d(4, 8), minutes: 300),
        PauseCondition(id: 'p', jobId: 'j', start: d(4, 6), end: d(4, 10)),
        ExpenseCondition(id: 'e1', name: '이사', amount: 1000, date: d(4, 5)),
        ExpenseCondition(id: 'e2', name: '이사', amount: 1000, date: d(4, 5)),
      ]);
      expect(o.conflicts.map((c) => (c.first.id, c.second.id, c.target.kind)), [
        ('t1', 't2', ScenarioTargetKind.plan),
        ('fx1', 'fx2', ScenarioTargetKind.fx),
        ('s', 'p', ScenarioTargetKind.work),
      ]);
      expect(o.comparable, isFalse);
      expect(balances(o.adjusted), balances(base));

      // 하나를 끄면 계산한다.
      final fixed = simulate(input, [
        FxCondition(id: 'fx1', percent: Rational.of(-5), from: asOf),
        FxCondition(id: 'fx2', on: false, targetPer100: Rational.of(950), from: asOf),
      ]);
      expect(fixed.conflicts, isEmpty);
      expect(fixed.after.krw, 855000);
    });

    test('같은 조건이면 넣은 순서와 상관없이 결과가 같다', () {
      final a = [
        ExpenseCondition(id: 'e', name: '이사', amount: 30000, date: d(4, 5)),
        TuitionCondition(id: 't', occurrenceId: '학비', amount: 80000),
      ];
      expect(balances(simulate(input, a).adjusted), balances(simulate(input, a.reversed.toList()).adjusted));
      expect(balances(simulate(input, a).adjusted), [-30000, -110000]);
    });

    test('저장했다 읽어도 같고, 깨진 항목과 모르는 종류는 버린다', () {
      final all = <ScenarioCondition>[
        FxCondition(id: '1', percent: Rational.of(75, 10), from: asOf),
        FxCondition(id: '2', on: false, targetPer100: Rational.of(9505, 10), from: asOf),
        ShiftCondition(id: '3', jobId: 'j', date: d(4, 8), minutes: 330, more: false),
        PauseCondition(id: '4', jobId: 'j', start: d(4, 6), end: d(4, 10)),
        CostCondition(id: '5', category: Category.housing, amount: -3000, month: d(5, 1), monthly: false),
        CostCondition(id: '6', category: Category.food, percent: Rational.of(-10), month: d(4, 1)),
        IncomeCondition(id: '7', occurrenceId: 'x', cut: 300000, cutCurrency: Currency.krw),
        IncomeCondition(id: '8', occurrenceId: 'x', delayTo: d(5, 1)),
        TuitionCondition(id: '9', occurrenceId: '학비', dueDate: d(4, 30)),
        ExpenseCondition(id: '10', name: '항공권', amount: 250000, currency: Currency.krw, date: d(4, 3)),
      ];
      final back = decodeConditions(encodeConditions(all))!;
      expect([for (final c in back) c.toJson()], [for (final c in all) c.toJson()]);
      expect(
        decodeConditions(
          '{"v":2,"conditions":[{"type":"fx","id":"a","from":"2027-04-01"},{"type":"warp","id":"b"},'
          '{"type":"expense","id":"c","name":"이사","amount":5000,"currency":"JPY","date":"2027-04-05"}]}',
        )!.map((c) => c.id),
        ['c'],
      );
      expect(decodeConditions(null), isEmpty);
      expect(decodeConditions('{깨짐'), isEmpty);
      expect(decodeConditions('rentUp'), isNull, reason: '예전 형식');
    });
  });

  test('예전 버전에서 켠 가정(장학금 0·첫 급여 절반·주거비 10%·원화 5% 약세)을 같은 계산으로 옮긴다', () {
    // 시작 100,000 · 4/20 장학금 +50,000 · 4/25 급여 +80,000 · 4/30 월세 −70,001 · 5/20 학비 −200,000
    // · 5/25 급여 +80,000 · 5/30 관리비 −5
    final asOf = d(4, 19);
    final events = [
      ev(d(4, 20), 50000, 's', CashEventSource.plannedIncome),
      ev(d(4, 25), 80000, 'p1', CashEventSource.salary),
      ev(d(4, 30), -70001, 'r1', CashEventSource.plannedExpense),
      ev(d(5, 20), -200000, 't', CashEventSource.tuition),
      ev(d(5, 25), 80000, 'p2', CashEventSource.salary),
      ev(d(5, 30), -5, 'r2', CashEventSource.plannedExpense),
    ];
    final flows = [
      flow('s', CashEventSource.plannedIncome, Category.scholarship, d(4, 20), 50000),
      flow('p1', CashEventSource.salary, Category.salary, d(4, 25), 80000),
      flow('r1', CashEventSource.plannedExpense, Category.housing, d(4, 30), 70001),
      flow('t', CashEventSource.tuition, Category.tuition, d(5, 20), 200000),
      flow('p2', CashEventSource.salary, Category.salary, d(5, 25), 80000),
      flow('r2', CashEventSource.plannedExpense, Category.housing, d(5, 30), 5),
    ];
    final input = ScenarioInput(
      base: projectCash(asOf: asOf, startBalance: 100000, events: events),
      flows: flows,
      basePer100: Rational.of(926),
    );
    final conditions = legacyConditions(
      'noScholarship,unpaidTwoWeeks,rentUp,wonWeaker,unknown',
      today: asOf,
      flows: flows,
    );
    expect(conditions.map((c) => c.type), ['income', 'income', 'cost', 'fx']);
    final o = simulate(input, conditions);
    // 장학금 0 → 4/25 +40,000 = 140,000 → 4/30 −77,001 = 62,999 → 5/20 −200,000 = −137,001
    // → 5/25 +80,000 = −57,001 → 5/30 −6 = −57,007
    expect(balances(o.adjusted), [140000, 62999, -137001, -57001, -57007]);
    expect(o.fx!.assumedPer100(Rational.of(926)), Rational.of(97230, 100));
    expect(legacyConditions('', today: asOf, flows: flows), isEmpty);
  });
}
