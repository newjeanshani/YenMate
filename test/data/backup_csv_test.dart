// 암호 백업·복원(Q40)과 CSV 내보내기.
// 복원은 검사 → 한 번에 바꾸기 → 실패하면 아무것도 바뀌지 않는지, 파일 DB면 바꾸기 전 사본이 남는지 본다.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:yenmate/data/backup.dart';
import 'package:yenmate/data/budget_repository.dart';
import 'package:yenmate/data/csv_export.dart';
import 'package:yenmate/data/database.dart' show debugSkipCopiesBeside;
import 'package:yenmate/data/ledger_repository.dart';
import 'package:yenmate/data/plan_repository.dart';
import 'package:yenmate/data/settings_repository.dart';
import 'package:yenmate/data/tax_repository.dart';
import 'package:yenmate/domain/clock.dart';
import 'package:yenmate/domain/ledger.dart';
import 'package:yenmate/domain/local_date.dart';
import 'package:yenmate/domain/money.dart';
import 'package:yenmate/domain/rational.dart';
import 'package:yenmate/domain/scenario.dart';
import 'package:yenmate/domain/tax/jp_tax.dart';
import 'package:yenmate/domain/travel.dart';
import 'package:yenmate/domain/worktime.dart';

import '../support/harness.dart';

final today = LocalDate(2027, 4, 19);

/// 테스트용 가벼운 키 유도 설정(실제 앱은 19 MiB·2회).
const light = KdfParams(memoryKiB: 64, iterations: 1, parallelism: 1);

BackupService service(Harness h, {KdfParams params = light}) =>
    BackupService(h.db, clock: h.clock, ledgerHash: h.ledger.ledgerHash, params: params);

Harness newHarness({AppDatabaseFactory? open}) {
  final h = Harness(
    open?.call() ?? openMemoryDb(),
    FixedClock.tokyoNoon(today),
    httpClient: MockClient(
      (_) async => http.Response('[{"date":"2027-04-16","base":"JPY","quote":"KRW","rate":9.26}]', 200),
    ),
  );
  addTearDown(h.close);
  return h;
}

typedef AppDatabaseFactory = dynamic Function();

/// 모든 표에 한 줄 이상 들어가게 기록을 만든다.
Future<void> fillEverything(Harness h) async {
  final settings = SettingsRepository(h.db, clock: h.clock);
  await settings.setLanguage('ja');
  await settings.set(SettingKey.livingRegion, 'kanto');
  await h.ledger.markOnboarded();
  final bank = await h.wallet('ゆうちょ', AccountType.bank, opening: 320000);
  final card = await h.wallet('카드 "메인"', AccountType.card, cardPayDay: 27);
  final krw = await h.wallet('원화 통장', AccountType.bank, currency: Currency.krw, opening: 500000);
  await h.ledger.recordExpense(
    category: Category.food,
    payFromId: card,
    amount: 3000,
    date: today,
    memo: '=점심',
    key: 'e1',
  );
  final wrong = await h.ledger.recordExpense(
    category: Category.daily,
    payFromId: bank,
    amount: 800,
    date: today,
    key: 'e2',
  );
  await h.ledger.reverseEntry((wrong as Posted).entryId, key: 'r2');
  await h.ledger.recordExchange(fromId: krw, fromAmount: 100000, toId: bank, toAmount: 10800, date: today, key: 'x1');
  await h.fx.fetchHistory(7);
  final job = (await h.work.addJob(name: '카페', hourlyWage: 1200, payDay: 25, key: 'job') as Posted).entryId;
  await h.work.saveShift(
    jobId: job,
    status: ShiftStatus.actual,
    workDate: today,
    startMinute: 600,
    endMinute: 900,
    breaks: const [(720, 765)],
    key: 'shift',
  );
  await h.work.addVacation(start: LocalDate(2027, 8, 1), end: LocalDate(2027, 9, 20), label: '여름방학');
  await h.plans.addPlan(
    kind: PlanKind.tuition,
    title: '학비',
    amount: 350000,
    dueDate: LocalDate(2027, 4, 20),
    repeatCount: 2,
    key: 'tuition',
  );
  final first = (await h.plans.items()).first;
  await h.plans.settle(occurrenceId: first.occurrenceId, accountId: bank, amount: 100000, date: today, key: 'settle');
  await TaxRepository(h.db, clock: h.clock).addPayslip(
    payDate: LocalDate(2027, 4, 15),
    kind: PayKind.monthly,
    column: WithholdingColumn.kou,
    gross: 88000,
    withheld: 0,
    jobId: job,
    key: 'slip',
  );
  final (trip, _) = await h.trips.addTrip(
    title: '오사카',
    start: LocalDate(2027, 4, 17),
    end: LocalDate(2027, 4, 21),
    budgetJpy: 80000,
    key: 'trip',
  );
  final taxFree = await h.trips.addTaxFreePurchase(
    tripId: trip!.id,
    store: '드럭스토어',
    date: today,
    priceWithTax: 11000,
    rate: ConsumptionTaxRate.standard,
    payFromId: bank,
    key: 'tf',
  );
  if (taxFree is! Posted) throw StateError('면세 기록 실패: $taxFree');
  await BudgetRepository(h.db, clock: h.clock).setBudget(Category.food, 40000);
  // '이런 일이 생기면'에서 저장한 상황과, 지금 넣어 둔 조건(설정에 저장).
  final fx = FxCondition(id: 'fx', percent: Rational.of(-5), from: today);
  final saved = await h.scenarios.save(name: '엔화 5% 내림', conditions: [fx], key: 'scenario');
  if (saved is! Posted) throw StateError('상황 저장 실패: $saved');
  await h.scenarios.saveDraft([fx]);
}

