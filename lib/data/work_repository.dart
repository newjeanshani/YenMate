import '../domain/clock.dart';
import '../domain/local_date.dart';
import '../domain/money.dart';
import '../domain/work_rules.dart';
import '../domain/worktime.dart';
import '../i18n/i18n.dart';
import 'database.dart';
import 'ledger_repository.dart';

class Job {
  const Job({required this.id, required this.name, this.hourlyWage, this.payDay, this.active = true, this.prefecture});

  final String id;
  final String name;

  /// 일하는 곳의 도도부현 코드(최저임금 비교용). 모르면 null.
  final String? prefecture;

  /// 시급(엔). 모르면 null.
  final int? hourlyWage;

  /// 매월 급여일(1~31). 모르면 null.
  final int? payDay;
  final bool active;
}

sealed class ShiftSaveResult {
  const ShiftSaveResult();
}

final class ShiftSaved extends ShiftSaveResult {
  const ShiftSaved(this.shiftId, {this.duplicate = false});

  final String shiftId;
  final bool duplicate;
}

final class ShiftRejected extends ShiftSaveResult {
  const ShiftRejected(this.errors);

  final List<String> errors;
}

/// 실제 근무끼리 겹침. 저장 전에 원본을 고치도록 양쪽 일정을 보여준다.
final class ShiftOverlaps extends ShiftSaveResult {
  const ShiftOverlaps(this.conflicts);

  final List<ShiftConflict> conflicts;
}

class WorkRepository {
  WorkRepository(this.db, {required this.clock});

  final AppDatabase db;
  final Clock clock;

