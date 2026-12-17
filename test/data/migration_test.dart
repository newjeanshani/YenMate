// 실제 SQLite 파일로 스키마 업그레이드(v1·v2·v4·v5 → v6)를 확인한다(명세 릴리스 CI: 실제 파일 migration).
import 'dart:io';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yenmate/data/database.dart';
import 'package:yenmate/domain/available.dart';
import 'package:yenmate/domain/clock.dart';
import 'package:yenmate/domain/ledger.dart';
import 'package:yenmate/domain/local_date.dart';
import 'package:yenmate/domain/rational.dart';
import 'package:yenmate/domain/scenario.dart';

import '../support/harness.dart';

/// 예전 앱(v1~v5)과 같은 스키마로 파일을 만든다.
class _V1Database extends GeneratedDatabase {
  _V1Database(super.executor, {this.version = 1});

  final int version;

  @override
  int get schemaVersion => version;

  @override
  Iterable<TableInfo<Table, dynamic>> get allTables => const [];

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (m) async {
      for (final s in [
        ...schemaV1,
        if (version >= 2) ...schemaV2,
        if (version >= 3) ...schemaV3,
        if (version >= 4) ...schemaV4,
        if (version >= 5) ...schemaV5,
      ]) {
        await customStatement(s);
      }
    },
  );
}

Future<void> _writeV1(File file, {bool corrupt = false}) async {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  final db = _V1Database(NativeDatabase(file));
  await db.customStatement(
    "INSERT INTO account (id, name, kind, type, currency, created_at) VALUES ('w', '엔화 지갑', 'asset', 'bank', 'JPY', 0)",
  );
  await db.customStatement(
    "INSERT INTO account (id, name, kind, type, currency, system_key, created_at) VALUES ('eq', '기초자본(JPY)', 'equity', 'openingEquity', 'JPY', 'opening:JPY', 0)",
  );
  await db.customStatement(
    "INSERT INTO entry (id, event_date, kind, idempotency_key, payload_hash, created_at) VALUES ('e1', '2026-12-01', 'opening', 'k1', 'h', 0)",
  );
  await db.customStatement(
    "INSERT INTO posting (id, entry_id, account_id, currency, signed_minor) VALUES ('p1', 'e1', 'w', 'JPY', 320000)",
  );
  await db.customStatement(
    "INSERT INTO posting (id, entry_id, account_id, currency, signed_minor) VALUES ('p2', 'e1', 'eq', 'JPY', ${corrupt ? -319999 : -320000})",
  );
  await db.customStatement("INSERT INTO job (id, name, hourly_wage_minor, created_at) VALUES ('j', '카페', 1300, 0)");
  await db.customStatement(
    "INSERT INTO shift (id, job_id, status, work_date, start_utc, end_utc, created_at) VALUES ('s', 'j', 'actual', '2026-12-01', 0, 3600000, 0)",
  );
  await db.customStatement("INSERT INTO profile (id, onboarded_at) VALUES (1, 5)");
  await db.close();
}

/// SQLite 파일 헤더 60~63바이트(빅엔디언)의 user_version. DB를 열지 않고 읽는다.
Future<int> _userVersion(File file) async {
  final bytes = await file.openRead(60, 64).expand((b) => b).toList();
  return (bytes[0] << 24) | (bytes[1] << 16) | (bytes[2] << 8) | bytes[3];
}

