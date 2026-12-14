import 'local_date.dart';
import 'rational.dart';

/// 여행 한 건. 날짜는 도쿄 기준이고 시작일·마지막 날을 모두 포함한다.
class Trip {
  const Trip({required this.id, required this.title, required this.start, required this.end, this.budgetJpy});

  final String id;
  final String title;
  final LocalDate start;
  final LocalDate end;

  /// 여행 중 쓸 돈(엔). 정하지 않았으면 null.
  final int? budgetJpy;

  int get days => end.daysSince(start) + 1;

  bool contains(LocalDate day) => !day.isBefore(start) && !day.isAfter(end);

  TripPhase phaseOn(LocalDate today) => today.isBefore(start)
      ? TripPhase.before
      : today.isAfter(end)
      ? TripPhase.after
      : TripPhase.during;
}

enum TripPhase { before, during, after }

/// 여행 예산 계산 결과. 예산을 정하지 않았으면 예산과 관련된 값은 모두 null.
class TripBudget {
  const TripBudget._({
    required this.trip,
    required this.today,
    required this.phase,
    required this.spent,
    required this.spentToday,
    required this.spentBeforeToday,
    required this.daysLeft,
    this.remaining,
    this.dailyShare,
    this.todayLeft,
    this.projectedTotal,
  });

  final Trip trip;
  final LocalDate today;
  final TripPhase phase;

  /// 여행 기간에 쓴 돈 합계(엔).
  final int spent;

  /// 오늘 쓴 돈. 여행 중일 때만 의미가 있다.
  final int spentToday;

  /// 어제까지 쓴 돈.
  final int spentBeforeToday;

  /// 오늘을 포함해 남은 날. 여행 전이면 전체 일수, 끝났으면 0.
  final int daysLeft;

  /// 예산 − 쓴 돈. 음수면 예산을 넘었다.
  final int? remaining;

  /// 오늘부터 하루에 써도 되는 돈: (예산 − 어제까지 쓴 돈) ÷ 남은 날.
  /// 오늘 쓴 돈은 빼지 않아서 하루 동안 값이 흔들리지 않는다. 이미 넘었으면 0.
  final int? dailyShare;

  /// 오늘 몫에서 남은 돈(= dailyShare − 오늘 쓴 돈). 여행 중일 때만.
  final int? todayLeft;

  /// 어제까지의 하루 평균으로 끝까지 쓰면 나올 합계. 이틀째부터 계산한다.
  final int? projectedTotal;

  /// 오늘이 몇째 날인지(여행 중일 때만 1 이상).
  int get dayNumber => phase == TripPhase.during ? today.daysSince(trip.start) + 1 : 0;

  bool get overBudget => remaining != null && remaining! < 0;
}

/// [spentByDay]는 여행 기간 날짜별 지출(엔, 환산까지 끝난 값).
/// 여행 기간 밖의 날짜는 무시한다.
TripBudget tripBudget({required Trip trip, required LocalDate today, required Map<LocalDate, int> spentByDay}) {
  var spent = 0;
  var spentToday = 0;
  var spentBefore = 0;
  for (final e in spentByDay.entries) {
    if (!trip.contains(e.key)) continue;
    spent += e.value;
    if (e.key == today) {
      spentToday += e.value;
    } else if (e.key.isBefore(today)) {
      spentBefore += e.value;
    }
  }
  final phase = trip.phaseOn(today);
  final daysLeft = switch (phase) {
    TripPhase.before => trip.days,
    TripPhase.during => trip.end.daysSince(today) + 1,
    TripPhase.after => 0,
  };
  final budget = trip.budgetJpy;
  int? dailyShare;
  int? todayLeft;
  int? projected;
  if (budget != null) {
    switch (phase) {
      case TripPhase.before:
        dailyShare = budget ~/ trip.days;
      case TripPhase.during:
        final left = budget - spentBefore;
        dailyShare = left > 0 ? left ~/ daysLeft : 0;
        todayLeft = dailyShare - spentToday;
      case TripPhase.after:
        break;
    }
  }
  if (phase == TripPhase.during) {
    final fullDays = today.daysSince(trip.start); // 어제까지 지난 날
    if (fullDays >= 1) {
      projected = Rational.of(spentBefore * trip.days, fullDays).roundHalfAwayFromZero().toInt();
    }
  }
  return TripBudget._(
    trip: trip,
    today: today,
    phase: phase,
    spent: spent,
    spentToday: phase == TripPhase.during ? spentToday : 0,
    spentBeforeToday: spentBefore,
    daysLeft: daysLeft,
    remaining: budget == null ? null : budget - spent,
    dailyShare: dailyShare,
    todayLeft: todayLeft,
    projectedTotal: projected,
  );
}

// ------------------------------------------------------------------ 환전

/// 원화를 엔화로 바꾼 한 번. 실제로 낸 원화와 받은 엔화(수수료 포함 그대로).
class ExchangeLot {
  const ExchangeLot({required this.date, required this.paidKrw, required this.gotJpy});

  final LocalDate date;
  final int paidKrw;
  final int gotJpy;
}

/// 내가 실제로 바꾼 평균 환율(100엔당 원). 바꾼 기록이 없으면 null.
Rational? averageKrwPer100Jpy(Iterable<ExchangeLot> lots) {
  var krw = 0;
  var jpy = 0;
  for (final l in lots) {
    if (l.paidKrw <= 0 || l.gotJpy <= 0) continue;
    krw += l.paidKrw;
    jpy += l.gotJpy;
  }
  if (krw == 0 || jpy == 0) return null;
  return Rational.of(krw * 100, jpy);
}

