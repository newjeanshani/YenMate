// 잔액 미입력과 0엔 구분: 잔액 칸을 비우면 홈·재무계획은 0엔 대신 '잔액을 알려주세요'를 보여 주고,
// 잔액을 넣으면 그 금액으로 계산한다. 0엔을 넣으면 오류 없이 0엔으로 계산한다.
import 'package:flutter_test/flutter_test.dart';
import 'package:yenmate/domain/ledger.dart';
import 'package:yenmate/domain/money.dart';

import '../support/app_driver.dart';
import '../support/harness.dart';

void main() {
  testWidgets('시작 화면에서 잔액을 비우면 홈은 0엔 대신 잔액을 묻고, 넣으면 그 금액으로 계산한다', (tester) async {
    final db = openMemoryDb();
    addTearDown(db.close);
    await pumpApp(tester, db);
    await tapAndSettle(tester, byKey('onboarding-start'));
    await tapAndSettle(tester, byKey('onboarding-wallet-next')); // 잔액 칸을 비운 채로
    await tapAndSettle(tester, find.text('나중에 입력'));

    expect(inside('home-available', find.text('잔액을 알려주세요')), findsOneWidget);
    expect(inside('home-available', find.text('엔화 지갑 잔액을 넣으면 지금 쓸 수 있는 돈을 계산해요.')), findsOneWidget);
    expect(inside('home-available', find.text('0')), findsNothing, reason: '미입력을 0엔으로 보여 주지 않는다');
    expect((await repos(db).ledger.walletBalances()).single.balanceUnset, isTrue);

    await tapAndSettle(tester, byKey('home-set-balance'));
    expect(find.text('엔화 지갑에 지금 있는 돈을 넣어 주세요.'), findsOneWidget);
    await tester.enterText(byKey('wallet-balance'), '30000');
    await tapAndSettle(tester, byKey('wallet-balance-save'));
    expect(find.text('엔화 지갑 잔액을 저장했어요'), findsOneWidget);
    expect(inside('home-available', find.text('30,000')), findsOneWidget);
    expect(find.text('잔액을 알려주세요'), findsNothing);
  });

  testWidgets('시작 화면에서 0을 넣으면 오류 없이 0엔으로 계산한다', (tester) async {
    final db = openMemoryDb();
    addTearDown(db.close);
    await pumpApp(tester, db);
    await tapAndSettle(tester, byKey('onboarding-start'));
    await tester.enterText(byKey('onboarding-jpy'), '0');
    await tapAndSettle(tester, byKey('onboarding-wallet-next'));
    expect(find.text('0보다 큰 금액을 입력해 주세요'), findsNothing);
    await tapAndSettle(tester, find.text('나중에 입력'));

    expect(inside('home-available', find.text('0')), findsOneWidget);
    expect(find.text('잔액을 알려주세요'), findsNothing);
    expect((await repos(db).ledger.walletBalances()).single.balanceUnset, isFalse);
  });

  testWidgets('재무계획도 같은 판정으로 잔액을 묻고, 지갑 목록은 미입력 지갑을 잔액 미입력으로 보여 주며 거기서 0엔을 넣을 수 있다', (tester) async {
    final db = openMemoryDb();
    addTearDown(db.close);
    final h = repos(db);
    await h.ledger.createWallet(
      name: '현금',
      type: AccountType.cash,
      currency: Currency.jpy,
      openingMinor: null,
      key: 'cash',
    );
    await h.wallet('은행', AccountType.bank, opening: 20000);
    await h.ledger.markOnboarded();
    await pumpApp(tester, db);

    await tapAndSettle(tester, byKey('tab-재무계획'));
    expect(inside('plan-available', find.text('잔액을 알려주세요')), findsOneWidget);
    expect(inside('plan-available', find.text('현금 잔액을 넣으면 지금 쓸 수 있는 돈을 계산해요.')), findsOneWidget);
    expect(byKey('plan-set-balance'), findsOneWidget);
    expect(byKey('plan-topup'), findsNothing, reason: '잔액을 모르면 모자라는 돈도 계산하지 않는다');

    await tapAndSettle(tester, byKey('tab-더보기'));
    await tapAndSettle(tester, byKey('more-wallets'));
    expect(inside('wallet-현금', find.text('잔액 미입력')), findsOneWidget);
    expect(inside('wallet-은행', find.text('잔액 미입력')), findsNothing);
    await tapAndSettle(tester, byKey('wallet-현금'));
    await tapAndSettle(tester, byKey('wallet-action-balance'));
    await tester.enterText(byKey('wallet-balance'), '0');
    await tapAndSettle(tester, byKey('wallet-balance-save'));
    expect(find.text('현금 잔액을 저장했어요'), findsOneWidget);
    expect(inside('wallet-현금', find.text('잔액 미입력')), findsNothing);
    final cash = (await h.ledger.walletBalances()).firstWhere((w) => w.name == '현금');
    expect((cash.balance, cash.balanceUnset), (0, false));
  });

  testWidgets('지갑 추가에서 잔액 칸을 비우면 잔액 미입력 지갑이 되어 홈이 잔액을 묻는다', (tester) async {
    final db = openMemoryDb();
    addTearDown(db.close);
    await repos(db).ledger.markOnboarded();
    await pumpApp(tester, db);
    await tapAndSettle(tester, byKey('home-add-wallet'));
    await tester.enterText(byKey('wallet-name'), '빈 지갑');
    await tapAndSettle(tester, find.text('지갑 만들기'));

    expect(find.text('빈 지갑을 만들었어요'), findsOneWidget);
    expect(inside('home-available', find.text('잔액을 알려주세요')), findsOneWidget);
    expect((await repos(db).ledger.walletBalances()).single.balanceUnset, isTrue);
  });

  testWidgets('지갑 추가에서 0을 넣으면 오류 없이 0엔 지갑이 된다', (tester) async {
    final db = openMemoryDb();
    addTearDown(db.close);
    await repos(db).ledger.markOnboarded();
    await pumpApp(tester, db);
    await tapAndSettle(tester, byKey('home-add-wallet'));
    await tester.enterText(byKey('wallet-opening'), '0');
    await tester.enterText(byKey('wallet-name'), '지갑 현금');
    await tapAndSettle(tester, find.text('지갑 만들기'));

    expect(find.text('0보다 큰 금액을 입력해 주세요'), findsNothing);
    expect(find.text('지갑 현금을 만들었어요'), findsOneWidget);
    expect(inside('home-available', find.text('0')), findsOneWidget);
    expect((await repos(db).ledger.walletBalances()).single.balanceUnset, isFalse);
  });
}
