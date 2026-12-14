// 근무 기록(야간·휴게·충돌·예정 확정)을 실제 SQLite 위에서 확인한다.
import 'package:flutter_test/flutter_test.dart';
import 'package:yenmate/data/ledger_repository.dart';
import 'package:yenmate/data/work_repository.dart';
import 'package:yenmate/domain/local_date.dart';
import 'package:yenmate/domain/worktime.dart';

import '../support/harness.dart';

void main() {
  final monday = LocalDate(2027, 4, 19);
  late Harness h;
  setUp(() => h = Harness.memory(today: monday));
  tearDown(() => h.close());

  Future<String> job(String name, {int? wage, int? payDay}) async =>
      (await h.work.addJob(name: name, hourlyWage: wage, payDay: payDay, key: h.key('job')) as Posted).entryId;

  Future<WorkWindowSummary> week() async =>
      WorkWindowSummary(monday, monday.addDays(7), await h.work.shiftsBetween(monday, monday.addDays(7)));

  test('Q10 23:00~02:00, 휴게 00:30~01:00 → 150분, 근로일은 시작일', () async {
    final cafe = await job('카페', wage: 1200);
    final r = await h.work.saveShift(
      jobId: cafe,
      status: ShiftStatus.actual,
      workDate: monday,
      startMinute: 23 * 60,
      endMinute: 2 * 60,
      breaks: const [(30, 60)],
      key: 'night',
    );
    expect(r, isA<ShiftSaved>());
    final shift = (await h.work.shiftsBetween(monday, monday.addDays(1))).single;
    expect(shift.netMinutes, 150);
    expect(shift.workDate, monday);
    final end = TokyoWallTime.fromUtcMs(shift.span.endUtcMs);
    expect(end.date, monday.addDays(1), reason: '끝나는 시각은 다음날 02:00');
    expect(formatClock(end.minuteOfDay + 24 * 60), '다음날 02:00');
    expect(await h.work.basicPayFor(cafe, monday, monday.addDays(7)), 3000, reason: '150분 × 1,200엔');
  });

  test('Q11 다른 근무처라도 10–14와 13–16은 60분 충돌, 14:00 시작은 허용', () async {
    final a = await job('A');
    final b = await job('B');
    await h.work.saveShift(
      jobId: a,
      status: ShiftStatus.actual,
      workDate: monday,
      startMinute: 600,
      endMinute: 840,
      key: 'a',
    );
    final clash = await h.work.saveShift(
      jobId: b,
      status: ShiftStatus.actual,
      workDate: monday,
      startMinute: 780,
      endMinute: 960,
      key: 'b',
    );
    expect(clash, isA<ShiftOverlaps>());
    expect((clash as ShiftOverlaps).conflicts.single.minutes, 60);
    final adjacent = await h.work.saveShift(
      jobId: b,
      status: ShiftStatus.actual,
      workDate: monday,
      startMinute: 840,
      endMinute: 960,
      key: 'c',
    );
    expect(adjacent, isA<ShiftSaved>());
    expect((await week()).actualMinutes, 240 + 120);
  });

  test('예정 근무를 실제로 확정하면 한 번만 집계되고, 두 번 확정할 수 없다', () async {
    final cafe = await job('카페', wage: 1100, payDay: 25);
    final planned = await h.work.saveShift(
      jobId: cafe,
      status: ShiftStatus.planned,
      workDate: monday.addDays(1),
      startMinute: 600,
      endMinute: 840,
      breaks: const [(720, 750)],
      key: 'plan',
    ) as ShiftSaved;
    var summary = await week();
    expect(summary.plannedMinutes, 210);
    expect(summary.actualMinutes, 0);

    final confirmed = await h.work.confirmPlanned(planned.shiftId, key: 'confirm:${planned.shiftId}');
    expect(confirmed, isA<ShiftSaved>());
    summary = await week();
    expect(summary.actualMinutes, 210);
    expect(summary.plannedMinutes, 0, reason: '확정된 예정은 빠진다');

    final sameKey = await h.work.confirmPlanned(planned.shiftId, key: 'confirm:${planned.shiftId}');
    expect((sameKey as ShiftSaved).duplicate, isTrue);
    final otherKey = await h.work.confirmPlanned(planned.shiftId, key: 'confirm-again');
    expect(otherKey, isA<ShiftRejected>());
    expect((await week()).actualMinutes, 210);
  });

  test('잘못된 휴게·시급·급여일은 저장 전에 막는다', () async {
    final cafe = await job('카페');
    final r = await h.work.saveShift(
      jobId: cafe,
      status: ShiftStatus.actual,
      workDate: monday,
      startMinute: 600,
      endMinute: 840,
      breaks: const [(500, 620)],
      key: 'bad',
    );
    expect(r, isA<ShiftRejected>());
    expect(await h.work.addJob(name: '편의점', hourlyWage: 0, key: 'w0'), isA<PostInvalid>());
    expect(await h.work.addJob(name: '편의점', payDay: 32, key: 'p32'), isA<PostInvalid>());
    expect(await h.work.addJob(name: '  ', key: 'blank'), isA<PostInvalid>());
    expect(await h.work.shiftsBetween(monday, monday.addDays(7)), isEmpty);
  });

  test('같은 키로 다시 저장하면 근무가 한 번만 남는다', () async {
    final cafe = await job('카페');
    Future<ShiftSaveResult> save() => h.work.saveShift(
      jobId: cafe,
      status: ShiftStatus.actual,
      workDate: monday,
      startMinute: 600,
      endMinute: 700,
      key: 'once',
    );
    expect(await save(), isA<ShiftSaved>());
    expect(((await save()) as ShiftSaved).duplicate, isTrue);
    expect((await h.work.shiftsBetween(monday, monday.addDays(1))).length, 1);
  });
}
