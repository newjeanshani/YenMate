import 'dart:convert';

import '../i18n/i18n.dart';
import 'forecast.dart';
import 'fx.dart';
import 'ledger.dart';
import 'local_date.dart';
import 'money.dart';
import 'rational.dart';
import 'worktime.dart';

// ====================================================================== 조건

/// 재무계획 '이런 일이 생기면'의 조건 하나. 켠 조건만 기본 예측에 씌워 다시 계산하고,
/// 가계부·근무·예정에는 아무것도 쓰지 않는다. 같은 입력이면 결과도 늘 같다(확률은 내지 않는다).
sealed class ScenarioCondition {
  const ScenarioCondition({required this.id, this.on = true});

  /// 목록 안에서 조건을 가리키는 값.
  final String id;

  /// 꺼 두면 지우지 않고 계산에서만 뺀다.
  final bool on;

  /// 저장할 때 쓰는 종류 이름.
  String get type;

  ScenarioCondition withOn(bool on);

  Map<String, Object?> get fields;

  Map<String, Object?> toJson() => {'type': type, 'id': id, 'on': on, ...fields};

  /// 저장된 값에서 읽는다. 모르는 종류나 깨진 값이면 null(버린다).
  static ScenarioCondition? fromJson(Object? json) {
    if (json is! Map) return null;
    final id = json['id'];
    if (id is! String || id.isEmpty) return null;
    final on = json['on'] != false;
    try {
      return switch (json['type']) {
        'fx' => FxCondition._read(id, on, json),
        'shift' => ShiftCondition._read(id, on, json),
        'pause' => PauseCondition._read(id, on, json),
        'cost' => CostCondition._read(id, on, json),
        'income' => IncomeCondition._read(id, on, json),
        'tuition' => TuitionCondition._read(id, on, json),
        'expense' => ExpenseCondition._read(id, on, json),
        _ => null,
      };
    } on Object {
      return null;
    }
  }
}

/// 환율이 바뀌면: 엔화 값이 [percent]% 바뀌거나, 100엔이 [targetPer100]원이 된다(둘 중 하나만).
/// [from]부터 새로 바꾸는 돈에만 쓴다. 가진 엔화·이미 낸 돈·지난 환전은 그대로다.
final class FxCondition extends ScenarioCondition {
  const FxCondition({required super.id, super.on, this.percent, this.targetPer100, required this.from})
    : assert((percent == null) != (targetPer100 == null));

  /// 엔화 값의 변화율(%). 음수면 내려간다(100엔에 원화가 덜 든다).
  final Rational? percent;

  /// 100엔당 원화.
  final Rational? targetPer100;
  final LocalDate from;

  @override
  String get type => 'fx';

  /// 가정한 100엔당 원화.
  Rational assumedPer100(Rational basePer100) =>
      targetPer100 ?? basePer100 * (Rational.one + percent! / Rational.fromInt(100));

  /// 지금 환율보다 몇 % 바뀌는지(음수면 내려감).
  Rational percentFrom(Rational basePer100) =>
      percent ?? (targetPer100! / basePer100 - Rational.one) * Rational.fromInt(100);

  @override
  FxCondition withOn(bool on) => FxCondition(id: id, on: on, percent: percent, targetPer100: targetPer100, from: from);

  @override
  Map<String, Object?> get fields => {
    if (percent != null) 'percent': _rat(percent!),
    if (targetPer100 != null) 'target': _rat(targetPer100!),
    'from': from.toIso(),
  };

  static FxCondition? _read(String id, bool on, Map json) {
    final percent = _readRat(json['percent']);
    final target = _readRat(json['target']);
    final from = _readDate(json['from']);
    if (from == null || (percent == null) == (target == null)) return null;
    if (target != null && !target.isPositive) return null;
    if (percent != null && percent <= Rational.fromInt(-100)) return null;
    return FxCondition(id: id, on: on, percent: percent, targetPer100: target, from: from);
  }
}

/// 알바를 하루 더(또는 덜) 하면. 그 근무처의 시급과 급여일로 기본급과 들어오는 날을 정한다.
final class ShiftCondition extends ScenarioCondition {
  const ShiftCondition({
    required super.id,
    super.on,
    required this.jobId,
    required this.date,
    required this.minutes,
    this.more = true,
  });

  final String jobId;
  final LocalDate date;

  /// 일한(또는 빠지는) 시간(분).
  final int minutes;

  /// true면 하루 더, false면 하루 덜.
  final bool more;

  @override
  String get type => 'shift';

  @override
  ShiftCondition withOn(bool on) =>
      ShiftCondition(id: id, on: on, jobId: jobId, date: date, minutes: minutes, more: more);

  @override
  Map<String, Object?> get fields => {'job': jobId, 'date': date.toIso(), 'minutes': minutes, 'more': more};

  static ShiftCondition? _read(String id, bool on, Map json) {
    final job = json['job'];
    final date = _readDate(json['date']);
    final minutes = json['minutes'];
    if (job is! String || job.isEmpty || date == null || minutes is! int || minutes < 1 || minutes > 24 * 60) {
      return null;
    }
    return ShiftCondition(id: id, on: on, jobId: job, date: date, minutes: minutes, more: json['more'] != false);
  }
}

/// 알바를 쉬면: [start]~[end] 동안 넣어 둔 근무(예정·실제)의 기본급이 빠진다.
final class PauseCondition extends ScenarioCondition {
  const PauseCondition({required super.id, super.on, required this.jobId, required this.start, required this.end});

  final String jobId;
  final LocalDate start;

  /// 이날까지 쉰다(이날 포함).
  final LocalDate end;

  @override
  String get type => 'pause';

  @override
  PauseCondition withOn(bool on) => PauseCondition(id: id, on: on, jobId: jobId, start: start, end: end);

  @override
  Map<String, Object?> get fields => {'job': jobId, 'start': start.toIso(), 'end': end.toIso()};

