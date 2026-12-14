// 근무허가 시간·휴게·가산임금·최저임금 테스트. 기대값은 명세 Q13~Q24와 공식 자료에서
// 손으로 옮겼다.
import 'package:flutter_test/flutter_test.dart';
import 'package:yenmate/domain/local_date.dart';
import 'package:yenmate/domain/work_rules.dart';
import 'package:yenmate/domain/worktime.dart';

var _seq = 0;

/// 도쿄 벽시계 분으로 근무를 만든다(종료가 시작보다 작으면 다음날).
Shift shift(
  LocalDate day,
  int startMinute,
  int endMinute, {
  String job = 'A',
  ShiftStatus status = ShiftStatus.actual,
  List<(int, int)> breaks = const [],
  bool legalHoliday = false,
}) {
  final end = endMinute <= startMinute ? endMinute + 24 * 60 : endMinute;
  return Shift(
    id: 's${_seq++}',
    jobId: job,
    status: status,
    workDate: day,
    span: TimeSpan(day.tokyoWallToUtcMs(startMinute), day.tokyoWallToUtcMs(end)),
    breaks: [for (final (s, e) in breaks) TimeSpan(day.tokyoWallToUtcMs(s), day.tokyoWallToUtcMs(e))],
    legalHoliday: legalHoliday,
  );
}

int h(int hours, [int minutes = 0]) => hours * 60 + minutes;

