import 'local_date.dart';
import 'worktime.dart';

/// 근무허가 시간(IM01·IM02), 휴게(LB02), 가산임금(PY01·PY02), 최저임금(PY03).
///
/// 근거(2026-12-06 확인):
///  - 出入国在留管理庁 「留学」の資格外活動許可: 1주 28시간 이내(어느 요일부터 세어도),
///    학칙의 장기휴업 기간은 1일 8시간 이내, 풍속영업 불가. (IM-1·IM-2)
///  - 労働基準法 34조: 6시간 초과 45분, 8시간 초과 60분 휴게. (LB-1)
///  - 労働基準法 37조·정령·施行規則 20조: 시간외 25%, 법정휴일 35%, 심야(22~5시) 25%,
///    월 60시간 초과 시간외 50%. (LB-1·LB-2)
///  - 厚生労働省 令和8年度 地域別最低賃金 全国一覧. (PY-3)

// ─────────────────────────────────────────── 실제 달력일로 나누기

class DayMinutes {
  int actual = 0;
  int planned = 0;

  int get total => actual + planned;
}

/// 휴게를 뺀 실제 일한 구간들.
List<TimeSpan> workPieces(Shift s) {
  final pieces = <TimeSpan>[];
  var cursor = s.span.startUtcMs;
  final breaks = [...s.breaks]..sort((a, b) => a.startUtcMs.compareTo(b.startUtcMs));
  for (final b in breaks) {
    final bs = b.startUtcMs < s.span.startUtcMs ? s.span.startUtcMs : b.startUtcMs;
    final be = b.endUtcMs > s.span.endUtcMs ? s.span.endUtcMs : b.endUtcMs;
    if (bs > cursor) pieces.add(TimeSpan(cursor, bs));
    if (be > cursor) cursor = be;
  }
  if (cursor < s.span.endUtcMs) pieces.add(TimeSpan(cursor, s.span.endUtcMs));
  return pieces;
}

/// 근무 분을 도쿄 달력일별로 나눈다(자정을 넘긴 근무는 두 날로 나뉜다).
/// 실제 근무로 바뀐 예정 근무는 세지 않는다.
Map<LocalDate, DayMinutes> minutesByCalendarDay(Iterable<Shift> shifts) {
  final replaced = {
    for (final s in shifts)
      if (s.status == ShiftStatus.actual && s.replacesPlannedId != null) s.replacesPlannedId!,
  };
  final out = <LocalDate, DayMinutes>{};
  for (final s in shifts) {
    if (s.status == ShiftStatus.planned && replaced.contains(s.id)) continue;
    for (final piece in workPieces(s)) {
      var start = piece.startUtcMs;
      while (start < piece.endUtcMs) {
        final wall = TokyoWallTime.fromUtcMs(start);
        final midnight = wall.date.addDays(1).tokyoWallToUtcMs(0);
        final end = midnight < piece.endUtcMs ? midnight : piece.endUtcMs;
        final day = out.putIfAbsent(wall.date, DayMinutes.new);
        final minutes = (end - start) ~/ Duration.millisecondsPerMinute;
        if (s.status == ShiftStatus.actual) {
          day.actual += minutes;
        } else {
          day.planned += minutes;
        }
        start = end;
      }
    }
  }
  return out;
}

// ─────────────────────────────────────────── IM03 근무허가 유무

/// 자격외활동허가 상태(사용자가 고름). 모르면 null.
enum WorkPermit {
  /// 유학생 포괄허가(주 28시간).
  comprehensive,

  /// 허가 없음.
  none;

  static WorkPermit? fromCode(String? code) => switch (code) {
    'comprehensive' => comprehensive,
    'none' => none,
    _ => null,
  };
}

enum PermitStatus {
  /// 포괄허가가 있어 28시간 규칙으로 남은 시간을 계산한다.
  covered,

  /// 허가가 없으면 일할 수 없다. 남은 시간은 계산하지 않는다.
  permitNeeded,

  /// 허가 상태를 모른다. 남은 시간은 계산하지 않는다.
  unknown,
}

PermitStatus permitStatus(WorkPermit? permit) => switch (permit) {
  WorkPermit.comprehensive => PermitStatus.covered,
  WorkPermit.none => PermitStatus.permitNeeded,
  null => PermitStatus.unknown,
};

/// 남은 시간은 포괄허가가 있고 학기 중인 7일 창에서만 숫자로 준다(Q12).
int? remainingMinutes(WorkPermit? permit, PermitWindow window) =>
    permitStatus(permit) == PermitStatus.covered ? window.remaining : null;

