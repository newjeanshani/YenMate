import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart' show kIsWeb, visibleForTesting;
import 'package:uuid/uuid.dart';

import 'connection.dart';

/// 테스트에서 웹처럼 DB 사본([AppDatabase.copyBeside])을 만들지 않게 한다.
@visibleForTesting
bool debugSkipCopiesBeside = false;

/// 단일 프로필 SQLite DB. 스키마는 SQL로 직접 선언해 제약(CHECK·UNIQUE·FK·트리거)을
/// DB 수준에서 강제한다. 저장 유스케이스는 [transaction] 안에서 검증 후 commit한다.
class AppDatabase extends GeneratedDatabase {
  AppDatabase(super.executor);

  /// 앱 전용 디렉터리(Application Support)의 yenmate.sqlite. 웹은 브라우저 저장소.
  factory AppDatabase.openDefault() => AppDatabase(openAppConnection());

  @override
  int get schemaVersion => 6;

  @override
  Iterable<TableInfo<Table, dynamic>> get allTables => const [];

  /// 버전별로 더하는 문장. v1은 처음 만들 때만 쓴다.
  static const Map<int, List<String>> upgrades = {2: schemaV2, 3: schemaV3, 4: schemaV4, 5: schemaV5, 6: schemaV6};

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (m) async {
      for (final statement in [...schemaV1, ...schemaV2, ...schemaV3, ...schemaV4, ...schemaV5, ...schemaV6]) {
        await customStatement(statement);
      }
    },
    onUpgrade: (m, from, to) async {
      if (from < 1 || to != schemaVersion || from >= to) {
        throw StateError('지원하지 않는 스키마 변경 $from → $to');
      }
      // 1) 바꾸기 전 파일을 옆에 복사(모바일·데스크톱). 웹 저장소는 복사하지 않는다.
      lastMigrationBackup = await _backupBeforeMigration(from);
      // 2) 한 트랜잭션으로 차례대로 올리고 3) 외래키·대차 검사가 통과해야 commit.
      await transaction(() async {
        for (var v = from + 1; v <= to; v++) {
          for (final statement in upgrades[v]!) {
            await customStatement(statement);
          }
        }
        await checkIntegrity();
      });
    },
    beforeOpen: (details) async {
      await customStatement('PRAGMA foreign_keys = ON');
    },
  );

  /// 마지막 업그레이드 때 만든 백업 파일 경로(없으면 null).
  String? lastMigrationBackup;

  Future<String?> _backupBeforeMigration(int from) => copyBeside('v$from.bak');

  /// DB 파일 옆에 지금 상태를 복사한다(모바일·데스크톱). 메모리 DB·웹은 null.
  ///
  /// 웹에서는 만들지 않는다. 웹의 DB는 브라우저 저장소 안의 가상 파일('/database')이라 사본도 그 안에
  /// 쌓이는데, 지난 사본을 지울 방법이 없고(local_files_web.dart) 사용자가 꺼내 쓸 수도 없다.
  /// 복원 미리 보기도 웹에서는 "바꾸기 전 기록을 따로 남기지 못한다"고 안내한다.
  Future<String?> copyBeside(String suffix) async {
    if (kIsWeb || debugSkipCopiesBeside) return null;
    final rows = await customSelect('PRAGMA database_list').get();
    final main = rows.where((r) => r.read<String>('name') == 'main').firstOrNull;
    final file = main?.readNullable<String>('file') ?? '';
    if (file.isEmpty || !file.startsWith('/')) return null; // 메모리 DB
    final target = '$file.$suffix';
    try {
      await customStatement("VACUUM INTO '${target.replaceAll("'", "''")}'");
      return target;
    } on Object {
      return null; // 같은 이름 백업이 이미 있으면 그대로 둔다.
    }
  }

  /// 외래키 위반이 없고, 모든 분개가 통화별로 차대 합 0인지 확인한다
  /// (환전도 통화마다 환전 정산 계정이 있어 통화별로 맞는다).
  Future<void> checkIntegrity() async {
    final fk = await customSelect('PRAGMA foreign_key_check').get();
    if (fk.isNotEmpty) throw StateError('외래키 검사 실패: ${fk.length}건');
    final unbalanced = await customSelect(
      'SELECT entry_id FROM posting GROUP BY entry_id, currency HAVING SUM(signed_minor) <> 0',
    ).get();
    if (unbalanced.isNotEmpty) throw StateError('대차가 맞지 않는 분개 ${unbalanced.length}건');
  }

  /// 값 목록을 drift 변수로 바꿔 SELECT.
  Future<List<QueryRow>> query(String sql, [List<Object?> args = const []]) =>
      customSelect(sql, variables: [for (final a in args) toVariable(a)]).get();

  Future<QueryRow?> queryOne(String sql, [List<Object?> args = const []]) async {
    final rows = await query(sql, args);
    return rows.isEmpty ? null : rows.first;
  }

  /// INSERT/UPDATE/DELETE 실행.
  Future<void> exec(String sql, [List<Object?> args = const []]) => customStatement(sql, args);

  static Variable<Object> toVariable(Object? v) => switch (v) {
    null => const Variable<Object>(null),
    final int i => Variable<int>(i),
    final String s => Variable<String>(s),
    final bool b => Variable<bool>(b),
    final BigInt b => Variable<BigInt>(b),
    _ => throw ArgumentError.value(v, 'v', '지원하지 않는 SQL 값'),
  };
}

