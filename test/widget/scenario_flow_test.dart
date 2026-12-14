// 재무계획 '이런 일이 생기면' 화면 흐름: 환율 900→855, 바뀐 환율과 비율 맞추기, 알바 하루 더,
// 좁은 화면, 저장·불러오기·지우기, 겹치는 조건. 어느 흐름에서도 가계부·예정·근무는 그대로다.
//
// 기대값은 손으로 셈한 값이다(계산 함수로 만들지 않는다).
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yenmate/data/ledger_repository.dart';
import 'package:yenmate/data/plan_repository.dart';
import 'package:yenmate/domain/ledger.dart';
import 'package:yenmate/domain/local_date.dart';
import 'package:yenmate/domain/rational.dart';

import '../support/app_driver.dart';
import '../support/harness.dart';

Future<void> tuition(Harness h, int amount, LocalDate due) async {
  final r = await h.plans.addPlan(
    kind: PlanKind.tuition,
    title: '학비',
    amount: amount,
    dueDate: due,
    category: Category.tuition,
    key: 'tuition-$due',
  );
  expect(r, isA<Posted>());
}

/// 가계부·예정·근무처를 한 번에 찍어 둔다(조건을 넣고 빼도 바뀌지 않았는지 비교용).
Future<List<Object?>> snapshot(Harness h) async => [
  await h.ledger.ledgerHash(),
  [for (final i in await h.plans.items()) (i.occurrenceId, i.dueDate, i.expected, i.matched)],
  [for (final j in await h.work.jobs()) (j.id, j.hourlyWage, j.payDay)],
];

String textOf(WidgetTester tester, String key) => tester.widget<Text>(byKey(key)).data!;
String fieldOf(WidgetTester tester, String key) => tester.widget<TextField>(byKey(key)).controller!.text;
bool fxDown(WidgetTester tester) =>
    tester.widget<SegmentedButton<bool>>(find.byType(SegmentedButton<bool>)).selected.single;

/// 100엔 = 900원, 은행 0엔, 4/20 학비 10만 엔. 재무계획 탭을 연다.
Future<Harness> openPlanWithTuition(WidgetTester tester) async {
  final db = openMemoryDb();
  addTearDown(db.close);
  final h = repos(db);
  await h.wallet('은행', AccountType.bank);
  // 앱이 켜질 때 받는 고정 환율은 4/16 926원이라, 오늘(4/19) 직접 넣은 900원이 최신으로 남는다.
  await h.fx.saveManual(rate: Rational.of(9), date: today);
  await tuition(h, 100000, LocalDate(2027, 4, 20));
  await h.ledger.markOnboarded();
  await pumpApp(tester, db);
  await tapAndSettle(tester, byKey('tab-재무계획'));
  return h;
}

/// 처음 고르는 목록(조건이 없을 때)에서 환율 조건을 5% 내려가면으로 넣는다.
Future<void> addFxDown5(WidgetTester tester) async {
  final preset = byKey('scenario-preset-fx');
  await scrollTo(tester, preset);
  await tapAndSettle(tester, preset);
  await tapAndSettle(tester, byKey('scenario-apply'));
}

const krwHeadline = '100엔이 900원에서 855원이 되면, 학비 10만 엔을 준비하는 데 원화가 4만 5천 원 덜 들어요.';

