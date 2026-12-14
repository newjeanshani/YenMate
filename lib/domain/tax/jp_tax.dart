import '../../i18n/i18n.dart';
import '../local_date.dart';
import 'withholding_tables.dart';

/// 일본 소득세·주민세·국민건강보험·국민연금 추정(순수 계산).
///
/// 숫자는 모두 2026-12-06에 확인한 공식 자료에서 가져왔다(sources.dart).
/// 확인하지 않은 연도·조건은 0이 아니라 null(또는 [TaxGap])로 돌려준다.

/// [value]를 [unit] 단위로 내린다(음수는 0으로 본다).
int floorTo(int value, int unit) => value <= 0 ? 0 : (value ~/ unit) * unit;

/// 계산하지 않는 이유. 화면은 이 코드를 보고 문장을 고른다.
enum TaxGap {
  /// 아직 확인하지 않은 연도.
  yearNotSupported,

  /// 거주자인지 아닌지 사용자가 정하지 않음.
  residencyUnknown,

  /// 연말정산 대상이 아닌 고소득(소득금액조정공제 등 미지원).
  incomeTooHigh,

  /// 원천징수표의 산식 구간(월 74만 엔 이상)은 지원하지 않음.
  overTableRange,

  /// 부양가족 공제는 아직 지원하지 않음.
  dependentsNotSupported,

  /// 비거주자는 연말정산 대상이 아님.
  nonResident,

  /// 일급(丙)·상여 표는 넣지 않았음. 명세서 금액만 기록.
  tableNotInstalled,

  /// 1월 1일 주소지가 지원 지역(도쿄 23구, 국보는 세타가야구)이 아님.
  municipalityNotSupported,

  /// 계산에 필요한 값(나이·전년 소득 등)을 아직 입력하지 않음.
  missingInput,
}

// ─────────────────────────────────────────── 급여소득

/// 給与所得(급여소득) = 급여 수입 − 급여소득공제.
///
/// 2026·2027년분(令和8・9年分): 74만 엔 최저보장, 219.1만~220만 엔 특례값,
/// 220만~660만 엔은 4,000엔 단위로 내린 금액에 비율 적용(年末調整用 표와 같음).
/// 2025년분(令和7年分): 65만 엔 최저보장(주민세 2026년도 계산용).
int? salaryIncome(int year, int gross) {
  if (gross < 0) return null;
  return switch (year) {
    2026 || 2027 => _salaryIncomeR8(gross),
    2025 => _salaryIncomeR7(gross),
    _ => null,
  };
}

int _salaryIncomeR8(int x) {
  if (x < 741000) return 0;
  if (x < 2191000) return x - 740000;
  if (x < 2193000) return 1451000;
  if (x < 2196000) return 1453000;
  if (x < 2200000) return 1456000;
  return _salaryIncomeAbove(x);
}

int _salaryIncomeR7(int x) {
  if (x < 651000) return 0;
  if (x < 1900000) return x - 650000;
  return _salaryIncomeAbove(x);
}

int _salaryIncomeAbove(int x) {
  if (x < 6600000) {
    final a = x ~/ 4000 * 4000;
    return x < 3600000 ? a * 7 ~/ 10 - 80000 : a * 8 ~/ 10 - 440000;
  }
  if (x < 8500000) return x * 9 ~/ 10 - 1100000;
  return x - 1950000;
}

// ─────────────────────────────────────────── 소득공제

/// 소득세 기초공제(2026·2027년분). 거주자는 특례 가산(104만/67만 엔)이 붙고
/// 비거주자는 본칙 62만 엔만 받는다. 합계소득 2,500만 엔 초과면 0.
int? basicDeduction(int year, int totalIncome, {required bool resident}) {
  if (year != 2026 && year != 2027) return null;
  if (totalIncome > 25000000) return 0;
  if (totalIncome > 24500000) return 160000;
  if (totalIncome > 24000000) return 320000;
  if (totalIncome > 23500000) return 480000;
  if (!resident) return 620000;
  if (totalIncome <= 4890000) return 1040000;
  if (totalIncome <= 6550000) return 670000;
  return 620000;
}