const _uuid = Uuid();

/// 모든 로컬 ID는 UUID.
String newId() => _uuid.v4();

/// 스키마 v1. 금액은 최소단위 정수, 날짜는 YYYY-MM-DD, 순간은 UTC epoch ms.
const List<String> schemaV1 = [
  '''
CREATE TABLE profile (
  id INTEGER PRIMARY KEY CHECK (id = 1),
  language TEXT NOT NULL DEFAULT 'ko',
  display_currency TEXT NOT NULL DEFAULT 'JPY',
  onboarded_at INTEGER
)''',
  '''
CREATE TABLE account (
  id TEXT PRIMARY KEY,
  name TEXT NOT NULL CHECK (length(trim(name)) > 0),
  kind TEXT NOT NULL CHECK (kind IN ('asset','liability','equity','income','expense')),
  type TEXT NOT NULL,
  currency TEXT NOT NULL CHECK (length(currency) = 3),
  active INTEGER NOT NULL DEFAULT 1 CHECK (active IN (0,1)),
  system_key TEXT UNIQUE,
  creation_key TEXT UNIQUE,
  card_pay_day INTEGER CHECK (card_pay_day IS NULL OR card_pay_day BETWEEN 1 AND 31),
  created_at INTEGER NOT NULL
)''',
  '''
CREATE TRIGGER account_no_delete BEFORE DELETE ON account
BEGIN SELECT RAISE(ABORT, 'accounts are closed, never deleted'); END''',
  '''
CREATE TABLE fx_rate (
  id TEXT PRIMARY KEY,
  provider TEXT NOT NULL,
  base TEXT NOT NULL,
  quote TEXT NOT NULL,
  rate_date TEXT NOT NULL,
  fetched_at INTEGER NOT NULL,
  num TEXT NOT NULL,
  den TEXT NOT NULL,
  rate_token TEXT NOT NULL,
  revision_hash TEXT NOT NULL,
  UNIQUE (provider, base, quote, rate_date, revision_hash)
)''',
  'CREATE INDEX fx_rate_pair_date ON fx_rate(base, quote, rate_date)',
  '''
CREATE TABLE fx_fetch_state (
  pair TEXT PRIMARY KEY,
  last_attempt_at INTEGER,
  last_success_at INTEGER,
  last_error TEXT,
  retry_after_until INTEGER
)''',
  '''
CREATE TABLE entry (
  id TEXT PRIMARY KEY,
  event_date TEXT NOT NULL CHECK (event_date GLOB '[0-9][0-9][0-9][0-9]-[0-1][0-9]-[0-3][0-9]'),
  kind TEXT NOT NULL CHECK (kind IN ('opening','expense','income','transfer','exchange','reversal')),
  memo TEXT NOT NULL DEFAULT '',
  idempotency_key TEXT NOT NULL UNIQUE,
  payload_hash TEXT NOT NULL,
  reversal_of TEXT UNIQUE REFERENCES entry(id),
  replaces TEXT REFERENCES entry(id),
  created_at INTEGER NOT NULL
)''',
  'CREATE INDEX entry_event_date ON entry(event_date)',
  '''
CREATE TABLE posting (
  id TEXT PRIMARY KEY,
  entry_id TEXT NOT NULL REFERENCES entry(id),
  account_id TEXT NOT NULL REFERENCES account(id),
  currency TEXT NOT NULL,
  signed_minor INTEGER NOT NULL CHECK (signed_minor <> 0),
  signed_base_jpy INTEGER,
  rate_id TEXT REFERENCES fx_rate(id),
  cost_basis_jpy INTEGER
)''',
  'CREATE INDEX posting_entry ON posting(entry_id)',
  'CREATE INDEX posting_account ON posting(account_id)',
  '''
CREATE TRIGGER posting_currency_matches_account BEFORE INSERT ON posting
WHEN NEW.currency <> (SELECT currency FROM account WHERE id = NEW.account_id)
BEGIN SELECT RAISE(ABORT, 'posting currency must match account currency'); END''',
  '''
CREATE TRIGGER posting_no_update BEFORE UPDATE ON posting
BEGIN SELECT RAISE(ABORT, 'postings are immutable; post a reversal'); END''',
  '''
CREATE TRIGGER posting_no_delete BEFORE DELETE ON posting
BEGIN SELECT RAISE(ABORT, 'postings are immutable; post a reversal'); END''',
  '''
CREATE TRIGGER entry_no_delete BEFORE DELETE ON entry
BEGIN SELECT RAISE(ABORT, 'entries are immutable; post a reversal'); END''',
  '''
CREATE TABLE job (
  id TEXT PRIMARY KEY,
  name TEXT NOT NULL CHECK (length(trim(name)) > 0),
  hourly_wage_minor INTEGER CHECK (hourly_wage_minor IS NULL OR hourly_wage_minor > 0),
  pay_day INTEGER CHECK (pay_day IS NULL OR pay_day BETWEEN 1 AND 31),
  active INTEGER NOT NULL DEFAULT 1 CHECK (active IN (0,1)),
  creation_key TEXT UNIQUE,
  created_at INTEGER NOT NULL
)''',
  '''
CREATE TABLE shift (
  id TEXT PRIMARY KEY,
  job_id TEXT NOT NULL REFERENCES job(id),
  status TEXT NOT NULL CHECK (status IN ('actual','planned')),
  work_date TEXT NOT NULL,
  start_utc INTEGER NOT NULL,
  end_utc INTEGER NOT NULL,
  zone TEXT NOT NULL DEFAULT 'Asia/Tokyo',
  replaces_planned TEXT UNIQUE REFERENCES shift(id) ON DELETE SET NULL,
  memo TEXT NOT NULL DEFAULT '',
  creation_key TEXT UNIQUE,
  created_at INTEGER NOT NULL,
  CHECK (end_utc > start_utc)
)''',
  'CREATE INDEX shift_work_date ON shift(work_date)',
  'CREATE INDEX shift_start ON shift(start_utc)',
  '''
CREATE TABLE break_period (
  id TEXT PRIMARY KEY,
  shift_id TEXT NOT NULL REFERENCES shift(id) ON DELETE CASCADE,
  start_utc INTEGER NOT NULL,
  end_utc INTEGER NOT NULL,
  CHECK (end_utc > start_utc)
)''',
  '''
CREATE TABLE plan (
  id TEXT PRIMARY KEY,
  kind TEXT NOT NULL CHECK (kind IN ('tuition','salary','income','expense')),
  title TEXT NOT NULL CHECK (length(trim(title)) > 0),
  currency TEXT NOT NULL,
  category_code TEXT NOT NULL,
  job_id TEXT REFERENCES job(id),
  recurrence TEXT NOT NULL DEFAULT 'none' CHECK (recurrence IN ('none')),
  creation_key TEXT UNIQUE,
  cancelled_at INTEGER,
  created_at INTEGER NOT NULL
)''',
  '''
CREATE TABLE occurrence (
  id TEXT PRIMARY KEY,
  plan_id TEXT NOT NULL REFERENCES plan(id),
  due_date TEXT NOT NULL,
  ordinal INTEGER NOT NULL DEFAULT 1,
  expected_minor INTEGER NOT NULL CHECK (expected_minor <> 0),
  UNIQUE (plan_id, due_date, ordinal)
)''',
  'CREATE INDEX occurrence_due ON occurrence(due_date)',
  '''
CREATE TABLE plan_match (
  id TEXT PRIMARY KEY,
  occurrence_id TEXT NOT NULL REFERENCES occurrence(id),
  entry_id TEXT NOT NULL REFERENCES entry(id),
  matched_minor INTEGER NOT NULL CHECK (matched_minor > 0),
  created_at INTEGER NOT NULL,
  UNIQUE (occurrence_id, entry_id)
)''',
  '''
CREATE TABLE audit (
  id TEXT PRIMARY KEY,
  at INTEGER NOT NULL,
  actor TEXT NOT NULL DEFAULT 'local',
  action TEXT NOT NULL,
  target_id TEXT NOT NULL,
  after_hash TEXT
)''',
];