void main() {
  late Directory dir;

  setUp(() => dir = Directory.systemTemp.createTempSync('yenmate_migration_'));
  tearDown(() => dir.deleteSync(recursive: true));

  test('v1 파일을 v6으로 올려도 잔액·근무·온보딩이 그대로이고, 새 표가 생기며 백업 파일이 남는다', () async {
    final file = File('${dir.path}/yenmate.sqlite');
    await _writeV1(file);

    final db = openFileDb(file);
    final h = Harness(db, FixedClock.tokyoNoon(LocalDate(2026, 12, 6)));
    final wallets = await h.ledger.walletBalances();
    expect(wallets.single.balance, 320000);
    expect(wallets.single.balanceUnset, isFalse, reason: 'v6: 예전 지갑은 잔액을 넣은 것으로 둔다');
    expect(await h.ledger.isOnboarded(), isTrue);
    final jobs = await h.work.jobs();
    expect(jobs.single.hourlyWage, 1300);
    expect(jobs.single.prefecture, isNull);
    final shifts = await h.work.shiftsBetween(LocalDate(2026, 11, 1), LocalDate(2026, 12, 31));
    expect(shifts.single.jobId, 'j', reason: '근무일 2026-12-01로 찾는다');
    expect(shifts.single.legalHoliday, isFalse);
    final legal = await db.queryOne('SELECT legal_holiday FROM shift WHERE id = ?', ['s']);
    expect(legal!.read<int>('legal_holiday'), 0);
    final plan = await db.query("SELECT name FROM pragma_table_info('plan') WHERE name = 'repeat_rule'");
    expect(plan, hasLength(1));
    final occ = await db.query("SELECT name FROM pragma_table_info('occurrence') WHERE name = 'cancelled_at'");
    expect(occ, hasLength(1), reason: 'v4: 반복 예정 회차 취소');
    for (final table in ['setting', 'payslip', 'trip', 'budget', 'vacation', 'tax_free_purchase', 'scenario']) {
      final t = await db.query("SELECT name FROM sqlite_master WHERE type = 'table' AND name = ?", [table]);
      expect(t, hasLength(1), reason: table);
    }
    expect(db.lastMigrationBackup, endsWith('/yenmate.sqlite.v1.bak'));
    expect(
      File(db.lastMigrationBackup!).resolveSymbolicLinksSync(),
      File('${file.path}.v1.bak').resolveSymbolicLinksSync(),
    );
    expect(File('${file.path}.v1.bak').existsSync(), isTrue);
    await db.close();

    expect(await _userVersion(file), 6);
    expect(await _userVersion(File('${file.path}.v1.bak')), 1, reason: '백업은 바꾸기 전 그대로');

    // 다시 열어도 업그레이드를 반복하지 않는다.
    final again = openFileDb(file);
    expect(
      (await Harness(again, FixedClock.tokyoNoon(LocalDate(2026, 12, 6))).ledger.walletBalances()).single.balance,
      320000,
    );
    expect(again.lastMigrationBackup, isNull);
    await again.close();
  });

  test('v2 파일은 면세 표·회차 취소 칸·상황 표만 더하고, 여행·설정은 그대로 둔다', () async {
    final file = File('${dir.path}/v2.sqlite');
    final old = _V1Database(NativeDatabase(file), version: 2);
    await old.customStatement(
      "INSERT INTO trip (id, title, start_date, end_date, budget_jpy, created_at) VALUES ('t', '도쿄', '2026-12-04', '2026-12-08', 100000, 0)",
    );
    await old.customStatement("INSERT INTO setting (key, value, updated_at) VALUES ('mode', 'traveler', 0)");
    await old.close();
    expect(await _userVersion(file), 2);

    final db = openFileDb(file);
    final h = Harness(db, FixedClock.tokyoNoon(LocalDate(2026, 12, 6)));
    final trip = await h.trips.trip('t');
    expect(trip!.budgetJpy, 100000);
    expect(await h.trips.taxFreePurchases('t'), isEmpty);
    final mode = await db.queryOne("SELECT value FROM setting WHERE key = 'mode'");
    expect(mode!.read<String>('value'), 'traveler');
    expect(db.lastMigrationBackup, endsWith('/v2.sqlite.v2.bak'));
    await db.close();
    expect(await _userVersion(file), 6);
    expect(await _userVersion(File('${file.path}.v2.bak')), 2);
  });

  test('v4 파일은 상황 표만 더하고, 예전 가정 이름은 같은 계산이 되는 조건으로 읽는다', () async {
    final file = File('${dir.path}/v4.sqlite');
    final old = _V1Database(NativeDatabase(file), version: 4);
    await old.customStatement("INSERT INTO setting (key, value, updated_at) VALUES ('plan.scenario', 'rentUp', 0)");
    await old.close();
    expect(await _userVersion(file), 4);

    final db = openFileDb(file);
    final h = Harness(db, FixedClock.tokyoNoon(LocalDate(2027, 4, 19)));
    final t = await db.query("SELECT name FROM sqlite_master WHERE type = 'table' AND name = 'scenario'");
    expect(t, hasLength(1));
    expect(await h.scenarios.saved(), isEmpty);
    final stored = await db.queryOne("SELECT value FROM setting WHERE key = 'plan.scenario'");
    expect(stored!.read<String>('value'), 'rentUp', reason: '설정 값은 바꾸지 않고 읽을 때만 옮긴다');
    final draft = await h.scenarios.draft();
    expect(draft.single, isA<CostCondition>());
    final rent = draft.single as CostCondition;
    expect(
      (rent.category, rent.percent, rent.month, rent.monthly),
      (Category.housing, Rational.of(10), LocalDate(2027, 4, 1), true),
    );
    expect(db.lastMigrationBackup, endsWith('/v4.sqlite.v4.bak'));
    await db.close();
    expect(await _userVersion(file), 6);
    expect(await _userVersion(File('${file.path}.v4.bak')), 4);
  });

  test('v5 파일은 지갑에 잔액 미입력 칸만 더하고, 예전 지갑은 짐작하지 않고 모두 잔액을 넣은 것으로 둔다', () async {
    final file = File('${dir.path}/v5.sqlite');
    final old = _V1Database(NativeDatabase(file), version: 5);
    // 1.2.0에서 잔액 칸을 비워 만든 지갑: 기초잔액 분개 없이 지갑만 있어 0엔과 구분할 수 없다.
    await old.customStatement(
      "INSERT INTO account (id, name, kind, type, currency, created_at) VALUES ('w', '엔화 지갑', 'asset', 'bank', 'JPY', 0)",
    );
    await old.close();
    expect(await _userVersion(file), 5);

    final db = openFileDb(file);
    final h = Harness(db, FixedClock.tokyoNoon(LocalDate(2026, 12, 17)));
    final wallet = (await h.ledger.walletBalances()).single;
    expect((wallet.balance, wallet.balanceUnset), (0, false));
    final status = AvailableStatus.of([wallet]);
    expect((status.kind, status.jpy), (AvailableKind.ready, 0), reason: '예전처럼 0엔과 잔액 확인을 보여 준다');
    final col = await db.query("SELECT name FROM pragma_table_info('account') WHERE name = 'balance_unset'");
    expect(col, hasLength(1));
    expect(db.lastMigrationBackup, endsWith('/v5.sqlite.v5.bak'));
    await db.close();
    expect(await _userVersion(file), 6);
    expect(await _userVersion(File('${file.path}.v5.bak')), 5);
  });

  test('대차가 맞지 않는 v1 파일은 올리지 않고 그대로 둔다(트랜잭션 되돌림)', () async {
    final file = File('${dir.path}/bad.sqlite');
    await _writeV1(file, corrupt: true);
    final db = openFileDb(file);
    await expectLater(db.query('SELECT 1'), throwsA(anything));
    await db.close();
    expect(await _userVersion(file), 1);
    final check = _V1Database(NativeDatabase(file));
    final tables = await check
        .customSelect("SELECT name FROM sqlite_master WHERE type = 'table' AND name = 'setting'")
        .get();
    expect(tables, isEmpty, reason: '새 표가 생기지 않았다');
    final cols = await check.customSelect("SELECT name FROM pragma_table_info('job') WHERE name = 'prefecture'").get();
    expect(cols, isEmpty);
    await check.close();
  });
}