  static PauseCondition? _read(String id, bool on, Map json) {
    final job = json['job'];
    final start = _readDate(json['start']);
    final end = _readDate(json['end']);
    if (job is! String || job.isEmpty || start == null || end == null) return null;
    if (end.isBefore(start) || end.daysSince(start) > maxPauseDays) return null;
    return PauseCondition(id: id, on: on, jobId: job, start: start, end: end);
  }
}

/// 쉬는 기간은 1년까지.
const int maxPauseDays = 366;

/// 월세·생활비가 바뀌면: [category] 지출이 [month]에 한 번(또는 그달부터 매달) [amount]엔이나
/// [percent]% 바뀐다(둘 중 하나만). 양수면 더 나간다.
final class CostCondition extends ScenarioCondition {
  const CostCondition({
    required super.id,
    super.on,
    required this.category,
    this.amount,
    this.percent,
    required this.month,
    this.monthly = true,
  }) : assert((amount == null) != (percent == null));

  final Category category;
  final int? amount;
  final Rational? percent;

  /// 바뀌기 시작하는 달(1일).
  final LocalDate month;

  /// true면 그달부터 매달, false면 그달 한 번.
  final bool monthly;

  @override
  String get type => 'cost';

  @override
  CostCondition withOn(bool on) => CostCondition(
    id: id,
    on: on,
    category: category,
    amount: amount,
    percent: percent,
    month: month,
    monthly: monthly,
  );

  @override
  Map<String, Object?> get fields => {
    'category': category.code,
    if (amount != null) 'amount': amount,
    if (percent != null) 'percent': _rat(percent!),
    'month': month.toIso(),
    'monthly': monthly,
  };

  static CostCondition? _read(String id, bool on, Map json) {
    final code = json['category'];
    final amount = json['amount'];
    final percent = _readRat(json['percent']);
    final month = _readDate(json['month']);
    if (code is! String || month == null || month.day != 1) return null;
    final category = Category.fromCode(code);
    if (category.isIncome) return null;
    if ((amount == null) == (percent == null)) return null;
    if (amount != null && (amount is! int || amount == 0)) return null;
    if (percent != null && (percent.isZero || percent <= Rational.fromInt(-100))) return null;
    return CostCondition(
      id: id,
      on: on,
      category: category,
      amount: amount as int?,
      percent: percent,
      month: month,
      monthly: json['monthly'] != false,
    );
  }
}

/// 장학금·가족지원 같은 수입 예정이 줄거나([cut]) 늦어지면([delayTo]). 둘은 따로 고른다.
final class IncomeCondition extends ScenarioCondition {
  const IncomeCondition({
    required super.id,
    super.on,
    required this.occurrenceId,
    this.cut,
    this.cutCurrency = Currency.jpy,
    this.delayTo,
  }) : assert(cut != null || delayTo != null);

  /// 바꿀 수입 예정(재무계획의 예정 회차).
  final String occurrenceId;

  /// 줄어드는 금액(최소단위, 양수). 원화면 그날 환율로 엔화로 바꿔 뺀다.
  final int? cut;
  final Currency cutCurrency;

  /// 새 입금일.
  final LocalDate? delayTo;

  @override
  String get type => 'income';

  @override
  IncomeCondition withOn(bool on) =>
      IncomeCondition(id: id, on: on, occurrenceId: occurrenceId, cut: cut, cutCurrency: cutCurrency, delayTo: delayTo);

  @override
  Map<String, Object?> get fields => {
    'target': occurrenceId,
    if (cut != null) 'cut': cut,
    if (cut != null) 'currency': cutCurrency.code,
    if (delayTo != null) 'delayTo': delayTo!.toIso(),
  };

  static IncomeCondition? _read(String id, bool on, Map json) {
    final target = json['target'];
    final cut = json['cut'];
    final delayTo = _readDate(json['delayTo']);
    if (target is! String || target.isEmpty) return null;
    if (cut != null && (cut is! int || cut <= 0)) return null;
    if (cut == null && delayTo == null) return null;
    final currency = Currency.tryCode('${json['currency'] ?? 'JPY'}');
    if (currency != Currency.jpy && currency != Currency.krw) return null;
    return IncomeCondition(
      id: id,
      on: on,
      occurrenceId: target,
      cut: cut as int?,
      cutCurrency: currency!,
      delayTo: delayTo,
    );
  }
}

/// 학비 일정이 바뀌면: 고른 학비의 납부일([dueDate])이나 낼 금액([amount])이 바뀐다.
final class TuitionCondition extends ScenarioCondition {
  const TuitionCondition({required super.id, super.on, required this.occurrenceId, this.dueDate, this.amount})
    : assert(dueDate != null || amount != null);

  final String occurrenceId;
  final LocalDate? dueDate;

  /// 새로 낼 금액(엔, 양수). 일부를 이미 냈다면 남은 금액 대신 쓴다.
  final int? amount;

  @override
  String get type => 'tuition';

  @override
  TuitionCondition withOn(bool on) =>
      TuitionCondition(id: id, on: on, occurrenceId: occurrenceId, dueDate: dueDate, amount: amount);

  @override
  Map<String, Object?> get fields => {
    'target': occurrenceId,
    if (dueDate != null) 'date': dueDate!.toIso(),
    if (amount != null) 'amount': amount,
  };

  static TuitionCondition? _read(String id, bool on, Map json) {
    final target = json['target'];
    final date = _readDate(json['date']);
    final amount = json['amount'];
    if (target is! String || target.isEmpty) return null;
    if (amount != null && (amount is! int || amount <= 0)) return null;
    if (date == null && amount == null) return null;
    return TuitionCondition(id: id, on: on, occurrenceId: target, dueDate: date, amount: amount as int?);
  }
}

