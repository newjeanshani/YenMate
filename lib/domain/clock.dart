import 'local_date.dart';

/// 모듈이 시스템 시계를 직접 읽지 않도록 주입하는 시계.
abstract interface class Clock {
  DateTime nowUtc();
}

class SystemClock implements Clock {
  const SystemClock();

  @override
  DateTime nowUtc() => DateTime.now().toUtc();
}

class FixedClock implements Clock {
  FixedClock(DateTime instant) : _now = instant.toUtc();

  /// 도쿄 날짜 [date]의 정오로 고정한 시계(테스트·데모용).
  factory FixedClock.tokyoNoon(LocalDate date) =>
      FixedClock(DateTime.fromMillisecondsSinceEpoch(date.tokyoWallToUtcMs(12 * 60), isUtc: true));

  DateTime _now;

  void advance(Duration d) => _now = _now.add(d);

  @override
  DateTime nowUtc() => _now;
}

extension ClockDates on Clock {
  LocalDate todayTokyo() => LocalDate.tokyoDateOf(nowUtc());
  int nowMs() => nowUtc().millisecondsSinceEpoch;
}
