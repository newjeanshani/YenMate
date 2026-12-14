import '../i18n/i18n.dart';
import 'local_date.dart';

/// 현금흐름 예측에 들어가는 예정 사건.
enum CashEventSource {
  tuition('학비'),
  salary('급여'),
  plannedIncome('예정 수입'),
  plannedExpense('예정 지출'),
  cardPayment('카드 결제');

  const CashEventSource(this.koLabel);

  final String koLabel;
  String get label => tr(koLabel);
}

class CashEvent {
  const CashEvent({
    required this.date,
    required this.signedMinor,
    required this.label,
    required this.source,
    this.refId,
    this.overdue = false,
  });

  final LocalDate date;

  /// 들어오면 양수, 나가면 음수.
  final int signedMinor;
  final String label;
  final CashEventSource source;
  final String? refId;

  /// 기준일 이전 납기인데 아직 실제로 처리되지 않은 사건(기준일로 옮겨 계산).
  final bool overdue;

  CashEvent movedTo(LocalDate d) =>
      CashEvent(date: d, signedMinor: signedMinor, label: label, source: source, refId: refId, overdue: true);
}

class DayBalance {
  const DayBalance({
    required this.date,
    required this.inflow,
    required this.outflow,
    required this.openingBalance,
    required this.events,
  });

  final LocalDate date;
  final int inflow;

  /// 양수로 표시한 유출 합.
  final int outflow;
  final int openingBalance;
  final List<CashEvent> events;

  /// 일말 잔액 B[d] = B[d−1] + 유입 − 유출.
  int get endBalance => openingBalance + inflow - outflow;

  /// 같은 날 입출금 순서를 모를 때, 지출이 먼저 나간다고 본 최저액.
  int get spendFirstLowest => openingBalance - outflow;
}

class ForecastResult {
  const ForecastResult({
    required this.asOf,
    required this.horizonEnd,
    required this.startBalance,
    required this.days,
    required this.excludedAfterHorizon,
    required this.notes,
    this.bufferTarget = 0,
  });

  final LocalDate asOf;
  final LocalDate horizonEnd;
  final int startBalance;

  /// 사건이 있는 날만(잔액은 사건이 있는 날에만 바뀐다).
  final List<DayBalance> days;
  final int excludedAfterHorizon;

  /// 예측에서 빠진 입력·가정(부분예측 표시).
  final List<String> notes;
  final int bufferTarget;

  /// 관측기간의 일말 최저 잔액(시작 잔액 포함).
  int get minEndBalance {
    var m = startBalance;
    for (final d in days) {
      if (d.endBalance < m) m = d.endBalance;
    }
    return m;
  }

  LocalDate? get minEndDate {
    if (days.isEmpty) return null;
    DayBalance? low;
    for (final d in days) {
      if (low == null || d.endBalance < low.endBalance) low = d;
    }
    return low!.endBalance < startBalance ? low.date : null;
  }

  /// 일말 잔액이 처음 0 미만이 되는 날.
  LocalDate? get firstShortDate {
    if (startBalance < 0) return asOf;
    for (final d in days) {
      if (d.endBalance < 0) return d.date;
    }
    return null;
  }

  /// 최소 보충액 = max(0, −min B).
  int get requiredTopUp => minEndBalance < 0 ? -minEndBalance : 0;

  /// 비상목표 포함 부족 = max(0, target − min B).
  int get shortfallWithBuffer {
    final v = bufferTarget - minEndBalance;
    return v > 0 ? v : 0;
  }

  /// 지출 선행 가정의 일중 최저액.
  int get spendFirstLowest {
    var m = startBalance;
    for (final d in days) {
      if (d.spendFirstLowest < m) m = d.spendFirstLowest;
    }
    return m;
  }

  /// 일말은 부족이 아니지만 같은 날 지출이 먼저면 음수가 되는 날(Q46).
  /// 전날부터 이어진 부족(시작 잔액이 이미 음수)은 같은 날 순서 문제가 아니므로 넣지 않는다.
  List<LocalDate> get intradayOnlyShortDates => [
    for (final d in days)
      if (d.openingBalance >= 0 && d.outflow > 0 && d.endBalance >= 0 && d.spendFirstLowest < 0) d.date,
  ];

  /// [date] 일말 예상 잔액(사건이 없는 날은 직전 잔액).
  int balanceOn(LocalDate date) {
    var b = startBalance;
    for (final d in days) {
      if (d.date.isAfter(date)) break;
      b = d.endBalance;
    }
    return b;
  }

  DayBalance? dayOf(LocalDate date) {
    for (final d in days) {
      if (d.date == date) return d;
    }
    return null;
  }
}

/// 일별 잔액 예측. 같은 입력이면 항상 같은 결과(결정론)를 낸다.
///
/// [startBalance]는 [asOf]까지 실제 반영된 사용가능 잔액. 기준일 이전 납기의
/// 미처리 예정은 기준일로 옮겨 계산하고 overdue로 표시한다. 시나리오나 예측은
/// 원장에 쓰지 않는다.
ForecastResult projectCash({
  required LocalDate asOf,
  required int startBalance,
  required List<CashEvent> events,
  LocalDate? horizonEnd,
  List<String> notes = const [],
  int bufferTarget = 0,
}) {
  final normalized = [
    for (final e in events)
      if (e.signedMinor != 0) e.date.isBefore(asOf) ? e.movedTo(asOf) : e,
  ];
  var lastDate = asOf;
  for (final e in normalized) {
    if (e.date.isAfter(lastDate)) lastDate = e.date;
  }
  final end = horizonEnd ?? lastDate;
  final inRange = normalized.where((e) => !e.date.isAfter(end)).toList()
    ..sort((a, b) {
      final c = a.date.compareTo(b.date);
      if (c != 0) return c;
      final s = a.source.index.compareTo(b.source.index);
      if (s != 0) return s;
      return (a.refId ?? a.label).compareTo(b.refId ?? b.label);
    });
  final excluded = normalized.length - inRange.length;

  final days = <DayBalance>[];
  var balance = startBalance;
  var i = 0;
  while (i < inRange.length) {
    final date = inRange[i].date;
    final dayEvents = <CashEvent>[];
    var inflow = 0;
    var outflow = 0;
    while (i < inRange.length && inRange[i].date == date) {
      final e = inRange[i];
      dayEvents.add(e);
      if (e.signedMinor > 0) {
        inflow += e.signedMinor;
      } else {
        outflow += -e.signedMinor;
      }
      i++;
    }
    final day = DayBalance(
      date: date,
      inflow: inflow,
      outflow: outflow,
      openingBalance: balance,
      events: List.unmodifiable(dayEvents),
    );
    days.add(day);
    balance = day.endBalance;
  }

  return ForecastResult(
    asOf: asOf,
    horizonEnd: end,
    startBalance: startBalance,
    days: List.unmodifiable(days),
    excludedAfterHorizon: excluded,
    notes: List.unmodifiable(notes),
    bufferTarget: bufferTarget,
  );
}