/// 갑자기 큰 지출이 생기면. 원화 지출은 그날 환율로 엔화로 바꿔 넣는다.
final class ExpenseCondition extends ScenarioCondition {
  const ExpenseCondition({
    required super.id,
    super.on,
    required this.name,
    required this.amount,
    this.currency = Currency.jpy,
    required this.date,
  });

  final String name;

  /// 최소단위, 양수.
  final int amount;
  final Currency currency;
  final LocalDate date;

  @override
  String get type => 'expense';

  @override
  ExpenseCondition withOn(bool on) =>
      ExpenseCondition(id: id, on: on, name: name, amount: amount, currency: currency, date: date);

  @override
  Map<String, Object?> get fields => {'name': name, 'amount': amount, 'currency': currency.code, 'date': date.toIso()};

  static ExpenseCondition? _read(String id, bool on, Map json) {
    final name = json['name'];
    final amount = json['amount'];
    final date = _readDate(json['date']);
    final currency = Currency.tryCode('${json['currency'] ?? 'JPY'}');
    if (name is! String || name.trim().isEmpty || amount is! int || amount <= 0 || date == null) return null;
    if (currency != Currency.jpy && currency != Currency.krw) return null;
    return ExpenseCondition(id: id, on: on, name: name.trim(), amount: amount, currency: currency!, date: date);
  }
}

String _rat(Rational r) => '${r.numerator}/${r.denominator}';

Rational? _readRat(Object? v) {
  if (v is! String) return null;
  final parts = v.split('/');
  if (parts.length != 2) return null;
  final n = BigInt.tryParse(parts[0]);
  final d = BigInt.tryParse(parts[1]);
  if (n == null || d == null || d == BigInt.zero) return null;
  return Rational(n, d);
}

LocalDate? _readDate(Object? v) => v is String ? LocalDate.tryParse(v) : null;

/// 조건 목록을 저장용 글자로 바꾼다.
String encodeConditions(List<ScenarioCondition> conditions) => jsonEncode({
  'v': 2,
  'conditions': [for (final c in conditions) c.toJson()],
});

/// 저장된 글자에서 조건 목록을 읽는다. 깨진 항목은 버린다.
/// 예전 버전이 남긴 가정 이름 목록이면 null을 돌려준다([legacyConditions]로 옮긴다).
List<ScenarioCondition>? decodeConditions(String? stored) {
  if (stored == null || stored.trim().isEmpty) return const [];
  if (!stored.trimLeft().startsWith('{')) return null;
  try {
    final json = jsonDecode(stored);
    final list = json is Map ? json['conditions'] : null;
    if (list is! List) return const [];
    return [for (final item in list) ?ScenarioCondition.fromJson(item)];
  } on FormatException {
    return const [];
  }
}

/// 예전 버전은 켠 가정의 이름을 쉼표로 이어 저장했다(장학금 0, 첫 급여 절반, 주거비 10%,
/// 원화 5% 약세). 같은 계산이 되도록 새 조건으로 옮긴다. [flows]는 날짜순.
List<ScenarioCondition> legacyConditions(String stored, {required LocalDate today, required List<PlannedFlow> flows}) {
  final names = {for (final n in stored.split(',')) n.trim()};
  return [
    if (names.contains('noScholarship'))
      for (final f in flows)
        if (f.inflow && f.category == Category.scholarship)
          IncomeCondition(id: 'legacy-scholarship-${f.id}', occurrenceId: f.id, cut: f.remaining),
    if (names.contains('unpaidTwoWeeks'))
      if (flows.where((f) => f.source == CashEventSource.salary).firstOrNull case final pay?)
        IncomeCondition(id: 'legacy-pay', occurrenceId: pay.id, cut: pay.remaining - pay.remaining ~/ 2),
    if (names.contains('rentUp'))
      CostCondition(id: 'legacy-rent', category: Category.housing, percent: Rational.of(10), month: today.firstOfMonth),
    if (names.contains('wonWeaker')) FxCondition(id: 'legacy-fx', percent: Rational.of(5), from: today),
  ];
}

// ====================================================================== 입력

/// 엔화 예측에 들어간 예정 회차 하나.
class PlannedFlow {
  const PlannedFlow({
    required this.id,
    required this.source,
    required this.category,
    required this.title,
    required this.date,
    required this.remaining,
    this.jobId,
  });

  /// 예정 회차 id(예측 사건의 refId와 같다).
  final String id;
  final CashEventSource source;
  final Category category;
  final String title;

  /// 원래 날짜. 지났으면 예측에서는 오늘로 옮겨 계산한다.
  final LocalDate date;

  /// 남은 금액(양수).
  final int remaining;
  final String? jobId;

  bool get inflow => source == CashEventSource.salary || source == CashEventSource.plannedIncome;
}

/// 근무처의 급여 정보.
class PayJob {
  const PayJob({required this.id, required this.name, this.hourlyWage, this.payDay});

  final String id;
  final String name;
  final int? hourlyWage;
  final int? payDay;
}

/// 시뮬레이션에 쓰는 것: 기본 예측, 예정, 근무처, 넣어 둔 근무, 지금 환율.
class ScenarioInput {
  const ScenarioInput({
    required this.base,
    this.flows = const [],
    this.jobs = const [],
    this.shifts = const [],
    this.basePer100,
    this.rateDate,
  });

  final ForecastResult base;
  final List<PlannedFlow> flows;
  final List<PayJob> jobs;

  /// 오늘부터 넣어 둔 근무(예정·실제).
  final List<Shift> shifts;

  /// 지금 100엔당 원화. 없으면 원화 계산을 하지 않는다(0으로 두지 않는다).
  final Rational? basePer100;
  final LocalDate? rateDate;

  LocalDate get today => base.asOf;

  PlannedFlow? flow(String? id) => id == null ? null : flows.where((f) => f.id == id).firstOrNull;
  PayJob? job(String id) => jobs.where((j) => j.id == id).firstOrNull;
}

