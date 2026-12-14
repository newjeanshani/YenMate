import '../i18n/i18n.dart';
import 'local_date.dart';
import 'rational.dart';

enum ShiftStatus {
  actual('actual', '실제'),
  planned('planned', '예정');

  const ShiftStatus(this.code, this.koLabel);

  final String code;
  final String koLabel;
  String get label => tr(koLabel);

  static ShiftStatus fromCode(String code) =>
      values.firstWhere((s) => s.code == code, orElse: () => throw ArgumentError(code));
}

/// [start, end) 반열린 구간, UTC epoch 밀리초.
class TimeSpan {
  const TimeSpan(this.startUtcMs, this.endUtcMs);

  final int startUtcMs;
  final int endUtcMs;

  int get minutes => (endUtcMs - startUtcMs) ~/ Duration.millisecondsPerMinute;

  int overlapMinutes(TimeSpan o) {
    final s = startUtcMs > o.startUtcMs ? startUtcMs : o.startUtcMs;
    final e = endUtcMs < o.endUtcMs ? endUtcMs : o.endUtcMs;
    return e > s ? (e - s) ~/ Duration.millisecondsPerMinute : 0;
  }
}

class Shift {
  const Shift({
    required this.id,
    required this.jobId,
    required this.status,
    required this.workDate,
    required this.span,
    this.breaks = const [],
    this.replacesPlannedId,
    this.memo = '',
    this.legalHoliday = false,
  });

  final String id;
  final String jobId;
  final ShiftStatus status;

  /// 근로일(도쿄 기준 시작일). 자정을 넘겨도 바뀌지 않는다.
  final LocalDate workDate;
  final TimeSpan span;
  final List<TimeSpan> breaks;
  final String? replacesPlannedId;
  final String memo;

  /// 사용자가 '법정휴일 근무'로 표시한 근무(35% 가산). 소정휴일과 다르다.
  final bool legalHoliday;

  int get breakMinutes => breaks.fold(0, (s, b) => s + b.minutes);

  /// 실근로 분 = 근무 구간 − 휴게 구간.
  int get netMinutes => span.minutes - breakMinutes;
}

/// 저장 전 근무 검증: 종료>시작, 휴게는 근무 안쪽, 휴게끼리 겹침 금지.
List<String> validateShiftShape(TimeSpan span, List<TimeSpan> breaks) {
  final errors = <String>[];
  if (span.endUtcMs <= span.startUtcMs) {
    errors.add(tr('종료 시각이 시작 시각보다 늦어야 해요'));
    return errors;
  }
  if (span.minutes > 24 * 60) errors.add(tr('한 번의 근무는 24시간을 넘을 수 없어요'));
  final sorted = [...breaks]..sort((a, b) => a.startUtcMs.compareTo(b.startUtcMs));
  for (var i = 0; i < sorted.length; i++) {
    final b = sorted[i];
    if (b.endUtcMs <= b.startUtcMs) {
      errors.add(tr('휴게 종료가 휴게 시작보다 늦어야 해요'));
    } else if (b.startUtcMs < span.startUtcMs || b.endUtcMs > span.endUtcMs) {
      errors.add(tr('휴게 시간은 근무 시간 안에 있어야 해요'));
    }
    if (i > 0 && sorted[i - 1].endUtcMs > b.startUtcMs) {
      errors.add(tr('휴게 구간끼리 겹쳐요'));
    }
  }
  return errors;
}

class ShiftConflict {
  const ShiftConflict(this.other, this.minutes);

  final Shift other;
  final int minutes;
}

/// 실제 근무끼리 겹치는 시간(Q11). 끝과 시작이 같은 인접 구간은 허용한다.
List<ShiftConflict> findActualConflicts(TimeSpan candidate, Iterable<Shift> existing, {String? ignoreId}) {
  return [
    for (final s in existing)
      if (s.status == ShiftStatus.actual && s.id != ignoreId)
        if (candidate.overlapMinutes(s.span) > 0) ShiftConflict(s, candidate.overlapMinutes(s.span)),
  ];
}

class JobMinutes {
  JobMinutes(this.jobId);

  final String jobId;
  int actual = 0;
  int planned = 0;
}

/// 달력일 창 [from, toExclusive)의 근무처별 실제/예정 분.
/// 실제 근무로 대체된 예정은 중복으로 세지 않는다.
class WorkWindowSummary {
  WorkWindowSummary(this.from, this.toExclusive, Iterable<Shift> shifts) {
    final replaced = {
      for (final s in shifts)
        if (s.status == ShiftStatus.actual && s.replacesPlannedId != null) s.replacesPlannedId!,
    };
    for (final s in shifts) {
      if (s.workDate.isBefore(from) || !s.workDate.isBefore(toExclusive)) continue;
      final jm = byJob.putIfAbsent(s.jobId, () => JobMinutes(s.jobId));
      if (s.status == ShiftStatus.actual) {
        jm.actual += s.netMinutes;
      } else if (!replaced.contains(s.id)) {
        jm.planned += s.netMinutes;
      }
    }
  }

  final LocalDate from;
  final LocalDate toExclusive;
  final Map<String, JobMinutes> byJob = {};

  int get actualMinutes => byJob.values.fold(0, (s, j) => s + j.actual);
  int get plannedMinutes => byJob.values.fold(0, (s, j) => s + j.planned);
}

/// 기본급 참고액 = 시급 × 분 / 60 (엔 미만 내림). 수당·가산·공제는 포함하지 않는다.
int basicPayEstimate({required int minutes, required int hourlyWage}) =>
    (Rational.of(minutes * hourlyWage, 60)).floor().toInt();

/// 근무한 날의 기본급이 들어오는 날. 말일에 마감하고 다음 달 [payDay]일에 준다고 본다
/// (그 달에 없는 날이면 말일). 예정의 '기록된 근무로 기본급 채우기'도 같은 규칙으로
/// 급여일이 속한 달의 전달 근무를 센다.
LocalDate payDateFor(LocalDate workDate, int payDay) {
  final next = workDate.firstOfMonth.addMonthsClamped(1);
  final last = LocalDate.daysInMonth(next.year, next.month);
  return LocalDate(next.year, next.month, payDay > last ? last : payDay);
}

/// "22시간 24분" 형식.
String formatMinutes(int minutes) {
  final h = minutes ~/ 60;
  final m = minutes % 60;
  if (h == 0) return tr('{m}분', {'m': m});
  if (m == 0) return tr('{h}시간', {'h': h});
  return tr('{h}시간 {m}분', {'h': h, 'm': m});
}

/// "09:30" 또는 24시 이후 "다음날 01:00".
String formatClock(int minuteOfDay) {
  final next = minuteOfDay >= 24 * 60;
  final m = minuteOfDay % (24 * 60);
  final text = '${(m ~/ 60).toString().padLeft(2, '0')}:${(m % 60).toString().padLeft(2, '0')}';
  return next ? tr('다음날 {time}', {'time': text}) : text;
}