const int workingStudentDeduction = 270000;

/// 근로학생공제(소득세). 학생 본인이 판단해 체크한 경우에만 쓴다.
/// 2026년분부터 합계소득 89만 엔 이하, 근로 외 소득 10만 엔 이하.
bool workingStudentQualifies({
  required int year,
  required bool isStudent,
  required int totalIncome,
  required int nonLaborIncome,
}) {
  if (!isStudent || year < 2026) return false;
  return totalIncome <= 890000 && nonLaborIncome <= 100000;
}

/// 소득세 속산표(1,000엔 미만을 버린 과세소득에 적용).
int incomeTaxOn(int taxableIncome) {
  final a = floorTo(taxableIncome, 1000);
  if (a <= 0) return 0;
  if (a <= 1950000) return a * 5 ~/ 100;
  if (a <= 3300000) return a * 10 ~/ 100 - 97500;
  if (a <= 6950000) return a * 20 ~/ 100 - 427500;
  if (a <= 9000000) return a * 23 ~/ 100 - 636000;
  if (a <= 18000000) return a * 33 ~/ 100 - 1536000;
  if (a <= 40000000) return a * 40 ~/ 100 - 2796000;
  return a * 45 ~/ 100 - 4796000;
}

// ─────────────────────────────────────────── 연말정산 추정

class YearEndInput {
  const YearEndInput({
    required this.year,
    required this.grossSalary,
    required this.socialInsurance,
    required this.withheld,
    this.isStudent = false,
    this.nonLaborIncome = 0,
    this.otherDeductions = 0,
  });

  final int year;

  /// 그해 모든 근무처 급여 합계(명세서의 지급총액).
  final int grossSalary;

  /// 급여에서 뗀 사회보험료 + 직접 낸 국민연금·국민건강보험료.
  final int socialInsurance;

  /// 명세서에 찍힌 원천징수 소득세 합계.
  final int withheld;
  final bool isStudent;

  /// 급여 외 소득(합계소득·근로학생 판정에만 씀).
  final int nonLaborIncome;

  /// 생명보험료공제 등 사용자가 직접 넣은 다른 소득공제.
  final int otherDeductions;
}

class YearEndEstimate {
  const YearEndEstimate({
    required this.input,
    required this.salaryIncome,
    required this.basicDeduction,
    required this.studentDeduction,
    required this.taxableIncome,
    required this.baseTax,
    required this.annualTax,
  });

  final YearEndInput input;
  final int salaryIncome;
  final int basicDeduction;
  final int studentDeduction;
  final int taxableIncome;

  /// 속산표로 계산한 소득세(부흥특별소득세 전).
  final int baseTax;

  /// 연말정산 연세액 = 소득세 × 102.1%, 100엔 미만 버림.
  final int annualTax;

  int get totalDeductions => basicDeduction + studentDeduction + input.socialInsurance + input.otherDeductions;

  /// 양수면 돌려받을 돈, 음수면 더 낼 돈.
  int get difference => input.withheld - annualTax;
}

class YearEndResult {
  const YearEndResult.ok(YearEndEstimate this.estimate) : gap = null;
  const YearEndResult.gap(TaxGap this.gap) : estimate = null;

  final YearEndEstimate? estimate;
  final TaxGap? gap;
}

/// 2026년분 연말정산 추정(거주자·급여만·부양가족 없음). 2027년분은 부흥·방위특별
/// 소득세 계산식을 아직 확인하지 않아 계산하지 않는다.
YearEndResult yearEndEstimate(YearEndInput input) {
  if (input.year != 2026) return const YearEndResult.gap(TaxGap.yearNotSupported);
  if (input.grossSalary > 8500000) return const YearEndResult.gap(TaxGap.incomeTooHigh);
  final salary = salaryIncome(input.year, input.grossSalary)!;
  final total = salary + input.nonLaborIncome;
  final basic = basicDeduction(input.year, total, resident: true)!;
  final student =
      workingStudentQualifies(
        year: input.year,
        isStudent: input.isStudent,
        totalIncome: total,
        nonLaborIncome: input.nonLaborIncome,
      )
      ? workingStudentDeduction
      : 0;
  final deductions = basic + student + input.socialInsurance + input.otherDeductions;
  final taxable = floorTo(salary - deductions, 1000);
  final base = incomeTaxOn(taxable);
  final annual = floorTo(base * 1021 ~/ 1000, 100);
  return YearEndResult.ok(
    YearEndEstimate(
      input: input,
      salaryIncome: salary,
      basicDeduction: basic,
      studentDeduction: student,
      taxableIncome: taxable,
      baseTax: base,
      annualTax: annual,
    ),
  );
}