// ====================================================================== 결과

/// 조건을 계산에 넣지 못한 까닭.
enum ScenarioMissing {
  /// 지금 환율이 없다.
  fxRate,

  /// 근무처가 없어졌다.
  job,

  /// 근무처에 시급이 없다.
  wage,

  /// 근무처에 급여일이 없다.
  payDay,

  /// 그 급여일에 줄일 급여 예정이 없다.
  salaryPlan,

  /// 쉬는 기간에 넣어 둔 근무가 없다.
  noShifts,

  /// 바꿀 예정 지출이 없다(비율로 바꾸거나 줄일 때).
  costPlan,

  /// 고른 예정이 처리됐거나 빠졌다.
  target,
}

/// 조건 하나 때문에 바뀐 예정. 새로 생긴 것은 [before]가 0, 빠진 것은 [after]가 0.
class ScenarioChange {
  const ScenarioChange({
    required this.label,
    required this.source,
    required this.beforeDate,
    required this.afterDate,
    required this.before,
    required this.after,
  });

  factory ScenarioChange.added(CashEvent e) => ScenarioChange(
    label: e.label,
    source: e.source,
    beforeDate: e.date,
    afterDate: e.date,
    before: 0,
    after: e.signedMinor,
  );

  factory ScenarioChange.of(CashEvent before, CashEvent after) => ScenarioChange(
    label: before.label,
    source: before.source,
    beforeDate: before.date,
    afterDate: after.date,
    before: before.signedMinor,
    after: after.signedMinor,
  );

  final String label;
  final CashEventSource source;
  final LocalDate beforeDate;
  final LocalDate afterDate;

  /// 부호 포함(들어오면 양수).
  final int before;
  final int after;

  int get delta => after - before;
  bool get moved => beforeDate != afterDate;
}

/// 켠 조건 하나의 계산 결과.
class ConditionResult {
  const ConditionResult(
    this.condition, {
    this.missing,
    this.missingDate,
    this.changes = const [],
    this.pay,
    this.payDate,
  });

  final ScenarioCondition condition;
  final ScenarioMissing? missing;

  /// [ScenarioMissing.salaryPlan]이면 급여 예정이 없는 급여일.
  final LocalDate? missingDate;
  final List<ScenarioChange> changes;

  /// 알바 하루 더·덜: 기본급과 들어오는 날.
  final int? pay;
  final LocalDate? payDate;

  bool get applied => missing == null;

  /// 엔화 잔액에 생긴 차이(들어오면 양수).
  int get net => changes.fold(0, (s, c) => s + c.delta);
}

/// 같은 것을 바꾸는 두 조건이 가리키는 대상.
enum ScenarioTargetKind { fx, work, cost, plan }

class ScenarioTarget {
  const ScenarioTarget(this.kind, {this.ref, this.date});

  final ScenarioTargetKind kind;

  /// 근무처 id, 분류 코드, 예정 회차 id.
  final String? ref;

  /// 근무일 또는 달(1일).
  final LocalDate? date;

  String get key => '${kind.name}|${ref ?? ''}|${date?.toIso() ?? ''}';
}

/// 두 조건이 같은 것을 다르게 바꾼다. 나중에 넣은 [second]를 고치거나 꺼야 계산한다.
class ScenarioConflict {
  const ScenarioConflict(this.first, this.second, this.target);

  final ScenarioCondition first;
  final ScenarioCondition second;
  final ScenarioTarget target;
}

/// 다음에 낼 돈: 학비가 있으면 다음 학비, 없으면 가장 먼저 나가는 예정.
class FocusPayment {
  const FocusPayment({
    required this.refId,
    required this.label,
    required this.source,
    required this.date,
    required this.amount,
    required this.balanceAfter,
  });

  final String? refId;
  final String label;
  final CashEventSource source;
  final LocalDate date;

  /// 낼 금액(양수).
  final int amount;

  /// 그날 끝의 예상 잔액.
  final int balanceAfter;
}

/// 원래 계획·바꾼 계획을 같은 잣대로 잰 값.
class ScenarioMetrics {
  const ScenarioMetrics({
    required this.focus,
    required this.firstShort,
    required this.topUp,
    required this.krw,
    required this.lowest,
  });

  final FocusPayment? focus;
  final LocalDate? firstShort;

  /// 모자라는 엔화(가장 낮은 잔액이 0 아래로 내려간 만큼).
  final int topUp;

  /// 모자라는 엔화를 원화로 사는 데 드는 원화. 환율이 없어 셀 수 없으면 null.
  final int? krw;
  final int lowest;
}

/// 가장 먼저 알려 줄 변화. 문장은 화면에서 만든다.
sealed class ScenarioHeadline {
  const ScenarioHeadline();
}

/// 부족한 날이 새로 생기거나 앞당겨진다.
final class ShortfallAppears extends ScenarioHeadline {
  const ShortfallAppears({required this.date, required this.deficit, this.cause, this.causeSource});

  final LocalDate date;

  /// 그날 끝에 모자라는 돈(양수).
  final int deficit;
  final String? cause;
  final CashEventSource? causeSource;
}

/// 부족한 날이 없어진다.
final class ShortfallGone extends ScenarioHeadline {
  const ShortfallGone({required this.lowest});

  final int lowest;
}

/// 모자라는 돈이 늘거나 준다.
final class ShortfallChanges extends ScenarioHeadline {
  const ShortfallChanges({required this.before, required this.after});

  final int before;
  final int after;
}

/// 환율 때문에 원화가 더(덜) 든다.
final class KrwChanges extends ScenarioHeadline {
  const KrwChanges({
    required this.fromPer100,
    required this.toPer100,
    required this.yen,
    required this.before,
    required this.after,
    this.cause,
    this.causeAmount,
  });

  final Rational fromPer100;
  final Rational toPer100;

