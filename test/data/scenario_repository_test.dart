// '이런 일이 생기면'을 실제 저장소 위에서: 입력을 모으고, 계산하고, 조건을 저장해도
// 가계부·예정·근무는 한 줄도 바뀌지 않는다.
import 'package:flutter_test/flutter_test.dart';
import 'package:yenmate/data/ledger_repository.dart';
import 'package:yenmate/data/plan_repository.dart';
import 'package:yenmate/data/settings_repository.dart';
import 'package:yenmate/data/work_repository.dart';
import 'package:yenmate/domain/forecast.dart';
import 'package:yenmate/domain/ledger.dart';
import 'package:yenmate/domain/local_date.dart';
import 'package:yenmate/domain/money.dart';
import 'package:yenmate/domain/rational.dart';
import 'package:yenmate/domain/scenario.dart';
import 'package:yenmate/domain/worktime.dart';

import '../support/harness.dart';

final today = LocalDate(2027, 4, 19);

/// 원장·예정·근무를 한 번에 찍어 둔다(바뀌었는지 비교용).
Future<List<Object?>> snapshot(Harness h) async => [
  await h.ledger.ledgerHash(),
  [for (final r in await h.db.query('SELECT id FROM entry ORDER BY id')) r.read<String>('id')],
  [for (final i in await h.plans.items()) (i.occurrenceId, i.dueDate, i.expected, i.matched)],
  [
    for (final s in await h.work.shiftsBetween(today.addDays(-60), today.addDays(400)))
      (s.id, s.jobId, s.workDate, s.status),
  ],
  [for (final j in await h.work.jobs()) (j.id, j.hourlyWage, j.payDay)],
];

