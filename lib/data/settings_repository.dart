import '../domain/clock.dart';
import '../domain/fx.dart';
import '../domain/money.dart';
import '../domain/tax/jp_tax.dart';
import '../domain/work_rules.dart';
import 'database.dart';

/// 앱을 어떤 용도로 쓰는지. 유학생(공부+알바)과 여행자는 첫 화면과 탭이 다르다.
enum AppMode {
  student,
  traveler;

  static AppMode fromCode(String? code) => code == 'traveler' ? traveler : student;
}

/// 설정 키. 값은 모두 문자열로 저장하고 읽을 때 형태를 바꾼다.
abstract final class SettingKey {
  static const mode = 'mode';
  static const residency = 'tax.residency';
  static const student = 'tax.student';
  static const wardNow = 'tax.ward_now';
  static const wardNextJan1 = 'tax.ward_next_jan1';
  static const age = 'tax.age';
  static const previousGross = 'tax.prev_gross';
  static const nonLaborIncome = 'tax.non_labor';
  static const pensionDeferral = 'tax.pension_deferral';
  static const workPermit = 'work.permit';
  static const livingRegion = 'living.region';
  static const activeTrip = 'trip.active';
  static const scenario = 'plan.scenario';
  static const fxQuote = 'fx.quote';
}

/// 설정 묶음(읽기 전용 스냅샷).
class AppSettings {
  const AppSettings(this.values, {this.language = 'ko'});

  final Map<String, String> values;
  final String language;

  String? operator [](String key) => values[key];

  AppMode get mode => AppMode.fromCode(values[SettingKey.mode]);

  Residency? get residency => switch (values[SettingKey.residency]) {
    'resident' => Residency.resident,
    'nonResident' => Residency.nonResident,
    _ => null,
  };

  /// 학생인지(근로학생공제 판단). 고르지 않았으면 null.
  bool? get isStudent => switch (values[SettingKey.student]) {
    'true' => true,
    'false' => false,
    _ => null,
  };

  /// 지금 사는 구. 23구 밖이면 'other', 고르지 않았으면 null.
  String? get wardNowCode => values[SettingKey.wardNow];
  TokyoWard? get wardNow => TokyoWard.byName(wardNowCode);

  /// 다음 1월 1일에 살 곳(주민세 기준). 따로 고르지 않으면 지금 사는 곳.
  String? get wardNextJan1Code => values[SettingKey.wardNextJan1] ?? wardNowCode;
  TokyoWard? get wardNextJan1 => TokyoWard.byName(wardNextJan1Code);

  int? get age => int.tryParse(values[SettingKey.age] ?? '');
  int? get previousGross => int.tryParse(values[SettingKey.previousGross] ?? '');
  int get nonLaborIncome => int.tryParse(values[SettingKey.nonLaborIncome] ?? '') ?? 0;
  bool get pensionDeferral => values[SettingKey.pensionDeferral] == 'true';
  WorkPermit? get workPermit => WorkPermit.fromCode(values[SettingKey.workPermit]);
  String? get livingRegion => values[SettingKey.livingRegion];
  String? get activeTripId => values[SettingKey.activeTrip];

  /// 환율 화면에서 엔화와 견줄 통화. 고르지 않았거나 고를 수 없는 값이면 원화.
  Currency get fxQuote {
    final c = Currency.tryCode(values[SettingKey.fxQuote] ?? '');
    return c != null && fxQuoteCurrencies.contains(c) ? c : Currency.krw;
  }
}

class SettingsRepository {
  SettingsRepository(this.db, {required this.clock});

  final AppDatabase db;
  final Clock clock;

  Future<AppSettings> load() async {
    final rows = await db.query('SELECT key, value FROM setting');
    final lang = await db.queryOne('SELECT language FROM profile WHERE id = 1');
    return AppSettings({
      for (final r in rows) r.read<String>('key'): r.read<String>('value'),
    }, language: lang?.read<String>('language') ?? 'ko');
  }

  /// [value]가 null이면 지운다(=모름으로 되돌림).
  Future<void> set(String key, String? value) async {
    if (value == null) {
      await db.exec('DELETE FROM setting WHERE key = ?', [key]);
      return;
    }
    await db.exec(
      'INSERT INTO setting (key, value, updated_at) VALUES (?, ?, ?) '
      'ON CONFLICT(key) DO UPDATE SET value = excluded.value, updated_at = excluded.updated_at',
      [key, value, clock.nowMs()],
    );
  }

  Future<void> setAll(Map<String, String?> values) => db.transaction(() async {
    for (final e in values.entries) {
      await set(e.key, e.value);
    }
  });

  Future<void> setLanguage(String code) {
    if (!const ['ko', 'ja', 'en'].contains(code)) throw ArgumentError.value(code, 'code');
    return db.exec(
      'INSERT INTO profile (id, language) VALUES (1, ?) '
      'ON CONFLICT(id) DO UPDATE SET language = excluded.language',
      [code],
    );
  }
}