  /// 가정한 환율로 사는 엔화.
  final int yen;
  final int before;
  final int after;

  /// 처음 모자라는 날 나가는 돈과 그 금액.
  final String? cause;
  final int? causeAmount;
}

/// 환율이 바뀌어도 원화가 더 들지 않는다.
final class FxNoEffect extends ScenarioHeadline {
  const FxNoEffect({required this.toPer100, required this.enoughYen, required this.from});

  final Rational toPer100;

  /// true면 가진 엔화로 충분하고, false면 바꿀 돈이 [from]보다 앞이다.
  final bool enoughYen;
  final LocalDate from;
}

/// 다음에 낼 돈을 내고 남는 돈이 바뀐다.
final class FocusChanges extends ScenarioHeadline {
  const FocusChanges({required this.focus, required this.before, required this.after});

  final FocusPayment focus;
  final int before;
  final int after;
}

/// 바뀌는 날이 다음에 낼 돈보다 뒤라 그 계산은 그대로다.
final class LaterThanFocus extends ScenarioHeadline {
  const LaterThanFocus({
    required this.kind,
    required this.amount,
    required this.date,
    required this.focus,
    required this.focusShort,
  });

  final LaterKind kind;

  /// 바뀐 금액(양수).
  final int amount;

  /// 바뀌는 날(급여일·입금일·지출일).
  final LocalDate date;
  final FocusPayment focus;

  /// 다음에 낼 돈을 내는 날 잔액이 모자라는지.
  final bool focusShort;
}

enum LaterKind { earnMore, earnLess, receiveMore, receiveLess, spendMore, spendLess, moved }

/// 켠 조건으로는 잔액이 달라지지 않는다.
final class NoChange extends ScenarioHeadline {
  const NoChange();
}

class ScenarioOutcome {
  const ScenarioOutcome({
    required this.input,
    required this.conditions,
    required this.results,
    required this.conflicts,
    required this.adjusted,
    required this.fx,
    required this.before,
    required this.after,
    required this.headline,
  });

  final ScenarioInput input;

  /// 꺼 둔 것까지 모든 조건(넣은 순서).
  final List<ScenarioCondition> conditions;

  /// 켠 조건마다 하나(넣은 순서). 충돌이 있으면 비어 있다.
  final List<ConditionResult> results;
  final List<ScenarioConflict> conflicts;

  /// 바꾼 계획. 켠 조건이 없거나 충돌이 있으면 원래 계획과 같다.
  final ForecastResult adjusted;

  /// 계산에 넣은 환율 조건.
  final FxCondition? fx;
  final ScenarioMetrics before;
  final ScenarioMetrics after;
  final ScenarioHeadline headline;

  ForecastResult get base => input.base;

  /// 비교를 보여 줄 수 있는지: 충돌이 없고 하나라도 계산에 들어갔다.
  bool get comparable => conflicts.isEmpty && results.any((r) => r.applied);

  ConditionResult? resultOf(String id) => results.where((r) => r.condition.id == id).firstOrNull;
}

// ====================================================================== 계산

/// 기본 예측에 켠 조건을 씌워 다시 계산한다. 입력은 바꾸지 않는다.
ScenarioOutcome simulate(ScenarioInput input, List<ScenarioCondition> conditions) {
  final active = [
    for (final c in conditions)
      if (c.on) c,
  ];
  final baseRates = _Rates(input.basePer100, null);
  final before = _metrics(input.base, baseRates);
  final conflicts = findConflicts(active, input);
  if (conflicts.isNotEmpty) {
    return ScenarioOutcome(
      input: input,
      conditions: conditions,
      results: const [],
      conflicts: conflicts,
      adjusted: input.base,
      fx: null,
      before: before,
      after: before,
      headline: const NoChange(),
    );
  }
  final fxCondition = active.whereType<FxCondition>().firstOrNull;
  final fx = input.basePer100 == null ? null : fxCondition;
  final rates = _Rates(input.basePer100, fx);
  final sim = _Simulation(input, rates);
  final results = [for (final c in active) sim.apply(c)];
  final adjusted = sim.project();
  final after = _metrics(adjusted, rates, focusRef: before.focus?.refId);
  return ScenarioOutcome(
    input: input,
    conditions: conditions,
    results: results,
    conflicts: const [],
    adjusted: adjusted,
    fx: fx,
    before: before,
    after: after,
    headline: _headline(input, adjusted, before, after, fx, rates, results),
  );
}

class _Rates {
  const _Rates(this.base, this.fx);

  final Rational? base;
  final FxCondition? fx;

  Rational? on(LocalDate day) {
    final b = base;
    if (b == null) return null;
    final f = fx;
    return f != null && !day.isBefore(f.from) ? f.assumedPer100(b) : b;
  }
}

class _Simulation {
  _Simulation(this.input, this.rates) : events = [for (final d in input.base.days) ...d.events];

  final ScenarioInput input;
  final _Rates rates;
  final List<CashEvent> events;

  ConditionResult apply(ScenarioCondition c) => switch (c) {
    FxCondition() => rates.base == null ? ConditionResult(c, missing: ScenarioMissing.fxRate) : ConditionResult(c),
    ShiftCondition() => _shift(c),
    PauseCondition() => _pause(c),
    CostCondition() => _cost(c),
    IncomeCondition() => _income(c),
    TuitionCondition() => _tuition(c),
    ExpenseCondition() => _expense(c),
  };

  ForecastResult project() {
    var end = input.base.horizonEnd;
    for (final e in events) {
      if (e.date.isAfter(end)) end = e.date;
    }
    return projectCash(
      asOf: input.base.asOf,
      startBalance: input.base.startBalance,
      events: events,
      horizonEnd: end,
      notes: input.base.notes,
      bufferTarget: input.base.bufferTarget,
    );
  }

