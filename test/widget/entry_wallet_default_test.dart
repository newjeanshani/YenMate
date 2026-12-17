// 거래 입력: 고를 수 있는 지갑이 하나뿐이면 미리 골라 둔다. 둘 이상이면 사용자가 직접 고른다.
// 지갑이 없으면 양식을 닫지 않고 지갑을 만든 뒤 같은 양식으로 돌아온다.
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yenmate/domain/ledger.dart';
import 'package:yenmate/domain/money.dart';
import 'package:yenmate/ui/pages/entry_form_page.dart';
import 'package:yenmate/ui/pages/home_page.dart';
import 'package:yenmate/ui/pages/wallets_page.dart';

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
    expect(find.text('식비 1,000엔을 기록했어요'), findsOneWidget);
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

    // 거래가 하나도 없으면 아래 + 버튼 없이 '첫 거래 기록하기' 하나만 있다.
    expect(byKey('add-entry'), findsNothing);
    await tapAndSettle(tester, byKey('ledger-first-entry'));
    expect(find.text('먼저 지갑이 필요해요'), findsOneWidget);
    expect(find.text('지갑 추가'), findsOneWidget);
  });

  testWidgets('지갑 없이 지출: 지갑 추가 → 만들고 나면 같은 지출 양식으로 돌아와 그 지갑을 골라 둔다', (tester) async {
    final db = openMemoryDb();
    addTearDown(db.close);
    final h = repos(db);
    await h.ledger.markOnboarded();
    await pumpApp(tester, db);

    await tapAndSettle(tester, byKey('quick-expense'));
    expect(find.byType(EntryFormPage), findsOneWidget);
    await tapAndSettle(tester, byKey('entry-add-wallet'));
    expect(find.byType(WalletFormPage), findsOneWidget);
    expect(find.text('지출은 은행·현금·전자지갑이나 카드에서 낼 수 있어요.'), findsOneWidget, reason: '쓸 수 있는 지갑 종류');
    await tester.enterText(byKey('wallet-name'), '지갑');
    await tester.enterText(byKey('wallet-opening'), '10000');
    await tester.pumpAndSettle();
    await tapAndSettle(tester, find.text('지갑 만들기'));

    // 빈 지갑 목록을 거치지 않고 같은 지출 양식으로 돌아온다.
    expect(find.byType(WalletFormPage), findsNothing);
    expect(find.byType(WalletsPage), findsNothing);
    expect(find.byType(EntryFormPage), findsOneWidget);
    expect(find.text('지갑 · 은행 · JPY'), findsOneWidget, reason: '새 지갑을 골라 둔다');
    await tester.enterText(byKey('entry-amount'), '800');
    await tester.pumpAndSettle();
    await tapAndSettle(tester, byKey('entry-save'));
    expect(find.text('식비 800엔을 기록했어요'), findsOneWidget);
    expect(find.byType(HomePage), findsOneWidget);
    expect(inside('home-available', find.text('9,200')), findsOneWidget);
  });

  testWidgets('지갑 없이 수입: 지갑을 만들고 돌아오면 수입 양식 그대로, 그 지갑으로 받는다', (tester) async {
    final db = openMemoryDb();
    addTearDown(db.close);
    final h = repos(db);
    await h.ledger.markOnboarded();
    await pumpApp(tester, db);

    await tapAndSettle(tester, byKey('quick-income'));
    await tapAndSettle(tester, byKey('entry-add-wallet'));
    expect(find.text('수입은 은행·현금·전자지갑·보증금 지갑으로 받을 수 있어요.'), findsOneWidget);
    await tester.enterText(byKey('wallet-name'), '급여 통장');
    await tester.pumpAndSettle();
    await tapAndSettle(tester, find.text('지갑 만들기'));

    expect(find.byType(EntryFormPage), findsOneWidget);
    expect(find.text('수입 저장'), findsOneWidget, reason: '수입 양식 그대로');
    expect(find.text('급여 통장 · 은행 · JPY'), findsOneWidget);
    await tester.enterText(byKey('entry-amount'), '60000');
    await tester.pumpAndSettle();
    await tapAndSettle(tester, byKey('entry-save'));
    expect(find.text('급여 60,000엔을 기록했어요'), findsOneWidget);
    final wallets = await h.ledger.walletBalances();
    expect(wallets.single.balance, 60000);
  });

  testWidgets('지갑 추가를 취소하면 아무것도 만들지 않고 같은 양식에 남는다', (tester) async {
    final db = openMemoryDb();
    addTearDown(db.close);
    final h = repos(db);
    await h.ledger.markOnboarded();
    await pumpApp(tester, db);

    await tapAndSettle(tester, byKey('quick-expense'));
    await tapAndSettle(tester, byKey('entry-add-wallet'));
    await tester.enterText(byKey('wallet-name'), '쓰다 만 지갑');
    await tester.pumpAndSettle();
    await tapAndSettle(tester, find.byType(BackButton));

    expect(find.byType(WalletFormPage), findsNothing);
    expect(find.byType(EntryFormPage), findsOneWidget);
    expect(find.text('먼저 지갑이 필요해요'), findsOneWidget);
    expect(await h.ledger.hasAnyWallet(), isFalse);
    expect(await h.ledger.entryCount(), 0);
  });

  testWidgets('지출에 쓸 수 없는 지갑(보증금)을 만들고 돌아오면 쓸 수 있는 종류를 알려 준다', (tester) async {
    final db = openMemoryDb();
    addTearDown(db.close);
    final h = repos(db);
    await h.ledger.markOnboarded();
    await pumpApp(tester, db);

    await tapAndSettle(tester, byKey('quick-expense'));
    await tapAndSettle(tester, byKey('entry-add-wallet'));
    await tester.enterText(byKey('wallet-name'), '기숙사 보증금');
    await tapAndSettle(tester, find.widgetWithText(ChoiceChip, '보증금'));
    await tapAndSettle(tester, find.text('지갑 만들기'));

    expect(find.byType(EntryFormPage), findsOneWidget);
    expect(
      inside('entry-wallet-note', find.text('기숙사 보증금은 이 거래에 쓸 수 없어요. 지출은 은행·현금·전자지갑이나 카드에서 낼 수 있어요.')),
      findsOneWidget,
    );
    expect(byKey('entry-no-option'), findsOneWidget, reason: '쓸 수 있는 지갑을 바로 만들 수 있다');
  });

  testWidgets('홈 첫 지갑 추가: 지갑 목록을 거치지 않고 양식을 열고, 만들면 홈으로 돌아온다', (tester) async {
    final db = openMemoryDb();
    addTearDown(db.close);
    await repos(db).ledger.markOnboarded();
    await pumpApp(tester, db);

    expect(inside('home-available', find.text('엔화 지갑이 없어요')), findsOneWidget);
    expect(find.text('0엔'), findsNothing, reason: '지갑이 없을 때는 0엔이라고 하지 않는다');
    await tapAndSettle(tester, byKey('home-add-wallet'));
    expect(find.byType(WalletFormPage), findsOneWidget);
    expect(find.byType(WalletsPage), findsNothing);
    await tester.enterText(byKey('wallet-name'), '현금');
    await tester.enterText(byKey('wallet-opening'), '5000');
    await tester.pumpAndSettle();
    await tapAndSettle(tester, find.text('지갑 만들기'));

    expect(find.byType(WalletFormPage), findsNothing);
    expect(inside('home-available', find.text('5,000')), findsOneWidget);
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
    expect(find.text('환전을 기록했어요'), findsOneWidget);
    expect(await h.balanceOf(won), 90000);
    expect(await h.balanceOf(yen), 1100);
  });
}
