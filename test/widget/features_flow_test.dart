// 7단계 화면 흐름: 반복 예정·시나리오, 예산·보고서·CSV, 암호 백업·복원, 환율 기간 그래프, 웹 저장소 안내.
import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yenmate/data/backup.dart';
import 'package:yenmate/data/budget_repository.dart';
import 'package:yenmate/data/file_gateway.dart';
import 'package:yenmate/data/plan_repository.dart';
import 'package:yenmate/data/settings_repository.dart';
import 'package:yenmate/data/storage_mode.dart';
import 'package:yenmate/domain/clock.dart';
import 'package:yenmate/domain/ledger.dart';
import 'package:yenmate/domain/local_date.dart';
import 'package:yenmate/domain/rational.dart';
import 'package:yenmate/state/providers.dart';

import '../support/app_driver.dart';
import '../support/harness.dart';

void main() {
  testWidgets('재무계획: 월세를 매월 3번 넣고 한 회차를 빼면 예측에서 빠지고, 장학금이 줄면 원래 계획과 비교가 나오되 가계부는 그대로다', (tester) async {
    final db = openMemoryDb();
    addTearDown(db.close);
    final h = repos(db);
    await h.wallet('은행', AccountType.bank, opening: 300000);
    await h.plans.addPlan(
      kind: PlanKind.income,
      title: '장학금',
      amount: 50000,
      dueDate: LocalDate(2027, 4, 25),
      category: Category.scholarship,
      key: 'sch',
    );
    await h.ledger.markOnboarded();
    await pumpApp(tester, db);

    await tapAndSettle(tester, byKey('tab-재무계획'));
    await tapAndSettle(tester, find.text('예정 추가').first);
    await tapAndSettle(tester, find.descendant(of: find.byType(SegmentedButton<PlanKind>), matching: find.text('지출')));
    await tester.enterText(byKey('plan-title'), '월세');
    await tester.enterText(byKey('plan-amount'), '70000');
    await choose(tester, '분류', '주거비');
    await tapAndSettle(tester, byKey('plan-repeat'));
    expect(tester.widget<Text>(byKey('plan-repeat-count')).data, '12회', reason: '처음에는 1년(12회)');
    for (var i = 0; i < 9; i++) {
      await tapAndSettle(tester, byKey('plan-repeat-minus'));
    }
    expect(tester.widget<Text>(byKey('plan-repeat-count')).data, '3회');
    expect(inside('plan-repeat-preview', find.text('4월 20일부터 6월 20일까지 3번 들어가요.')), findsOneWidget);
    await tapAndSettle(tester, find.text('예정 저장'));
    expect(find.text('월세 3번을 예정에 넣었어요'), findsOneWidget);

    final rent = [
      for (final i in await h.plans.items())
        if (i.title == '월세') i,
    ];
    expect(rent.map((i) => (i.dueDate, i.ordinal, i.category)), [
      (LocalDate(2027, 4, 20), 1, Category.housing),
      (LocalDate(2027, 5, 20), 2, Category.housing),
      (LocalDate(2027, 6, 20), 3, Category.housing),
    ]);
    expect(byKey('plan-balance-chart'), findsOneWidget);

    // 첫 회차(4/20)만 뺀다.
    final first = byKey('plan-item-${rent.first.occurrenceId}');
    await scrollTo(tester, first);
    expect(find.descendant(of: first, matching: find.textContaining('1/3회')), findsOneWidget);
    await tapAndSettle(tester, first);
    await tapAndSettle(tester, byKey('plan-skip-one'));
    expect(find.text('이번 회차를 뺄까요?'), findsOneWidget);
    await tapAndSettle(tester, find.text('빼기'));
    final left = [
      for (final i in (await h.plans.overview()).openItems)
        if (i.title == '월세') i.ordinal,
    ];
    expect(left, [2, 3]);
    expect(first, findsNothing);

    // 시작 300,000 → 4/25 +50,000 → 5/20 −70,000 → 6/20 −70,000.
    // 장학금이 5만 엔 줄면(0엔): 5/20 월세 낸 뒤 280,000 → 230,000, 가장 적을 때 160,000.
    final hashBefore = await h.ledger.ledgerHash();
    final preset = byKey('scenario-preset-income');
    await scrollTo(tester, preset);
    await tapAndSettle(tester, preset);
    expect(find.text('장학금·지원금이 바뀌면'), findsWidgets);
    await tester.enterText(byKey('scenario-income-amount'), '50000');
    await tapAndSettle(tester, byKey('scenario-apply'));

    final headline = byKey('scenario-headline');
    await scrollTo(tester, headline);
    expect(tester.widget<Text>(headline).data, '5월 20일 월세 내고 나면 5만 엔 덜 남아요.');
    expect(inside('scenario-compare', find.text('280,000엔')), findsOneWidget);
    expect(inside('scenario-compare', find.text('230,000엔')), findsOneWidget);
    expect(inside('scenario-compare', find.text('월세 낸 뒤 잔액 · 5월 20일')), findsOneWidget);
    expect(inside('scenario-compare', find.text('필요 없어요')), findsNWidgets(2), reason: '두 계획 모두 부족한 날이 없으면 원화도 필요 없다');
    final id = (tester.widget(keyStartsWith('scenario-toggle-')).key! as ValueKey<String>).value.substring(
      'scenario-toggle-'.length,
    );
    expect(tester.widget<Text>(byKey('scenario-effect-$id')).data, '5만 엔 → 0엔');
    expect(inside('plan-balance-chart', find.text('바꾼 계획')), findsOneWidget, reason: '두 줄이면 범례');
    expect(inside('plan-balance-chart', find.text('원래 계획')), findsOneWidget);

    final semantics = tester.ensureSemantics();
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel(RegExp('바꾼 계획에서 가장 적을 때 160,000엔')), findsOneWidget);
    semantics.dispose();

    expect(await h.ledger.ledgerHash(), hashBefore, reason: '조건은 가계부에 쓰지 않는다');
    final settings = await SettingsRepository(db, clock: FixedClock.tokyoNoon(today)).load();
    expect(jsonDecode(settings[SettingKey.scenario]!)['conditions'][0]['type'], 'income');

    // 끄면 원래 계획만 남고, 지우면 처음 고르던 목록으로 돌아간다(되돌리기 가능).
    await tapAndSettle(tester, byKey('scenario-toggle-$id'));
    // 비교표가 빠지면 결과 문장이 화면 위로 밀려날 수 있다(이 구역은 이제 날짜별 잔액 아래에 있다). 위로 올려 본다.
    if (headline.evaluate().isEmpty) {
      await tester.scrollUntilVisible(headline, -300, scrollable: find.byType(Scrollable).hitTestable().first);
      await tester.pumpAndSettle();
    }
    expect(tester.widget<Text>(headline).data, '켠 조건이 없어요. 원래 계획 그대로예요.');
    expect(inside('plan-balance-chart', find.text('바꾼 계획')), findsNothing);
    await tapAndSettle(tester, byKey('scenario-remove-$id'));
    expect(find.text('조건을 지웠어요'), findsOneWidget);
    expect(preset, findsOneWidget);
    await tapAndSettle(tester, find.text('되돌리기'));
    expect(byKey('scenario-toggle-$id'), findsOneWidget);
    expect(await h.ledger.ledgerHash(), hashBefore);
  });

  testWidgets('가계부 예산·보고서: 식비 예산 10,000엔에 12,000엔을 쓰면 넘은 금액을 아이콘과 글자로 알리고, CSV는 안내 뒤 내보낸다', (tester) async {
    final db = openMemoryDb();
    addTearDown(db.close);
    final h = repos(db);
    final cash = await h.wallet('현금', AccountType.cash, opening: 50000);
    await h.ledger.recordExpense(category: Category.food, payFromId: cash, amount: 12000, date: today, key: 'f');
    await h.ledger.markOnboarded();
    final files = FakeFileGateway();
    await pumpApp(tester, db, overrides: [fileGatewayProvider.overrideWithValue(files)]);

    await tapAndSettle(tester, byKey('tab-가계부'));
    await tapAndSettle(tester, byKey('open-budget'));
    await tapAndSettle(tester, byKey('budget-food'));
    await tester.enterText(byKey('budget-amount'), '10000');
    await tapAndSettle(tester, byKey('budget-save'));
    expect(find.text('식비 예산을 10,000엔으로 정했어요'), findsOneWidget);
    expect(await BudgetRepository(db, clock: FixedClock.tokyoNoon(today)).budgets(), {Category.food: 10000});
    await tapAndSettle(tester, find.byTooltip('뒤로'));

    final budget = byKey('ledger-budget');
    await scrollTo(tester, budget);
    expect(inside('ledger-budget', find.text('예산을 넘은 분류가 1개 있어요')), findsOneWidget);
    expect(inside('ledger-budget', find.text('2,000엔 넘었어요')), findsOneWidget);
    expect(inside('ledger-budget', find.byIcon(Icons.warning_amber_rounded)), findsNWidgets(2));

    await scrollTo(tester, byKey('open-report'));
    await tapAndSettle(tester, byKey('open-report'));
    expect(inside('report-rate', find.text('알 수 없어요')), findsOneWidget, reason: '수입이 0이면 저축률을 만들지 않는다');
    expect(inside('report-savings', find.text('−12,000엔')), findsOneWidget);

    await scrollTo(tester, byKey('report-cat-food'));
    await tapAndSettle(tester, byKey('report-cat-food'));
    expect(keyStartsWith('cat-entry-'), findsOneWidget);
    await tapAndSettle(tester, find.byTooltip('뒤로'));

    await tapAndSettle(tester, byKey('report-export'));
    expect(find.text('CSV 파일로 내보낼까요?'), findsOneWidget);
    expect(files.exported, isEmpty, reason: '안내를 보기 전에는 내보내지 않는다');
    await tapAndSettle(tester, byKey('csv-confirm'));
    final csv = files.exported.single;
    expect(csv.origin, isNotNull, reason: 'iPad 공유 창을 누른 버튼에 붙여 띄운다');
    expect((csv.fileName, csv.mimeType), ('yenmate-2027-04-01_2027-04-30.csv', 'text/csv'));
    expect(csv.bytes.sublist(0, 3), [0xEF, 0xBB, 0xBF]);
    expect(utf8.decode(csv.bytes.sublist(3)), contains('2027-04-19,지출,식비,현금,JPY,12000,,'));
    expect(find.text('거래 2건을 CSV로 내보냈어요'), findsOneWidget);
  });

  testWidgets('백업: 설정에서 비밀번호로 잠근 파일을 만들고, 기록이 바뀐 뒤 틀린 비밀번호는 거절, 맞는 비밀번호로 원래대로 복원', (tester) async {
    final db = openMemoryDb();
    addTearDown(db.close);
    final h = repos(db);
    final bank = await h.wallet('은행', AccountType.bank, opening: 100000);
    await h.ledger.markOnboarded();
    final hashAtBackup = await h.ledger.ledgerHash();
    final files = FakeFileGateway();
    await pumpApp(
      tester,
      db,
      overrides: [
        fileGatewayProvider.overrideWithValue(files),
        backupServiceProvider.overrideWith(
          (ref) => BackupService(
            ref.watch(databaseProvider),
            clock: ref.watch(clockProvider),
            ledgerHash: ref.watch(ledgerRepoProvider).ledgerHash,
            params: const KdfParams(memoryKiB: 64, iterations: 1, parallelism: 1),
          ),
        ),
      ],
    );

    await tapAndSettle(tester, byKey('open-settings'));
    await scrollTo(tester, byKey('settings-backup'));
    await tapAndSettle(tester, byKey('settings-backup'));
    expect(find.text('비밀번호를 잊으면 아무도 열 수 없어요'), findsOneWidget);

    await tapAndSettle(tester, byKey('backup-create'));
    await tester.enterText(byKey('backup-password'), '1234');
    await tester.enterText(byKey('backup-password-again'), '1234');
    await tapAndSettle(tester, byKey('backup-password-ok'));
    expect(find.text('비밀번호는 8자 이상으로 정해 주세요'), findsOneWidget);
    await tester.enterText(byKey('backup-password'), 'correct horse');
    await tester.enterText(byKey('backup-password-again'), 'correct horse');
    // 저장이 끝나기 전까지는 무엇을 하는 중인지, 몇 초 걸릴 수 있다는 것을 보여 준다.
    final saving = files.holdExport = Completer<void>();
    await tester.tap(byKey('backup-password-ok'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('백업 파일을 만드는 중이에요'), findsOneWidget);
    expect(find.text('비밀번호로 잠그는 데 몇 초 걸릴 수 있어요'), findsOneWidget);
    expect(tester.widget<FilledButton>(byKey('backup-create')).onPressed, isNull, reason: '진행 중에는 다시 누를 수 없다');
    saving.complete();
    files.holdExport = null;
    await tester.pumpAndSettle();
    expect(byKey('backup-busy'), findsNothing);
    final backup = files.exported.single;
    expect(backup.origin, tester.getRect(byKey('backup-create')), reason: 'iPad 공유 창을 누른 버튼에 붙여 띄운다');
    expect(backup.fileName, 'yenmate-backup-2027-04-19.yenmate');
    expect(find.text('백업 파일을 만들었어요. 비밀번호는 따로 적어 두세요.'), findsOneWidget);

    // 백업 뒤에 기록이 바뀐다.
    await h.ledger.recordExpense(category: Category.food, payFromId: bank, amount: 5000, date: today, key: 'later');
    final hashChanged = await h.ledger.ledgerHash();
    expect(hashChanged, isNot(hashAtBackup));

    // Android 파일 고르기는 모르는 확장자를 .bin으로 바꿔 넘긴다. 확장자를 빼고 보여 준다.
    files.next = PickedFile('yenmate-backup-2027-04-19.bin', backup.bytes);
    await tapAndSettle(tester, byKey('backup-restore'));
    expect(find.text('yenmate-backup-2027-04-19'), findsOneWidget);
    expect(find.textContaining('.bin'), findsNothing);
    await tester.enterText(byKey('restore-password'), 'wrong horse');
    await tapAndSettle(tester, byKey('restore-password-ok'));
    expect(find.text('비밀번호가 맞지 않거나 파일이 바뀌었어요'), findsOneWidget);
    expect(await h.ledger.ledgerHash(), hashChanged, reason: '틀린 비밀번호면 아무것도 바꾸지 않는다');

    // 틀렸을 때만 비밀번호를 다시 묻는다.
    await tester.enterText(byKey('restore-password'), 'correct horse');
    await tapAndSettle(tester, byKey('restore-password-ok'));
    expect(byKey('restore-preview'), findsOneWidget);
    expect(inside('restore-preview', find.text('1개')), findsOneWidget, reason: '지갑 1개');
    expect(inside('restore-preview', find.text('1건')), findsOneWidget, reason: '백업 때 거래는 기초잔액 1건');
    expect(await h.ledger.ledgerHash(), hashChanged, reason: '미리 보기만으로는 바꾸지 않는다');
    await tapAndSettle(tester, byKey('restore-confirm'));

    expect(find.text('복원했어요'), findsOneWidget);
    expect(byKey('tab-홈'), findsOneWidget);
    expect(await h.ledger.ledgerHash(), hashAtBackup);
    expect((await h.ledger.walletBalances()).map((w) => (w.name, w.balance)), [('은행', 100000)]);
  });

  testWidgets('환율 기간: 한 달 흐름을 그래프와 표로 보여 주고, 관측 없는 날은 점선이라고 알려 준다', (tester) async {
    final db = openMemoryDb();
    addTearDown(db.close);
    final h = repos(db);
    await h.wallet('은행', AccountType.bank, opening: 100000);
    await h.ledger.markOnboarded();
    await h.fx.saveManual(rate: Rational.parseDecimal('9.1'), date: LocalDate(2027, 4, 12));
    await h.fx.saveManual(rate: Rational.parseDecimal('9.2'), date: LocalDate(2027, 4, 14));
    final requests = <Uri>[];
    await pumpApp(tester, db, requests: requests);

    await scrollTo(tester, find.text('100엔 기준환율'));
    await tapAndSettle(tester, find.text('100엔 기준환율'));
    final range = requests.where((u) => u.queryParameters.containsKey('from')).single;
    expect((range.queryParameters['from'], range.queryParameters['to']), ('2027-03-20', '2027-04-19'));

    await scrollTo(tester, byKey('fx-history-chart'));
    expect(find.text('최저 910.00원(4.12) · 최고 926.00원(4.16)'), findsOneWidget);
    expect(find.text('환율이 없는 날은 점선으로 이었어요.'), findsOneWidget);

    await tapAndSettle(tester, byKey('fx-history-toggle'));
    final table = byKey('fx-history-table');
    expect(table, findsOneWidget);
    expect(find.descendant(of: table, matching: find.text('926.00')), findsOneWidget);
    expect(find.descendant(of: table, matching: find.text('910.00')), findsOneWidget);
    expect(find.descendant(of: table, matching: find.text('직접 입력')), findsNWidgets(2));
  });

  testWidgets('웹 저장소: 메모리에만 저장되면 첫 화면부터 맨 위에 경고가 나오고, 한 탭 모드면 안내로 바뀌며, 정상이면 사라진다', (tester) async {
    final db = openMemoryDb();
    addTearDown(db.close);
    addTearDown(() => storageMode.value = StorageMode.persistent);
    storageMode.value = StorageMode.memoryOnly;
    await pumpApp(tester, db);

    expect(byKey('storage-memory-only'), findsOneWidget);
    expect(find.text('이 브라우저에서는 기록이 저장되지 않아요'), findsOneWidget);
    // 안내 아래에서 시작 화면은 그대로 쓸 수 있다.
    expect(byKey('onboarding-restore'), findsOneWidget);
    expect(
      tester.getTopLeft(byKey('storage-memory-only')).dy,
      lessThan(tester.getTopLeft(byKey('onboarding-restore')).dy),
    );

    storageMode.value = StorageMode.singleTab;
    await tester.pumpAndSettle();
    expect(byKey('storage-memory-only'), findsNothing);
    expect(find.text('이 브라우저에서는 탭 하나로만 열어 주세요'), findsOneWidget);

    storageMode.value = StorageMode.persistent;
    await tester.pumpAndSettle();
    expect(byKey('storage-single-tab'), findsNothing);
    expect(byKey('onboarding-restore'), findsOneWidget);
  });

  testWidgets('앱 정보: 설정에서 오픈소스 라이선스 화면을 연다', (tester) async {
    final db = openMemoryDb();
    addTearDown(db.close);
    final h = repos(db);
    await h.wallet('은행', AccountType.bank, opening: 100000);
    await h.ledger.markOnboarded();
    await pumpApp(tester, db);

    await tapAndSettle(tester, byKey('open-settings'));
    await scrollTo(tester, byKey('settings-licenses'));
    expect(find.text('오픈소스 라이선스'), findsOneWidget);
    expect(find.text('앱이 쓰는 공개 소프트웨어 목록'), findsOneWidget);
    await tester.tap(byKey('settings-licenses'));
    // 라이선스 목록은 따로 읽어 오므로, 화면이 열린 것까지만 본다.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.byType(LicensePage), findsOneWidget);
  });

  testWidgets('환율 화면 맨 아래에 환율 출처(Frankfurter)를 적는다', (tester) async {
    final db = openMemoryDb();
    addTearDown(db.close);
    final h = repos(db);
    await h.wallet('은행', AccountType.bank, opening: 100000);
    await h.ledger.markOnboarded();
    await h.fx.saveManual(rate: Rational.parseDecimal('9.1'), date: LocalDate(2027, 4, 12));
    await pumpApp(tester, db);

    await scrollTo(tester, find.text('100엔 기준환율'));
    await tapAndSettle(tester, find.text('100엔 기준환율'));
    await scrollTo(tester, byKey('fx-source'));
    expect(find.text('환율: Frankfurter (frankfurter.dev)'), findsOneWidget);
  });
}