/// 스키마 v2: 설정·급여명세서·여행·예산·방학 기간, 근무처 지역·법정휴일·반복 예정.
const List<String> schemaV2 = [
  '''
CREATE TABLE setting (
  key TEXT PRIMARY KEY CHECK (length(key) > 0),
  value TEXT NOT NULL,
  updated_at INTEGER NOT NULL
)''',
  '''
CREATE TABLE payslip (
  id TEXT PRIMARY KEY,
  job_id TEXT REFERENCES job(id),
  pay_date TEXT NOT NULL CHECK (pay_date GLOB '[0-9][0-9][0-9][0-9]-[0-1][0-9]-[0-3][0-9]'),
  pay_kind TEXT NOT NULL DEFAULT 'monthly' CHECK (pay_kind IN ('monthly','daily','bonus')),
  tax_column TEXT NOT NULL DEFAULT 'kou' CHECK (tax_column IN ('kou','otsu')),
  gross_minor INTEGER NOT NULL CHECK (gross_minor > 0),
  social_insurance_minor INTEGER NOT NULL DEFAULT 0 CHECK (social_insurance_minor >= 0),
  withheld_minor INTEGER NOT NULL DEFAULT 0 CHECK (withheld_minor >= 0),
  memo TEXT NOT NULL DEFAULT '',
  creation_key TEXT UNIQUE,
  deleted_at INTEGER,
  created_at INTEGER NOT NULL,
  CHECK (social_insurance_minor <= gross_minor)
)''',
  'CREATE INDEX payslip_pay_date ON payslip(pay_date)',
  '''
CREATE TABLE trip (
  id TEXT PRIMARY KEY,
  title TEXT NOT NULL CHECK (length(trim(title)) > 0),
  start_date TEXT NOT NULL CHECK (start_date GLOB '[0-9][0-9][0-9][0-9]-[0-1][0-9]-[0-3][0-9]'),
  end_date TEXT NOT NULL CHECK (end_date GLOB '[0-9][0-9][0-9][0-9]-[0-1][0-9]-[0-3][0-9]'),
  budget_jpy INTEGER CHECK (budget_jpy IS NULL OR budget_jpy > 0),
  home_currency TEXT NOT NULL DEFAULT 'KRW' CHECK (length(home_currency) = 3),
  creation_key TEXT UNIQUE,
  archived_at INTEGER,
  created_at INTEGER NOT NULL,
  CHECK (end_date >= start_date)
)''',
  '''
CREATE TABLE budget (
  id TEXT PRIMARY KEY,
  category_code TEXT NOT NULL,
  currency TEXT NOT NULL DEFAULT 'JPY' CHECK (length(currency) = 3),
  monthly_limit_minor INTEGER NOT NULL CHECK (monthly_limit_minor > 0),
  updated_at INTEGER NOT NULL,
  UNIQUE (category_code, currency)
)''',
  '''
CREATE TABLE vacation (
  id TEXT PRIMARY KEY,
  start_date TEXT NOT NULL CHECK (start_date GLOB '[0-9][0-9][0-9][0-9]-[0-1][0-9]-[0-3][0-9]'),
  end_date TEXT NOT NULL CHECK (end_date GLOB '[0-9][0-9][0-9][0-9]-[0-1][0-9]-[0-3][0-9]'),
  label TEXT NOT NULL DEFAULT '',
  created_at INTEGER NOT NULL,
  CHECK (end_date >= start_date)
)''',
  'ALTER TABLE job ADD COLUMN prefecture TEXT',
  'ALTER TABLE shift ADD COLUMN legal_holiday INTEGER NOT NULL DEFAULT 0 CHECK (legal_holiday IN (0,1))',
  "ALTER TABLE plan ADD COLUMN repeat_rule TEXT NOT NULL DEFAULT 'none' CHECK (repeat_rule IN ('none','monthly'))",
  'ALTER TABLE plan ADD COLUMN repeat_count INTEGER NOT NULL DEFAULT 1 CHECK (repeat_count BETWEEN 1 AND 24)',
];

