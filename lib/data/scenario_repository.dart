import '../domain/clock.dart';
import '../domain/money.dart';
import '../domain/scenario.dart';
import '../i18n/i18n.dart';
import 'database.dart';
import 'fx_repository.dart';
import 'ledger_repository.dart';
import 'plan_repository.dart';
import 'settings_repository.dart';
import 'work_repository.dart';

/// 저장해 둔 상황(조건 묶음).
class SavedScenario {
  const SavedScenario({required this.id, required this.name, required this.conditions, required this.savedAtMs});

  final String id;
  final String name;
  final List<ScenarioCondition> conditions;
  final int savedAtMs;
}

/// 근무는 오늘부터 이만큼 뒤까지 읽는다(쉬는 기간 1년 + 다음 달 급여일).
const int _shiftWindowDays = 430;

/// '이런 일이 생기면'의 입력·조건 저장. 가계부·예정·근무 표는 읽기만 한다.
/// 고치고 있는 조건은 설정에, 이름을 붙여 저장한 상황은 scenario 표에 둔다.
class ScenarioRepository {
  ScenarioRepository(
    this.db, {
    required this.plans,
    required this.work,
    required this.fx,
    required this.settings,
    required this.clock,
  });

  final AppDatabase db;
  final PlanRepository plans;
  final WorkRepository work;
  final FxRepository fx;
  final SettingsRepository settings;
  final Clock clock;

  /// 시뮬레이션 입력: 기본 예측과 그 예정, 근무처, 오늘부터 넣어 둔 근무, 지금 환율.
  Future<ScenarioInput> input({PlanOverview? overview}) async {
    final o = overview ?? await plans.overview();
    final jobs = await work.jobs();
    final view = await fx.view();
    return ScenarioInput(
      base: o.forecast,
      flows: flowsOf(o),
      jobs: [for (final j in jobs) PayJob(id: j.id, name: j.name, hourlyWage: j.hourlyWage, payDay: j.payDay)],
      shifts: await work.shiftsBetween(o.asOf, o.asOf.addDays(_shiftWindowDays)),
      basePer100: view.latest?.per100,
      rateDate: view.latest?.rateDate,
    );
  }

  /// 엔화 예측에 들어간 예정(날짜순).
  static List<PlannedFlow> flowsOf(PlanOverview o) => [
    for (final i in o.openItems)
      if (i.currency == Currency.jpy)
        PlannedFlow(
          id: i.occurrenceId,
          source: i.kind.source,
          category: i.category,
          title: i.title,
          date: i.dueDate,
          remaining: i.remaining,
          jobId: i.jobId,
        ),
  ];

  /// 지금 고치고 있는 조건. 예전 버전이 남긴 가정 이름이면 같은 계산이 되는 새 조건으로 옮긴다.
  Future<List<ScenarioCondition>> draft() async {
    final stored = (await settings.load())[SettingKey.scenario];
    final decoded = decodeConditions(stored);
    if (decoded != null) return decoded;
    final o = await plans.overview();
    return legacyConditions(stored!, today: o.asOf, flows: flowsOf(o));
  }

  Future<void> saveDraft(List<ScenarioCondition> conditions) =>
      settings.set(SettingKey.scenario, conditions.isEmpty ? null : encodeConditions(conditions));

  Future<List<SavedScenario>> saved() async {
    final rows = await db.query('SELECT id, name, conditions, updated_at FROM scenario ORDER BY updated_at DESC, id');
    return [
      for (final r in rows)
        SavedScenario(
          id: r.read<String>('id'),
          name: r.read<String>('name'),
          conditions: decodeConditions(r.read<String>('conditions')) ?? const [],
          savedAtMs: r.read<int>('updated_at'),
        ),
    ];
  }

  /// 조건 묶음을 이름을 붙여 저장한다. 같은 키로 다시 눌러도 한 번만 저장한다.
  Future<PostResult> save({
    required String name,
    required List<ScenarioCondition> conditions,
    required String key,
  }) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return PostInvalid([tr('이름을 입력해 주세요')]);
    if (trimmed.length > maxScenarioName) {
      return PostInvalid([
        tr('이름은 {n}자까지 쓸 수 있어요', {'n': maxScenarioName}),
      ]);
    }
    if (conditions.isEmpty) return PostInvalid([tr('저장할 조건이 없어요')]);
    return db.transaction(() async {
      final existing = await db.queryOne('SELECT id FROM scenario WHERE creation_key = ?', [key]);
      if (existing != null) return Posted(existing.read<String>('id'), duplicate: true);
      final id = newId();
      final now = clock.nowMs();
      await db.exec(
        'INSERT INTO scenario (id, name, conditions, creation_key, created_at, updated_at) VALUES (?, ?, ?, ?, ?, ?)',
        [id, trimmed, encodeConditions(conditions), key, now, now],
      );
      return Posted(id);
    });
  }

  Future<void> delete(String id) => db.exec('DELETE FROM scenario WHERE id = ?', [id]);
}

/// 저장하는 상황 이름 길이.
const int maxScenarioName = 40;
