// 거래 입력: 고를 수 있는 지갑이 하나뿐이면 미리 골라 둔다. 둘 이상이면 사용자가 직접 고른다.
import 'package:flutter_test/flutter_test.dart';
import 'package:yenmate/domain/ledger.dart';
import 'package:yenmate/domain/money.dart';

import '../support/app_driver.dart';
import '../support/harness.dart';

void main() {
  testWidgets('지갑이 하나뿐이면 고르지 않아도 그 지갑에서 나간다', (tester) async {
    final db = openMemoryDb();
    addTearDown(db.close);
    final h = repos(db);
    final wallet = await h.wallet('엔화 지갑', AccountType.bank, opening: 10000);
    await h.ledger.markOnboarded();
    await pumpApp(tester, db);
    await tapAndSettle(tester, byKey('tab-가계부'));

    await tapAndSettle(tester, byKey('add-entry'));
    expect(find.text('엔화 지갑 · 은행 · JPY'), findsOneWidget, reason: '미리 골라 둔 지갑');
    await tester.enterText(byKey('entry-amount'), '1000');
    await tester.pumpAndSettle();
    expect(find.textContaining('엔화 지갑에서 1,000엔 줄어요'), findsOneWidget);
    await tapAndSettle(tester, byKey('entry-save'));
    expect(find.text('지출을 저장했어요'), findsOneWidget);
    expect(await h.balanceOf(wallet), 9000);
  });

  testWidgets('지갑 목록을 읽는 동안에는 "먼저 지갑이 필요해요"를 띄우지 않는다', (tester) async {
    final db = openMemoryDb();
    addTearDown(db.close);
    final h = repos(db);
    await h.wallet('엔화 지갑', AccountType.bank, opening: 10000);
    await h.ledger.markOnboarded();
    await pumpApp(tester, db);
    await tapAndSettle(tester, byKey('tab-가계부'));

    // 거래 입력이 처음 만들어지는 프레임을 찾는다. 그 프레임에서는 지갑 목록을 아직 읽는 중이다
    // (웹은 DB가 작업자에 있어 이 상태가 1초쯤 이어진다). 첫 프레임은 Hero 애니메이션 때문에
    // 화면 밖(offstage)에서 만들어지므로 skipOffstage: false로 찾는다.
    final title = find.text('거래 입력', skipOffstage: false);
    await tester.tap(byKey('add-entry'));
    for (var i = 0; i < 20 && title.evaluate().isEmpty; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(title, findsWidgets);
    expect(find.text('먼저 지갑이 필요해요', skipOffstage: false), findsNothing);

    await tester.pumpAndSettle();
    expect(find.text('먼저 지갑이 필요해요'), findsNothing);
    expect(find.text('엔화 지갑 · 은행 · JPY'), findsOneWidget);
  });

  testWidgets('지갑이 정말 없으면 지갑부터 만들라고 알려 준다', (tester) async {
    final db = openMemoryDb();
    addTearDown(db.close);
    await repos(db).ledger.markOnboarded();
    await pumpApp(tester, db);
    await tapAndSettle(tester, byKey('tab-가계부'));

    await tapAndSettle(tester, byKey('add-entry'));
    expect(find.text('먼저 지갑이 필요해요'), findsOneWidget);
    expect(find.text('지갑 추가'), findsOneWidget);
  });

  testWidgets('고를 것이 둘이면 비워 두고, 환전에서 바꾼 뒤 지갑이 하나뿐이면 그것으로 둔다', (tester) async {
    final db = openMemoryDb();
    addTearDown(db.close);
    final h = repos(db);
    final won = await h.wallet('원화 지갑', AccountType.bank, opening: 100000, currency: Currency.krw);
    final yen = await h.wallet('엔화 지갑', AccountType.bank);
    await h.ledger.markOnboarded();
    await pumpApp(tester, db);
    await tapAndSettle(tester, byKey('tab-가계부'));

    // 지출: 원화 지갑과 엔화 지갑 둘 다 낼 수 있어 미리 고르지 않는다.
    await tapAndSettle(tester, byKey('add-entry'));
    expect(find.text('원화 지갑 · 은행 · KRW'), findsNothing);
    expect(find.text('엔화 지갑 · 은행 · JPY'), findsNothing);
    await tester.enterText(byKey('entry-amount'), '1000');
    await tapAndSettle(tester, byKey('entry-save'));
    expect(find.text('지갑이나 카드를 골라 주세요'), findsOneWidget);

    // 환전: 바꾸기 전 지갑은 둘 중에서 고르고, 원화를 고르면 바꾼 뒤 지갑(엔화)은 하나뿐이라 미리 골라진다.
    await tapAndSettle(tester, find.text('환전'));
    await choose(tester, '바꾸기 전 지갑', '원화 지갑 · 은행 · KRW');
    expect(find.text('엔화 지갑 · 은행 · JPY'), findsOneWidget, reason: '바꾼 뒤 지갑');
    await tester.enterText(byKey('entry-amount'), '10000');
    await tester.enterText(byKey('entry-amount2'), '1100');
    await tester.pumpAndSettle();
    await tapAndSettle(tester, byKey('entry-save'));
    expect(find.text('환전을 저장했어요'), findsOneWidget);
    expect(await h.balanceOf(won), 90000);
    expect(await h.balanceOf(yen), 1100);
  });
}