// ─────────────────────────────────────────── 매달 원천징수

/// 甲(扶養控除等申告書를 낸 주된 근무처) / 乙(그 밖의 근무처).
enum WithholdingColumn { kou, otsu }

class WithholdingTable {
  const WithholdingTable({
    required this.id,
    required this.year,
    required this.rows,
    required this.zeroBelow,
    required this.sourceId,
    this.endRow = const [],
  });

  /// 표 식별자(지급일이 다르면 다른 표).
  final String id;
  final int year;
  final List<List<int>> rows;

  /// 이 금액 미만이면 甲은 0엔, 乙은 3.063%.
  final int zeroBelow;
  final String sourceId;

  /// 표 마지막 줄 "740,000円" 정확히 그 금액의 세액(甲 0~7명, 乙).
  final List<int> endRow;

  /// 표의 산식 구간 시작. 이 금액은 [endRow]로, 넘으면 계산하지 않는다.
  int get tableEnd => rows.last[1];
}

const withholdingTable2026 = WithholdingTable(
  id: '令和8年分 月額表',
  year: 2026,
  rows: monthlyTable2026,
  zeroBelow: 105000,
  sourceId: 'TX-6',
  endRow: [71680, 65210, 58750, 52290, 45810, 39350, 32890, 26410, 259200],
);

const withholdingTable2027 = WithholdingTable(
  id: '令和9年分 月額表',
  year: 2027,
  rows: monthlyTable2027,
  zeroBelow: 111000,
  sourceId: 'TX-7',
  endRow: [71000, 64540, 58060, 51600, 45140, 38670, 32200, 25740, 259000],
);

/// 지급일이 속한 해의 월액표. 확인한 표가 없으면 null.
WithholdingTable? monthlyTableFor(LocalDate payDate) => switch (payDate.year) {
  2026 => withholdingTable2026,
  2027 => withholdingTable2027,
  _ => null,
};

class WithholdingAmount {
  const WithholdingAmount(this.table, this.amount);

  final WithholdingTable table;
  final int amount;
}

class WithholdingResult {
  const WithholdingResult.ok(WithholdingAmount this.value) : gap = null;
  const WithholdingResult.gap(TaxGap this.gap) : value = null;

  final WithholdingAmount? value;
  final TaxGap? gap;
}

/// 월급 원천징수(월액표). [taxableAmount]는 그 달 급여에서 사회보험료 등을 뺀 금액.
WithholdingResult monthlyWithholding({
  required LocalDate payDate,
  required WithholdingColumn column,
  required int taxableAmount,
  int dependents = 0,
}) {
  final table = monthlyTableFor(payDate);
  if (table == null) return const WithholdingResult.gap(TaxGap.yearNotSupported);
  if (taxableAmount < 0 || dependents < 0) {
    throw ArgumentError(tr('금액과 부양 인원은 0 이상이어야 해요'));
  }
  if (taxableAmount > table.tableEnd) return const WithholdingResult.gap(TaxGap.overTableRange);
  if (taxableAmount < table.zeroBelow) {
    final amount = column == WithholdingColumn.kou ? 0 : taxableAmount * 3063 ~/ 100000;
    return WithholdingResult.ok(WithholdingAmount(table, amount));
  }
  // 표의 각 줄: [이상, 미만, 甲 0~7명, 乙]. 정확히 740,000엔은 마지막 줄([甲 0~7명, 乙]).
  final row = taxableAmount == table.tableEnd
      ? [taxableAmount, taxableAmount + 1, ...table.endRow]
      : table.rows.firstWhere((r) => taxableAmount >= r[0] && taxableAmount < r[1]);
  if (column == WithholdingColumn.otsu) return WithholdingResult.ok(WithholdingAmount(table, row[10]));
  final base = row[2 + (dependents > 7 ? 7 : dependents)];
  final amount = dependents > 7 ? (base - 1610 * (dependents - 7)).clamp(0, base) : base;
  return WithholdingResult.ok(WithholdingAmount(table, amount));
}

