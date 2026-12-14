// 화면 테스트 공통: 실제 앱 위젯 + 메모리 SQLite + 고정 시계(2027-04-19) + 고정 환율 응답.
import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' show Tristate;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yenmate/data/database.dart';
import 'package:yenmate/data/file_gateway.dart';
import 'package:yenmate/domain/clock.dart';
import 'package:yenmate/domain/local_date.dart';
import 'package:yenmate/state/providers.dart';
import 'package:yenmate/ui/app.dart';
import 'package:yenmate/ui/web_fonts.dart';

import 'harness.dart';

final today = LocalDate(2027, 4, 19); // 월요일
const fxFixture = '[{"date":"2027-04-16","base":"JPY","quote":"KRW","rate":9.26}]';

/// 통화별 고정 환율(1엔당, 2027-04-16). 원화는 [fxFixture]와 같다.
const fxFixtureRates = {
  'KRW': '9.26',
  'CNY': '0.04712',
  'USD': '0.006523',
  'AUD': '0.009871',
  'EUR': '0.005614',
  'TWD': '0.20517',
};

/// 요청한 통화(quotes)만 담은 고정 응답. 원화만 물으면 [fxFixture] 그대로다.
String fxFixtureFor(Uri url) {
  final quotes = (url.queryParameters['quotes'] ?? 'KRW').split(',');
  final rows = [for (final q in quotes) '{"date":"2027-04-16","base":"JPY","quote":"$q","rate":${fxFixtureRates[q]}}'];
  return '[${rows.join(',')}]';
}

Finder byKey(String key) => find.byKey(ValueKey(key));
Finder inside(String key, Finder matching) => find.descendant(of: byKey(key), matching: matching);

/// 휴대폰 크기(390×844)로 앱을 띄운다. 네트워크는 고정 응답만 돌려준다([offline]이면 연결 실패).
Future<void> pumpApp(
  WidgetTester tester,
  AppDatabase db, {
  List<Uri>? requests,
  List<Override> overrides = const [],
  bool offline = false,
}) async {
  tester.view.physicalSize = const Size(1170, 2532);
  tester.view.devicePixelRatio = 3.0;
  addTearDown(tester.view.reset);
  // 웹판과 같은 글꼴 설정으로 띄워, 화면을 옮길 때마다 글꼴이 빠진 글자가 없는지 본다.
  debugForceWebFonts = true;
  addTearDown(() => debugForceWebFonts = false);
  await tester.pumpWidget(
    ProviderScope(
      retry: (_, _) => null,
      overrides: [
        databaseProvider.overrideWithValue(db),
        clockProvider.overrideWithValue(FixedClock.tokyoNoon(today)),
        httpClientProvider.overrideWithValue(
          MockClient((req) async {
            requests?.add(req.url);
            if (offline) throw http.ClientException('오프라인', req.url);
            return http.Response(fxFixtureFor(req.url), 200);
          }),
        ),
        ...overrides,
      ],
      child: const YenMateApp(),
    ),
  );
  await tester.pumpAndSettle();
  expectAppFont(tester);
  expectScreenReaderUsable(tester);
}

/// 화면 읽기로 쓸 수 없는 곳을 찾는다.
/// - 버튼인데 누르기 동작이 없는 칸: 바깥 Semantics가 안쪽 InkWell을 가리고 onTap을 받지 않은 경우.
///   TalkBack에서 두 번 눌러도 아무 일이 없다.
/// - 입력칸이 버튼·글과 한 칸으로 합쳐진 경우: 따로 골라 입력할 수 없다.
/// - 제목·진행 막대가 둘레 글과 한 칸으로 합쳐진 경우: 제목 탐색이나 값 읽기가 엉뚱한 덩어리를 읽는다.
void expectScreenReaderUsable(WidgetTester tester) {
  final root = tester.binding.renderViews.first.owner?.semanticsOwner?.rootSemanticsNode;
  if (root == null) return;
  final problems = <String>[];
  // 입력칸 예시(hintText)는 입력칸에 딸린 글이라 이름 뒤에 붙어 읽혀도 된다("이름 / 예) …").
  final hints = {for (final f in tester.widgetList<TextField>(find.byType(TextField))) ?f.decoration?.hintText};
  String fieldName(String label) {
    for (final h in hints) {
      if (label.endsWith('\n$h')) return label.substring(0, label.length - h.length - 1);
    }
    return label;
  }

  bool visit(SemanticsNode node) {
    final data = node.getSemanticsData();
    final flags = data.flagsCollection;
    final label = data.label.replaceAll('\n', ' / ');
    final disabled = flags.isEnabled == Tristate.isFalse;
    if (flags.isButton && !data.hasAction(SemanticsAction.tap) && !disabled) {
      problems.add('누를 수 없는 버튼: "$label"');
    }
    if (flags.isTextField && flags.isButton) {
      problems.add('입력칸과 버튼이 한 칸으로 합쳐짐: "$label"');
    }
    if (flags.isTextField && fieldName(data.label).contains('\n')) {
      problems.add('입력칸 이름에 둘레 글이 섞임: "$label"');
    }
    // 제목으로 건너뛰기(TalkBack 제목 탐색)를 하면 제목만 읽혀야 한다.
    if (flags.isHeader && data.label.contains('\n')) {
      problems.add('제목에 둘레 글이 섞임: "$label"');
    }
    // 값이 있는 칸(진행 막대 등)이 둘레 글을 끌어안으면 카드 여러 장이 "진행 막대 3%" 하나로 읽힌다.
    if (data.value.isNotEmpty && !flags.isTextField && data.label.contains('\n')) {
      problems.add('값(${data.value})이 있는 칸에 둘레 글이 섞임: "$label"');
    }
    node.visitChildren(visit);
    return true;
  }

  visit(root);
  expect(problems, isEmpty, reason: '화면 읽기로 쓸 수 없는 곳');
}

