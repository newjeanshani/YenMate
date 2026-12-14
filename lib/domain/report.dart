import '../i18n/i18n.dart';
import 'ledger.dart';
import 'local_date.dart';
import 'money.dart';
import 'rational.dart';

/// 예산·보고 기간. 끝은 모두 이번 달 말까지(앞으로 올 달은 넣지 않는다).
enum ReportRange {
  thisMonth('이번 달'),
  lastMonth('지난달'),
  last3Months('최근 3개월'),
  thisYear('올해');

  const ReportRange(this.koLabel);

  final String koLabel;
  String get label => tr(koLabel);

  /// [today]가 속한 기간 [from, toExclusive).
  (LocalDate, LocalDate) bounds(LocalDate today) {
    final m = today.firstOfMonth;
    final next = m.addMonthsClamped(1);
    return switch (this) {
      ReportRange.thisMonth => (m, next),
      ReportRange.lastMonth => (m.addMonthsClamped(-1), m),
      ReportRange.last3Months => (m.addMonthsClamped(-2), next),
      ReportRange.thisYear => (LocalDate(today.year, 1, 1), next),
    };
  }
}

/// 기간 보고서(엔화만 합산). 다른 통화 지출은 합계에 넣지 않고 따로 알린다.
class PeriodReport {
  const PeriodReport({
    required this.from,
    required this.toExclusive,
    required this.expenses,
    required this.incomes,
    required this.budgets,
    this.otherCurrencyExpense = const {},
  });

  final LocalDate from;
  final LocalDate toExclusive;

  /// 분류별 엔화 지출(취소분 반영, 0인 분류는 없다).
  final Map<Category, int> expenses;

  /// 분류별 엔화 수입.
  final Map<Category, int> incomes;

  /// 분류별 월 예산(엔).
  final Map<Category, int> budgets;

  /// 엔화가 아닌 지출(통화별 합계).
  final Map<Currency, int> otherCurrencyExpense;

  /// 기간에 든 달 수(이번 달은 한 달로 센다).
  int get months => (toExclusive.year - from.year) * 12 + toExclusive.month - from.month;

  int get expenseTotal => expenses.values.fold(0, (s, v) => s + v);
  int get incomeTotal => incomes.values.fold(0, (s, v) => s + v);

  /// 수입 − 지출(환평가 제외).
  int get savings => incomeTotal - expenseTotal;

  /// 저축률 = 저축액 ÷ 수입. 수입이 0 이하이면 계산하지 않는다(null).
  Rational? get savingsRate => incomeTotal <= 0 ? null : Rational.of(savings, incomeTotal);

  /// 지출이 큰 순서(같으면 분류 순서).
  List<MapEntry<Category, int>> get rankedExpenses =>
      expenses.entries.toList()
        ..sort((a, b) => b.value != a.value ? b.value.compareTo(a.value) : a.key.index.compareTo(b.key.index));

  /// 기간 예산 = 월 예산 × 달 수. 예산이 없으면 null.
  int? budgetFor(Category c) {
    final monthly = budgets[c];
    return monthly == null ? null : monthly * months;
  }

  int get budgetTotal => budgets.values.fold(0, (s, v) => s + v) * months;

  /// 예산을 넘은 분류(넘은 금액이 큰 순서).
  List<Category> get overBudget {
    final over = [
      for (final c in budgets.keys)
        if ((expenses[c] ?? 0) > budgetFor(c)!) c,
    ];
    over.sort((a, b) => ((expenses[b] ?? 0) - budgetFor(b)!).compareTo((expenses[a] ?? 0) - budgetFor(a)!));
    return over;
  }
}

/// 비율을 0.1% 단위로 반올림한 백분율 글자("12.5%"). 음수면 "−12.5%".
String formatPercent(Rational r) {
  final tenths = (r * Rational.of(1000)).roundHalfAwayFromZero().toInt();
  final sign = tenths < 0 ? '−' : '';
  final a = tenths.abs();
  return '$sign${a ~/ 10}.${a % 10}%';
}