/// 비거주자의 일본 국내 근무 급여 원천징수(20.42%). 2026년 지급분만 확인했다.
WithholdingResult nonResidentWithholding({required LocalDate payDate, required int gross}) {
  if (payDate.year != 2026) return const WithholdingResult.gap(TaxGap.yearNotSupported);
  return WithholdingResult.ok(
    WithholdingAmount(
      const WithholdingTable(id: '非居住者 20.42%', year: 2026, rows: [], zeroBelow: 0, sourceId: 'TX-8'),
      gross * 2042 ~/ 10000,
    ),
  );
}

// ─────────────────────────────────────────── 주민세(도쿄 23구)

class ResidentTaxInput {
  const ResidentTaxInput({
    required this.fiscalYear,
    required this.grossSalary,
    required this.socialInsurance,
    this.isStudent = false,
    this.nonLaborIncome = 0,
    this.dependents = 0,
    this.otherDeductions = 0,
  });

  /// 부과 연도(2026 = 令和8年度, 2025년 소득 / 2027 = 令和9年度, 2026년 소득).
  final int fiscalYear;

  /// 전년 1~12월 급여 합계.
  final int grossSalary;
  final int socialInsurance;
  final bool isStudent;
  final int nonLaborIncome;
  final int dependents;
  final int otherDeductions;

  int get incomeYear => fiscalYear - 1;
}

class ResidentTaxEstimate {
  const ResidentTaxEstimate({
    required this.input,
    required this.totalIncome,
    required this.exempt,
    this.studentDeduction = 0,
    this.taxableIncome = 0,
    this.adjustmentCredit = 0,
    this.wardTotal = 0,
    this.metroTotal = 0,
    this.forestTax = 0,
  });

  final ResidentTaxInput input;
  final int totalIncome;

  /// 합계소득이 비과세 기준 이하라 균등할·소득할 모두 없음.
  final bool exempt;
  final int studentDeduction;
  final int taxableIncome;
  final int adjustmentCredit;

  /// 특별구민세(소득할 6% − 조정공제 3% + 균등할 3,000엔, 100엔 미만 버림).
  final int wardTotal;

  /// 도민세(소득할 4% − 조정공제 2% + 균등할 1,000엔, 100엔 미만 버림).
  final int metroTotal;

  /// 삼림환경세(국세, 균등할과 함께 1,000엔).
  final int forestTax;

  int get total => wardTotal + metroTotal + forestTax;
}

class ResidentTaxResult {
  const ResidentTaxResult.ok(ResidentTaxEstimate this.estimate) : gap = null;
  const ResidentTaxResult.gap(TaxGap this.gap) : estimate = null;

  final ResidentTaxEstimate? estimate;
  final TaxGap? gap;
}