void main() {
  testWidgets('환율: 100엔 900원이 5% 내려가면 학비 10만 엔에 드는 원화가 900,000원에서 855,000원이 된다', (tester) async {
    final h = await openPlanWithTuition(tester);
    final before = await snapshot(h);

    final preset = byKey('scenario-preset-fx');
    await scrollTo(tester, preset);
    expect(inside('scenario-preset-fx', find.text('지금 100엔 = 900원')), findsOneWidget);
    await tapAndSettle(tester, preset);

    expect(textOf(tester, 'scenario-fx-base'), '지금 환율은 100엔 = 900원이에요 (4월 19일 기준).');
    // 처음 값은 5% 내려가면: 900 × 0.95 = 855.
    expect(fieldOf(tester, 'scenario-fx-percent'), '5');
    expect(fieldOf(tester, 'scenario-fx-target'), '855');
    expect(textOf(tester, 'scenario-fx-preview'), '100엔이 900원에서 855원이 돼요 (5% 내려감).');
    await tapAndSettle(tester, byKey('scenario-apply'));

    final headline = byKey('scenario-headline');
    await scrollTo(tester, headline);
    expect(textOf(tester, 'scenario-headline'), krwHeadline);
    // 학비를 모두 원화로 준비: 100,000엔 × 9 = 900,000원 → × 8.55 = 855,000원.
    expect(inside('scenario-compare', find.text('900,000원')), findsOneWidget);
    expect(inside('scenario-compare', find.text('855,000원')), findsOneWidget);
    // 환율만 바꾸면 엔화 잔액은 그대로다.
    expect(inside('scenario-compare', find.text('−100,000엔')), findsNWidgets(2));
    expect(find.text('모자라는 엔화를 그날 환율로 원화에서 바꾼다고 보고 계산했어요. 환전 수수료는 빼고 계산했어요.'), findsOneWidget);

    expect(await snapshot(h), before, reason: '조건은 가계부·예정·근무를 바꾸지 않는다');
  });

  testWidgets('환율이 아직 없을 때: 원화를 0원으로 보이지 않고, 다시 불러오기·직접 입력을 알려 주며, 넣으면 바로 계산한다', (tester) async {
    final db = openMemoryDb();
    addTearDown(db.close);
    final h = repos(db);
    await h.wallet('은행', AccountType.bank);
    await tuition(h, 100000, LocalDate(2027, 4, 20));
    await h.ledger.markOnboarded();
    await pumpApp(tester, db, offline: true);
    await tapAndSettle(tester, byKey('tab-재무계획'));

    final preset = byKey('scenario-preset-fx');
    await scrollTo(tester, preset);
    expect(inside('scenario-preset-fx', find.text('환율을 불러오거나 직접 넣으면 계산해요')), findsOneWidget);
    await tapAndSettle(tester, preset);
    expect(find.text('아직 환율이 없어요'), findsOneWidget);
    expect(byKey('scenario-fx-base'), findsNothing);
    expect(byKey('scenario-fx-preview'), findsNothing, reason: '환율 없이 바뀐 금액을 지어내지 않는다');

    // 다시 불러와도 연결이 안 되면 무엇을 하면 되는지 알려 준다.
    await tapAndSettle(tester, find.text('다시 불러오기'));
    await tester.pump(const Duration(seconds: 2)); // 연결 실패 뒤 1초 쉬고 한 번 더 시도한다.
    await tester.pumpAndSettle();
    expect(find.text('새 환율을 불러오지 못했어요. 인터넷 연결을 확인하고 다시 불러오거나, 환율을 직접 넣어 주세요.'), findsOneWidget);

    // 환율 없이도 조건은 넣어 둘 수 있고, 결과 대신 넣을 것을 알려 준다.
    await tapAndSettle(tester, byKey('scenario-apply'));
    await scrollTo(tester, byKey('scenario-headline'));
    expect(textOf(tester, 'scenario-headline'), '넣은 조건을 계산할 수 없어요. 조건 아래 안내를 확인해 주세요.');
    expect(find.textContaining('0원'), findsNothing);
    final missing = keyStartsWith('scenario-missing-');
    await scrollTo(tester, missing);
    expect(find.descendant(of: missing, matching: find.text('계산에 넣지 못했어요')), findsOneWidget);

    // 카드 안에서 바로 직접 입력: 100엔 = 900원.
    await tapAndSettle(tester, find.descendant(of: missing, matching: find.text('환율 직접 입력')));
    await tapAndSettle(tester, find.text('저장'));
    expect(find.text('0보다 큰 숫자를 넣어 주세요'), findsOneWidget);
    await tester.enterText(byKey('fx-manual-rate'), '900');
    await tapAndSettle(tester, find.text('저장'));
    expect(byKey('fx-manual-rate'), findsNothing);

    await scrollTo(tester, byKey('scenario-headline'));
    expect(textOf(tester, 'scenario-headline'), krwHeadline);
    expect(inside('scenario-compare', find.text('900,000원')), findsOneWidget);
    expect(inside('scenario-compare', find.text('855,000원')), findsOneWidget);
  });

  testWidgets('환율: 시트를 연 채로 환율을 넣으면 바뀐 환율 칸이 그 환율로 채워진다', (tester) async {
    final db = openMemoryDb();
    addTearDown(db.close);
    final h = repos(db);
    await h.wallet('은행', AccountType.bank);
    await h.ledger.markOnboarded();
    await pumpApp(tester, db, offline: true);
    await tapAndSettle(tester, byKey('tab-재무계획'));
    final preset = byKey('scenario-preset-fx');
    await scrollTo(tester, preset);
    await tapAndSettle(tester, preset);
    expect(fieldOf(tester, 'scenario-fx-target'), '');

    await tapAndSettle(tester, find.text('환율 직접 입력'));
    await tester.enterText(byKey('fx-manual-rate'), '900');
    await tapAndSettle(tester, find.text('저장'));
    expect(textOf(tester, 'scenario-fx-base'), '지금 환율은 100엔 = 900원이에요 (4월 19일 기준).');
    expect(fieldOf(tester, 'scenario-fx-target'), '855');
    expect(textOf(tester, 'scenario-fx-preview'), '100엔이 900원에서 855원이 돼요 (5% 내려감).');
  });

  testWidgets('환율: 바뀐 환율을 넣으면 비율·방향이 따라오고, 비율을 넣으면 바뀐 환율이 따라온다', (tester) async {
    await openPlanWithTuition(tester);
    final preset = byKey('scenario-preset-fx');
    await scrollTo(tester, preset);
    await tapAndSettle(tester, preset);

    // 950 / 900 = 1.0555… → 5.56% 오름.
    await tester.enterText(byKey('scenario-fx-target'), '950');
    await tester.pumpAndSettle();
    expect(fieldOf(tester, 'scenario-fx-percent'), '5.56');
    expect(fxDown(tester), isFalse, reason: '오르면');
    expect(textOf(tester, 'scenario-fx-preview'), '100엔이 900원에서 950원이 돼요 (5.56% 오름).');

    // 7.5% 내려가면: 900 × 0.925 = 832.5.
    await tapAndSettle(tester, find.descendant(of: find.byType(SegmentedButton<bool>), matching: find.text('내려가면')));
    await tester.enterText(byKey('scenario-fx-percent'), '7.5');
    await tester.pumpAndSettle();
    expect(fieldOf(tester, 'scenario-fx-target'), '832.5');
    expect(textOf(tester, 'scenario-fx-preview'), '100엔이 900원에서 832.5원이 돼요 (7.5% 내려감).');

    // 3% 오르면: 900 × 1.03 = 927.
    await tapAndSettle(tester, find.descendant(of: find.byType(SegmentedButton<bool>), matching: find.text('오르면')));
    await tester.enterText(byKey('scenario-fx-percent'), '3');
    await tester.pumpAndSettle();
    expect(fieldOf(tester, 'scenario-fx-target'), '927');

    // 칩을 누르면 5%로 돌아간다.
    await tapAndSettle(tester, byKey('scenario-fx-chip--5'));
    expect(fieldOf(tester, 'scenario-fx-percent'), '5');
    expect(fieldOf(tester, 'scenario-fx-target'), '855');
    expect(fxDown(tester), isTrue);

    // 0이나 빈칸은 넣지 않고 까닭을 알려 준다.
    await tester.enterText(byKey('scenario-fx-percent'), '0');
    await tester.pumpAndSettle();
    await tapAndSettle(tester, byKey('scenario-apply'));
    expect(find.text('바뀌는 비율을 0보다 크고 100보다 작은 숫자로 넣어 주세요'), findsOneWidget);
    expect(byKey('scenario-apply'), findsOneWidget, reason: '시트는 닫히지 않는다');
  });

  testWidgets('알바 하루 더: 시급 1,200엔 × 5시간 = 6,000엔이 5월 15일 급여에 더해져 5/20 학비 부족액이 줄어든다', (tester) async {
    final db = openMemoryDb();
    addTearDown(db.close);
    final h = repos(db);
    await h.wallet('은행', AccountType.bank);
    await h.work.addJob(name: '편의점', hourlyWage: 1200, payDay: 15, key: 'job');
    await tuition(h, 100000, LocalDate(2027, 5, 20));
    await h.ledger.markOnboarded();
    await pumpApp(tester, db);
    await tapAndSettle(tester, byKey('tab-재무계획'));
    final before = await snapshot(h);

    final preset = byKey('scenario-preset-shift');
    await scrollTo(tester, preset);
    await tapAndSettle(tester, preset);
    // 내일(4/20) 5시간. 4월 근무는 말일 마감 → 5월 15일 급여.
    expect(textOf(tester, 'scenario-shift-preview'), '시급 1,200엔 × 5시간 = 6,000엔. 5월 15일 급여에 더해져요.');
    await tester.enterText(byKey('scenario-shift-hours'), '4.5');
    await tester.pumpAndSettle();
    expect(textOf(tester, 'scenario-shift-preview'), '시급 1,200엔 × 4시간 30분 = 5,400엔. 5월 15일 급여에 더해져요.');
    await tester.enterText(byKey('scenario-shift-hours'), '5');
    await tester.pumpAndSettle();
    await tapAndSettle(tester, byKey('scenario-apply'));

    final headline = byKey('scenario-headline');
    await scrollTo(tester, headline);
    // 0 + 6,000(5/15) − 100,000(5/20): 모자라는 돈 100,000 → 94,000.
    expect(textOf(tester, 'scenario-headline'), '모자라는 돈이 10만 엔에서 9만 4천 엔으로 줄어요.');
    expect(inside('scenario-compare', find.text('−100,000엔')), findsOneWidget);
    expect(inside('scenario-compare', find.text('−94,000엔')), findsOneWidget);
    final card = keyStartsWith('scenario-effect-');
    expect(tester.widget<Text>(card).data, '6,000엔 더 · 5월 15일 급여에 들어와요');
    expect(find.text('알바를 하루 더 하면'), findsOneWidget);

    expect(await snapshot(h), before, reason: '조건은 근무를 새로 만들지 않는다');
  });

  testWidgets('좁은 화면(320)·큰 글자에서는 금액을 먼저 세로로, 넓은 화면에서는 표로 비교한다', (tester) async {
    await openPlanWithTuition(tester);
    await addFxDown5(tester);

    // 320 × 844, 글자 1.3배.
    tester.view.physicalSize = const Size(960, 2532);
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpAndSettle();
    final compare = byKey('scenario-compare');
    await scrollTo(tester, compare);
    expect(tester.widget(compare), isA<Column>());
    expect(inside('scenario-compare', find.text('원래 계획 → 바꾼 계획')), findsOneWidget);
    expect(inside('scenario-compare', find.text('855,000원')), findsOneWidget);
    final semantics = tester.ensureSemantics();
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('원화로 준비할 돈: 원래 계획 900,000원, 바꾼 계획 855,000원'), findsOneWidget);
    semantics.dispose();
    expectScreenReaderUsable(tester);

    // 600 × 844, 보통 글자: 항목 | 원래 계획 | 바꾼 계획 표.
    tester.platformDispatcher.clearTextScaleFactorTestValue();
    tester.view.physicalSize = const Size(1800, 2532);
    await tester.pumpAndSettle();
    await scrollTo(tester, compare);
    expect(tester.widget(compare), isA<Table>());
    expect(inside('scenario-compare', find.text('바꾼 계획')), findsOneWidget);
  });

  testWidgets('저장·불러오기·지우기: 저장한 상황은 따로 남고, 불러오면 같은 결과가 나오며, 지워도 지금 조건은 그대로다', (tester) async {
    final h = await openPlanWithTuition(tester);
    final before = await snapshot(h);
    await addFxDown5(tester);

    await tapAndSettle(tester, byKey('scenario-save'));
    await tapAndSettle(tester, byKey('scenario-save-confirm'));
    expect(find.text('이름을 입력해 주세요'), findsOneWidget, reason: '빈 이름은 저장하지 않는다');
    await tester.enterText(byKey('scenario-save-name'), '엔화 5% 내림');
    await tapAndSettle(tester, byKey('scenario-save-confirm'));
    expect(find.text('저장했어요. 위의 \'저장한 상황\'에서 다시 불러올 수 있어요.'), findsOneWidget);
    expect(find.text('저장한 상황 1'), findsOneWidget);
    expect((await h.scenarios.saved()).single.name, '엔화 5% 내림');

    // 모두 지우면 처음 고르는 목록으로 돌아간다.
    await tapAndSettle(tester, byKey('scenario-clear'));
    expect(find.text('조건을 모두 지울까요?'), findsOneWidget);
    await tapAndSettle(tester, find.widgetWithText(FilledButton, '모두 지우기'));
    expect(byKey('scenario-preset-fx'), findsOneWidget);
    expect(byKey('scenario-headline'), findsNothing);

    // 불러오기: 지금 조건이 없으니 묻지 않고 바로 불러온다.
    await tapAndSettle(tester, byKey('scenario-saved'));
    await tapAndSettle(tester, keyStartsWith('scenario-saved-'));
    expect(find.text('\'엔화 5% 내림\' 상황을 불러왔어요'), findsOneWidget);
    await scrollTo(tester, byKey('scenario-headline'));
    expect(textOf(tester, 'scenario-headline'), krwHeadline);

    // 지금 조건이 있을 때 불러오면 먼저 묻는다.
    await tapAndSettle(tester, byKey('scenario-saved'));
    await tapAndSettle(tester, keyStartsWith('scenario-saved-'));
    expect(find.text('저장한 상황을 불러올까요?'), findsOneWidget);
    await tapAndSettle(tester, find.text('닫기'));

    // 저장한 상황 지우기.
    await tapAndSettle(tester, find.byTooltip('엔화 5% 내림 지우기'));
    expect(find.text('저장한 상황을 지울까요?'), findsOneWidget);
    await tapAndSettle(tester, find.widgetWithText(FilledButton, '지우기'));
    expect(find.text('저장한 상황을 지웠어요'), findsOneWidget);
    expect(find.text('저장한 상황이 없어요.'), findsOneWidget);
    expect(await h.scenarios.saved(), isEmpty);
    await tester.tapAt(const Offset(20, 20)); // 시트 닫기
    await tester.pumpAndSettle();
    expect(textOf(tester, 'scenario-headline'), krwHeadline, reason: '지금 넣은 조건은 그대로');
    expect(byKey('scenario-saved'), findsNothing);

    expect(await snapshot(h), before);
  });

  testWidgets('겹치는 조건: 환율 조건이 둘이면 계산을 멈추고 어느 쪽을 고칠지 알려 주며, 하나를 끄면 다시 계산한다', (tester) async {
    await openPlanWithTuition(tester);
    await addFxDown5(tester);

    await tapAndSettle(tester, byKey('scenario-add'));
    await tapAndSettle(tester, byKey('scenario-preset-fx'));
    await tapAndSettle(tester, byKey('scenario-fx-chip-5'));
    await tapAndSettle(tester, byKey('scenario-apply'));

    await scrollTo(tester, byKey('scenario-headline'));
    expect(textOf(tester, 'scenario-headline'), '조건이 겹쳐서 계산하지 않았어요.');
    expect(byKey('scenario-compare'), findsNothing, reason: '겹친 채로는 비교표를 보이지 않는다');
    expect(find.text('조건이 겹쳐요'), findsOneWidget);
    expect(
      find.text('환율 조건이 두 개라 계산을 멈췄어요. 나중에 넣은 조건(100엔 900원 → 945원 (5% 오름) · 4월 19일부터)을 고치거나 꺼 주세요.'),
      findsOneWidget,
    );
    expect(find.text('다른 조건과 겹쳐요'), findsOneWidget, reason: '나중에 넣은 조건에만 표시');

    // 나중에 넣은 조건(겹친 쪽)을 끄면 앞의 조건으로 다시 계산한다.
    final toggles = keyStartsWith('scenario-toggle-');
    expect(toggles, findsNWidgets(2));
    await tapAndSettle(tester, toggles.last);
    expect(find.text('조건이 겹쳐요'), findsNothing);
    expect(textOf(tester, 'scenario-headline'), krwHeadline);
  });
}