/// 보이는 글자가 모두 앱 글꼴(웹판의 Noto Sans KR·JP)을 쓰는지 확인한다.
/// 글꼴이 빠진 글자는 웹에서 □로 깨진다(버튼·앱바 제목처럼 바탕 스타일을 물려받지 않는 곳).
void expectAppFont(WidgetTester tester) {
  if (!debugForceWebFonts) return;
  const appFonts = {webKoreanFont, webJapaneseFont};
  final missing = <String>[];
  for (final paragraph in tester.renderObjectList<RenderParagraph>(find.byType(RichText))) {
    final family = paragraph.text.style?.fontFamily;
    if (family != null && family.contains('Icons')) continue; // 아이콘 글꼴
    if (!appFonts.contains(family)) missing.add('"${paragraph.text.toPlainText()}" ($family)');
  }
  for (final state in tester.stateList<EditableTextState>(find.byType(EditableText))) {
    final family = state.renderEditable.text?.style?.fontFamily;
    if (!appFonts.contains(family)) missing.add('입력칸 "${state.textEditingValue.text}" ($family)');
  }
  expect(missing, isEmpty, reason: '앱 글꼴이 빠진 글자');
}

/// 같은 DB를 쓰는 저장소 묶음(화면 밖에서 데이터 확인·준비용).
/// 지금 화면에서 스크롤해 [target]을 보이게 한다(아직 안 그려졌으면 아래로 내려 찾는다).
Future<void> scrollTo(WidgetTester tester, Finder target) async {
  if (target.evaluate().isEmpty) {
    await tester.scrollUntilVisible(target, 300, scrollable: find.byType(Scrollable).hitTestable().first);
  }
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
}

Finder keyStartsWith(String prefix) =>
    find.byWidgetPredicate((w) => w.key is ValueKey<String> && (w.key! as ValueKey<String>).value.startsWith(prefix));

Harness repos(AppDatabase db) => Harness(db, FixedClock.tokyoNoon(today));

/// 유학 모드에서 세금·보험 화면을 연다(더보기 탭 안에 있다).
Future<void> openTax(WidgetTester tester) async {
  await tapAndSettle(tester, byKey('tab-더보기'));
  await scrollTo(tester, byKey('more-tax'));
  await tapAndSettle(tester, byKey('more-tax'));
}

/// 위로 연 화면(세금·보험, 설정 등)을 화면 위 뒤로 가기 버튼으로 닫는다.
Future<void> closePage(WidgetTester tester) => tapAndSettle(tester, find.byType(BackButton));

Future<void> tapAndSettle(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
  expectAppFont(tester);
  expectScreenReaderUsable(tester);
}

/// 드롭다운을 열고 [itemText] 항목을 고른다.
Future<void> choose(WidgetTester tester, String label, String itemText) async {
  await tapAndSettle(tester, find.widgetWithText(InputDecorator, label));
  await tester.tap(find.text(itemText).last);
  await tester.pumpAndSettle();
}

/// 내보낸 파일을 모아 두고, 고를 파일을 미리 정해 두는 가짜 파일 창구.
class FakeFileGateway implements FileGateway {
  final exported = <({String fileName, Uint8List bytes, String mimeType, Rect? origin})>[];
  PickedFile? next;

  /// 정해 두면 저장 창이 떠 있는 것처럼 이것이 끝날 때까지 export가 돌아오지 않는다.
  Completer<void>? holdExport;

  @override
  Future<bool> export({
    required String fileName,
    required Uint8List bytes,
    required String mimeType,
    Rect? origin,
  }) async {
    exported.add((fileName: fileName, bytes: bytes, mimeType: mimeType, origin: origin));
    await holdExport?.future;
    return true;
  }

  @override
  Future<PickedFile?> pick({required int maxBytes}) async => next;
}