/// 스키마 v3: 여행자 모드의 면세 구매 기록.
const List<String> schemaV3 = [
  '''
CREATE TABLE tax_free_purchase (
  id TEXT PRIMARY KEY,
  trip_id TEXT NOT NULL REFERENCES trip(id),
  store TEXT NOT NULL CHECK (length(trim(store)) > 0),
  purchase_date TEXT NOT NULL CHECK (purchase_date GLOB '[0-9][0-9][0-9][0-9]-[0-1][0-9]-[0-3][0-9]'),
  price_with_tax_minor INTEGER NOT NULL CHECK (price_with_tax_minor > 0),
  tax_percent INTEGER NOT NULL CHECK (tax_percent IN (8, 10)),
  memo TEXT NOT NULL DEFAULT '',
  entry_id TEXT REFERENCES entry(id),
  creation_key TEXT UNIQUE,
  deleted_at INTEGER,
  created_at INTEGER NOT NULL
)''',
  'CREATE INDEX tax_free_trip ON tax_free_purchase(trip_id, purchase_date)',
];

/// 스키마 v4: 반복 예정의 회차별 취소.
const List<String> schemaV4 = ['ALTER TABLE occurrence ADD COLUMN cancelled_at INTEGER'];

/// 스키마 v5: 재무계획 '이런 일이 생기면'에서 저장한 상황(조건 묶음). 가계부·예정·근무와 따로 둔다.
const List<String> schemaV5 = [
  '''
CREATE TABLE scenario (
  id TEXT PRIMARY KEY,
  name TEXT NOT NULL CHECK (length(trim(name)) > 0),
  conditions TEXT NOT NULL,
  creation_key TEXT UNIQUE,
  created_at INTEGER NOT NULL,
  updated_at INTEGER NOT NULL
)''',
];

/// 스키마 v6: 지갑 잔액을 아직 넣지 않았는지(1). 지갑을 만들 때 잔액 칸을 비우면 1이고, 잔액을 넣으면 0이 된다.
/// 예전 지갑은 '안 넣음'과 '0엔'을 구분할 수 없어서 짐작하지 않고 모두 0(넣은 것)으로 둔다.
const List<String> schemaV6 = [
  'ALTER TABLE account ADD COLUMN balance_unset INTEGER NOT NULL DEFAULT 0 CHECK (balance_unset IN (0,1))',
];
