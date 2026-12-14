import 'dart:io';

import 'package:drift/drift.dart' show DatabaseConnection, driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:yenmate/data/database.dart';
import 'package:yenmate/data/frankfurter_client.dart';
import 'package:yenmate/data/fx_repository.dart';
import 'package:yenmate/data/ledger_repository.dart';
import 'package:yenmate/data/plan_repository.dart';
import 'package:yenmate/data/scenario_repository.dart';
import 'package:yenmate/data/settings_repository.dart';
import 'package:yenmate/data/trip_repository.dart';
import 'package:yenmate/data/work_repository.dart';
import 'package:yenmate/domain/clock.dart';
import 'package:yenmate/domain/ledger.dart';
import 'package:yenmate/domain/local_date.dart';
import 'package:yenmate/domain/money.dart';

/// 실제 SQLite(메모리 또는 파일) 위에서 저장소를 묶는 테스트 하네스.
class Harness {
  Harness(this.db, this.clock, {http.Client? httpClient})
    : ledger = LedgerRepository(db, clock: clock),
      work = WorkRepository(db, clock: clock),
      fxClient = FrankfurterClient(
        httpClient ?? MockClient((_) async => http.Response('[]', 200)),
        sleep: (_) async {},
      ) {
    plans = PlanRepository(db, ledger, clock: clock);
    fx = FxRepository(db, fxClient, clock: clock);
    trips = TripRepository(db, ledger, clock: clock);
    settings = SettingsRepository(db, clock: clock);
    scenarios = ScenarioRepository(db, plans: plans, work: work, fx: fx, settings: settings, clock: clock);
  }

  factory Harness.memory({LocalDate? today, http.Client? httpClient}) =>
      Harness(openMemoryDb(), FixedClock.tokyoNoon(today ?? LocalDate(2027, 4, 19)), httpClient: httpClient);

  final AppDatabase db;
  final FixedClock clock;
  final LedgerRepository ledger;
  final WorkRepository work;
  final FrankfurterClient fxClient;
  late final PlanRepository plans;
  late final FxRepository fx;
  late final TripRepository trips;
  late final SettingsRepository settings;
  late final ScenarioRepository scenarios;

  LocalDate get today => clock.todayTokyo();

  int _seq = 0;
  String key([String prefix = 'k']) => '$prefix-${_seq++}';

  Future<String> wallet(
    String name,
    AccountType type, {
    int opening = 0,
    Currency currency = Currency.jpy,
    int? cardPayDay,
  }) async {
    final r = await ledger.createWallet(
      name: name,
      type: type,
      currency: currency,
      openingMinor: opening,
      cardPayDay: cardPayDay,
      key: key('wallet'),
    );
    if (r is! Posted) throw StateError('지갑 생성 실패: $r');
    return r.entryId;
  }

  Future<int> balanceOf(String accountId) async {
    final all = await ledger.walletBalances();
    return all.firstWhere((b) => b.id == accountId).balance;
  }

  Future<void> close() => db.close();
}

// 테스트는 서로 다른 실행기(메모리·임시 파일)로 DB를 여러 개 동시에 연다. 같은 파일을
// 동시에 여는 일은 없으므로 drift의 중복 생성 경고를 끈다.
void _quiet() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

AppDatabase openMemoryDb() {
  _quiet();
  return AppDatabase(DatabaseConnection(NativeDatabase.memory(), closeStreamsSynchronously: true));
}

AppDatabase openFileDb(File file) {
  _quiet();
  return AppDatabase(DatabaseConnection(NativeDatabase(file), closeStreamsSynchronously: true));
}
