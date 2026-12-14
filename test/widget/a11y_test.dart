// 화면 읽기(TalkBack·VoiceOver) 동작과 글자 대비·누르는 칸 크기 점검.
// 화면을 옮길 때마다 하는 일반 검사(누를 수 없는 버튼, 합쳐진 입력칸)는 app_driver의
// expectScreenReaderUsable이 맡고, 여기서는 화면 읽기 동작으로 실제로 쓸 수 있는지 본다.
import 'dart:ui' show CheckedState, SemanticsAction, Tristate;

import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yenmate/domain/ledger.dart';

import '../support/app_driver.dart';
import '../support/harness.dart';

/// 아래 탭 하나(라벨이 같고, 골라짐 상태를 가진 버튼).
SemanticsFinder tabNode(String label) => find.semantics.byPredicate((node) {
  final data = node.getSemanticsData();
  return data.label == label && data.flagsCollection.isButton && data.flagsCollection.isSelected != Tristate.none;
}, describeMatch: (_) => '탭 "$label"');

Tristate selectedOf(WidgetTester tester, String label) =>
    tabNode(label).evaluate().single.getSemanticsData().flagsCollection.isSelected;

Future<void> startHome(WidgetTester tester) async {
  final db = openMemoryDb();
  addTearDown(db.close);
  final h = repos(db);
  await h.wallet('은행', AccountType.bank, opening: 100000);
  await h.ledger.markOnboarded();
  await pumpApp(tester, db);
}

void main() {
  testWidgets('아래 탭: 화면 읽기에서 두 번 눌러도 바뀌고, 지금 탭이 골라졌다고 알린다', (tester) async {
    await startHome(tester);
    expect(selectedOf(tester, '홈'), Tristate.isTrue);
    expect(selectedOf(tester, '가계부'), Tristate.isFalse);

    tester.semantics.tap(tabNode('가계부'));
    await tester.pumpAndSettle();
    expect(selectedOf(tester, '가계부'), Tristate.isTrue);
    expect(selectedOf(tester, '홈'), Tristate.isFalse);
    expectScreenReaderUsable(tester);
  });

  testWidgets('시작 3단계: 학비 입력칸과 납부일은 따로 고를 수 있고, 납부일은 화면 읽기로 달력을 연다', (tester) async {
    final db = openMemoryDb();
    addTearDown(db.close);
    await pumpApp(tester, db);
    await tapAndSettle(tester, byKey('onboarding-start'));
    await tapAndSettle(tester, byKey('onboarding-wallet-next'));

    final amount = tester.getSemantics(byKey('onboarding-tuition')).getSemanticsData();
    expect(amount.flagsCollection.isTextField, isTrue);
    expect(amount.label, '학비', reason: '제목·설명·날짜와 섞이지 않은 입력칸 이름');

    final due = find.semantics.byLabel(RegExp(r'^납부일, '));
    final dueData = due.evaluate().single.getSemanticsData();
    expect(dueData.flagsCollection.isButton, isTrue);
    expect(dueData.flagsCollection.isTextField, isFalse);
    tester.semantics.tap(due);
    await tester.pumpAndSettle();
    expect(find.byType(DatePickerDialog), findsOneWidget);
  });

  testWidgets('설정의 언어·쓰는 방식: 라디오 단추처럼 이름·골라짐을 읽고, 화면 읽기로 고를 수 있다', (tester) async {
    await startHome(tester);
    await tapAndSettle(tester, byKey('open-settings'));

    final choices = find.semantics
        .byPredicate((node) => node.getSemanticsData().flagsCollection.isInMutuallyExclusiveGroup)
        .evaluate()
        .map((node) => node.getSemanticsData())
        .toList();
    expect(choices.map((d) => d.label.split('\n').first), ['한국어', '日本語', 'English', '일본에서 공부하며 지내요', '일본을 여행해요']);
    for (final choice in choices) {
      expect(choice.hasAction(SemanticsAction.tap), isTrue, reason: choice.label);
      expect(choice.flagsCollection.isChecked, isNot(CheckedState.none), reason: choice.label);
    }

    tester.semantics.tap(find.semantics.byLabel('English'));
    await tester.pumpAndSettle();
    final english = find.semantics.byLabel('English').evaluate().single.getSemanticsData();
    expect(english.flagsCollection.isChecked, CheckedState.isTrue);
    expect(find.text('Settings'), findsOneWidget, reason: '화면 글자도 영어로 바뀐다');
  });

  testWidgets('제목 옆 작은 + 버튼은 제목과 같은 이름이 아니라 "근무처 추가"처럼 읽힌다', (tester) async {
    await startHome(tester);
    Future<void> check(Future<void> Function() open, String title, String button) async {
      await open();
      final same = find.semantics.byLabel(title).evaluate().map((n) => n.getSemanticsData());
      expect(same.where((d) => d.flagsCollection.isButton), isEmpty, reason: '"$title"로만 읽히는 버튼');
      final add = find.semantics.byLabel(button).evaluate().map((n) => n.getSemanticsData());
      expect(
        add.where((d) => d.flagsCollection.isButton && d.hasAction(SemanticsAction.tap)),
        isNotEmpty,
        reason: button,
      );
    }

    await check(() => tapAndSettle(tester, byKey('tab-알바')), '근무처', '근무처 추가');
    await check(() => openTax(tester), '명세서', '급여명세서 추가');
    // 세금·보험은 더보기에서 위로 여는 화면이라, 닫고 나서 탭으로 간다.
    await closePage(tester);
    await check(() => tapAndSettle(tester, byKey('tab-재무계획')), '추가', '예정 추가');
  });

  testWidgets('글자 크기 200%: 다섯 탭과 세금·보험을 모두 열어도 넘치는 칸이 없고, 아래 탭 이름이 잘리지 않는다', (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 2.0;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await startHome(tester);
    // 탭 id → 화면에 보이는 이름
    const tabs = {'홈': '홈', '가계부': '가계부', '알바': '근무·급여', '재무계획': '재무계획', '더보기': '더보기'};
    for (final tab in tabs.keys) {
      // 넘치는 칸(RenderFlex overflow)이 있으면 그 자리에서 테스트가 실패한다.
      await tapAndSettle(tester, byKey('tab-$tab'));
    }
    for (final MapEntry(key: tab, value: label) in tabs.entries) {
      final paragraph = tester.renderObject<RenderParagraph>(
        find.descendant(of: byKey('tab-$tab'), matching: find.text(label)),
      );
      expect(paragraph.didExceedMaxLines, isFalse, reason: '$label 이름이 잘림');
    }
    await openTax(tester);
  });

  for (final brightness in Brightness.values) {
    testWidgets('글자 대비와 누르는 칸 크기(${brightness.name}): 홈·가계부·설정', (tester) async {
      tester.platformDispatcher.platformBrightnessTestValue = brightness;
      addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
      await startHome(tester);
      Future<void> check(String screen) async {
        await expectLater(tester, meetsGuideline(textContrastGuideline), reason: '$screen 글자 대비');
        await expectLater(tester, meetsGuideline(androidTapTargetGuideline), reason: '$screen 누르는 칸 48dp');
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline), reason: '$screen 누르는 칸 이름');
      }

      await check('홈');
      await tapAndSettle(tester, byKey('tab-가계부'));
      await check('가계부');
      await tapAndSettle(tester, byKey('tab-홈'));
      await tapAndSettle(tester, byKey('open-settings'));
      await check('설정');
    });
  }
}