  CashEvent _with(CashEvent e, {LocalDate? date, int? signed}) => CashEvent(
    date: date ?? e.date,
    signedMinor: signed ?? e.signedMinor,
    label: e.label,
    source: e.source,
    refId: e.refId,
    overdue: e.overdue && (date == null || date == e.date),
  );

  ScenarioMissing? _jobProblem(PayJob? job) {
    if (job == null) return ScenarioMissing.job;
    if (job.hourlyWage == null) return ScenarioMissing.wage;
    if (job.payDay == null) return ScenarioMissing.payDay;
    return null;
  }

  ConditionResult _shift(ShiftCondition c) {
    final job = input.job(c.jobId);
    final problem = _jobProblem(job);
    if (problem != null) return ConditionResult(c, missing: problem);
    final pay = basicPayEstimate(minutes: c.minutes, hourlyWage: job!.hourlyWage!);
    final payDate = payDateFor(c.date, job.payDay!);
    if (c.more) {
      final e = CashEvent(
        date: payDate,
        signedMinor: pay,
        label: tr('{job} 추가 근무', {'job': job.name}),
        source: CashEventSource.salary,
        refId: 'scenario:${c.id}',
      );
      events.add(e);
      return ConditionResult(c, changes: [ScenarioChange.added(e)], pay: pay, payDate: payDate);
    }
    final cut = _cutSalary(job.id, payDate, pay);
    if (cut == null) {
      return ConditionResult(c, missing: ScenarioMissing.salaryPlan, missingDate: payDate, pay: pay, payDate: payDate);
    }
    return ConditionResult(c, changes: cut, pay: pay, payDate: payDate);
  }

  ConditionResult _pause(PauseCondition c) {
    final job = input.job(c.jobId);
    final problem = _jobProblem(job);
    if (problem != null) return ConditionResult(c, missing: problem);
    final loss = pauseLoss(input.shifts, job!, c.start, c.end);
    if (loss.isEmpty) return ConditionResult(c, missing: ScenarioMissing.noShifts);
    // 급여일마다 줄일 급여 예정이 있어야 한다. 하나라도 없으면 일부만 줄인 결과를 보여 주지 않는다.
    final snapshot = [...events];
    final changes = <ScenarioChange>[];
    for (final l in loss) {
      final cut = _cutSalary(job.id, l.payDate, l.pay);
      if (cut == null) {
        events
          ..clear()
          ..addAll(snapshot);
        return ConditionResult(c, missing: ScenarioMissing.salaryPlan, missingDate: l.payDate);
      }
      changes.addAll(cut);
    }
    return ConditionResult(c, changes: changes, pay: loss.fold<int>(0, (s, l) => s + l.pay));
  }

  /// [payDate]가 있는 달의 급여 예정에서 [amount]를 뺀다(0 아래로는 내리지 않는다).
  /// 그 근무처 예정을 먼저 보고, 없으면 근무처를 고르지 않은 급여 예정을 본다. 급여일이
  /// 주말이라 하루 이틀 당겨 넣은 예정도 같은 달이면 찾는다. 하나도 없으면 null.
  List<ScenarioChange>? _cutSalary(String jobId, LocalDate payDate, int amount) {
    bool inMonth(CashEvent e) =>
        e.source == CashEventSource.salary &&
        e.signedMinor > 0 &&
        e.date.year == payDate.year &&
        e.date.month == payDate.month;
    List<int> pick(bool Function(PlannedFlow f) match) {
      final idx = <int>[];
      for (var i = 0; i < events.length; i++) {
        final f = input.flow(events[i].refId);
        if (inMonth(events[i]) && f != null && match(f)) idx.add(i);
      }
      int gap(int i) => events[i].date.daysSince(payDate).abs();
      return idx..sort((a, b) => gap(a).compareTo(gap(b)));
    }

    var idx = pick((f) => f.jobId == jobId);
    if (idx.isEmpty) idx = pick((f) => f.jobId == null);
    if (idx.isEmpty) return null;
    final changes = <ScenarioChange>[];
    var left = amount;
    for (final i in idx) {
      if (left <= 0) break;
      final e = events[i];
      final cut = left < e.signedMinor ? left : e.signedMinor;
      events[i] = _with(e, signed: e.signedMinor - cut);
      changes.add(ScenarioChange.of(e, events[i]));
      left -= cut;
    }
    return changes;
  }

  ConditionResult _cost(CostCondition c) {
    final changes = <ScenarioChange>[];
    for (final m in costMonths(c, input.base)) {
      final next = m.addMonthsClamped(1);
      bool hit(CashEvent e) =>
          e.source == CashEventSource.plannedExpense &&
          !e.date.isBefore(m) &&
          e.date.isBefore(next) &&
          input.flow(e.refId)?.category == c.category;
      final idx = [
        for (var i = 0; i < events.length; i++)
          if (hit(events[i])) i,
      ];
      if (c.percent case final p?) {
        final factor = Rational.one + p / Rational.fromInt(100);
        for (final i in idx) {
          final e = events[i];
          final v = (Rational.fromInt(e.signedMinor) * factor).roundHalfAwayFromZero().toInt();
          events[i] = _with(e, signed: v > 0 ? 0 : v);
          changes.add(ScenarioChange.of(e, events[i]));
        }
      } else if (idx.isNotEmpty) {
        final e = events[idx.first];
        final v = e.signedMinor - c.amount!;
        events[idx.first] = _with(e, signed: v > 0 ? 0 : v);
        changes.add(ScenarioChange.of(e, events[idx.first]));
      } else if (c.amount! > 0) {
        // 예정 지출이 없는 달에는 그달 1일(이번 달이면 오늘)에 늘어난 만큼 나간다고 본다.
        final e = CashEvent(
          date: m.isBefore(input.base.asOf) ? input.base.asOf : m,
          signedMinor: -c.amount!,
          label: c.category.label,
          source: CashEventSource.plannedExpense,
          refId: 'scenario:${c.id}:${m.toIso()}',
        );
        events.add(e);
        changes.add(ScenarioChange.added(e));
      }
    }
    if (changes.isEmpty) return ConditionResult(c, missing: ScenarioMissing.costPlan);
    return ConditionResult(c, changes: changes);
  }

