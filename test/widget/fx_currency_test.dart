// 환율 화면의 견줄 통화: 기본은 원화. 다른 통화를 고르면 환율·계산기·홈의 환율 줄과 환산이 그 통화로 바뀐다.
// 원화 지갑·재무계획 계산은 고른 통화와 상관없이 원화 그대로다.
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yenmate/data/plan_repository.dart';
import 'package:yenmate/data/settings_repository.dart';
import 'package:yenmate/domain/ledger.dart';
import 'package:yenmate/domain/local_date.dart';
import 'package:yenmate/domain/money.dart';

import '../support/app_driver.dart';
import '../support/harness.dart';

bool chipSelected(WidgetTester tester, String code) => tester.widget<ChoiceChip>(byKey('fx-quote-$code')).selected;

void main() {
  testWidgets('기본은 원화. 미국 달러를 고르면 환율·계산기·홈 환율 줄이 달러로 바뀌고, 다시 원화로 돌아온다', (tester) async {
    final db = openMemoryDb();
    addTearDown(db.close);
    final h = repos(db);
    await h.wallet('은행', AccountType.bank, opening: 100000);
    await h.ledger.markOnboarded();
    final requests = <Uri>[];
    await pumpApp(tester, db, requests: requests);

    expect(inside('home-available', find.text('원화로 약 92만 6천 원 · 100엔 926원 기준')), findsOneWidget);
    await scrollTo(tester, find.text('100엔 기준환율'));
    expect(find.text('926원'), findsOneWidget);
    await tapAndSettle(tester, find.text('100엔 기준환율'));
    expect(chipSelected(tester, 'KRW'), isTrue);
    expect(inside('fx-hero', find.text('926.00')), findsOneWidget);

    requests.clear();
    await tapAndSettle(tester, byKey('fx-quote-USD'));
    expect(chipSelected(tester, 'USD'), isTrue);
    expect(chipSelected(tester, 'KRW'), isFalse);
    expect(requests.map((u) => u.queryParameters['quotes']).toSet(), {'USD'}, reason: '달러만 새로 묻는다(최신값·기간)');
    expect(inside('fx-hero', find.text('0.6523')), findsOneWidget);
    expect(inside('fx-hero', find.text('USD')), findsOneWidget);
    expect(inside('fx-hero', find.textContaining('1 USD = 153.3엔')), findsOneWidget);
    expect((await h.settings.load()).fxQuote, Currency.usd, reason: '고른 통화는 저장된다');

    // 계산기: 3만 엔이 필요하면 보낼 달러는 30,000 × 0.006523 = 195.69 USD.
    await scrollTo(tester, find.text('필요한 엔 → USD'));
    expect(find.text('보낼 미국 달러 약 195.69 USD (올림)'), findsOneWidget);

    await closePage(tester);
    await scrollTo(tester, find.text('100엔 기준환율'));
    expect(find.text('0.6523 USD'), findsOneWidget, reason: '홈 환율 줄도 고른 통화');
    expect(find.text('926원'), findsNothing);

    await tapAndSettle(tester, find.text('100엔 기준환율'));
    requests.clear();
    await tapAndSettle(tester, byKey('fx-quote-KRW'));
    expect(requests, isEmpty, reason: '원화는 12시간 안에 받아 둔 값을 그대로 쓴다');
    expect(inside('fx-hero', find.text('926.00')), findsOneWidget);
    expect((await h.settings.load()).fxQuote, Currency.krw);
  });

  testWidgets('달러를 골라 둔 채 앱을 열면 원화와 달러를 함께 받고, 홈 환산은 달러·재무계획은 원화로 보인다', (tester) async {
    final db = openMemoryDb();
    addTearDown(db.close);
    final h = repos(db);
    await h.wallet('은행', AccountType.bank, opening: 320000);
    await h.plans.addPlan(
      kind: PlanKind.tuition,
      title: '학비',
      amount: 350000,
      dueDate: LocalDate(2027, 4, 20),
      key: 't',
    );
    await h.ledger.markOnboarded();
    await h.settings.set(SettingKey.fxQuote, 'USD');
    final requests = <Uri>[];
    await pumpApp(tester, db, requests: requests);

    expect([for (final u in requests) u.queryParameters['quotes']]..sort(), ['KRW', 'USD']);
    expect(inside('home-available', find.text('미국 달러로 약 2,087.36 USD · 100엔 0.6523 USD 기준')), findsOneWidget);
    expect(
      inside('home-tuition', find.text('미국 달러로는 약 195.69 USD · 100엔 0.6523 USD 기준, 환전 수수료 제외')),
      findsOneWidget,
      reason: '모자라는 3만 엔 × 0.006523',
    );

    await tapAndSettle(tester, byKey('tab-재무계획'));
    expect(
      inside('plan-topup', find.text('원화로는 약 27만 7,800원 · 100엔 926원 기준, 환전 수수료 제외')),
      findsOneWidget,
      reason: '재무계획은 원화로 준비하는 계산이라 고른 통화와 상관없이 원화',
    );
  });
}