/// 도쿄 23구 주민세 추정(1월 1일에 23구에 살았던 사람, 급여 소득, 부양가족 없음).
ResidentTaxResult residentTaxEstimate(ResidentTaxInput input) {
  if (input.fiscalYear != 2026 && input.fiscalYear != 2027) {
    return const ResidentTaxResult.gap(TaxGap.yearNotSupported);
  }
  if (input.dependents > 0) return const ResidentTaxResult.gap(TaxGap.dependentsNotSupported);
  if (input.grossSalary > 8500000) return const ResidentTaxResult.gap(TaxGap.incomeTooHigh);
  final salary = salaryIncome(input.incomeYear, input.grossSalary)!;
  final total = salary + input.nonLaborIncome;
  // 비과세: 합계소득 35만 × (부양 + 1) + 10만 이하(1인 45만 엔).
  if (total <= 450000) {
    return ResidentTaxResult.ok(ResidentTaxEstimate(input: input, totalIncome: total, exempt: true));
  }
  final studentLimit = input.fiscalYear == 2026 ? 850000 : 890000;
  final student = input.isStudent && total <= studentLimit && input.nonLaborIncome <= 100000;
  final studentDeduction = student ? 260000 : 0;
  final deductions = 430000 + studentDeduction + input.socialInsurance + input.otherDeductions;
  final taxable = floorTo(total - deductions, 1000);
  // 조정공제: 인적공제 차이(기초 5만 + 근로학생 1만)의 5%(구 3%·도 2%).
  final personalGap = 50000 + (student ? 10000 : 0);
  final creditBase = taxable <= 2000000
      ? (personalGap < taxable ? personalGap : taxable)
      : ((personalGap - (taxable - 2000000)) < 50000 ? 50000 : personalGap - (taxable - 2000000));
  final wardCredit = creditBase * 3 ~/ 100;
  final metroCredit = creditBase * 2 ~/ 100;
  final wardIncome = (taxable * 6 ~/ 100 - wardCredit).clamp(0, 1 << 40);
  final metroIncome = (taxable * 4 ~/ 100 - metroCredit).clamp(0, 1 << 40);
  return ResidentTaxResult.ok(
    ResidentTaxEstimate(
      input: input,
      totalIncome: total,
      exempt: false,
      studentDeduction: studentDeduction,
      taxableIncome: taxable,
      adjustmentCredit: wardCredit + metroCredit,
      wardTotal: floorTo(wardIncome + 3000, 100),
      metroTotal: floorTo(metroIncome + 1000, 100),
      forestTax: 1000,
    ),
  );
}

// ─────────────────────────────────────────── 국민건강보험(세타가야구)

enum NhiReduction {
  none(0),
  twenty(20),
  fifty(50),
  seventy(70);

  const NhiReduction(this.percent);

  final int percent;
}

class NhiInput {
  const NhiInput({
    required this.fiscalYear,
    required this.previousYearIncome,
    required this.age,
    this.months = 12,
    this.salaryEarner = true,
  });

  /// 보험 연도(2026 = 2026년 4월~2027년 3월).
  final int fiscalYear;

  /// 전년 소득(급여만이면 급여소득). 신고하지 않았으면 경감을 받지 못할 수 있음.
  final int previousYearIncome;

  /// 그해 나이(40~64세만 개호분).
  final int age;

  /// 가입 개월 수(1~12).
  final int months;

  /// 전년 급여 수입이 55만 엔을 넘었는지(경감 기준의 급여소득자 수).
  final bool salaryEarner;
}

class NhiPart {
  const NhiPart(this.incomePart, this.perCapita, this.cap);

  final int incomePart;
  final int perCapita;
  final int cap;

  int get total {
    final sum = incomePart + perCapita;
    return sum > cap ? cap : sum;
  }
}

class NhiEstimate {
  const NhiEstimate({
    required this.input,
    required this.assessmentBase,
    required this.reduction,
    required this.medical,
    required this.support,
    required this.care,
    required this.child,
  });

  final NhiInput input;

  /// 賦課基準額 = 전년 소득 − 43만 엔.
  final int assessmentBase;
  final NhiReduction reduction;
  final NhiPart medical;
  final NhiPart support;
  final NhiPart care;
  final NhiPart child;

  int get total => medical.total + support.total + care.total + child.total;
}