  ConditionResult _income(IncomeCondition c) {
    final flow = input.flow(c.occurrenceId);
    final i = events.indexWhere((e) => e.refId == c.occurrenceId);
    if (flow == null || !flow.inflow || i < 0 || events[i].signedMinor <= 0) {
      return ConditionResult(c, missing: ScenarioMissing.target);
    }
    final e = events[i];
    final date = c.delayTo ?? e.date;
    var cut = 0;
    if (c.cut case final amount?) {
      if (c.cutCurrency == Currency.jpy) {
        cut = amount;
      } else {
        final rate = rates.on(date);
        if (rate == null) return ConditionResult(c, missing: ScenarioMissing.fxRate);
        cut = jpyFromKrw(amount, rate);
      }
    }
    final v = e.signedMinor - cut;
    events[i] = _with(e, date: date, signed: v < 0 ? 0 : v);
    return ConditionResult(c, changes: [ScenarioChange.of(e, events[i])]);
  }

  ConditionResult _tuition(TuitionCondition c) {
    final flow = input.flow(c.occurrenceId);
    final i = events.indexWhere((e) => e.refId == c.occurrenceId);
    if (flow == null || flow.source != CashEventSource.tuition || i < 0) {
      return ConditionResult(c, missing: ScenarioMissing.target);
    }
    final e = events[i];
    events[i] = _with(e, date: c.dueDate, signed: c.amount == null ? null : -c.amount!);
    return ConditionResult(c, changes: [ScenarioChange.of(e, events[i])]);
  }

  ConditionResult _expense(ExpenseCondition c) {
    var yen = c.amount;
    if (c.currency != Currency.jpy) {
      final rate = rates.on(c.date);
      final converted = rate == null ? null : jpyToPayKrw(c.amount, rate);
      if (converted == null) return ConditionResult(c, missing: ScenarioMissing.fxRate);
      yen = converted;
    }
    final e = CashEvent(
      date: c.date,
      signedMinor: -yen,
      label: c.name,
      source: CashEventSource.plannedExpense,
      refId: 'scenario:${c.id}',
    );
    events.add(e);
    return ConditionResult(c, changes: [ScenarioChange.added(e)]);
  }
}

/// [start]~[end]에 [job]을 쉬면 빠지는 기본급(급여일별). 넣어 둔 근무(예정·실제)로 센다.
List<({LocalDate payDate, int minutes, int pay})> pauseLoss(
  List<Shift> shifts,
  PayJob job,
  LocalDate start,
  LocalDate end,
) {
  final wage = job.hourlyWage;
  final payDay = job.payDay;
  if (wage == null || payDay == null || end.isBefore(start)) return const [];
  final out = <({LocalDate payDate, int minutes, int pay})>[];
  final stop = end.addDays(1);
  for (var m = start.firstOfMonth; m.isBefore(stop); m = m.addMonthsClamped(1)) {
    final next = m.addMonthsClamped(1);
    final from = start.isAfter(m) ? start : m;
    final to = stop.isBefore(next) ? stop : next;
    final minutes = WorkWindowSummary(from, to, shifts).byJob[job.id];
    final total = (minutes?.actual ?? 0) + (minutes?.planned ?? 0);
    if (total > 0) {
      out.add((
        payDate: payDateFor(m, payDay),
        minutes: total,
        pay: basicPayEstimate(minutes: total, hourlyWage: wage),
      ));
    }
  }
  return out;
}

/// 월세·생활비 조건이 닿는 달: 한 번이면 그달, 매달이면 그달부터 예측 마지막 달까지(최대 24달).
List<LocalDate> costMonths(CostCondition c, ForecastResult base) {
  if (!c.monthly) return [c.month];
  final last = base.horizonEnd.firstOfMonth;
  final out = [c.month];
  var m = c.month.addMonthsClamped(1);
  while (!m.isAfter(last) && out.length < 24) {
    out.add(m);
    m = m.addMonthsClamped(1);
  }
  return out;
}

/// 같은 것을 바꾸는 켠 조건 쌍. 나중에 넣은 조건을 고치라고 알려 준다.
List<ScenarioConflict> findConflicts(List<ScenarioCondition> active, ScenarioInput input) {
  final owner = <String, ScenarioCondition>{};
  final out = <ScenarioConflict>[];
  for (final c in active) {
    for (final t in _targets(c, input)) {
      final first = owner[t.key];
      if (first == null) {
        owner[t.key] = c;
      } else if (first.id != c.id && !out.any((x) => x.first.id == first.id && x.second.id == c.id)) {
        out.add(ScenarioConflict(first, c, t));
      }
    }
  }
  return out;
}

Iterable<ScenarioTarget> _targets(ScenarioCondition c, ScenarioInput input) sync* {
  switch (c) {
    case FxCondition():
      yield const ScenarioTarget(ScenarioTargetKind.fx);
    case ShiftCondition(:final jobId, :final date):
      yield ScenarioTarget(ScenarioTargetKind.work, ref: jobId, date: date);
    case PauseCondition(:final jobId, :final start, :final end):
      for (var d = start; !d.isAfter(end); d = d.addDays(1)) {
        yield ScenarioTarget(ScenarioTargetKind.work, ref: jobId, date: d);
      }
    case CostCondition():
      for (final m in costMonths(c, input.base)) {
        yield ScenarioTarget(ScenarioTargetKind.cost, ref: c.category.code, date: m);
      }
    case IncomeCondition(:final occurrenceId) || TuitionCondition(:final occurrenceId):
      yield ScenarioTarget(ScenarioTargetKind.plan, ref: occurrenceId);
    case ExpenseCondition():
      break;
  }
}

