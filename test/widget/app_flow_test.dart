// 화면 흐름 테스트: 실제 앱 위젯 + 메모리 SQLite + 고정 시계(2027-04-19) + 고정 환율 응답.
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yenmate/data/ledger_repository.dart';
import 'package:yenmate/data/plan_repository.dart';
import 'package:yenmate/domain/ledger.dart';
import 'package:yenmate/domain/local_date.dart';
import 'package:yenmate/domain/money.dart';
import 'package:yenmate/domain/worktime.dart';
import 'package:yenmate/ui/app.dart';

import '../support/app_driver.dart';
import '../support/harness.dart';

void main() {
  testWidgets('첫 실행: 예시 잔액 없이 시작하고, 입력한 엔·원 잔액과 학비가 홈에 그대로 나온다', (tester) async {
    final db = openMemoryDb();
    addTearDown(db.close);
    final h = repos(db);
    final requests = <Uri>[];
    await pumpApp(tester, db, requests: requests);

    expect(find.text('시작하기'), findsOneWidget);
    expect(await h.ledger.hasAnyWallet(), isFalse, reason: '시작할 때 가짜 잔액을 저장하지 않는다');
    expect(await h.ledger.entryCount(), 0);

    await tapAndSettle(tester, byKey('onboarding-start'));
    await tester.enterText(byKey('onboarding-jpy'), '320000');
    await tapAndSettle(tester, byKey('onboarding-krw-switch'));
    await tester.enterText(byKey('onboarding-krw'), '500000');
    await tapAndSettle(tester, byKey('onboarding-wallet-next'));
    await tester.enterText(byKey('onboarding-tuition'), '350000');
    await tapAndSettle(tester, byKey('onboarding-finish'));

    // 홈: 지금 쓸 수 있는 돈 → 학비 납부 전후 → 필요할 때 설정해요 순서
    expect(inside('home-available', find.text('320,000')), findsOneWidget);
    expect(inside('home-upcoming', find.text('학비 납부 전후')), findsOneWidget);
    expect(inside('home-upcoming', find.text('5.19')), findsOneWidget, reason: '기본 납부일은 30일 뒤');
    expect(inside('home-after', find.text('5.19 학비 납부 후 예상')), findsOneWidget);
    expect(inside('home-after', find.text('−30,000엔')), findsOneWidget);
    expect(inside('home-shortfall', find.text('5월 19일에 30,000엔이 부족할 수 있어요')), findsOneWidget);
    expect(inside('home-setup-payday', find.text('급여일 미등록')), findsOneWidget);
    expect(byKey('home-setup-tuition'), findsNothing, reason: '넣은 학비는 설정 목록에서 빠진다');
    final y1 = tester.getTopLeft(byKey('home-available')).dy;
    final y2 = tester.getTopLeft(byKey('home-upcoming')).dy;
    final y3 = tester.getTopLeft(byKey('home-setup')).dy;
    expect(y1 < y2 && y2 < y3, isTrue, reason: '홈 구역 순서');

    // 원화는 엔화 예측에 넣지 않고 따로 보여준다. 부족분의 원화 환산은 조회한 환율로 계산.
    expect(find.text('500,000원'), findsOneWidget);
    expect(find.text('926원'), findsOneWidget, reason: '1엔 9.26원 → 100엔 926원(홈은 끝자리 0을 뺀다)');
    expect(
      find.text('원화로는 약 27만 7,800원 · 100엔 926원 기준, 환전 수수료 제외'),
      findsOneWidget,
      reason: '30,000엔 × 9.26 = 277,800원',
    );
    expect(requests.single.queryParameters, {'base': 'JPY', 'quotes': 'KRW'});

    // DB에는 사용자가 입력한 값만 있다.
    final wallets = await h.ledger.walletBalances();
    expect(wallets.map((w) => (w.currency, w.balance)), [(Currency.jpy, 320000), (Currency.krw, 500000)]);
    expect((await h.plans.items()).single.expected, 350000);
  });

  testWidgets('홈: 잔액 32만·4/20 학비 35만·4/25 급여 6만 → 학비 뒤 −3만, 재무계획에서 25일 입금 뒤 3만', (tester) async {
    final db = openMemoryDb();
    addTearDown(db.close);
    final h = repos(db);
    await h.wallet('엔화 지갑', AccountType.bank, opening: 320000);
    await h.plans.addPlan(
      kind: PlanKind.tuition,
      title: '학비',
      amount: 350000,
      dueDate: LocalDate(2027, 4, 20),
      key: 't',
    );
    await h.plans.addPlan(
      kind: PlanKind.salary,
      title: '카페 급여',
      amount: 60000,
      dueDate: LocalDate(2027, 4, 25),
      key: 's',
    );
    await h.ledger.markOnboarded();
    await pumpApp(tester, db);

    expect(inside('home-available', find.text('320,000')), findsOneWidget);
    expect(inside('home-upcoming', find.text('학비')), findsOneWidget);
    expect(inside('home-upcoming', find.text('−350,000엔')), findsOneWidget);
    expect(inside('home-after', find.text('4.20 학비 납부 후 예상')), findsOneWidget);
    expect(inside('home-after', find.text('−30,000엔')), findsOneWidget);
    expect(inside('home-shortfall', find.text('4월 20일에 30,000엔이 부족할 수 있어요')), findsOneWidget);
    expect(byKey('home-setup-payday'), findsNothing, reason: '급여 예정이 있으면 설정 목록에서 빠진다');

    // 재무계획: 최소 추가 필요액 30,000엔, 20일 −30,000, 25일 +30,000
    await tapAndSettle(tester, byKey('tab-재무계획'));
    expect(inside('plan-topup', find.text('30,000')), findsOneWidget);
    expect(inside('plan-day-2027-04-20', find.text('−30,000엔')), findsOneWidget);
    expect(inside('plan-day-2027-04-25', find.text('30,000엔')), findsOneWidget);
  });

  testWidgets('가계부: 카드로 식비 3,000엔 → 카드대금 3,000엔 납부 → 식비는 3,000엔 그대로', (tester) async {
    final db = openMemoryDb();
    addTearDown(db.close);
    final h = repos(db);
    await h.wallet('엔화 지갑', AccountType.bank, opening: 100000);
    final card = await h.wallet('카드', AccountType.card);
    await h.ledger.markOnboarded();
    await pumpApp(tester, db);
    await tapAndSettle(tester, byKey('tab-가계부'));

    // 1) 지출: 카드로 식비 3,000엔
    await tapAndSettle(tester, byKey('add-entry'));
    await choose(tester, '결제 수단(지갑·카드)', '카드 · 카드 · JPY');
    await tester.enterText(byKey('entry-amount'), '3000');
    await tester.pumpAndSettle();
    expect(find.textContaining('카드값을 내도 식비는 다시 늘지 않아요'), findsOneWidget);
    expect(find.text('지출 저장'), findsOneWidget, reason: '저장 버튼은 무엇을 저장하는지 말한다');
    await tapAndSettle(tester, byKey('entry-save'));
    expect(find.text('식비 3,000엔을 기록했어요'), findsOneWidget);
    expect(inside('cat-식비-JPY', find.text('3,000엔')), findsOneWidget);
    expect(inside('ledger-expense', find.text('3,000')), findsOneWidget);
    expect(await h.balanceOf(card), 3000);

    // 2) 이체: 엔화 지갑 → 카드(카드대금 납부)
    await tapAndSettle(tester, byKey('add-entry'));
    await tapAndSettle(tester, find.text('이체'));
    await choose(tester, '보내는 지갑', '엔화 지갑 · 은행 · JPY');
    await choose(tester, '받는 곳(카드를 고르면 카드값 결제)', '카드 · 카드 · JPY');
    await tester.enterText(byKey('entry-amount'), '3000');
    await tester.pumpAndSettle();
    await tapAndSettle(tester, byKey('entry-save'));
    expect(find.text('이체를 기록했어요'), findsOneWidget);

    expect(inside('cat-식비-JPY', find.text('3,000엔')), findsOneWidget, reason: '카드대금 납부는 비용이 아니다');
    expect(inside('ledger-expense', find.text('3,000')), findsOneWidget);
    expect(await h.balanceOf(card), 0);
    final totals = await h.ledger.categoryTotals(
      from: LocalDate(2027, 4, 1),
      toExclusive: LocalDate(2027, 5, 1),
      income: false,
    );
    expect(totals.single.amount, 3000);
  });

  testWidgets('세금: 거주 구분 전에는 숫자를 만들지 않고, 확인한 규칙은 예상으로 표시', (tester) async {
    final db = openMemoryDb();
    addTearDown(db.close);
    await repos(db).ledger.markOnboarded();
    await pumpApp(tester, db);

    await openTax(tester);
    expect(inside('tax-hero', find.text('거주 구분 필요')), findsOneWidget);
    // 계산 기준은 접혀 있다가 눌러서 펼친다.
    expect(byKey('rule-TX01'), findsNothing);
    await scrollTo(tester, byKey('tax-rules-toggle'));
    await tapAndSettle(tester, byKey('tax-rules-toggle'));
    await tester.scrollUntilVisible(byKey('rule-TX01'), 300);
    expect(inside('rule-TX01', find.text('예상')), findsOneWidget);

    await closePage(tester);
    await tapAndSettle(tester, byKey('tab-알바'));
    expect(inside('work-permit', find.text('근무허가가 있나요?')), findsOneWidget, reason: '허가 상태를 모르면 남은 시간을 계산하지 않는다');
  });

  testWidgets('알바: 포괄허가를 고르면 최근 7일을 28시간과 비교하고, 최저임금보다 낮은 시급을 알려 준다', (tester) async {
    final db = openMemoryDb();
    addTearDown(db.close);
    final h = repos(db);
    await h.ledger.markOnboarded();
    final job = await h.work.addJob(name: '카페', hourlyWage: 1200, prefecture: 'tokyo', key: 'j');
    final jobId = (job as Posted).entryId;
    for (var i = 0; i < 5; i++) {
      await h.work.saveShift(
        jobId: jobId,
        status: ShiftStatus.actual,
        workDate: today.addDays(-i),
        startMinute: 9 * 60,
        endMinute: 15 * 60,
        key: 's$i',
      );
    }
    await pumpApp(tester, db);
    await tapAndSettle(tester, byKey('tab-알바'));
    await tapAndSettle(tester, byKey('permit-pick'));
    await tapAndSettle(tester, byKey('permit-comprehensive'));

    expect(inside('work-permit', find.text('30시간')), findsOneWidget);
    expect(inside('work-permit', find.text('28시간 초과')), findsOneWidget);
    expect(byKey('permit-over'), findsOneWidget);
    await tester.scrollUntilVisible(byKey('pay-카페'), 300);
    expect(inside('pay-카페', find.text('36,000엔')), findsOneWidget, reason: '30시간 × 1,200엔, 가산 없음');
    expect(inside('pay-카페', find.text('최저임금보다 시간당 80엔 낮아요')), findsOneWidget, reason: '2027-04-19 도쿄 최저임금 1,280엔');
  });

  testWidgets('세금: 기본 정보와 명세서를 넣으면 환급 예상과 표 비교가 나온다', (tester) async {
    final db = openMemoryDb();
    addTearDown(db.close);
    final h = repos(db);
    await h.ledger.markOnboarded();
    await pumpApp(tester, db);
    await openTax(tester);
    await tapAndSettle(tester, find.text('2026년분'));
    await tapAndSettle(tester, byKey('tax-setup'));
    await choose(tester, '거주 구분', '거주자');
    await choose(tester, '학생인가요', '학생 아님');
    await tapAndSettle(tester, byKey('tax-settings-save'));

    await tapAndSettle(tester, byKey('add-payslip'));
    await tester.enterText(byKey('payslip-gross'), '120000');
    await tester.enterText(byKey('payslip-si'), '13000');
    await tester.enterText(byKey('payslip-tax'), '280');
    await tester.pumpAndSettle();
    expect(inside('payslip-preview', find.text('표대로면 소득세 280엔')), findsOneWidget);
    await tapAndSettle(tester, byKey('payslip-save'));

    // 연급여 12만 엔이면 연세액 0 → 뗀 280엔을 돌려받는다.
    await tester.scrollUntilVisible(byKey('tax-hero'), -300);
    expect(inside('tax-hero', find.text('280')), findsOneWidget);
    expect(inside('tax-hero', find.text('엔 돌려받을 것 같아요')), findsOneWidget);
    expect(find.text('표와 같음'), findsOneWidget);
    expect(await h.ledger.entryCount(), 0, reason: '세금 계산은 가계부 분개를 만들지 않는다');
  });

  testWidgets('금액 숨기기를 켜면 홈 금액이 가려진다', (tester) async {
    final db = openMemoryDb();
    addTearDown(db.close);
    final h = repos(db);
    await h.wallet('엔화 지갑', AccountType.bank, opening: 320000);
    await pumpApp(tester, db);
    expect(inside('home-available', find.text('320,000')), findsOneWidget);
    await tapAndSettle(tester, find.byTooltip('금액 숨기기'));
    expect(inside('home-available', find.text('320,000')), findsNothing);
  });

  testWidgets('여행: 여행을 고르고 일정·예산·엔화를 넣으면 오늘 더 써도 되는 돈과 면세 환급이 나온다', (tester) async {
    final db = openMemoryDb();
    addTearDown(db.close);
    final h = repos(db);
    await pumpApp(tester, db);

    await tapAndSettle(tester, byKey('onboarding-mode-travel'));
    await tapAndSettle(tester, byKey('onboarding-start'));
    // 출발 오늘(4/19), 돌아오는 날 4/23 → 4박 5일, 예산 10만 엔
    await tester.enterText(byKey('onboarding-trip-budget'), '100000');
    await tapAndSettle(tester, byKey('onboarding-trip-next'));
    await tester.enterText(byKey('onboarding-jpy'), '60000');
    await tapAndSettle(tester, byKey('onboarding-travel-finish'));

    expect(byKey('tab-여행'), findsOneWidget);
    expect(byKey('tab-알바'), findsNothing, reason: '여행자에게는 알바·세금 탭이 없다');
    expect(find.text('4.19 – 4.23 · 4박 5일'), findsOneWidget);
    // 첫날: 10만 엔 ÷ 5일 = 하루 2만 엔
    expect(inside('travel-hero', find.text('오늘 더 써도 되는 돈')), findsOneWidget);
    expect(inside('travel-hero', find.text('20,000')), findsOneWidget);

    // 식비 3,500엔. 여행자 분류(숙박)가 보이고 학비는 없다.
    await tapAndSettle(tester, byKey('travel-add-expense'));
    expect(byKey('cat-chip-lodging'), findsOneWidget);
    expect(byKey('cat-chip-tuition'), findsNothing);
    await choose(tester, '결제 수단(지갑·카드)', '엔화 현금 · 현금 · JPY');
    await tester.enterText(byKey('entry-amount'), '3500');
    await tester.pumpAndSettle();
    await tapAndSettle(tester, byKey('entry-save'));
    expect(inside('travel-hero', find.text('16,500')), findsOneWidget);

    // 면세: 유니클로 5,500엔(10%) → 세금 500엔, 세금 빼고 5,000엔이라 기준 충족
    await tapAndSettle(tester, byKey('tab-면세'));
    await tapAndSettle(tester, byKey('add-taxfree'));
    await tester.enterText(byKey('taxfree-store'), 'Uniqlo');
    await tester.enterText(byKey('taxfree-amount'), '5500');
    await tester.pumpAndSettle();
    await tapAndSettle(tester, find.text('8% 먹을 것'));
    expect(find.text('2027년 4월부터 먹을 것 세율이 바뀌어요'), findsOneWidget);
    await tapAndSettle(tester, find.text('10% 물건'));
    expect(inside('taxfree-preview', find.text('세금 500엔 · 세금 빼고 5,000엔')), findsOneWidget);
    await tapAndSettle(tester, byKey('taxfree-save'));
    expect(inside('taxfree-hero', find.text('500')), findsOneWidget);
    expect(inside('taxfree-2027-04-19-Uniqlo', find.text('면세 가능')), findsOneWidget);

    // 가계부에도 쇼핑 5,500엔이 들어가 오늘 몫이 11,000엔으로 준다.
    await tapAndSettle(tester, byKey('tab-여행'));
    expect(inside('travel-hero', find.text('11,000')), findsOneWidget);
    final totals = await h.ledger.categoryTotals(
      from: LocalDate(2027, 4, 19),
      toExclusive: LocalDate(2027, 4, 20),
      income: false,
    );
    expect({for (final t in totals) t.name: t.amount}, {'쇼핑': 5500, '식비': 3500});

    // 설정에서 유학 방식으로 바꾸면 5개 탭으로 돌아오고 기록은 그대로다.
    await tapAndSettle(tester, byKey('open-settings'));
    await tapAndSettle(tester, byKey('mode-student'));
    await tapAndSettle(tester, find.byTooltip('뒤로'));
    expect(byKey('tab-알바'), findsOneWidget);
    expect(inside('home-available', find.text('51,000')), findsOneWidget);
  });

  testWidgets('재무계획 생활비: 기록이 없으면 지역 유학생 평균을 지금 물가로, 고른 지역은 다시 켜도 남는다', (tester) async {
    final db = openMemoryDb();
    addTearDown(db.close);
    await repos(db).ledger.markOnboarded();
    await pumpApp(tester, db);
    await tapAndSettle(tester, byKey('tab-재무계획'));
    await tester.scrollUntilVisible(byKey('living-cost'), 300);

    // 전국 105,000엔(2023년 조사, 학비 빼고) → 분류별로 2026년 10월 물가를 곱해 113,055엔
    expect(inside('living-cost', find.text('전국 유학생 평균을 지금 물가로')), findsOneWidget);
    expect(inside('living-cost', find.text('113,055엔')), findsOneWidget);
    expect(inside('living-cost', find.textContaining('2023년 조사 때 105,000엔')), findsOneWidget);
    expect(inside('living-cost', find.text('예상')), findsOneWidget);
    await tapAndSettle(tester, byKey('living-cost-lines'));
    expect(find.text('42,100엔'), findsOneWidget, reason: '주거비 41,000엔 × 2028/1975');
    expect(find.text('36,417엔'), findsOneWidget, reason: '식비 32,000엔 × 2086/1833');

    await tapAndSettle(tester, byKey('living-region'));
    await tapAndSettle(tester, byKey('region-tokyo'));
    expect(inside('living-cost', find.text('도쿄 유학생 평균을 지금 물가로')), findsOneWidget);
    expect(inside('living-cost', find.text('139,562엔')), findsOneWidget);

    // 앱을 다시 켜도(같은 DB, 새 상태) 고른 지역이 남는다.
    await tester.pumpWidget(const SizedBox());
    await pumpApp(tester, db);
    await tapAndSettle(tester, byKey('tab-재무계획'));
    await tester.scrollUntilVisible(byKey('living-cost'), 300);
    expect(inside('living-cost', find.text('139,562엔')), findsOneWidget);
    expect(inside('living-region', find.text('도쿄')), findsOneWidget);
  });

  testWidgets('재무계획 생활비: 꽉 찬 달의 지출이 있으면 분류별 물가 오름폭으로 1년 뒤를 예상한다', (tester) async {
    final db = openMemoryDb();
    addTearDown(db.close);
    final h = repos(db);
    final wallet = await h.wallet('엔화 지갑', AccountType.bank, opening: 1000000);
    await h.ledger.markOnboarded();
    Future<void> spend(Category c, int amount, LocalDate date) async {
      final r = await h.ledger.recordExpense(category: c, payFromId: wallet, amount: amount, date: date, key: h.key());
      expect(r, isA<Posted>());
    }

    // 1~3월: 식비 4만·월세 6만씩. 학비는 물가와 상관없어 뺀다. 4월은 아직 덜 찬 달.
    for (final m in [1, 2, 3]) {
      await spend(Category.food, 40000, LocalDate(2027, m, 1));
      await spend(Category.housing, 60000, LocalDate(2027, m, 25));
    }
    await spend(Category.tuition, 350000, LocalDate(2027, 2, 10));
    await spend(Category.food, 99999, LocalDate(2027, 4, 5));
    await pumpApp(tester, db);
    await tapAndSettle(tester, byKey('tab-재무계획'));
    await tester.scrollUntilVisible(byKey('living-cost'), 300);

    // 식비 40,000 × 1.027 = 41,080 · 월세 60,000 × 1.011 = 60,660 → 101,740
    expect(inside('living-cost', find.text('물가가 지금처럼 오르면 1년 뒤')), findsOneWidget);
    expect(inside('living-cost', find.text('101,740엔')), findsOneWidget);
    expect(inside('living-cost', find.textContaining('최근 3개월 내 지출 월평균 100,000엔')), findsOneWidget);
    expect(inside('living-survey', find.text('113,055엔')), findsOneWidget, reason: '비교용 전국 평균');
  });

  testWidgets('첫 실행: 언어를 English로 고르면 온보딩부터 영어로 나오고, 다시 켜도 영어로 남는다', (tester) async {
    final db = openMemoryDb();
    addTearDown(db.close);
    final h = repos(db);
    await pumpApp(tester, db);

    expect(find.text('시작하기'), findsOneWidget);
    await tapAndSettle(tester, byKey('onboarding-lang'));
    await tapAndSettle(tester, byKey('onboarding-lang-en'));
    expect(find.text('Get started'), findsOneWidget);
    expect(find.text('시작하기'), findsNothing);
    expect(await h.ledger.entryCount(), 0, reason: '언어만 골랐을 때는 아무 기록도 만들지 않는다');

    await tapAndSettle(tester, byKey('onboarding-start'));
    await tester.enterText(byKey('onboarding-jpy'), '320000');
    await tapAndSettle(tester, byKey('onboarding-wallet-next'));
    await tester.enterText(byKey('onboarding-tuition'), '350000');
    await tapAndSettle(tester, byKey('onboarding-finish'));

    expect(find.descendant(of: find.byType(YenNavBar), matching: find.text('Ledger')), findsOneWidget);
    expect(inside('home-available', find.text('320,000')), findsOneWidget);
    expect(inside('home-after', find.text('−¥30,000')), findsOneWidget);
    expect(inside('home-upcoming', find.text('5/19')), findsOneWidget);
    expect(inside('home-shortfall', find.text('You may be ¥30,000 short on May 19')), findsOneWidget);
    expect(find.text('Apr 19 (Mon) · Tokyo'), findsOneWidget, reason: '도쿄 날짜');
    expect(find.textContaining(RegExp('[가-힣]')), findsNothing, reason: '홈에 한국어가 남지 않는다');

    // 다시 켜도 고른 언어로 뜬다.
    await tester.pumpWidget(const SizedBox());
    await pumpApp(tester, db);
    expect(find.descendant(of: find.byType(YenNavBar), matching: find.text('Ledger')), findsOneWidget);
    expect(inside('home-after', find.text('−¥30,000')), findsOneWidget);
  });

  testWidgets('설정 언어: 한국어→일본어→영어로 바꿔도 잔액·기록은 그대로고, 부족 경고는 같은 아이콘·같은 뜻으로 나온다', (tester) async {
    final db = openMemoryDb();
    addTearDown(db.close);
    final h = repos(db);
    final wallet = await h.wallet('엔화 지갑', AccountType.bank, opening: 320000);
    expect(
      await h.ledger.recordExpense(category: Category.food, payFromId: wallet, amount: 1200, date: today, key: h.key()),
      isA<Posted>(),
    );
    await h.plans.addPlan(
      kind: PlanKind.tuition,
      title: '학비',
      amount: 350000,
      dueDate: LocalDate(2027, 4, 20),
      key: 't',
    );
    await h.ledger.markOnboarded();
    Future<List<String>> snapshot() async => [
      for (final r in await db.query('SELECT id, kind, memo, payload_hash FROM entry ORDER BY id'))
        [r.data['id'], r.data['kind'], r.data['memo'], r.data['payload_hash']].join('|'),
      for (final r in await db.query('SELECT id, name, system_key FROM account ORDER BY id'))
        [r.data['id'], r.data['name'], r.data['system_key']].join('|'),
      for (final w in await h.ledger.walletBalances()) '${w.name}:${w.balance}',
    ];
    final before = await snapshot();
    await pumpApp(tester, db);

    final warnIcons = inside('home-upcoming', find.byIcon(Icons.warning_amber_rounded));
    int? koIcons;
    void expectShort(String amount, String sentence) {
      expect(inside('home-available', find.text('318,800')), findsOneWidget);
      expect(inside('home-after', find.text(amount)), findsOneWidget);
      expect(inside('home-shortfall', find.text(sentence)), findsOneWidget);
      final icons = tester.widgetList(warnIcons).length;
      expect(icons, greaterThan(0));
      expect(icons, koIcons ??= icons, reason: '경고 아이콘은 언어와 상관없이 같다');
    }

    expectShort('−31,200엔', '4월 20일에 31,200엔이 부족할 수 있어요');

    await tapAndSettle(tester, byKey('open-settings'));
    await tapAndSettle(tester, byKey('lang-ja'));
    // 설정 목록이 화면보다 길어서, 누르기 전에 목록이 조금 내려가 맨 위 제목이 화면 밖에 있을 수 있다.
    expect(find.text('言語', skipOffstage: false), findsOneWidget);
    await tapAndSettle(tester, find.byTooltip('戻る'));
    expect(find.descendant(of: find.byType(YenNavBar), matching: find.text('家計簿')), findsOneWidget);
    expectShort('−31,200円', '4月20日に31,200円不足する可能性があります');

    await tapAndSettle(tester, byKey('open-settings'));
    await tapAndSettle(tester, byKey('lang-en'));
    expect(find.text('Language', skipOffstage: false), findsOneWidget);
    await tapAndSettle(tester, find.byTooltip('Back'));
    expect(find.descendant(of: find.byType(YenNavBar), matching: find.text('Ledger')), findsOneWidget);
    expectShort('−¥31,200', 'You may be ¥31,200 short on Apr 20');

    // 가계부: 분류는 영어로 보이지만 저장된 이름(한국어)은 바뀌지 않는다.
    await tapAndSettle(tester, byKey('tab-가계부'));
    expect(find.text('Food'), findsWidgets);
    expect(find.textContaining('식비'), findsNothing);
    expect(await snapshot(), before, reason: '언어를 바꿔도 기록·계정·잔액은 그대로');
  });
}