// ─────────────────────────────────────────── IM01·IM02 근무허가 시간

const int weeklyLimitMinutes = 28 * 60;
const int vacationDailyLimitMinutes = 8 * 60;

/// 학교가 정한 장기휴업(방학) 기간. 시작·끝 날짜 포함.
class Vacation {
  const Vacation({required this.id, required this.start, required this.end, this.label = ''});

  final String id;
  final LocalDate start;
  final LocalDate end;
  final String label;

  bool contains(LocalDate d) => !d.isBefore(start) && !d.isAfter(end);
}

bool inVacation(LocalDate d, List<Vacation> vacations) => vacations.any((v) => v.contains(d));

enum PermitStage {
  ok,

  /// 28시간의 80%(22시간 24분) 이상.
  warn80,

  /// 90%(25시간 12분) 이상.
  warn90,

  /// 28시간 초과.
  over;

  static PermitStage of(int minutes) {
    if (minutes > weeklyLimitMinutes) return over;
    if (minutes * 10 >= weeklyLimitMinutes * 9) return warn90;
    if (minutes * 10 >= weeklyLimitMinutes * 8) return warn80;
    return ok;
  }
}

/// 연속 7일 창(시작·끝 포함).
class PermitWindow {
  const PermitWindow({
    required this.start,
    required this.end,
    required this.actual,
    required this.planned,
    required this.vacationDays,
  });

  final LocalDate start;
  final LocalDate end;
  final int actual;
  final int planned;

  /// 창 안의 방학 날짜 수(0~7).
  final int vacationDays;

  int get withPlanned => actual + planned;

  /// 방학과 학기가 섞인 창. 어느 기준을 쓸지 정할 수 없어 남은 시간을 만들지 않는다.
  bool get mixed => vacationDays > 0 && vacationDays < 7;

  /// 전부 방학. 28시간 대신 하루 8시간 기준을 쓴다.
  bool get allVacation => vacationDays == 7;

  /// 학기 중 창에서만 남은 시간을 계산한다. 넘었으면 음수.
  int? get remaining => vacationDays == 0 ? weeklyLimitMinutes - actual : null;

  PermitStage? get stage => vacationDays == 0 ? PermitStage.of(actual) : null;
  PermitStage? get stageWithPlanned => vacationDays == 0 ? PermitStage.of(withPlanned) : null;
}

PermitWindow windowEnding(LocalDate end, Map<LocalDate, DayMinutes> days, List<Vacation> vacations) {
  var actual = 0;
  var planned = 0;
  var vac = 0;
  for (var i = 0; i < 7; i++) {
    final d = end.addDays(-i);
    actual += days[d]?.actual ?? 0;
    planned += days[d]?.planned ?? 0;
    if (inVacation(d, vacations)) vac++;
  }
  return PermitWindow(start: end.addDays(-6), end: end, actual: actual, planned: planned, vacationDays: vac);
}

/// 방학 중 하루 8시간을 넘긴 날.
class DailyOver {
  const DailyOver(this.date, this.minutes, {required this.planned});

  final LocalDate date;

  /// 8시간을 넘긴 분.
  final int minutes;

  /// 예정 근무까지 더했을 때만 넘는 경우.
  final bool planned;
}

class PermitReport {
  const PermitReport({
    required this.current,
    required this.worst,
    required this.firstOverActual,
    required this.firstOverPlanned,
    required this.vacationOver,
  });

  /// 오늘로 끝나는 7일 창.
  final PermitWindow current;

  /// 살펴본 기간에서 예정 포함 합계가 가장 큰 학기 중 창(없으면 null).
  final PermitWindow? worst;

  /// 실제 근무만으로 28시간을 처음 넘은 창의 마지막 날.
  final LocalDate? firstOverActual;

  /// 예정 근무까지 더하면 처음 넘는 창의 마지막 날.
  final LocalDate? firstOverPlanned;
  final List<DailyOver> vacationOver;
}