/// 엔 → 원 환산(원 단위 반올림). [krwPer100Jpy]는 100엔당 원.
int jpyToKrw(int jpy, Rational krwPer100Jpy) =>
    (Rational.fromInt(jpy) * krwPer100Jpy / Rational.fromInt(100)).roundHalfAwayFromZero().toInt();

/// 원 → 엔 환산(엔 단위 반올림).
int krwToJpy(int krw, Rational krwPer100Jpy) =>
    (Rational.fromInt(krw) * Rational.fromInt(100) / krwPer100Jpy).roundHalfAwayFromZero().toInt();

// ------------------------------------------------------------------ 면세

/// 소비세율. 식품·음료(술·외식 제외)는 8%, 나머지는 10%(TF-3).
enum ConsumptionTaxRate {
  standard(10),
  reduced(8);

  const ConsumptionTaxRate(this.percent);

  final int percent;

  static ConsumptionTaxRate fromPercent(int p) => p == 8 ? reduced : standard;

  /// 2027년 4월 1일부터 2년 동안 식품 세율이 내려간다고 공지됐지만(TF-3) 새 세율은
  /// 아직 확인하지 못했다. 그날부터 산 8% 품목은 계산하지 않는다.
  static final LocalDate reducedRateChange = LocalDate(2027, 4, 1);

  bool knownOn(LocalDate day) => this == standard || day.isBefore(reducedRateChange);
}

/// 면세 최소 금액: 같은 가게에서 같은 날 산 금액이 세금 빼고 5,000엔 이상(TF-1).
const int taxFreeMinimumWithoutTax = 5000;

/// 구매일부터 90일 안에 출국하면서 세관 확인을 받아야 한다(TF-1).
const int taxFreeExportDays = 90;

/// 면세로 산 물건 한 건(영수증 한 장 또는 물건 하나). 가격은 세금 포함.
class TaxFreePurchase {
  const TaxFreePurchase({
    required this.id,
    required this.store,
    required this.date,
    required this.priceWithTax,
    required this.rate,
    this.memo = '',
  });

  final String id;
  final String store;
  final LocalDate date;
  final int priceWithTax;
  final ConsumptionTaxRate rate;
  final String memo;

  /// 세금 포함 가격 안의 소비세(엔 미만 버림). 가게 영수증과 1엔쯤 다를 수 있다.
  int get tax => priceWithTax * rate.percent ~/ (100 + rate.percent);

  int get priceWithoutTax => priceWithTax - tax;
}

/// 같은 가게·같은 날 묶음. 5,000엔 기준은 이 묶음으로 본다.
class TaxFreeGroup {
  const TaxFreeGroup(this.store, this.date, this.items);

  final String store;
  final LocalDate date;
  final List<TaxFreePurchase> items;

  int get withoutTax => items.fold(0, (s, p) => s + p.priceWithoutTax);
  int get withTax => items.fold(0, (s, p) => s + p.priceWithTax);
  int get tax => items.fold(0, (s, p) => s + p.tax);

  bool get meetsMinimum => withoutTax >= taxFreeMinimumWithoutTax;

  /// 기준까지 모자란 금액(세금 빼고).
  int get shortBy => meetsMinimum ? 0 : taxFreeMinimumWithoutTax - withoutTax;

  /// 넉넉하게 잡은 출국 마감일: 구매한 날을 1일째로 세어 90일째.
  LocalDate get leaveBy => date.addDays(taxFreeExportDays - 1);
}

String _storeKey(String store) => store.trim().replaceAll(RegExp(r'\s+'), ' ').toLowerCase();

/// 가게 이름(공백·대소문자 무시)과 날짜로 묶는다. 최근 날짜가 먼저.
List<TaxFreeGroup> groupTaxFree(Iterable<TaxFreePurchase> purchases) {
  final groups = <String, List<TaxFreePurchase>>{};
  for (final p in purchases) {
    groups.putIfAbsent('${p.date.toIso()}|${_storeKey(p.store)}', () => []).add(p);
  }
  final out = [for (final items in groups.values) TaxFreeGroup(items.first.store.trim(), items.first.date, items)];
  out.sort((a, b) {
    final byDate = b.date.compareTo(a.date);
    return byDate != 0 ? byDate : a.store.compareTo(b.store);
  });
  return out;
}

class TaxFreeSummary {
  const TaxFreeSummary(this.groups);

  final List<TaxFreeGroup> groups;

  List<TaxFreeGroup> get qualifying => groups.where((g) => g.meetsMinimum).toList();

  /// 돌려받을 수 있는 세금(최대). 가게·대행사 수수료를 빼기 전 금액.
  int get refundableTax => qualifying.fold(0, (s, g) => s + g.tax);

  /// 기준을 넘은 묶음 가운데 가장 이른 출국 마감일.
  LocalDate? get earliestLeaveBy {
    LocalDate? best;
    for (final g in qualifying) {
      if (best == null || g.leaveBy.isBefore(best)) best = g.leaveBy;
    }
    return best;
  }

  /// 여행 마지막 날이 마감일보다 늦은 묶음(출국이 늦으면 환급을 못 받는다).
  List<TaxFreeGroup> lateFor(LocalDate departure) => qualifying.where((g) => departure.isAfter(g.leaveBy)).toList();
}