void main() {
  late Harness h;

  setUp(() async {
    h = Harness.memory(today: today);
    // 100엔 = 900원(1엔 = 9원).
    await h.fx.saveManual(rate: Rational.of(9), date: today);
  });
  tearDown(() => h.close());

  Future<void> tuition(int amount, {LocalDate? due, String key = 'tuition'}) async {
    final r = await h.plans.addPlan(
      kind: PlanKind.tuition,
      title: '학비',
      amount: amount,
      dueDate: due ?? LocalDate(2027, 4, 20),
      category: Category.tuition,
      key: key,
    );
    expect(r, isA<Posted>());
  }

  Future<String> job(String name, {required int wage, required int payDay}) async {
    final r = await h.work.addJob(name: name, hourlyWage: wage, payDay: payDay, key: 'job-$name');
    return (r as Posted).entryId;
  }

  Future<void> shift(String jobId, LocalDate day, {required int from, required int to, String key = 'shift'}) async {
    final r = await h.work.saveShift(
      jobId: jobId,
      status: ShiftStatus.planned,
      workDate: day,
      startMinute: from,
      endMinute: to,
      key: key,
    );
    expect(r, isA<ShiftSaved>());
  }

  FxCondition yenDown5() => FxCondition(id: 'fx', percent: Rational.of(-5), from: today);

  test('입력: 기본 예측·엔화 예정·근무처·환율(100엔 900원)을 저장소에서 모은다', () async {
    await h.wallet('은행', AccountType.bank, opening: 60000);
    await tuition(100000);
    final input = await h.scenarios.input();
    expect(input.today, today);
    expect(input.basePer100, Rational.of(900));
    expect(input.rateDate, today);
    expect(input.base.startBalance, 60000);
    expect(input.flows.single.source, CashEventSource.tuition);
    expect(input.flows.single.remaining, 100000);
  });

  test('학비 10만 엔·가진 엔화 없음: 100엔 900원 → 855원이면 원화 90만 원 → 85만 5천 원', () async {
    await h.wallet('은행', AccountType.bank);
    await tuition(100000);
    final o = simulate(await h.scenarios.input(), [yenDown5()]);
    expect((o.before.krw, o.after.krw), (900000, 855000));
    expect(o.headline, isA<KrwChanges>());
    final k = o.headline as KrwChanges;
    expect((k.yen, k.cause, k.causeAmount), (100000, '학비', 100000));
  });

  test('가진 엔화 6만 엔: 모자라는 4만 엔만 원화로 사서 차이는 1만 8천 원', () async {
    await h.wallet('은행', AccountType.bank, opening: 60000);
    await tuition(100000);
    final o = simulate(await h.scenarios.input(), [yenDown5()]);
    expect((o.before.krw, o.after.krw), (360000, 342000));
    expect(o.before.krw! - o.after.krw!, 18000);
    expect((o.headline as KrwChanges).yen, 40000);
  });

  test('알바 하루 더: 급여일이 학비보다 앞이면 학비 내는 날 잔액이 바뀌고, 뒤면 그대로다', () async {
    await h.wallet('은행', AccountType.bank);
    await tuition(20000, due: LocalDate(2027, 5, 20));
    final early = await job('카페', wage: 1000, payDay: 15);
    final late = await job('편의점', wage: 1000, payDay: 25);
    final input = await h.scenarios.input();
    // 4월 20일에 5시간: 5월 15일(카페) 또는 5월 25일(편의점)에 5,000엔.
    ShiftCondition extra(String id) => ShiftCondition(id: 's', jobId: id, date: LocalDate(2027, 4, 20), minutes: 300);
    final before = simulate(input, const []).before.focus!;
    final a = simulate(input, [extra(early)]).after.focus!;
    final b = simulate(input, [extra(late)]).after.focus!;
    expect((before.date, before.balanceAfter), (LocalDate(2027, 5, 20), -20000));
    expect(a.balanceAfter, -15000, reason: '5월 15일에 받아 학비 날 잔액에 들어간다');
    expect(b.balanceAfter, -20000, reason: '5월 25일에 받아 학비 날에는 아직 없다');
    expect(simulate(input, [extra(late)]).headline, isA<LaterThanFocus>());
  });

  test('조건을 넣고 계산·임시 저장·이름 저장을 해도 가계부·예정·근무는 그대로고, 모두 끄면 원래 계획과 같다', () async {
    final bank = await h.wallet('은행', AccountType.bank, opening: 50000);
    await h.ledger.recordExpense(
      category: Category.food,
      payFromId: bank,
      amount: 1200,
      date: today,
      memo: '점심',
      key: 'lunch',
    );
    await tuition(100000);
    await h.plans.addPlan(
      kind: PlanKind.income,
      title: '장학금',
      amount: 30000,
      dueDate: LocalDate(2027, 4, 30),
      category: Category.scholarship,
      key: 'sch',
    );
    final cafe = await job('카페', wage: 1200, payDay: 25);
    await shift(cafe, LocalDate(2027, 4, 22), from: 10 * 60, to: 15 * 60);
    final before = await snapshot(h);
    final input = await h.scenarios.input();
    final scholarship = input.flows.firstWhere((f) => f.source == CashEventSource.plannedIncome);
    final conditions = <ScenarioCondition>[
      yenDown5(),
      ShiftCondition(id: 's', jobId: cafe, date: LocalDate(2027, 4, 24), minutes: 240),
      PauseCondition(id: 'p', jobId: cafe, start: LocalDate(2027, 4, 21), end: LocalDate(2027, 4, 23)),
      CostCondition(id: 'c', category: Category.food, amount: 10000, month: LocalDate(2027, 5, 1), monthly: false),
      IncomeCondition(id: 'i', occurrenceId: scholarship.id, cut: 10000, delayTo: LocalDate(2027, 5, 10)),
      TuitionCondition(id: 't', occurrenceId: input.flows.first.id, dueDate: LocalDate(2027, 4, 28)),
      ExpenseCondition(id: 'e', name: '노트북 수리', amount: 200000, currency: Currency.krw, date: LocalDate(2027, 5, 2)),
    ];
    final o = simulate(input, conditions);
    expect(o.conflicts, isEmpty);
    expect(o.results.where((r) => !r.applied).map((r) => (r.condition.id, r.missing)), [
      ('p', ScenarioMissing.salaryPlan),
    ]);
    await h.scenarios.saveDraft(conditions);
    expect(await h.scenarios.save(name: '5월이 빠듯할 때', conditions: conditions, key: 'k1'), isA<Posted>());
    expect(await snapshot(h), before, reason: '시뮬레이션·저장은 원장·예정·근무에 쓰지 않는다');

    final off = [for (final c in conditions) c.withOn(false)];
    final all = simulate(await h.scenarios.input(), off);
    final base = all.base;
    expect(all.adjusted.days.map((d) => (d.date, d.endBalance)), base.days.map((d) => (d.date, d.endBalance)));
    expect(
      (all.after.krw, all.after.topUp, all.after.firstShort),
      (all.before.krw, all.before.topUp, all.before.firstShort),
    );
    expect(all.headline, isA<NoChange>());
    expect(all.comparable, isFalse);
  });

  test('임시 조건은 설정에 JSON으로 저장되고 그대로 다시 읽힌다. 비우면 설정에서 지운다', () async {
    final conditions = [yenDown5(), ExpenseCondition(id: 'e', name: '이사', amount: 80000, date: LocalDate(2027, 6, 1))];
    await h.scenarios.saveDraft(conditions);
    final stored = (await h.settings.load())[SettingKey.scenario]!;
    expect(stored, startsWith('{"v":2'));
    final back = await h.scenarios.draft();
    expect([for (final c in back) c.toJson()], [for (final c in conditions) c.toJson()]);
    await h.scenarios.saveDraft(const []);
    expect((await h.settings.load())[SettingKey.scenario], isNull);
    expect(await h.scenarios.draft(), isEmpty);
  });

  test('예전 가정 이름(장학금이 안 들어오면)은 같은 계산이 되는 조건으로 읽는다', () async {
    await h.wallet('은행', AccountType.bank, opening: 300000);
    await h.plans.addPlan(
      kind: PlanKind.income,
      title: '장학금',
      amount: 50000,
      dueDate: LocalDate(2027, 4, 25),
      category: Category.scholarship,
      key: 'sch',
    );
    await h.settings.set(SettingKey.scenario, 'noScholarship');
    final draft = await h.scenarios.draft();
    final cut = draft.single as IncomeCondition;
    expect((cut.cut, cut.cutCurrency, cut.delayTo), (50000, Currency.jpy, null));
    final o = simulate(await h.scenarios.input(), draft);
    expect((o.before.lowest, o.after.lowest), (300000, 300000));
    expect(o.adjusted.balanceOn(LocalDate(2027, 4, 25)), 300000);
  });

  test('이름 저장: 빈 이름·긴 이름·빈 조건은 막고, 같은 키로 두 번 눌러도 한 번만 저장하며, 지우면 사라진다', () async {
    final c = [yenDown5()];
    expect((await h.scenarios.save(name: '  ', conditions: c, key: 'a') as PostInvalid).message, '이름을 입력해 주세요');
    expect(
      (await h.scenarios.save(name: 'ㄱ' * 41, conditions: c, key: 'a') as PostInvalid).message,
      '이름은 40자까지 쓸 수 있어요',
    );
    expect((await h.scenarios.save(name: '환율', conditions: const [], key: 'a') as PostInvalid).message, '저장할 조건이 없어요');
    final first = await h.scenarios.save(name: ' 환율 5% ', conditions: c, key: 'a') as Posted;
    final again = await h.scenarios.save(name: ' 환율 5% ', conditions: c, key: 'a') as Posted;
    expect((again.entryId, again.duplicate), (first.entryId, true));
    final saved = await h.scenarios.saved();
    expect(saved.map((s) => (s.name, encodeConditions(s.conditions))), [('환율 5%', encodeConditions(c))]);
    await h.scenarios.delete(first.entryId);
    expect(await h.scenarios.saved(), isEmpty);
  });

  test('쉬는 기간: 넣어 둔 근무의 기본급이 근무한 달의 다음 달 급여일 급여 예정에서 빠진다', () async {
    await h.wallet('은행', AccountType.bank, opening: 100000);
    final cafe = await job('카페', wage: 1200, payDay: 25);
    final pay = await h.plans.addPlan(
      kind: PlanKind.salary,
      title: '카페 급여',
      amount: 60000,
      dueDate: LocalDate(2027, 5, 25),
      category: Category.salary,
      jobId: cafe,
      key: 'pay',
    );
    expect(pay, isA<Posted>());
    await shift(cafe, LocalDate(2027, 4, 22), from: 10 * 60, to: 14 * 60, key: 's1');
    await shift(cafe, LocalDate(2027, 4, 24), from: 10 * 60, to: 14 * 60, key: 's2');
    final input = await h.scenarios.input();
    final o = simulate(input, [
      PauseCondition(id: 'p', jobId: cafe, start: LocalDate(2027, 4, 20), end: LocalDate(2027, 4, 30)),
    ]);
    final r = o.resultOf('p')!;
    // 8시간 × 1,200엔 = 9,600엔.
    expect((r.applied, r.pay), (true, basicPayEstimate(minutes: 480, hourlyWage: 1200)));
    expect(r.pay, 9600);
    expect(r.changes.single.before - r.changes.single.after, 9600);
    expect(o.adjusted.balanceOn(LocalDate(2027, 5, 25)), 100000 + 60000 - 9600);
  });
}