/// 세타가야구 국민건강보험료(2026년도, 1인 세대). 원 단위 추정이라 고지액과
/// 끝자리가 다를 수 있다.
NhiEstimate? setagayaNhiEstimate(NhiInput input) {
  if (input.fiscalYear != 2026) return null;
  if (input.months < 1 || input.months > 12 || input.age < 0) return null;
  final base = input.previousYearIncome - 430000;
  final assessment = base < 0 ? 0 : base;
  final income = input.previousYearIncome < 0 ? 0 : input.previousYearIncome;
  // 균등할 경감(1인 세대, 급여소득자 1명 기준): 7할 43만, 5할 74만, 2할 100만 엔 이하.
  final reduction = income <= 430000
      ? NhiReduction.seventy
      : income <= 430000 + 310000
      ? NhiReduction.fifty
      : income <= 430000 + 570000
      ? NhiReduction.twenty
      : NhiReduction.none;
  int incomePart(int bp) => assessment * bp * input.months ~/ (10000 * 12);
  int perCapita(int yen) => yen * (100 - reduction.percent) * input.months ~/ (100 * 12);
  final careApplies = input.age >= 40 && input.age <= 64;
  final childApplies = input.age >= 18;
  return NhiEstimate(
    input: input,
    assessmentBase: assessment,
    reduction: reduction,
    medical: NhiPart(incomePart(751), perCapita(47600), 670000),
    support: NhiPart(incomePart(280), perCapita(17600), 260000),
    care: careApplies ? NhiPart(incomePart(243), perCapita(17800), 170000) : const NhiPart(0, 0, 0),
    child: NhiPart(incomePart(27), childApplies ? perCapita(1873) : 0, 30000),
  );
}

// ─────────────────────────────────────────── 국민연금

/// 국민연금 제1호 월 보험료. 2026년 4월~2027년 3월분만 확인(17,920엔).
int? nationalPensionMonthly(LocalDate month) {
  final m = month.firstOfMonth;
  if (m.isBefore(LocalDate(2026, 4, 1)) || m.isAfter(LocalDate(2027, 3, 1))) return null;
  return 17920;
}

/// 학생납부특례 소득 기준: 전년 소득 ≤ 128만 + 부양 × 38만 + 사회보험료공제 등.
bool studentPensionDeferralIncomeOk({
  required int previousYearIncome,
  int dependents = 0,
  int socialInsuranceDeduction = 0,
}) => previousYearIncome <= 1280000 + dependents * 380000 + socialInsuranceDeduction;

// ─────────────────────────────────────────── 거주 구분·급여 종류

/// 세법상 거주 구분(No.2875). 사용자가 고르기 전에는 null(모름)로 둔다.
enum Residency { resident, nonResident }

/// 급여 종류. 월급만 표를 넣었고 일급(丙)·상여는 명세서 금액만 기록한다.
enum PayKind { monthly, daily, bonus }

/// 명세서 한 장에서 회사가 뗐어야 할 소득세 추정.
///
/// 거주 구분을 모르면 계산하지 않는다. 비거주자는 월액표가 아니라 총지급액의
/// 20.42%이고, 거주자는 사회보험료 등을 뺀 금액으로 월액표를 찾는다.
WithholdingResult expectedWithholding({
  required Residency? residency,
  required PayKind kind,
  required LocalDate payDate,
  required int gross,
  int socialInsurance = 0,
  WithholdingColumn column = WithholdingColumn.kou,
  int dependents = 0,
}) {
  if (residency == null) return const WithholdingResult.gap(TaxGap.residencyUnknown);
  if (kind != PayKind.monthly) return const WithholdingResult.gap(TaxGap.tableNotInstalled);
  if (residency == Residency.nonResident) {
    return nonResidentWithholding(payDate: payDate, gross: gross);
  }
  final taxable = gross - socialInsurance;
  return monthlyWithholding(
    payDate: payDate,
    column: column,
    taxableAmount: taxable < 0 ? 0 : taxable,
    dependents: dependents,
  );
}

// ─────────────────────────────────────────── 한일 조세조약 제20조(학생)

/// 받은 돈의 성격.
enum TreatyIncome {
  /// 일본 사업주가 일본에서 주는 급여(알바 급여).
  japaneseEmployerPay,

  /// 생활비·학비로 일본 밖에서 보내 오는 돈(가족 송금, 해외 장학금 등).
  paymentFromAbroad,
}

enum TreatyOutcome {
  /// 제20조로 면제되지 않음. 일반 규칙대로 과세.
  notExempt,

  /// 조건을 맞추면 면제될 수 있음. 앱은 자동으로 세금을 줄이지 않는다.
  reviewCandidate,
}

