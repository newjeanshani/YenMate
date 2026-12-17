// UI 개편 기획서(2판)의 확인 시나리오를 화면에서: 홈에서 지출을 기록하면 홈 숫자가 함께 바뀌고,
// 환율 계산기는 100엔 900원에서 1,000엔을 9,000원으로 계산하며, 재무계획 맨 위 큰 숫자는 지금 쓸 수 있는 돈 하나다.
// 거래가 없는 가계부는 가장 작은 화면(320×568)에서도 '첫 거래 기록하기'가 첫 화면에 보인다.
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yenmate/data/budget_repository.dart';
import 'package:yenmate/data/ledger_repository.dart';
import 'package:yenmate/data/plan_repository.dart';
import 'package:yenmate/domain/clock.dart';
import 'package:yenmate/domain/ledger.dart';
import 'package:yenmate/domain/local_date.dart';
import 'package:yenmate/domain/rational.dart';
import 'package:yenmate/ui/app.dart';

import '../support/app_driver.dart';
import '../support/harness.dart';

void main() {
  testWidgets('현금 1만 엔·식비 예산 5천 엔: 홈 지출 기록으로 800엔 → 홈 9,200엔·4월 지출 800엔·4,200엔 남았어요', (tester) async {
    final db = openMemoryDb();
    addTearDown(db.close);
    final h = repos(db);
    await h.wallet('현금', AccountType.cash, opening: 10000);
    await BudgetRepository(db, clock: FixedClock.tokyoNoon(today)).setBudget(Category.food, 5000);
    await h.ledger.markOnboarded();
    await pumpApp(tester, db);

    expect(inside('home-available', find.text('10,000')), findsOneWidget);
    expect(inside('home-month', find.text('5,000엔 남았어요')), findsOneWidget);

    // 홈 '지출 기록' → 지출이 골라진 양식(지갑 하나면 그 지갑) → 금액 → '지출 저장' → 홈으로.
    await tapAndSettle(tester, byKey('quick-expense'));
    expect(find.text('현금 · 현금 · JPY'), findsOneWidget, reason: '지갑이 하나면 미리 골라 둔다');
    await tester.enterText(byKey('entry-amount'), '800');
    await tester.pumpAndSettle();
    await tapAndSettle(tester, byKey('entry-save'));
    expect(find.text('식비 800엔을 기록했어요'), findsOneWidget);

    expect(inside('home-available', find.text('9,200')), findsOneWidget);
    expect(inside('home-month', find.text('800엔')), findsOneWidget);
    expect(inside('home-month', find.text('4,200엔 남았어요')), findsOneWidget);
    expect(await h.balanceOf((await h.ledger.walletBalances()).single.id), 9200);
  });

  testWidgets('환율 계산기: 100엔 900원·수수료 0이면 1,000엔을 사려면 9,000원(올림), 팔면 9,000원(내림)', (tester) async {
    final db = openMemoryDb();
    addTearDown(db.close);
    final h = repos(db);
    await h.wallet('은행', AccountType.bank, opening: 50000);
    // 앱이 켜질 때 받는 고정 환율은 4/16 926원이라, 오늘(4/19) 직접 넣은 900원이 최신으로 남는다.
    await h.fx.saveManual(rate: Rational.of(9), date: today);
    await h.ledger.markOnboarded();
    await pumpApp(tester, db);

    await tapAndSettle(tester, byKey('quick-fx'));
    expect(inside('fx-hero', find.text('900.00')), findsOneWidget);
    expect(inside('fx-hero', find.text('직접 입력')), findsOneWidget, reason: '직접 입력은 환율 덩어리 안에 작게');
    expect(inside('fx-hero', find.text('다시 불러오기')), findsOneWidget);

    await scrollTo(tester, byKey('fx-calc-amount'));
    expect(find.text('엔화를 사려면'), findsOneWidget);
    await tester.enterText(byKey('fx-calc-amount'), '1000');
    await tester.pumpAndSettle();
    expect(inside('fx-calc-result', find.text('보낼 원화 약 9,000원 (올림)')), findsOneWidget);

    await tapAndSettle(tester, find.text('엔화를 팔면'));
    expect(find.text('팔 엔화'), findsOneWidget);
    expect(inside('fx-calc-result', find.text('받는 금액 약 9,000원 (내림)')), findsOneWidget);
  });

  testWidgets('재무계획: 부족한 날이 없으면 큰 숫자는 지금 쓸 수 있는 돈 하나이고, 가장 적을 때는 한 줄로 알린다', (tester) async {
    final db = openMemoryDb();
    addTearDown(db.close);
    final h = repos(db);
    await h.wallet('은행', AccountType.bank, opening: 150000);
    final r = await h.plans.addPlan(
      kind: PlanKind.tuition,
      title: '학비',
      amount: 100000,
      dueDate: LocalDate(2027, 4, 20),
      category: Category.tuition,
      key: 'tuition-2027-04-20',
    );
    expect(r, isA<Posted>());
    await h.ledger.markOnboarded();
    await pumpApp(tester, db);
    await tapAndSettle(tester, byKey('tab-재무계획'));

    expect(inside('plan-available', find.text('150,000')), findsOneWidget);
    expect(byKey('plan-topup'), findsNothing, reason: '모자라지 않으면 두 번째 큰 숫자를 두지 않는다');
    expect(inside('plan-lowest', find.text('넣어 둔 예정대로라면 부족한 날이 없어요.')), findsOneWidget);
    expect(inside('plan-lowest', find.text('가장 적을 때 50,000엔 · 4월 20일')), findsOneWidget);
  });

  testWidgets("가계부: 거래가 없는 달은 320×568에서도 '첫 거래 기록하기' 하나가 첫 화면에 있고, 기록하면 + 버튼이 돌아온다", (tester) async {
    final db = openMemoryDb();
    addTearDown(db.close);
    final h = repos(db);
    await h.wallet('현금', AccountType.cash); // 잔액을 넣지 않아 이 달 거래가 0건
    await h.ledger.markOnboarded();
    await pumpApp(tester, db);
    tester.view.physicalSize = const Size(320, 568) * tester.view.devicePixelRatio;
    await tester.pumpAndSettle();
    await tapAndSettle(tester, byKey('tab-가계부'));

    expect(byKey('add-entry'), findsNothing, reason: '같은 일을 하는 버튼을 두 개 두지 않는다');
    expect(find.text('수입 − 지출'), findsNothing, reason: '거래가 없는 달은 0뿐인 수입 줄을 빼 둔다');
    final first = byKey('ledger-first-entry');
    expect(
      tester.getRect(first).bottom,
      lessThanOrEqualTo(tester.getRect(find.byType(YenNavBar)).top),
      reason: '스크롤하지 않아도 보인다',
    );

    await tapAndSettle(tester, first);
    await tester.enterText(byKey('entry-amount'), '500');
    await tester.pumpAndSettle();
    await tapAndSettle(tester, byKey('entry-save'));
    expect(find.text('식비 500엔을 기록했어요'), findsOneWidget);
    expect(byKey('add-entry'), findsOneWidget, reason: '거래가 생기면 아래 + 버튼으로 이어서 적는다');
    expect(find.text('수입 − 지출'), findsOneWidget);
  });
}