Future<Map<String, List<Map<String, Object?>>>> dump(Harness h) async => {
  for (final t in backupTables)
    t: [for (final r in await h.db.query('SELECT * FROM $t ORDER BY rowid')) Map.of(r.data)],
};

Map<String, Object?> envelope(Uint8List bytes) => jsonDecode(utf8.decode(bytes)) as Map<String, Object?>;
Uint8List encode(Map<String, Object?> e) => Uint8List.fromList(utf8.encode(jsonEncode(e)));

void main() {
  group('암호 백업', () {
    test('백업 표 목록이 DB의 모든 표와 같다(새 표를 빠뜨리지 않음)', () async {
      final h = newHarness();
      final rows = await h.db.query("SELECT name FROM sqlite_master WHERE type = 'table' AND name NOT LIKE 'sqlite_%'");
      expect(rows.map((r) => r.read<String>('name')).toSet(), backupTables.toSet());
    });

    test('백업 → 다른 기기(새 DB)에 복원: 모든 표가 같고 원장 지문도 같다', () async {
      final a = newHarness();
      await fillEverything(a);
      final before = await dump(a);
      for (final t in backupTables) {
        expect(before[t], isNotEmpty, reason: '$t 표도 백업·복원을 거쳐야 한다');
      }
      final bytes = await service(a).create('correct horse');

      // 파일에는 암호문만 있다: 지갑 이름·메모가 그대로 보이지 않는다.
      final text = utf8.decode(bytes);
      expect(text.contains('ゆうちょ') || text.contains('점심') || text.contains('카페'), isFalse);
      final header = envelope(bytes)['header']! as Map<String, Object?>;
      expect((header['kdf']! as Map)['name'], 'argon2id');
      expect((header['cipher']! as Map)['name'], 'xchacha20-poly1305');

      final b = newHarness();
      await b.wallet('지울 지갑', AccountType.cash, opening: 1);
      final contents = await service(b).open(bytes, 'correct horse');
      expect(contents.wallets, 3);
      expect(contents.count('entry'), before['entry']!.length);
      await service(b).restore(contents);
      expect(await dump(b), before);
      expect(await b.ledger.ledgerHash(), await a.ledger.ledgerHash());
      expect((await b.ledger.trialBalance()).values, everyElement(0));
    });

    test('같은 기록·같은 비밀번호라도 파일은 매번 다르다(무작위 salt·nonce)', () async {
      final h = newHarness();
      await h.wallet('현금', AccountType.cash, opening: 1000);
      final s = service(h);
      final one = envelope(await s.create('password-1'));
      final two = envelope(await s.create('password-1'));
      expect(one['data'], isNot(two['data']));
      final kdf1 = (one['header']! as Map)['kdf']! as Map;
      final kdf2 = (two['header']! as Map)['kdf']! as Map;
      expect(kdf1['salt'], isNot(kdf2['salt']));
    });

    group('Q40 실패하면 지금 기록은 하나도 바뀌지 않는다', () {
      late Harness source;
      late Uint8List bytes;
      late Harness target;
      late Map<String, List<Map<String, Object?>>> targetBefore;

      setUp(() async {
        source = newHarness();
        await fillEverything(source);
        bytes = await service(source).create('correct horse');
        target = newHarness();
        final cash = await target.wallet('지금 지갑', AccountType.cash, opening: 5000);
        await target.ledger.recordExpense(category: Category.food, payFromId: cash, amount: 700, date: today, key: 't');
        targetBefore = await dump(target);
      });

      Future<void> expectUnchanged() async => expect(await dump(target), targetBefore);

      Future<void> expectProblem(Future<Object?> Function() run, BackupProblem problem) async {
        await expectLater(run(), throwsA(isA<BackupException>().having((e) => e.problem, 'problem', problem)));
        await expectUnchanged();
      }

      test(
        '비밀번호가 틀림',
        () => expectProblem(() => service(target).open(bytes, 'wrong horse'), BackupProblem.wrongPassword),
      );

      test(
        '파일 끝이 잘림',
        () => expectProblem(
          () => service(target).open(Uint8List.sublistView(bytes, 0, bytes.length - 40), 'correct horse'),
          BackupProblem.corrupt,
        ),
      );

      test(
        '백업 파일이 아님',
        () => expectProblem(
          () => service(target).open(Uint8List.fromList(utf8.encode('date,amount\n')), 'x'),
          BackupProblem.notBackup,
        ),
      );

      test('암호문 한 글자가 바뀜', () async {
        final e = envelope(bytes);
        final data = base64Decode(e['data']! as String);
        data[10] ^= 1;
        e['data'] = base64Encode(data);
        await expectProblem(() => service(target).open(encode(e), 'correct horse'), BackupProblem.wrongPassword);
      });

      test('암호화하지 않은 머리글(만든 때)을 고침 → 인증 데이터가 달라 열리지 않음', () async {
        final e = envelope(bytes);
        (e['header']! as Map<String, Object?>)['createdAt'] = '2020-01-01T00:00:00.000Z';
        await expectProblem(() => service(target).open(encode(e), 'correct horse'), BackupProblem.wrongPassword);
      });

      test('더 새 버전 앱의 백업', () async {
        final e = envelope(bytes);
        (e['header']! as Map<String, Object?>)['schemaVersion'] = 99;
        await expectProblem(() => service(target).open(encode(e), 'correct horse'), BackupProblem.tooNew);
      });

      test('기기를 멈출 만큼 큰 키 유도 설정', () async {
        final e = envelope(bytes);
        ((e['header']! as Map<String, Object?>)['kdf']! as Map<String, Object?>)['memoryKiB'] = 4 * 1024 * 1024;
        await expectProblem(() => service(target).open(encode(e), 'correct horse'), BackupProblem.corrupt);
      });

      test('열린 뒤 복원 중에 원장 지문이 맞지 않으면 전부 되돌림', () async {
        final c = await service(target).open(bytes, 'correct horse');
        final forged = BackupContents(
          createdAt: c.createdAt,
          schemaVersion: c.schemaVersion,
          ledgerHash: '0' * 64,
          tables: c.tables,
        );
        await expectProblem(() => service(target).restore(forged), BackupProblem.mismatch);
      });

      test('없는 열이 섞인 행이 있으면 전부 되돌림', () async {
        final c = await service(target).open(bytes, 'correct horse');
        final tables = {
          for (final e in c.tables.entries) e.key: [...e.value],
        };
        tables['budget'] = [
          {...tables['budget']!.first, 'evil': 1},
        ];
        final bad = BackupContents(
          createdAt: c.createdAt,
          schemaVersion: c.schemaVersion,
          ledgerHash: c.ledgerHash,
          tables: tables,
        );
        await expectProblem(() => service(target).restore(bad), BackupProblem.corrupt);
      });

      test(
        '짧은 비밀번호로는 만들지 않는다',
        () => expectProblem(() => service(target).create('1234567'), BackupProblem.weakPassword),
      );
    });

    test('파일 DB는 바꾸기 직전 상태를 옆에 한 부 남기고, 다시 열어도 복원한 기록이 그대로다', () async {
      final dir = await Directory.systemTemp.createTemp('yenmate-restore');
      addTearDown(() => dir.delete(recursive: true));
      final file = File('${dir.path}/yenmate.sqlite');

      final source = newHarness();
      await fillEverything(source);
      final bytes = await service(source).create('correct horse');

      final target = Harness(openFileDb(file), FixedClock.tokyoNoon(today));
      await target.wallet('예전 지갑', AccountType.cash, opening: 777);
      final contents = await service(target).open(bytes, 'correct horse');
      final kept = await service(target).restore(contents);
      final restoredHash = await target.ledger.ledgerHash();
      await target.close();

      expect(kept, isNotNull);
      expect(File(kept!).existsSync(), isTrue);
      final old = Harness(openFileDb(File(kept)), FixedClock.tokyoNoon(today));
      expect((await old.ledger.walletBalances()).single.name, '예전 지갑');
      await old.close();

      final reopened = Harness(openFileDb(file), FixedClock.tokyoNoon(today));
      addTearDown(reopened.close);
      expect(await reopened.ledger.ledgerHash(), restoredHash);
      expect(restoredHash, await source.ledger.ledgerHash());
    });

    test('복원을 여러 번 해도 복원 전 사본은 가장 최근 한 부만 남고, 다른 파일은 건드리지 않는다', () async {
      final dir = await Directory.systemTemp.createTemp('yenmate-restore');
      addTearDown(() => dir.delete(recursive: true));
      final file = File('${dir.path}/yenmate.sqlite');
      final migration = File('${file.path}.v1.bak')..writeAsStringSync('예전 구조 사본');
      final otherDb = File('${dir.path}/other.sqlite.before-restore-1.bak')..writeAsStringSync('다른 DB의 사본');

      final source = newHarness();
      await fillEverything(source);
      final bytes = await service(source).create('correct horse');

      final clock = FixedClock.tokyoNoon(today);
      final target = Harness(openFileDb(file), clock);
      addTearDown(target.close);
      final contents = await service(target).open(bytes, 'correct horse');
      final first = await service(target).restore(contents);
      clock.advance(const Duration(minutes: 5));
      final second = await service(target).restore(contents);

      expect(first, isNotNull);
      expect(second, isNot(first));
      expect(File(first!).existsSync(), isFalse, reason: '지난 복원 때 남긴 사본은 지운다');
      expect(File(second!).existsSync(), isTrue);
      final copies = dir
          .listSync()
          .map((e) => e.uri.pathSegments.last)
          .where((n) => n.startsWith('yenmate.sqlite.before-restore-'));
      expect(copies, [second.split('/').last]);
      expect(migration.existsSync(), isTrue, reason: '구조를 올릴 때 남긴 사본은 그대로');
      expect(otherDb.existsSync(), isTrue, reason: '이름이 다른 DB의 사본은 그대로');
    });

    test('웹(브라우저 저장소)에서는 복원 전 사본을 만들지 않는다', () async {
      // 웹의 DB는 브라우저 저장소 안의 가상 파일('/database')이다. 사본을 만들면 지울 방법 없이 쌓이고,
      // 화면은 "기기 안에 한 부 남겨 뒀어요"라고 잘못 알렸다(미리 보기는 "남기지 못해요"인데).
      debugSkipCopiesBeside = true;
      addTearDown(() => debugSkipCopiesBeside = false);
      final dir = await Directory.systemTemp.createTemp('yenmate-restore-web');
      addTearDown(() => dir.delete(recursive: true));

      final source = newHarness();
      await fillEverything(source);
      final bytes = await service(source).create('correct horse');

      final target = Harness(openFileDb(File('${dir.path}/yenmate.sqlite')), FixedClock.tokyoNoon(today));
      addTearDown(target.close);
      final contents = await service(target).open(bytes, 'correct horse');
      expect(await service(target).restore(contents), isNull, reason: '남긴 사본이 없으면 화면은 "복원했어요"만 띄운다');
      expect(dir.listSync().map((e) => e.uri.pathSegments.last).where((n) => n.endsWith('.bak')), isEmpty);
      expect(await target.ledger.ledgerHash(), await source.ledger.ledgerHash());
    });

    test('실제 앱 설정(Argon2id 19 MiB·2회)으로도 만들고 열린다', () async {
      final h = newHarness();
      await h.wallet('현금', AccountType.cash, opening: 1000);
      final s = service(h, params: const KdfParams());
      final watch = Stopwatch()..start();
      final bytes = await s.create('correct horse');
      final contents = await s.open(bytes, 'correct horse');
      watch.stop();
      expect(contents.wallets, 1);
      final kdf = (envelope(bytes)['header']! as Map)['kdf']! as Map;
      expect((kdf['memoryKiB'], kdf['iterations'], kdf['parallelism']), (19456, 2, 1));
      // ignore: avoid_print
      print('Argon2id 19 MiB·2회, 만들기+열기: ${watch.elapsedMilliseconds}ms');
    }, timeout: const Timeout(Duration(minutes: 2)));
  });

  group('CSV', () {
    test('수식으로 읽힐 수 있는 칸은 앞에 작은따옴표, 쉼표·따옴표·줄바꿈·앞뒤 공백은 따옴표로 감싼다', () {
      expect(csvField('=SUM(A1:A9)'), "'=SUM(A1:A9)");
      expect(csvField('+82 10'), "'+82 10");
      expect(csvField('-5'), "'-5");
      expect(csvField('@home'), "'@home");
      expect(csvField('\tx'), "'\tx");
      expect(csvField('a,b'), '"a,b"');
      expect(csvField('say "hi"'), '"say ""hi"""');
      expect(csvField('두 줄\n메모'), '"두 줄\n메모"');
      expect(csvField(' 앞 공백'), '" 앞 공백"');
      expect(csvField('=1,2'), '"\'=1,2"');
      expect(csvField('-1500', text: false), '-1500', reason: '숫자 칸은 그대로');
      expect(csvField('평범한 메모'), '평범한 메모');
    });

    test('최소단위 → 소수 문자열', () {
      expect(minorToDecimal(12345, Currency.jpy), '12345');
      expect(minorToDecimal(-7, Currency.krw), '-7');
      expect(minorToDecimal(5, Currency.usd), '0.05');
      expect(minorToDecimal(-123456, Currency.usd), '-1234.56');
    });

    test('UTF-8 BOM·CRLF·오래된 순, 취소한 거래는 상태 칸으로 구분', () async {
      final h = newHarness();
      final cash = await h.wallet('현금, 지갑', AccountType.cash, opening: 10000);
      await h.ledger.recordExpense(
        category: Category.food,
        payFromId: cash,
        amount: 1200,
        date: LocalDate(2027, 4, 18),
        memo: '=HYPERLINK("x")',
        key: 'a',
      );
      final b = await h.ledger.recordExpense(
        category: Category.leisure,
        payFromId: cash,
        amount: 500,
        date: today,
        memo: '영화',
        key: 'b',
      );
      await h.ledger.reverseEntry((b as Posted).entryId, key: 'rb');
      final entries = await h.ledger.entriesBetween(LocalDate(2027, 4, 1), LocalDate(2027, 5, 1));
      final bytes = entriesCsv(entries);
      expect(bytes.sublist(0, 3), [0xEF, 0xBB, 0xBF]);
      final text = utf8.decode(bytes.sublist(3));
      expect(text.endsWith('\r\n'), isTrue);
      final lines = text.split('\r\n')..removeLast();
      expect(lines.first, '날짜,종류,내용,지갑,통화,금액,메모,상태');
      // 같은 날·같은 시각(고정 시계)이면 넣은 순서대로: 기초잔액 → 여가 → 그 취소.
      expect(lines.sublist(1), [
        '2027-04-18,지출,식비,"현금, 지갑",JPY,1200,"\'=HYPERLINK(""x"")",',
        '2027-04-19,기초잔액,기초잔액,"현금, 지갑",JPY,10000,"현금, 지갑 기초잔액",',
        '2027-04-19,지출,여가,"현금, 지갑",JPY,500,영화,취소됨',
        '2027-04-19,취소,취소 기록,"현금, 지갑",JPY,500,거래 취소,취소 기록',
      ]);
    });
  });
}