  Future<PostResult> addJob({
    required String name,
    int? hourlyWage,
    int? payDay,
    String? prefecture,
    required String key,
  }) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return PostInvalid([tr('근무처 이름을 입력해 주세요')]);
    if (hourlyWage != null && (hourlyWage <= 0 || hourlyWage > 100000)) {
      return PostInvalid([tr('시급을 다시 확인해 주세요')]);
    }
    if (payDay != null && (payDay < 1 || payDay > 31)) {
      return PostInvalid([tr('급여일은 1~31일이에요')]);
    }
    return db.transaction(() async {
      final existing = await db.queryOne('SELECT id FROM job WHERE creation_key = ?', [key]);
      if (existing != null) return Posted(existing.read<String>('id'), duplicate: true);
      final id = newId();
      await db.exec(
        'INSERT INTO job (id, name, hourly_wage_minor, pay_day, active, creation_key, created_at, prefecture) '
        'VALUES (?, ?, ?, ?, 1, ?, ?, ?)',
        [id, trimmed, hourlyWage, payDay, key, clock.nowMs(), prefecture],
      );
      return Posted(id);
    });
  }

  /// 근무처 정보 고치기(이름·시급·급여일·지역).
  Future<PostResult> updateJob(
    String id, {
    required String name,
    int? hourlyWage,
    int? payDay,
    String? prefecture,
  }) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return PostInvalid([tr('근무처 이름을 입력해 주세요')]);
    if (hourlyWage != null && (hourlyWage <= 0 || hourlyWage > 100000)) {
      return PostInvalid([tr('시급을 다시 확인해 주세요')]);
    }
    if (payDay != null && (payDay < 1 || payDay > 31)) {
      return PostInvalid([tr('급여일은 1~31일이에요')]);
    }
    await db.exec('UPDATE job SET name = ?, hourly_wage_minor = ?, pay_day = ?, prefecture = ? WHERE id = ?', [
      trimmed,
      hourlyWage,
      payDay,
      prefecture,
      id,
    ]);
    return Posted(id);
  }

  // ---------------------------------------------------------------- 방학

  Future<PostResult> addVacation({required LocalDate start, required LocalDate end, String label = ''}) async {
    if (end.isBefore(start)) return PostInvalid([tr('끝나는 날이 시작하는 날보다 빨라요')]);
    if (end.daysSince(start) > 120) return PostInvalid([tr('방학은 120일까지만 넣을 수 있어요')]);
    final id = newId();
    await db.exec('INSERT INTO vacation (id, start_date, end_date, label, created_at) VALUES (?, ?, ?, ?, ?)', [
      id,
      start.toIso(),
      end.toIso(),
      label.trim(),
      clock.nowMs(),
    ]);
    return Posted(id);
  }

  Future<void> deleteVacation(String id) => db.exec('DELETE FROM vacation WHERE id = ?', [id]);

  Future<List<Vacation>> vacations() async {
    final rows = await db.query('SELECT id, start_date, end_date, label FROM vacation ORDER BY start_date');
    return [
      for (final r in rows)
        Vacation(
          id: r.read<String>('id'),
          start: LocalDate.parse(r.read<String>('start_date')),
          end: LocalDate.parse(r.read<String>('end_date')),
          label: r.read<String>('label'),
        ),
    ];
  }

  Future<List<Job>> jobs() async {
    final rows = await db.query(
      'SELECT id, name, hourly_wage_minor, pay_day, active, prefecture FROM job ORDER BY created_at',
    );
    return [
      for (final r in rows)
        Job(
          id: r.read<String>('id'),
          name: r.read<String>('name'),
          hourlyWage: r.readNullable<int>('hourly_wage_minor'),
          payDay: r.readNullable<int>('pay_day'),
          active: r.read<int>('active') == 1,
          prefecture: r.readNullable<String>('prefecture'),
        ),
    ];
  }

  /// 근무 저장. 시각은 도쿄 벽시계 분(종료가 시작보다 작거나 같으면 다음날로 본다).
  Future<ShiftSaveResult> saveShift({
    required String jobId,
    required ShiftStatus status,
    required LocalDate workDate,
    required int startMinute,
    required int endMinute,
    List<(int, int)> breaks = const [],
    String? replacesPlannedId,
    String memo = '',
    bool legalHoliday = false,
    required String key,
  }) async {
    final endAdj = endMinute <= startMinute ? endMinute + 24 * 60 : endMinute;
    final span = TimeSpan(workDate.tokyoWallToUtcMs(startMinute), workDate.tokyoWallToUtcMs(endAdj));
    final breakSpans = [
      for (final (s, e) in breaks)
        () {
          // 휴게 시각이 근무 시작보다 이르면 다음날 시각으로 본다.
          final bs = s < startMinute ? s + 24 * 60 : s;
          var be = e < startMinute ? e + 24 * 60 : e;
          if (be <= bs) be += 24 * 60;
          return TimeSpan(workDate.tokyoWallToUtcMs(bs), workDate.tokyoWallToUtcMs(be));
        }(),
    ];
    final errors = validateShiftShape(span, breakSpans);
    if (errors.isNotEmpty) return ShiftRejected(errors);
    if (span.minutes - breakSpans.fold(0, (s, b) => s + b.minutes) <= 0) {
      return ShiftRejected([tr('쉬는 시간을 빼면 일한 시간이 없어요')]);
    }

    return db.transaction(() async {
      final existing = await db.queryOne('SELECT id FROM shift WHERE creation_key = ?', [key]);
      if (existing != null) return ShiftSaved(existing.read<String>('id'), duplicate: true);
      final job = await db.queryOne('SELECT id FROM job WHERE id = ?', [jobId]);
      if (job == null) return ShiftRejected([tr('근무처를 먼저 골라 주세요')]);
      if (replacesPlannedId != null) {
        final planned = await db.queryOne("SELECT id FROM shift WHERE id = ? AND status = 'planned'", [
          replacesPlannedId,
        ]);
        if (planned == null) return ShiftRejected([tr('바꿀 예정 근무가 없어요')]);
        final replaced = await db.queryOne('SELECT id FROM shift WHERE replaces_planned = ?', [replacesPlannedId]);
        if (replaced != null) return ShiftRejected([tr('이미 실제로 일한 근무로 바꾼 예정이에요')]);
      }
      if (status == ShiftStatus.actual) {
        final nearby = await _shiftsWhere('start_utc < ? AND end_utc > ?', [span.endUtcMs, span.startUtcMs]);
        final conflicts = findActualConflicts(span, nearby);
        if (conflicts.isNotEmpty) return ShiftOverlaps(conflicts);
      }
      final id = newId();
      await db.exec(
        'INSERT INTO shift (id, job_id, status, work_date, start_utc, end_utc, zone, replaces_planned, memo, creation_key, created_at, legal_holiday) '
        "VALUES (?, ?, ?, ?, ?, ?, 'Asia/Tokyo', ?, ?, ?, ?, ?)",
        [
          id,
          jobId,
          status.code,
          workDate.toIso(),
          span.startUtcMs,
          span.endUtcMs,
          replacesPlannedId,
          memo.trim(),
          key,
          clock.nowMs(),
          legalHoliday ? 1 : 0,
        ],
      );
      for (final b in breakSpans) {
        await db.exec('INSERT INTO break_period (id, shift_id, start_utc, end_utc) VALUES (?, ?, ?, ?)', [
          newId(),
          id,
          b.startUtcMs,
          b.endUtcMs,
        ]);
      }
      return ShiftSaved(id);
    });
  }

  /// 예정 근무를 같은 시각의 실제 근무로 확정한다(예정은 중복 집계에서 빠짐).
  Future<ShiftSaveResult> confirmPlanned(String plannedId, {required String key}) async {
    final rows = await _shiftsWhere("id = ? AND status = 'planned'", [plannedId]);
    if (rows.isEmpty) return ShiftRejected([tr('예정 근무를 찾을 수 없어요')]);
    final p = rows.first;
    final start = TokyoWallTime.fromUtcMs(p.span.startUtcMs);
    final startMinute = p.workDate == start.date ? start.minuteOfDay : start.minuteOfDay + 24 * 60;
    final endMinute = startMinute + p.span.minutes;
    int wall(int utcMs) {
      final t = TokyoWallTime.fromUtcMs(utcMs);
      return t.date == p.workDate ? t.minuteOfDay : t.minuteOfDay + 24 * 60;
    }

    return saveShift(
      jobId: p.jobId,
      status: ShiftStatus.actual,
      workDate: p.workDate,
      startMinute: startMinute,
      endMinute: endMinute,
      breaks: [for (final b in p.breaks) (wall(b.startUtcMs), wall(b.endUtcMs))],
      replacesPlannedId: p.id,
      memo: p.memo,
      legalHoliday: p.legalHoliday,
      key: key,
    );
  }

  Future<void> deleteShift(String id) => db.transaction(() async {
    await db.exec('DELETE FROM break_period WHERE shift_id = ?', [id]);
    await db.exec('DELETE FROM shift WHERE id = ?', [id]);
  });

  /// 근로일 [from, toExclusive)의 근무.
  Future<List<Shift>> shiftsBetween(LocalDate from, LocalDate toExclusive) =>
      _shiftsWhere('work_date >= ? AND work_date < ?', [from.toIso(), toExclusive.toIso()]);

  Future<List<Shift>> _shiftsWhere(String where, List<Object?> args) async {
    final rows = await db.query(
      'SELECT id, job_id, status, work_date, start_utc, end_utc, replaces_planned, memo, legal_holiday '
      'FROM shift WHERE $where ORDER BY start_utc',
      args,
    );
    if (rows.isEmpty) return const [];
    final ids = [for (final r in rows) r.read<String>('id')];
    final breakRows = await db.query(
      'SELECT shift_id, start_utc, end_utc FROM break_period WHERE shift_id IN '
      '(${List.filled(ids.length, '?').join(',')}) ORDER BY start_utc',
      ids,
    );
    final breaks = <String, List<TimeSpan>>{};
    for (final b in breakRows) {
      breaks
          .putIfAbsent(b.read<String>('shift_id'), () => [])
          .add(TimeSpan(b.read<int>('start_utc'), b.read<int>('end_utc')));
    }
    return [
      for (final r in rows)
        Shift(
          id: r.read<String>('id'),
          jobId: r.read<String>('job_id'),
          status: ShiftStatus.fromCode(r.read<String>('status')),
          workDate: LocalDate.parse(r.read<String>('work_date')),
          span: TimeSpan(r.read<int>('start_utc'), r.read<int>('end_utc')),
          breaks: breaks[r.read<String>('id')] ?? const [],
          replacesPlannedId: r.readNullable<String>('replaces_planned'),
          memo: r.read<String>('memo'),
          legalHoliday: r.read<int>('legal_holiday') == 1,
        ),
    ];
  }

  /// 기간 근무로 만든 기본급 참고액(시급이 없으면 null). 수당·공제 미반영.
  Future<int?> basicPayFor(String jobId, LocalDate from, LocalDate toExclusive) async {
    final job = (await jobs()).where((j) => j.id == jobId).firstOrNull;
    if (job?.hourlyWage == null) return null;
    final summary = WorkWindowSummary(from, toExclusive, await shiftsBetween(from, toExclusive));
    final minutes = summary.byJob[jobId];
    if (minutes == null) return 0;
    return basicPayEstimate(minutes: minutes.actual + minutes.planned, hourlyWage: job!.hourlyWage!);
  }
}

String formatWage(int? wage) => wage == null ? tr('시급 없음') : tr('시급 {wage}', {'wage': formatMoney(wage, Currency.jpy)});