/// [from]~[to](포함)로 끝나는 모든 7일 창을 본다. 어느 요일부터 세어도 28시간 이내여야
/// 하므로 월요일에 다시 세지 않는다.
PermitReport permitReport({
  required Iterable<Shift> shifts,
  required List<Vacation> vacations,
  required LocalDate today,
  required LocalDate from,
  required LocalDate to,
}) {
  final days = minutesByCalendarDay(shifts);
  PermitWindow? worst;
  LocalDate? firstActual;
  LocalDate? firstPlanned;
  for (var d = from; !d.isAfter(to); d = d.addDays(1)) {
    final w = windowEnding(d, days, vacations);
    if (w.vacationDays > 0) continue;
    if (worst == null || w.withPlanned > worst.withPlanned) worst = w;
    if (firstActual == null && w.actual > weeklyLimitMinutes) firstActual = d;
    if (firstPlanned == null && w.withPlanned > weeklyLimitMinutes) firstPlanned = d;
  }
  final over = <DailyOver>[];
  for (final e in days.entries) {
    if (e.key.isBefore(from.addDays(-6)) || e.key.isAfter(to)) continue;
    if (!inVacation(e.key, vacations)) continue;
    if (e.value.actual > vacationDailyLimitMinutes) {
      over.add(DailyOver(e.key, e.value.actual - vacationDailyLimitMinutes, planned: false));
    } else if (e.value.total > vacationDailyLimitMinutes) {
      over.add(DailyOver(e.key, e.value.total - vacationDailyLimitMinutes, planned: true));
    }
  }
  over.sort((a, b) => a.date.compareTo(b.date));
  return PermitReport(
    current: windowEnding(today, days, vacations),
    worst: worst,
    firstOverActual: firstActual,
    firstOverPlanned: firstPlanned,
    vacationOver: over,
  );
}

// ─────────────────────────────────────────── LB02 휴게

/// 법정 최소 휴게. 실근로 6시간 초과 45분, 8시간 초과 60분.
int requiredBreakMinutes(int workMinutes) {
  if (workMinutes > 8 * 60) return 60;
  if (workMinutes > 6 * 60) return 45;
  return 0;
}

/// 휴게가 법정 최소보다 짧으면 모자란 분, 아니면 0.
int breakShortfall(Shift s) {
  final need = requiredBreakMinutes(s.netMinutes);
  final gap = need - s.breakMinutes;
  return gap > 0 ? gap : 0;
}

// ─────────────────────────────────────────── PY01·PY02 가산임금

/// 1분의 임금률(%). 법정휴일은 시간외 개념 없이 35%, 심야면 60%.
/// 시간외는 25%(월 60시간을 넘은 뒤 50%), 심야는 25%를 더한다.
int minuteRate({required bool legalHoliday, required bool night, required bool overtime, required bool over60}) {
  if (legalHoliday) return night ? 160 : 135;
  var rate = 100;
  if (overtime) rate += over60 ? 50 : 25;
  if (night) rate += 25;
  return rate;
}

bool isNightMinute(int minuteOfDay) => minuteOfDay >= 22 * 60 || minuteOfDay < 5 * 60;

class ShiftPay {
  ShiftPay(this.shift);

  final Shift shift;

  /// 임금률(%)별 분.
  final Map<int, int> minutesByRate = {};
  int get minutes => minutesByRate.values.fold(0, (s, m) => s + m);
  int get premiumMinutes => minutesByRate.entries.where((e) => e.key > 100).fold(0, (s, e) => s + e.value);
  int rateMinutesSum() => minutesByRate.entries.fold(0, (s, e) => s + e.key * e.value);
}

class PayEstimate {
  const PayEstimate(this.hourlyWage, this.shifts, this.nightMinutes, this.overtimeMinutes);

  final int hourlyWage;
  final List<ShiftPay> shifts;
  final int nightMinutes;
  final int overtimeMinutes;

  int get _numerator => shifts.fold(0, (s, p) => s + p.rateMinutesSum()) * hourlyWage;

  /// 가산 포함 합계(엔). 1엔 미만은 반올림(50전 이상 올림).
  int get total => (_numerator + 3000) ~/ 6000;

  /// 가산 없이 시급 × 시간(엔 미만 내림).
  int get basic => shifts.fold(0, (s, p) => s + p.minutes) * hourlyWage ~/ 60;

  int get premium => total - basic;

  int amountFor(ShiftPay p) => (p.rateMinutesSum() * hourlyWage + 3000) ~/ 6000;
}