void main() {
  final mon = LocalDate(2026, 11, 2); // 월요일

  group('IM01 연속 7일 28시간', () {
    test('Q13 A 20시간 + B 8시간 = 1,680분은 초과 아님, 1분 더하면 초과·그날 반환', () {
      final shifts = [
        for (var i = 0; i < 5; i++) shift(mon.addDays(i), h(9), h(13)), // A 4h × 5 = 20h
        shift(mon.addDays(5), h(10), h(18), job: 'B'), // B 8h
      ];
      final r = permitReport(shifts: shifts, vacations: const [], today: mon.addDays(6), from: mon, to: mon.addDays(6));
      expect(r.current.actual, 1680);
      expect(r.current.remaining, 0);
      expect(r.firstOverActual, isNull);
      final plus = [...shifts, shift(mon.addDays(6), h(10), h(10, 1))];
      final r2 = permitReport(shifts: plus, vacations: const [], today: mon.addDays(6), from: mon, to: mon.addDays(6));
      expect(r2.current.actual, 1681);
      expect(r2.current.remaining, -1);
      expect(r2.current.stage, PermitStage.over);
      expect(r2.firstOverActual, mon.addDays(6));
    });

    test('Q14 금~일 6시간씩, 다음 월·화 6시간씩 → 월요일에 다시 세지 않음, 금~목 30시간·2시간 초과', () {
      final fri = mon.addDays(4);
      final shifts = [for (var i = 0; i < 5; i++) shift(fri.addDays(i), h(9), h(15))];
      final thu = fri.addDays(6);
      final r = permitReport(shifts: shifts, vacations: const [], today: thu, from: fri, to: thu);
      expect(r.current.start, fri);
      expect(r.current.actual, h(30));
      expect(r.current.remaining, -h(2));
      expect(r.firstOverActual, fri.addDays(4), reason: '화요일로 끝나는 창에서 처음 30시간');
    });

    test('Q15 22시간 24분 → 80%, 25시간 12분 → 90%, 예정 포함 29시간 → 예정만 초과', () {
      expect(PermitStage.of(h(22, 23)), PermitStage.ok);
      expect(PermitStage.of(h(22, 24)), PermitStage.warn80);
      expect(PermitStage.of(h(25, 11)), PermitStage.warn80);
      expect(PermitStage.of(h(25, 12)), PermitStage.warn90);
      expect(PermitStage.of(h(28)), PermitStage.warn90);
      final shifts = [
        for (var i = 0; i < 4; i++) shift(mon.addDays(i), h(9), h(15, 18)), // 6h18m × 4 = 25h12m
        shift(mon.addDays(5), h(9), h(12, 48), status: ShiftStatus.planned), // 3h48m 예정
      ];
      final r = permitReport(shifts: shifts, vacations: const [], today: mon.addDays(6), from: mon, to: mon.addDays(6));
      expect(r.current.actual, h(25, 12));
      expect(r.current.stage, PermitStage.warn90);
      expect(r.current.withPlanned, h(29));
      expect(r.current.stageWithPlanned, PermitStage.over);
      expect(r.firstOverActual, isNull, reason: '실적만으로는 넘지 않았다');
      expect(r.firstOverPlanned, mon.addDays(5), reason: '예정 근무가 있는 토요일로 끝나는 창부터 29시간');
    });

    test('자정을 넘긴 근무는 실제 날짜로 나눠 센다', () {
      final days = minutesByCalendarDay([shift(mon, h(22), h(2))]);
      expect(days[mon]!.actual, 120);
      expect(days[mon.addDays(1)]!.actual, 120);
    });

    test('실제로 바뀐 예정 근무는 두 번 세지 않는다', () {
      final planned = shift(mon, h(9), h(13), status: ShiftStatus.planned);
      final actual = Shift(
        id: 'act',
        jobId: 'A',
        status: ShiftStatus.actual,
        workDate: mon,
        span: planned.span,
        replacesPlannedId: planned.id,
      );
      final days = minutesByCalendarDay([planned, actual]);
      expect(days[mon]!.actual, 240);
      expect(days[mon]!.planned, 0);
    });
  });

  test('Q12 허가 없음 → 허가 필요, 허가 모름 → 미확인, 둘 다 남은 시간 null', () {
    final w = permitReport(
      shifts: [shift(mon, h(9), h(13))],
      vacations: const [],
      today: mon,
      from: mon,
      to: mon,
    ).current;
    expect(permitStatus(WorkPermit.none), PermitStatus.permitNeeded);
    expect(permitStatus(null), PermitStatus.unknown);
    expect(remainingMinutes(WorkPermit.none, w), isNull);
    expect(remainingMinutes(null, w), isNull);
    expect(remainingMinutes(WorkPermit.comprehensive, w), h(24));
  });

  group('IM02 방학 중 하루 8시간', () {
    final summer = Vacation(id: 'v', start: LocalDate(2026, 8, 1), end: LocalDate(2026, 9, 20));

    test('Q16 방학 중 480분은 상한 도달, 481분은 1분 초과', () {
      final d = LocalDate(2026, 8, 10);
      final ok = permitReport(shifts: [shift(d, h(9), h(17))], vacations: [summer], today: d, from: d, to: d);
      expect(ok.vacationOver, isEmpty);
      final over = permitReport(shifts: [shift(d, h(9), h(17, 1))], vacations: [summer], today: d, from: d, to: d);
      expect(over.vacationOver.single.minutes, 1);
      expect(over.vacationOver.single.date, d);
    });

    test('방학 중에는 주 28시간을 넘어도 28시간 초과로 보지 않음', () {
      final d = LocalDate(2026, 8, 10);
      final shifts = [for (var i = 0; i < 5; i++) shift(d.addDays(i), h(9), h(16))]; // 35h
      final r = permitReport(shifts: shifts, vacations: [summer], today: d.addDays(6), from: d, to: d.addDays(6));
      expect(r.current.allVacation, isTrue);
      expect(r.current.remaining, isNull);
      expect(r.firstOverActual, isNull);
      expect(r.vacationOver, isEmpty);
    });

    test('Q17 방학이 화요일에 시작하면 그 창은 섞인 창, 남은 시간 null', () {
      final tue = LocalDate(2026, 7, 28);
      final v = Vacation(id: 'v2', start: tue, end: LocalDate(2026, 8, 31));
      final shifts = [shift(tue.addDays(-1), h(9), h(15)), shift(tue, h(9), h(15))];
      final r = permitReport(shifts: shifts, vacations: [v], today: tue, from: tue, to: tue);
      expect(r.current.mixed, isTrue);
      expect(r.current.remaining, isNull);
      expect(r.current.stage, isNull);
      final noVacation = permitReport(shifts: shifts, vacations: const [], today: tue, from: tue, to: tue);
      expect(noVacation.current.remaining, isNotNull, reason: '개인 휴강일은 방학으로 치지 않음');
    });
  });

  test('Q19 휴게: 실근로 360/361/480/481분 → 0/45/45/60분', () {
    expect(requiredBreakMinutes(360), 0);
    expect(requiredBreakMinutes(361), 45);
    expect(requiredBreakMinutes(480), 45);
    expect(requiredBreakMinutes(481), 60);
    expect(breakShortfall(shift(mon, h(9), h(16))), 45);
    expect(breakShortfall(shift(mon, h(9), h(16, 45), breaks: [(h(12), h(12, 45))])), 0);
    expect(breakShortfall(shift(mon, h(9), h(18, 30), breaks: [(h(12), h(12, 45))])), 15);
  });

  group('PY01·PY02 가산임금', () {
    test('Q20 시급 1,200, 22~23시 한 시간이 전부 시간외 → 1,800 / 법정휴일 심야 → 1,920', () {
      expect(1200 * minuteRate(legalHoliday: false, night: true, overtime: true, over60: false) ~/ 100, 1800);
      expect(1200 * minuteRate(legalHoliday: true, night: true, overtime: false, over60: false) ~/ 100, 1920);
      final p = premiumPay(shifts: [shift(mon, h(14), h(23))], hourlyWage: 1200);
      expect(p.total, 9600 + 1800, reason: '14~22시 8시간 9,600 + 22~23시 1,800');
      expect(p.overtimeMinutes, 60);
      expect(p.nightMinutes, 60);
      final holiday = premiumPay(shifts: [shift(mon, h(22), h(23), legalHoliday: true)], hourlyWage: 1200);
      expect(holiday.total, 1920);
    });

    test('Q21 월 시간외가 정확히 60시간 뒤 심야 시간외 1시간 → 2,100', () {
      final shifts = [
        for (var i = 0; i < 15; i++) shift(LocalDate(2026, 11, 1 + i), h(8), h(20)), // 하루 4시간 × 15
        shift(LocalDate(2026, 11, 16), h(14), h(23)),
      ];
      final p = premiumPay(shifts: shifts, hourlyWage: 1200);
      expect(p.overtimeMinutes, h(61));
      expect(p.amountFor(p.shifts.last), 9600 + 2100);
    });

    test('소정휴일이라는 이유만으로 35%를 붙이지 않음, 심야만 25%', () {
      final sunday = LocalDate(2026, 11, 8);
      final p = premiumPay(shifts: [shift(sunday, h(20), h(23))], hourlyWage: 1000);
      expect(p.total, 2000 + 1250);
    });

    test('Q23 두 근무처 같은 날 5시간씩 → 합계 10시간 표시, 가산은 각자 0', () {
      final shifts = [shift(mon, h(8), h(13), job: 'A'), shift(mon, h(14), h(19), job: 'B')];
      expect(multiJobLongDays(shifts), [(mon, 600)]);
      final a = premiumPay(shifts: shifts.where((s) => s.jobId == 'A'), hourlyWage: 1200);
      expect(a.overtimeMinutes, 0);
    });

    test('1엔 미만은 반올림(50전 이상 올림)', () {
      final p = premiumPay(shifts: [shift(mon, h(9), h(9, 1))], hourlyWage: 1030); // 17.166..엔
      expect(p.total, 17);
      final q = premiumPay(shifts: [shift(mon, h(9), h(9, 1))], hourlyWage: 1050); // 17.5엔
      expect(q.total, 18);
    });
  });

  group('PY03 최저임금', () {
    test('Q24 합성 지역: 1,100 → 1,150(10/1 시행), 계약 1,120 → 9/30 통과, 10/1 시간당 30엔 미달', () {
      const synthetic = MinWage('x', 'X', 'X', 'X', 1150, 1100, '2026-10-01');
      expect(minimumWageShortfall(wage: synthetic, date: LocalDate(2026, 9, 30), hourlyWage: 1120), 0);
      expect(minimumWageShortfall(wage: synthetic, date: LocalDate(2026, 10, 1), hourlyWage: 1120), 30);
      expect(minimumWageShortfall(wage: synthetic, date: LocalDate(2026, 3, 31), hourlyWage: 1120), isNull);
      expect(minimumWageShortfall(wage: null, date: LocalDate(2026, 10, 1), hourlyWage: 1120), isNull);
    });

    test('공식 표: 47개 도도부현, 도쿄 1,280(10/1), 오키나와 12/2 전날까지 1,023', () {
      expect(minimumWages2026, hasLength(47));
      expect({for (final w in minimumWages2026) w.code}, hasLength(47));
      final tokyo = MinWage.byCode('tokyo')!;
      expect(tokyo.on(LocalDate(2026, 9, 30)), 1226);
      expect(tokyo.on(LocalDate(2026, 10, 1)), 1280);
      final okinawa = MinWage.byCode('okinawa')!;
      expect(okinawa.on(LocalDate(2026, 12, 1)), 1023);
      expect(okinawa.on(LocalDate(2026, 12, 2)), 1086);
      for (final w in minimumWages2026) {
        expect(w.amount > w.previous, isTrue, reason: w.code);
        expect(w.on(LocalDate(2026, 12, 6)), w.amount, reason: '2026-12-06에는 모두 시행됨');
      }
    });
  });
}
