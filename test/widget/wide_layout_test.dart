// 넓은 창(태블릿 가로, 큰 브라우저 창): 연 화면이 있을 때만 왼쪽은 탭 화면, 오른쪽은 거기서 연 화면.
// 연 화면이 없으면 빈 오른쪽 칸을 두지 않고 탭 화면이 창 전체를 쓴다(내용은 가운데 최대 폭).
// 좁은 창(휴대폰)은 다른 화면 테스트가 모두 그대로 확인한다.
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yenmate/domain/ledger.dart';
import 'package:yenmate/ui/pages/entry_form_page.dart';
import 'package:yenmate/ui/pages/fx_page.dart';
import 'package:yenmate/ui/pages/home_page.dart';
import 'package:yenmate/ui/pages/ledger_page.dart';
import 'package:yenmate/ui/pages/settings_page.dart';
import 'package:yenmate/ui/pages/travel_home_page.dart';
import 'package:yenmate/ui/pages/trip_form_page.dart';
import 'package:yenmate/ui/pages/wallets_page.dart';
import 'package:yenmate/ui/widgets/detail_pane.dart';

import '../support/app_driver.dart';
import '../support/harness.dart';

const tablet = Size(1280, 800);
const phone = Size(390, 844);

Future<void> setWindow(WidgetTester tester, Size size) async {
  tester.view.physicalSize = size * tester.view.devicePixelRatio;
  await tester.pumpAndSettle();
}

String amountText(WidgetTester tester) => tester
    .widget<EditableText>(find.descendant(of: byKey('entry-amount'), matching: find.byType(EditableText)))
    .controller
    .text;

/// 오른쪽 칸이 닫혀 있으면 탭 화면이 창 전체 폭을 쓴다.
void expectFullWidth(WidgetTester tester, Type page, {String? reason}) => expect(
  tester.getSize(find.byType(page)).width,
  tester.view.physicalSize.width / tester.view.devicePixelRatio,
  reason: reason,
);

Future<void> startHome(WidgetTester tester) async {
  final db = openMemoryDb();
  addTearDown(db.close);
  final h = repos(db);
  await h.wallet('은행', AccountType.bank, opening: 100000);
  await h.ledger.markOnboarded();
  await pumpApp(tester, db);
  await setWindow(tester, tablet);
}