/// 日韓租税条約 第20条: 교육·훈련을 위해 머무는 학생이 생계·교육을 위해 받는 돈은
/// "일본 밖에서 지급되는 경우에 한해" 면제. 그래서 일본 알바 급여는 해당하지 않는다.
TreatyOutcome koreaJapanTreatyArticle20(TreatyIncome kind) => switch (kind) {
  TreatyIncome.japaneseEmployerPay => TreatyOutcome.notExempt,
  TreatyIncome.paymentFromAbroad => TreatyOutcome.reviewCandidate,
};

// ─────────────────────────────────────────── 지역(1월 1일 주소지)

/// 도쿄 23구. 주민세 세율·균등할은 23구 공통이라 모두 계산하고,
/// 국민건강보험료는 세타가야구 자료만 확인했다.
enum TokyoWard {
  chiyoda('千代田区'),
  chuo('中央区'),
  minato('港区'),
  shinjuku('新宿区'),
  bunkyo('文京区'),
  taito('台東区'),
  sumida('墨田区'),
  koto('江東区'),
  shinagawa('品川区'),
  meguro('目黒区'),
  ota('大田区'),
  setagaya('世田谷区'),
  shibuya('渋谷区'),
  nakano('中野区'),
  suginami('杉並区'),
  toshima('豊島区'),
  kita('北区'),
  arakawa('荒川区'),
  itabashi('板橋区'),
  nerima('練馬区'),
  adachi('足立区'),
  katsushika('葛飾区'),
  edogawa('江戸川区');

  const TokyoWard(this.japanese);

  final String japanese;

  static TokyoWard? byName(String? name) {
    for (final w in values) {
      if (w.name == name) return w;
    }
    return null;
  }
}

/// 1월 1일 주소지 기준 주민세 추정. 23구가 아니면 고지서 금액을 직접 넣게 한다.
ResidentTaxResult residentTaxFor({required TokyoWard? jan1Ward, required ResidentTaxInput input}) {
  if (jan1Ward == null) return const ResidentTaxResult.gap(TaxGap.municipalityNotSupported);
  return residentTaxEstimate(input);
}

class NhiResult {
  const NhiResult.ok(NhiEstimate this.estimate) : gap = null;
  const NhiResult.gap(TaxGap this.gap) : estimate = null;

  final NhiEstimate? estimate;
  final TaxGap? gap;
}

/// 국민건강보험료 추정. 세타가야구 2026년도만 계산하고, 나이·전년 소득이 없으면
/// 숫자를 만들지 않는다(고지서 금액을 입력하게 한다).
NhiResult nhiFor({
  required TokyoWard? ward,
  required int fiscalYear,
  required int? previousYearIncome,
  required int? age,
  int months = 12,
}) {
  if (ward != TokyoWard.setagaya) return const NhiResult.gap(TaxGap.municipalityNotSupported);
  if (fiscalYear != 2026) return const NhiResult.gap(TaxGap.yearNotSupported);
  if (previousYearIncome == null || age == null) return const NhiResult.gap(TaxGap.missingInput);
  final estimate = setagayaNhiEstimate(
    NhiInput(fiscalYear: fiscalYear, previousYearIncome: previousYearIncome, age: age, months: months),
  );
  return estimate == null ? const NhiResult.gap(TaxGap.missingInput) : NhiResult.ok(estimate);
}

/// 국민연금 한 달. 학생납부특례가 승인된 달은 "유예"다(면제가 아니고 10년 안에 추납 가능).
class PensionMonth {
  const PensionMonth({required this.month, required this.premium, required this.deferred});

  final LocalDate month;
  final int premium;
  final bool deferred;

  /// 이번 달에 낼 돈. 유예된 달은 0이지만 [premium]은 그대로 남긴다.
  int get dueNow => deferred ? 0 : premium;
}

PensionMonth? pensionForMonth(LocalDate month, {bool studentDeferralApproved = false}) {
  final premium = nationalPensionMonthly(month);
  if (premium == null) return null;
  return PensionMonth(month: month.firstOfMonth, premium: premium, deferred: studentDeferralApproved);
}