/// 한 근무처의 실제 근무로 가산 포함 임금을 추정한다.
///
/// 하루 8시간은 시작한 날(근무일) 기준으로 같은 근무처 안에서만 센다. 주 40시간 초과,
/// 다른 근무처와의 통산, 변형근로시간제는 계산하지 않는다. 법정휴일은 사용자가
/// 표시한 근무만 35%를 붙인다(소정휴일만으로는 붙이지 않음).
PayEstimate premiumPay({required Iterable<Shift> shifts, required int hourlyWage}) {
  final sorted = [
    for (final s in shifts)
      if (s.status == ShiftStatus.actual) s,
  ]..sort((a, b) => a.span.startUtcMs.compareTo(b.span.startUtcMs));
  final dayWorked = <LocalDate, int>{};
  final monthOvertime = <String, int>{};
  final out = <ShiftPay>[];
  var night = 0;
  var overtime = 0;
  for (final s in sorted) {
    final pay = ShiftPay(s);
    final monthKey = '${s.workDate.year}-${s.workDate.month}';
    for (final piece in workPieces(s)) {
      for (var t = piece.startUtcMs; t < piece.endUtcMs; t += Duration.millisecondsPerMinute) {
        final isNight = isNightMinute(TokyoWallTime.fromUtcMs(t).minuteOfDay);
        var isOvertime = false;
        var over60 = false;
        if (!s.legalHoliday) {
          final worked = dayWorked[s.workDate] ?? 0;
          dayWorked[s.workDate] = worked + 1;
          if (worked >= 8 * 60) {
            isOvertime = true;
            final m = (monthOvertime[monthKey] ?? 0) + 1;
            monthOvertime[monthKey] = m;
            over60 = m > 60 * 60;
          }
        }
        if (isNight) night++;
        if (isOvertime) overtime++;
        final rate = minuteRate(legalHoliday: s.legalHoliday, night: isNight, overtime: isOvertime, over60: over60);
        pay.minutesByRate[rate] = (pay.minutesByRate[rate] ?? 0) + 1;
      }
    }
    out.add(pay);
  }
  return PayEstimate(hourlyWage, out, night, overtime);
}

/// 같은 날 여러 근무처를 합쳐 8시간을 넘은 날(어느 쪽이 가산을 줄지는 판단하지 않음).
List<(LocalDate, int)> multiJobLongDays(Iterable<Shift> shifts) {
  final byDay = <LocalDate, Map<String, int>>{};
  for (final s in shifts) {
    if (s.status != ShiftStatus.actual) continue;
    final m = byDay.putIfAbsent(s.workDate, () => {});
    m[s.jobId] = (m[s.jobId] ?? 0) + s.netMinutes;
  }
  return [
    for (final e in byDay.entries)
      if (e.value.length > 1 && e.value.values.fold(0, (a, b) => a + b) > 8 * 60)
        (e.key, e.value.values.fold(0, (a, b) => a + b)),
  ]..sort((a, b) => a.$1.compareTo(b.$1));
}

// ─────────────────────────────────────────── PY03 최저임금

class MinWage {
  const MinWage(this.code, this.japanese, this.korean, this.english, this.amount, this.previous, this.effectiveIso);

  final String code;
  final String japanese;
  final String korean;
  final String english;

  /// 令和8年度 최저임금(시급, 엔).
  final int amount;

  /// 바뀌기 전 금액(발효일 전날까지).
  final int previous;
  final String effectiveIso;

  LocalDate get effective => LocalDate.parse(effectiveIso);

  /// [date]에 적용되는 최저임금. 2026년 4월 전은 확인하지 않아 null.
  int? on(LocalDate date) {
    if (!date.isBefore(effective)) return amount;
    if (!date.isBefore(LocalDate(2026, 4, 1))) return previous;
    return null;
  }

  static MinWage? byCode(String? code) {
    for (final w in minimumWages2026) {
      if (w.code == code) return w;
    }
    return null;
  }
}

/// 시급이 최저임금보다 낮으면 시간당 모자란 금액, 아니면 0. 기준을 모르면 null.
int? minimumWageShortfall({required MinWage? wage, required LocalDate date, required int hourlyWage}) {
  final minimum = wage?.on(date);
  if (minimum == null) return null;
  return hourlyWage < minimum ? minimum - hourlyWage : 0;
}