void main() {
  test('두 칸 기준: 태블릿 가로·큰 창만 넓은 창, 휴대폰 가로처럼 낮은 창은 한 열', () {
    expect(isWideLayout(tablet), isTrue);
    expect(isWideLayout(const Size(800, 1280)), isFalse, reason: '태블릿 세로');
    expect(isWideLayout(const Size(915, 412)), isFalse, reason: '휴대폰 가로');
    expect(isWideLayout(phone), isFalse);
    expect(listColumnWidth(1280), 480);
    expect(listColumnWidth(900), 360);
  });

  testWidgets('홈에서 연 지갑은 오른쪽에 열리고 홈은 왼쪽에 남는다. 왼쪽에서 다른 걸 고르면 칸을 바꾼다', (tester) async {
    await startHome(tester);
    expectFullWidth(tester, HomePage, reason: '연 화면이 없으면 빈 오른쪽 칸을 두지 않는다');
    expect(find.text('왼쪽에서 고르면 여기에 자세히 보여요'), findsNothing);

    // 홈 맨 위 '지금 쓸 수 있는 돈'을 누르면 지갑이 열린다.
    await tapAndSettle(tester, byKey('home-available'));
    expect(find.byType(WalletsPage), findsOneWidget);
    expect(find.byType(HomePage), findsOneWidget, reason: '홈이 가려지지 않는다');
    expect(tester.getTopLeft(find.byType(WalletsPage)).dx, 480);
    expect(tester.getTopRight(find.byType(HomePage)).dx, 480);

    await tapAndSettle(tester, find.text('100엔 기준환율'));
    expect(find.byType(FxPage), findsOneWidget);
    expect(find.byType(WalletsPage), findsNothing, reason: '지갑 위에 쌓지 않고 바꾼다');

    await tapAndSettle(tester, find.byType(BackButton));
    expect(find.byType(FxPage), findsNothing);
    expectFullWidth(tester, HomePage, reason: '닫으면 홈이 다시 창 전체를 쓴다');
  });

  testWidgets('가계부 + 버튼은 왼쪽 칸 아래에 있고, 탭마다 열어 둔 화면이 남으며, 기기 뒤로 가기는 그 칸을 닫는다', (tester) async {
    await startHome(tester);
    await tapAndSettle(tester, byKey('tab-가계부'));
    // 칸을 나누기 전: + 버튼은 가운데 놓인 목록의 오른쪽 아래.
    final frameRight = (tablet.width + 640) / 2;
    expect(tester.getRect(byKey('add-entry')).right, lessThanOrEqualTo(frameRight));
    expect(tester.getRect(byKey('add-entry')).right, greaterThan(frameRight - 120));

    await tapAndSettle(tester, byKey('add-entry'));
    expect(find.byType(EntryFormPage), findsOneWidget);
    expect(find.byType(LedgerPage), findsOneWidget);
    expect(tester.getRect(byKey('add-entry')).right, lessThanOrEqualTo(480), reason: '오른쪽 입력 화면을 가리지 않는다');

    await tapAndSettle(tester, byKey('tab-홈'));
    expect(find.byType(EntryFormPage), findsNothing);
    expectFullWidth(tester, HomePage);
    await tapAndSettle(tester, byKey('tab-가계부'));
    expect(find.byType(EntryFormPage), findsOneWidget, reason: '가계부 탭에 열어 둔 입력 화면');

    expect(await tester.binding.handlePopRoute(), isTrue, reason: '앱이 닫히지 않고 칸을 닫는다');
    await tester.pumpAndSettle();
    expect(find.byType(EntryFormPage), findsNothing);
    expectFullWidth(tester, LedgerPage);
  });

  testWidgets('오른쪽 칸에서 저장하면 그 칸만 닫히고 왼쪽 목록에 바로 보인다', (tester) async {
    await startHome(tester);
    await tapAndSettle(tester, byKey('tab-가계부'));
    await tapAndSettle(tester, byKey('add-entry'));
    await choose(tester, '결제 수단(지갑·카드)', '은행 · 은행 · JPY');
    await tester.enterText(byKey('entry-amount'), '3000');
    await tester.pumpAndSettle();
    await tapAndSettle(tester, byKey('entry-save'));
    expect(find.text('식비 3,000엔을 기록했어요'), findsOneWidget);
    expect(find.byType(EntryFormPage), findsNothing);
    expectFullWidth(tester, LedgerPage);
    expect(find.descendant(of: find.byType(LedgerPage), matching: find.textContaining('3,000')), findsWidgets);
  });

  testWidgets('창이 좁아지면 열어 둔 입력 화면이 탭을 덮어 보이고 입력값이 남는다. 닫으면 목록과 + 버튼이 돌아온다', (tester) async {
    await startHome(tester);
    await tapAndSettle(tester, byKey('tab-가계부'));
    await tapAndSettle(tester, byKey('add-entry'));
    await tester.enterText(byKey('entry-amount'), '1200');
    await tester.pumpAndSettle();
    expect(amountText(tester), '1,200', reason: '입력칸은 천 단위 쉼표를 넣어 보여 준다');

    await setWindow(tester, phone);
    expect(find.byType(EntryFormPage), findsOneWidget);
    expect(tester.getTopLeft(find.byType(EntryFormPage)).dx, 0);
    expect(tester.getSize(find.byType(EntryFormPage)).width, phone.width);
    expect(amountText(tester), '1,200', reason: '창 크기가 바뀌어도 입력값 유지');
    expect(byKey('add-entry'), findsNothing, reason: '+ 버튼이 입력 화면을 가리지 않는다');
    expectScreenReaderUsable(tester);

    await tapAndSettle(tester, find.byType(BackButton));
    expect(find.byType(EntryFormPage), findsNothing);
    expect(byKey('add-entry'), findsOneWidget);
    expectFullWidth(tester, LedgerPage, reason: '좁은 창에서는 빈 칸을 보이지 않는다');

    // 좁은 창에서 새로 여는 화면은 전처럼 전체 화면.
    await tapAndSettle(tester, byKey('add-entry'));
    expect(find.byType(LedgerPage), findsNothing, reason: '전체 화면으로 덮음');
    expect(tester.getTopLeft(find.byType(EntryFormPage)).dx, 0);
  });

  testWidgets('설정에서 여행으로 바꾸면 설정은 오른쪽에 남고, 왼쪽은 여행 홈, 여행 만들기는 같은 칸에 열린다', (tester) async {
    await startHome(tester);
    await tapAndSettle(tester, byKey('open-settings'));
    expect(find.byType(SettingsPage), findsOneWidget);

    await tapAndSettle(tester, byKey('mode-traveler'));
    expect(find.byType(TravelHomePage), findsOneWidget);
    expect(find.byType(TripFormPage), findsOneWidget);
    expect(tester.getTopLeft(find.byType(TripFormPage)).dx, 480);

    await tapAndSettle(tester, find.byType(BackButton));
    expect(find.byType(SettingsPage), findsOneWidget, reason: '여행 만들기를 닫으면 설정으로');
  });
}
