import '../data/settings_repository.dart';
import '../data/tax_repository.dart';
import '../domain/local_date.dart';
import '../domain/tax/jp_tax.dart';

/// 명세서 한 장과 그 명세서에서 회사가 뗐어야 할 소득세.
class SlipCheck {
  const SlipCheck(this.slip, this.expected);

  final Payslip slip;
  final WithholdingResult expected;

  /// 실제로 뗀 금액 − 표 금액. 표를 못 찾으면 null.
  int? get difference {
    final v = expected.value;
    return v == null ? null : slip.withheld - v.amount;
  }
}

/// 세금 탭에 보여 줄 숫자 묶음. 계산하지 않은 항목은 0이 아니라 gap이다.
class TaxOverview {
  const TaxOverview({
    required this.year,
    required this.today,
    required this.settings,
    required this.slips,
    required this.checks,
    required this.yearEnd,
    required this.residentTax,
    required this.nhiFiscalYear,
    required this.nhi,
    required this.pension,
    required this.pensionIncomeOk,
  });

  final int year;
  final LocalDate today;
  final AppSettings settings;
  final PayslipYear slips;
  final List<SlipCheck> checks;
  final YearEndResult yearEnd;

  /// [year]년 소득으로 [year]+1년도에 내는 주민세.
  final ResidentTaxResult residentTax;
  final int nhiFiscalYear;
  final NhiResult nhi;
  final PensionMonth? pension;

  /// 학생납부특례 소득 기준을 넘지 않는지(전년 급여를 모르면 null).
  final bool? pensionIncomeOk;

  /// 직접 낸 국민연금·국민건강보험료를 더한 사회보험료.
  int get socialInsuranceTotal => slips.socialInsurance + selfPaidInsurance(settings);
}

int selfPaidInsurance(AppSettings s) => int.tryParse(s['tax.self_paid_si'] ?? '') ?? 0;

/// 오늘 기준 기본 연도: 1~3월에는 확정신고 시즌이라 지난해를 먼저 보여 준다.
int defaultTaxYear(LocalDate today) => today.month <= 3 ? today.year - 1 : today.year;

TaxOverview buildTaxOverview({
  required int year,
  required LocalDate today,
  required AppSettings settings,
  required PayslipYear slips,
}) {
  final residency = settings.residency;
  final checks = [
    for (final p in slips.slips)
      SlipCheck(
        p,
        expectedWithholding(
          residency: residency,
          kind: p.kind,
          payDate: p.payDate,
          gross: p.gross,
          socialInsurance: p.socialInsurance,
          column: p.column,
        ),
      ),
  ];
  final si = slips.socialInsurance + selfPaidInsurance(settings);
  final student = settings.isStudent ?? false;
  final YearEndResult yearEnd = switch (residency) {
    null => const YearEndResult.gap(TaxGap.residencyUnknown),
    Residency.nonResident => const YearEndResult.gap(TaxGap.nonResident),
    Residency.resident => yearEndEstimate(
      YearEndInput(
        year: year,
        grossSalary: slips.gross,
        socialInsurance: si,
        withheld: slips.withheld,
        isStudent: student,
        nonLaborIncome: settings.nonLaborIncome,
      ),
    ),
  };
  final ResidentTaxResult residentTax = switch (residency) {
    null => const ResidentTaxResult.gap(TaxGap.residencyUnknown),
    Residency.nonResident => const ResidentTaxResult.gap(TaxGap.nonResident),
    Residency.resident => residentTaxFor(
      jan1Ward: settings.wardNextJan1,
      input: ResidentTaxInput(
        fiscalYear: year + 1,
        grossSalary: slips.gross,
        socialInsurance: si,
        isStudent: student,
        nonLaborIncome: settings.nonLaborIncome,
      ),
    ),
  };
  final nhiYear = today.month >= 4 ? today.year : today.year - 1;
  final prevGross = settings.previousGross;
  final prevIncome = prevGross == null ? null : salaryIncome(nhiYear - 1, prevGross);
  final nhi = nhiFor(ward: settings.wardNow, fiscalYear: nhiYear, previousYearIncome: prevIncome, age: settings.age);
  return TaxOverview(
    year: year,
    today: today,
    settings: settings,
    slips: slips,
    checks: checks,
    yearEnd: yearEnd,
    residentTax: residentTax,
    nhiFiscalYear: nhiYear,
    nhi: nhi,
    pension: pensionForMonth(today, studentDeferralApproved: settings.pensionDeferral),
    pensionIncomeOk: prevIncome == null ? null : studentPensionDeferralIncomeOk(previousYearIncome: prevIncome),
  );
}
