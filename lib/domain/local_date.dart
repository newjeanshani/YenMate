/// 시간대가 없는 달력 날짜(YYYY-MM-DD).
///
/// 일본 판정은 Asia/Tokyo 기준이다. 일본은 일광절약시간이 없어 UTC+9 고정
/// 오프셋으로 계산해도 결과가 같다. 기기 시간대와 무관하게 동작한다.
class LocalDate implements Comparable<LocalDate> {
  const LocalDate._(this.year, this.month, this.day);

  factory LocalDate(int year, int month, int day) {
    if (year < 1900 || year > 2999) {
      throw ArgumentError.value(year, 'year', '지원 범위 밖의 연도');
    }
    if (month < 1 || month > 12) {
      throw ArgumentError.value(month, 'month');
    }
    if (day < 1 || day > daysInMonth(year, month)) {
      throw ArgumentError.value(day, 'day');
    }
    return LocalDate._(year, month, day);
  }

  final int year;
  final int month;
  final int day;

  static const int tokyoOffsetMinutes = 9 * 60;
  static final RegExp _isoPattern = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$');

  /// 엄격한 YYYY-MM-DD 파싱. 형식이나 날짜가 틀리면 [FormatException].
  static LocalDate parse(String text) {
    final m = _isoPattern.firstMatch(text);
    if (m == null) throw FormatException('날짜 형식은 YYYY-MM-DD', text);
    try {
      return LocalDate(int.parse(m.group(1)!), int.parse(m.group(2)!), int.parse(m.group(3)!));
    } on ArgumentError {
      throw FormatException('존재하지 않는 날짜', text);
    }
  }

  static LocalDate? tryParse(String text) {
    try {
      return parse(text);
    } on FormatException {
      return null;
    }
  }

  /// 주어진 순간의 도쿄 날짜.
  static LocalDate tokyoDateOf(DateTime instant) {
    final t = instant.toUtc().add(const Duration(minutes: tokyoOffsetMinutes));
    return LocalDate._(t.year, t.month, t.day);
  }

  static LocalDate fromEpochDay(int epochDay) {
    final t = DateTime.fromMillisecondsSinceEpoch(epochDay * Duration.millisecondsPerDay, isUtc: true);
    return LocalDate._(t.year, t.month, t.day);
  }

  static int daysInMonth(int year, int month) {
    const days = [31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31];
    if (month == 2 && _isLeap(year)) return 29;
    return days[month - 1];
  }

  static bool _isLeap(int y) => (y % 4 == 0 && y % 100 != 0) || y % 400 == 0;

  DateTime get _utcMidnight => DateTime.utc(year, month, day);

  /// 1970-01-01부터의 일수.
  int get epochDay => _utcMidnight.millisecondsSinceEpoch ~/ Duration.millisecondsPerDay;

  /// 1=월요일 … 7=일요일.
  int get weekday => _utcMidnight.weekday;

  LocalDate addDays(int days) => fromEpochDay(epochDay + days);

  /// 월을 더하고 말일을 넘으면 그 달의 말일로 맞춘다.
  LocalDate addMonthsClamped(int months) {
    final total = year * 12 + (month - 1) + months;
    final y = total ~/ 12;
    final m = total % 12 + 1;
    final d = day > daysInMonth(y, m) ? daysInMonth(y, m) : day;
    return LocalDate._(y, m, d);
  }

  LocalDate get firstOfMonth => LocalDate._(year, month, 1);

  /// 이 날짜가 속한 주의 월요일.
  LocalDate get mondayOfWeek => addDays(1 - weekday);

  /// [from]부터 이 날짜까지의 일수(이 날짜가 뒤면 양수).
  int daysSince(LocalDate from) => epochDay - from.epochDay;

  /// 도쿄 벽시계 [minuteOfDay]분(24시 이후 허용)의 UTC epoch 밀리초.
  int tokyoWallToUtcMs(int minuteOfDay) =>
      _utcMidnight.millisecondsSinceEpoch + (minuteOfDay - tokyoOffsetMinutes) * Duration.millisecondsPerMinute;

  /// 이 날짜에서 [day]일이 되는 다음(또는 같은) 날짜. 말일보다 크면 말일.
  LocalDate nextDayOfMonth(int dayOfMonth) {
    LocalDate inMonth(int y, int m) {
      final d = dayOfMonth > daysInMonth(y, m) ? daysInMonth(y, m) : dayOfMonth;
      return LocalDate._(y, m, d);
    }

    final candidate = inMonth(year, month);
    if (!candidate.isBefore(this)) return candidate;
    final next = firstOfMonth.addMonthsClamped(1);
    return inMonth(next.year, next.month);
  }

  bool isBefore(LocalDate other) => compareTo(other) < 0;
  bool isAfter(LocalDate other) => compareTo(other) > 0;

  String toIso() =>
      '${year.toString().padLeft(4, '0')}-${month.toString().padLeft(2, '0')}-${day.toString().padLeft(2, '0')}';

  @override
  int compareTo(LocalDate other) {
    if (year != other.year) return year.compareTo(other.year);
    if (month != other.month) return month.compareTo(other.month);
    return day.compareTo(other.day);
  }

  bool operator <(LocalDate other) => compareTo(other) < 0;
  bool operator <=(LocalDate other) => compareTo(other) <= 0;
  bool operator >(LocalDate other) => compareTo(other) > 0;
  bool operator >=(LocalDate other) => compareTo(other) >= 0;

  @override
  bool operator ==(Object other) =>
      other is LocalDate && other.year == year && other.month == month && other.day == day;

  @override
  int get hashCode => Object.hash(year, month, day);

  @override
  String toString() => toIso();
}

/// 도쿄 시각으로 변환한 순간(날짜 + 0시부터의 분).
class TokyoWallTime {
  const TokyoWallTime(this.date, this.minuteOfDay);

  factory TokyoWallTime.fromUtcMs(int utcMs) {
    final t = DateTime.fromMillisecondsSinceEpoch(
      utcMs,
      isUtc: true,
    ).add(const Duration(minutes: LocalDate.tokyoOffsetMinutes));
    return TokyoWallTime(LocalDate(t.year, t.month, t.day), t.hour * 60 + t.minute);
  }

  final LocalDate date;
  final int minuteOfDay;
}