/// 날짜별로 새로 모자라는 엔화(그날까지 채워야 하는 돈이 늘어난 만큼). 합은 [ForecastResult.requiredTopUp].
List<(LocalDate, int)> shortfallSteps(ForecastResult f) {
  final out = <(LocalDate, int)>[];
  var covered = 0;
  void step(LocalDate day, int balance) {
    if (-balance > covered) {
      out.add((day, -balance - covered));
      covered = -balance;
    }
  }

  step(f.asOf, f.startBalance);
  for (final d in f.days) {
    step(d.date, d.endBalance);
  }
  return out;
}

/// 모자라는 엔화를 그날 환율로 원화로 사는 데 드는 원화. 모자라지 않으면 0, 환율이 없으면 null.
int? krwToCover(ForecastResult f, Rational? Function(LocalDate day) per100On) {
  var total = 0;
  for (final (day, yen) in shortfallSteps(f)) {
    final rate = per100On(day);
    final krw = rate == null ? null : krwToBuyJpy(yen, rate);
    if (krw == null) return null;
    total += krw;
  }
  return total;
}

ScenarioMetrics _metrics(ForecastResult f, _Rates rates, {String? focusRef}) => ScenarioMetrics(
  focus: focusOf(f, refId: focusRef),
  firstShort: f.firstShortDate,
  topUp: f.requiredTopUp,
  krw: krwToCover(f, rates.on),
  lowest: f.minEndBalance,
);

/// 다음에 낼 돈. [refId]를 주면 그 예정을(날짜가 바뀌었어도) 찾는다.
FocusPayment? focusOf(ForecastResult f, {String? refId}) {
  final events = [for (final d in f.days) ...d.events];
  final out = events.where((e) => e.signedMinor < 0);
  final e = refId != null
      ? out.where((e) => e.refId == refId).firstOrNull
      : out.where((e) => e.source == CashEventSource.tuition).firstOrNull ?? out.firstOrNull;
  if (e == null) return null;
  return FocusPayment(
    refId: e.refId,
    label: e.label,
    source: e.source,
    date: e.date,
    amount: -e.signedMinor,
    balanceAfter: f.balanceOn(e.date),
  );
}

/// [day]에 나가는 돈 중 하나(학비가 있으면 학비, 없으면 가장 큰 것).
CashEvent? mainOutflowOn(ForecastResult f, LocalDate day) {
  final out = [...?f.dayOf(day)?.events.where((e) => e.signedMinor < 0)];
  if (out.isEmpty) return null;
  final tuition = out.where((e) => e.source == CashEventSource.tuition).firstOrNull;
  if (tuition != null) return tuition;
  out.sort((a, b) => a.signedMinor.compareTo(b.signedMinor));
  return out.first;
}

ScenarioHeadline _headline(
  ScenarioInput input,
  ForecastResult adjusted,
  ScenarioMetrics b,
  ScenarioMetrics a,
  FxCondition? fx,
  _Rates rates,
  List<ConditionResult> results,
) {
  final bs = b.firstShort;
  final as = a.firstShort;
  if (as != null && (bs == null || as.isBefore(bs))) {
    final cause = mainOutflowOn(adjusted, as);
    return ShortfallAppears(
      date: as,
      deficit: -adjusted.balanceOn(as),
      cause: cause?.label,
      causeSource: cause?.source,
    );
  }
  if (as == null && bs != null) return ShortfallGone(lowest: a.lowest);
  if (as != null && bs != null && a.topUp != b.topUp) return ShortfallChanges(before: b.topUp, after: a.topUp);
  final base = rates.base;
  if (fx != null && base != null && a.krw != null && b.krw != null && a.krw != b.krw) {
    final steps = [
      for (final s in shortfallSteps(adjusted))
        if (!s.$1.isBefore(fx.from)) s,
    ];
    final cause = steps.isEmpty ? null : mainOutflowOn(adjusted, steps.first.$1);
    return KrwChanges(
      fromPer100: base,
      toPer100: fx.assumedPer100(base),
      yen: steps.fold(0, (s, x) => s + x.$2),
      before: b.krw!,
      after: a.krw!,
      cause: cause?.label,
      causeAmount: cause == null ? null : -cause.signedMinor,
    );
  }
  final bf = b.focus;
  final af = a.focus;
  if (bf != null && af != null && (bf.balanceAfter != af.balanceAfter || bf.date != af.date)) {
    return FocusChanges(focus: af, before: bf.balanceAfter, after: af.balanceAfter);
  }
  final moved = results.where((r) => r.applied && r.changes.any((c) => c.delta != 0 || c.moved)).toList();
  if (fx != null && base != null && moved.isEmpty) {
    return FxNoEffect(toPer100: fx.assumedPer100(base), enoughYen: a.topUp == 0, from: fx.from);
  }
  if (bf != null) {
    for (final r in moved) {
      final first = r.changes.map((c) => c.afterDate).reduce((x, y) => x.isBefore(y) ? x : y);
      if (!first.isAfter(bf.date)) continue;
      final net = r.net;
      final kind = switch (r.condition) {
        ShiftCondition() || PauseCondition() => net >= 0 ? LaterKind.earnMore : LaterKind.earnLess,
        IncomeCondition() =>
          net > 0
              ? LaterKind.receiveMore
              : net < 0
              ? LaterKind.receiveLess
              : LaterKind.moved,
        _ =>
          net < 0
              ? LaterKind.spendMore
              : net > 0
              ? LaterKind.spendLess
              : LaterKind.moved,
      };
      return LaterThanFocus(kind: kind, amount: net.abs(), date: first, focus: bf, focusShort: bf.balanceAfter < 0);
    }
  }
  return const NoChange();
}