/// 厚生労働省 令和8年度 地域別最低賃金 全국一覧(괄호 안은 개정 전 금액).
const List<MinWage> minimumWages2026 = [
  MinWage('hokkaido', '北海道', '홋카이도', 'Hokkaido', 1131, 1075, '2026-10-01'),
  MinWage('aomori', '青森', '아오모리', 'Aomori', 1090, 1029, '2026-10-29'),
  MinWage('iwate', '岩手', '이와테', 'Iwate', 1090, 1031, '2026-12-01'),
  MinWage('miyagi', '宮城', '미야기', 'Miyagi', 1098, 1038, '2026-10-01'),
  MinWage('akita', '秋田', '아키타', 'Akita', 1090, 1031, '2026-10-14'),
  MinWage('yamagata', '山形', '야마가타', 'Yamagata', 1092, 1032, '2026-10-30'),
  MinWage('fukushima', '福島', '후쿠시마', 'Fukushima', 1094, 1033, '2026-10-16'),
  MinWage('ibaraki', '茨城', '이바라키', 'Ibaraki', 1136, 1074, '2026-10-18'),
  MinWage('tochigi', '栃木', '도치기', 'Tochigi', 1125, 1068, '2026-10-01'),
  MinWage('gunma', '群馬', '군마', 'Gunma', 1120, 1063, '2026-10-03'),
  MinWage('saitama', '埼玉', '사이타마', 'Saitama', 1196, 1141, '2026-10-01'),
  MinWage('chiba', '千葉', '지바', 'Chiba', 1195, 1140, '2026-10-01'),
  MinWage('tokyo', '東京', '도쿄', 'Tokyo', 1280, 1226, '2026-10-01'),
  MinWage('kanagawa', '神奈川', '가나가와', 'Kanagawa', 1279, 1225, '2026-10-01'),
  MinWage('niigata', '新潟', '니가타', 'Niigata', 1108, 1050, '2026-10-01'),
  MinWage('toyama', '富山', '도야마', 'Toyama', 1119, 1062, '2026-10-01'),
  MinWage('ishikawa', '石川', '이시카와', 'Ishikawa', 1113, 1054, '2026-10-03'),
  MinWage('fukui', '福井', '후쿠이', 'Fukui', 1112, 1053, '2026-10-04'),
  MinWage('yamanashi', '山梨', '야마나시', 'Yamanashi', 1113, 1052, '2026-11-01'),
  MinWage('nagano', '長野', '나가노', 'Nagano', 1117, 1061, '2026-10-02'),
  MinWage('gifu', '岐阜', '기후', 'Gifu', 1121, 1065, '2026-10-01'),
  MinWage('shizuoka', '静岡', '시즈오카', 'Shizuoka', 1154, 1097, '2026-10-15'),
  MinWage('aichi', '愛知', '아이치', 'Aichi', 1195, 1140, '2026-10-01'),
  MinWage('mie', '三重', '미에', 'Mie', 1143, 1087, '2026-10-01'),
  MinWage('shiga', '滋賀', '시가', 'Shiga', 1136, 1080, '2026-10-03'),
  MinWage('kyoto', '京都', '교토', 'Kyoto', 1180, 1122, '2026-11-16'),
  MinWage('osaka', '大阪', '오사카', 'Osaka', 1231, 1177, '2026-10-01'),
  MinWage('hyogo', '兵庫', '효고', 'Hyogo', 1172, 1116, '2026-10-01'),
  MinWage('nara', '奈良', '나라', 'Nara', 1107, 1051, '2026-10-04'),
  MinWage('wakayama', '和歌山', '와카야마', 'Wakayama', 1101, 1045, '2026-10-03'),
  MinWage('tottori', '鳥取', '돗토리', 'Tottori', 1090, 1030, '2026-10-03'),
  MinWage('shimane', '島根', '시마네', 'Shimane', 1092, 1033, '2026-10-10'),
  MinWage('okayama', '岡山', '오카야마', 'Okayama', 1104, 1047, '2026-10-02'),
  MinWage('hiroshima', '広島', '히로시마', 'Hiroshima', 1141, 1085, '2026-10-11'),
  MinWage('yamaguchi', '山口', '야마구치', 'Yamaguchi', 1101, 1043, '2026-10-08'),
  MinWage('tokushima', '徳島', '도쿠시마', 'Tokushima', 1103, 1046, '2026-11-01'),
  MinWage('kagawa', '香川', '가가와', 'Kagawa', 1092, 1036, '2026-10-01'),
  MinWage('ehime', '愛媛', '에히메', 'Ehime', 1093, 1033, '2026-11-01'),
  MinWage('kochi', '高知', '고치', 'Kochi', 1086, 1023, '2026-10-29'),
  MinWage('fukuoka', '福岡', '후쿠오카', 'Fukuoka', 1114, 1057, '2026-10-04'),
  MinWage('saga', '佐賀', '사가', 'Saga', 1095, 1030, '2026-11-15'),
  MinWage('nagasaki', '長崎', '나가사키', 'Nagasaki', 1087, 1031, '2026-11-02'),
  MinWage('kumamoto', '熊本', '구마모토', 'Kumamoto', 1092, 1034, '2026-12-01'),
  MinWage('oita', '大分', '오이타', 'Oita', 1096, 1035, '2026-11-01'),
  MinWage('miyazaki', '宮崎', '미야자키', 'Miyazaki', 1085, 1023, '2026-10-24'),
  MinWage('kagoshima', '鹿児島', '가고시마', 'Kagoshima', 1090, 1026, '2026-10-25'),
  MinWage('okinawa', '沖縄', '오키나와', 'Okinawa', 1086, 1023, '2026-12-02'),
];
