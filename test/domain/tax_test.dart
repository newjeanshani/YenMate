// 세금 계산 테스트. 기대값은 함수로 만들지 않고 국세청·구청 자료의 표와 예시에서
// 손으로 옮겨 적었다(명세 "구현과 같은 함수로 기대값을 만들지 않는다").
//
// 출처(2026-12-06 확인):
//  - 給与所得控除後の給与等の金額の表(令和8年分) — TX-3
//  - 算出所得税額の速算表・基礎控除額の表(令和8年分) — TX-4
//  - 源泉徴収税額表 月額表(令和8年分 / 令和9年分) — TX-6 / TX-7
//  - 東京23区の住民税(令和8年度版), 令和9年度から変わる住民税 — RT-1 / RT-2
//  - 世田谷区 国民健康保険料(令和8年度) — SI-1 / SI-2
import 'package:flutter_test/flutter_test.dart';
import 'package:yenmate/domain/local_date.dart';
import 'package:yenmate/domain/sources.dart';
import 'package:yenmate/domain/tax/jp_tax.dart';

void main() {
  group('급여소득(給与所得控除後の金額, 令和8年分 표)', () {
    test('표 경계 직전·경계·직후', () {
      const cases = {
        0: 0,
        740999: 0,
        741000: 1000,
        1630000: 890000,
        2000000: 1260000,
        2190999: 1450999,
        2191000: 1451000,
        2192999: 1451000,
        2193000: 1453000,
        2195999: 1453000,
        2196000: 1456000,
        2199999: 1456000,
        2200000: 1460000,
        2203999: 1460000,
        2204000: 1462800,
        3596000: 2437200,
        3600000: 2440000,
        6184000: 4507200,
        6187999: 4507200,
        6524000: 4779200,
      };
      cases.forEach((gross, expected) {
        expect(salaryIncome(2026, gross), expected, reason: '급여 $gross엔');
      });
    });

    test('2025년분은 최저 65만 엔 공제(주민세 2026년도용), 확인하지 않은 연도는 null', () {
      expect(salaryIncome(2025, 650999), 0);
      expect(salaryIncome(2025, 1100000), 450000);
      expect(salaryIncome(2025, 1500000), 850000);
      expect(salaryIncome(2024, 1000000), isNull);
      expect(salaryIncome(2028, 1000000), isNull);
    });
  });

  group('기초공제·근로학생공제', () {
    test('기초공제 표(令和8年分)', () {
      int? b(int total) => basicDeduction(2026, total, resident: true);
      expect(b(4890000), 1040000);
      expect(b(4890001), 670000);
      expect(b(6550000), 670000);
      expect(b(6550001), 620000);
      expect(b(23500000), 620000);
      expect(b(23500001), 480000);
      expect(b(24000001), 320000);
      expect(b(24500001), 160000);
      expect(b(25000000), 160000);
      expect(b(25000001), 0);
      expect(basicDeduction(2026, 1000000, resident: false), 620000, reason: '비거주자는 본칙 62만 엔');
      expect(basicDeduction(2025, 1000000, resident: true), isNull);
    });

    test('Q26 근로학생: 합계소득 890,000은 대상, 890,001은 제외, 근로 외 100,001이면 제외', () {
      bool q(int total, {int other = 0, bool student = true}) =>
          workingStudentQualifies(year: 2026, isStudent: student, totalIncome: total, nonLaborIncome: other);
      expect(q(890000), isTrue);
      expect(q(890001), isFalse);
      expect(q(800000, other: 100000), isTrue);
      expect(q(800000, other: 100001), isFalse);
      expect(q(500000, student: false), isFalse);
      expect(workingStudentDeduction, 270000);
    });
  });

  test('속산표 각 구간 끝', () {
    expect(incomeTaxOn(0), 0);
    expect(incomeTaxOn(999), 0, reason: '1,000엔 미만 버림');
    expect(incomeTaxOn(220000), 11000);
    expect(incomeTaxOn(1950000), 97500);
    expect(incomeTaxOn(1951000), 97600);
    expect(incomeTaxOn(3300000), 232500);
    expect(incomeTaxOn(6950000), 962500);
    expect(incomeTaxOn(9000000), 1434000);
    expect(incomeTaxOn(18000000), 4404000);
    expect(incomeTaxOn(40000000), 13204000);
  });

  group('연말정산 추정(2026년분)', () {
    test('Q25 연급여 200만 → 과세 220,000, 연세액 11,200 / Q32 원천 15,000이면 환급 3,800', () {
      final r = yearEndEstimate(
        const YearEndInput(year: 2026, grossSalary: 2000000, socialInsurance: 0, withheld: 15000),
      );
      final e = r.estimate!;
      expect(e.salaryIncome, 1260000);
      expect(e.basicDeduction, 1040000);
      expect(e.studentDeduction, 0);
      expect(e.taxableIncome, 220000);
      expect(e.baseTax, 11000);
      expect(e.annualTax, 11200);
      expect(e.difference, 3800);
    });

    test('학생이고 급여 163만 엔이면 연세액 0(근로학생공제 27만)', () {
      final e = yearEndEstimate(
        const YearEndInput(year: 2026, grossSalary: 1630000, socialInsurance: 0, withheld: 5000, isStudent: true),
      ).estimate!;
      expect(e.salaryIncome, 890000);
      expect(e.studentDeduction, 270000);
      expect(e.taxableIncome, 0);
      expect(e.annualTax, 0);
      expect(e.difference, 5000);
    });

    test('2027년분·고소득은 숫자를 만들지 않음', () {
      expect(
        yearEndEstimate(const YearEndInput(year: 2027, grossSalary: 2000000, socialInsurance: 0, withheld: 0)).gap,
        TaxGap.yearNotSupported,
      );
      final high = yearEndEstimate(
        const YearEndInput(year: 2026, grossSalary: 8500001, socialInsurance: 0, withheld: 0),
      );
      expect(high.estimate, isNull);
      expect(high.gap, TaxGap.incomeTooHigh);
    });
  });

  group('월급 원천징수(월액표)', () {
    final pay2026 = LocalDate(2026, 6, 25);
    final pay2027 = LocalDate(2027, 6, 25);
    int kou(LocalDate d, int amount, [int dep = 0]) => monthlyWithholding(
      payDate: d,
      column: WithholdingColumn.kou,
      taxableAmount: amount,
      dependents: dep,
    ).value!.amount;
    int otsu(LocalDate d, int amount) =>
        monthlyWithholding(payDate: d, column: WithholdingColumn.otsu, taxableAmount: amount).value!.amount;

    test('Q27 2026년 지급 100,000 → 甲 0 / 乙 3,063', () {
      expect(kou(pay2026, 100000), 0);
      expect(otsu(pay2026, 100000), 3063);
      expect(kou(pay2026, 104999), 0);
      expect(otsu(pay2026, 104999), 3216);
    });

    test('2026년 표 행(국세청 PDF에서 옮김)', () {
      expect(kou(pay2026, 105000), 170);
      expect(otsu(pay2026, 105000), 3800);
      expect(kou(pay2026, 107000), 280);
      expect(kou(pay2026, 168999), 3200);
      expect(kou(pay2026, 167000, 1), 1580);
      expect(otsu(pay2026, 167000), 11000);
      expect(kou(pay2026, 201000, 2), 1170);
      expect(otsu(pay2026, 202999), 20400);
      expect(kou(pay2026, 302000, 4), 1590);
      expect(kou(pay2026, 302000, 5), 0);
      expect(otsu(pay2026, 304999), 54500);
      expect(kou(pay2026, 500000), 28190);
      expect(kou(pay2026, 500000, 7), 4830);
      expect(otsu(pay2026, 500000), 145700);
      expect(kou(pay2026, 739999), 71380);
      expect(otsu(pay2026, 737000), 257700);
      expect(kou(pay2026, 740000), 71680, reason: '표 마지막 줄 "740,000円"');
      expect(kou(pay2026, 740000, 7), 26410);
      expect(otsu(pay2026, 740000), 259200);
    });

    test('2027년 표 행(국세청 PDF에서 옮김): 甲 0엔 기준이 111,000엔', () {
      expect(kou(pay2027, 110999), 0);
      expect(otsu(pay2027, 105000), 3216);
      expect(kou(pay2027, 111000), 140);
      expect(otsu(pay2027, 111000), 4000);
      expect(kou(pay2027, 167000), 3000);
      expect(kou(pay2027, 167000, 1), 1390);
      expect(otsu(pay2027, 167000), 10800);
      expect(kou(pay2027, 500000), 27520);
      expect(kou(pay2027, 740000), 71000);
      expect(otsu(pay2027, 740000), 259000);
    });

    test('Q28 2026-12-31과 2027-01-01 지급일은 다른 표, 표 금액에 세금을 다시 더하지 않음', () {
      final dec31 = LocalDate(2026, 12, 31);
      final jan1 = LocalDate(2027, 1, 1);
      final a = monthlyWithholding(payDate: dec31, column: WithholdingColumn.otsu, taxableAmount: 100000);
      final b = monthlyWithholding(payDate: jan1, column: WithholdingColumn.otsu, taxableAmount: 100000);
      expect(a.value!.table.id, '令和8年分 月額表');
      expect(b.value!.table.id, '令和9年分 月額表');
      expect(a.value!.amount, 3063);
      expect(b.value!.amount, 3063, reason: '표 금액에 특별세를 다시 더하지 않음');
      expect(kou(dec31, 100000), 0);
      expect(kou(jan1, 100000), 0);
      // 같은 111,000엔이라도 표가 바뀌면 甲 세액이 달라진다(2026: 480 / 2027: 140).
      expect(kou(dec31, 111000), 480);
      expect(kou(jan1, 111000), 140);
      expect(monthlyTableFor(LocalDate(2025, 12, 31)), isNull);
      expect(monthlyTableFor(LocalDate(2028, 1, 1)), isNull);
    });

    test('표 구조: 빈틈없이 이어지고 세액이 줄지 않음', () {
      for (final t in [withholdingTable2026, withholdingTable2027]) {
        expect(t.rows.first[0], t.zeroBelow);
        expect(t.tableEnd, 740000);
        for (var i = 1; i < t.rows.length; i++) {
          expect(t.rows[i][0], t.rows[i - 1][1], reason: '${t.id} $i행 시작');
          for (var c = 2; c <= 10; c++) {
            expect(t.rows[i][c] >= t.rows[i - 1][c], isTrue, reason: '${t.id} $i행 $c열');
          }
        }
        expect(sourceById(t.sourceId).url, startsWith('https://www.nta.go.jp/'));
      }
    });

    test('740,000엔 초과(산식 구간)는 계산하지 않음', () {
      final r = monthlyWithholding(payDate: pay2026, column: WithholdingColumn.kou, taxableAmount: 740001);
      expect(r.value, isNull);
      expect(r.gap, TaxGap.overTableRange);
    });

    test('Q29 비거주자 100,000 → 20,420 / 거주 구분 모름 → 숫자 없음', () {
      final non = expectedWithholding(
        residency: Residency.nonResident,
        kind: PayKind.monthly,
        payDate: pay2026,
        gross: 100000,
        socialInsurance: 14000,
      );
      expect(non.value!.amount, 20420, reason: '사회보험료를 빼지 않고 총지급액의 20.42%');
      final unknown = expectedWithholding(residency: null, kind: PayKind.monthly, payDate: pay2026, gross: 100000);
      expect(unknown.value, isNull);
      expect(unknown.gap, TaxGap.residencyUnknown);
      final resident = expectedWithholding(
        residency: Residency.resident,
        kind: PayKind.monthly,
        payDate: pay2026,
        gross: 120000,
        socialInsurance: 13000,
      );
      expect(resident.value!.amount, 280, reason: '120,000 − 13,000 = 107,000 → 甲 280');
    });

    test('Q45 일급·상여는 표를 넣지 않아 숫자 없음', () {
      for (final kind in [PayKind.daily, PayKind.bonus]) {
        final r = expectedWithholding(residency: Residency.resident, kind: kind, payDate: pay2026, gross: 50000);
        expect(r.value, isNull);
        expect(r.gap, TaxGap.tableNotInstalled);
      }
    });
  });

  test('Q30 한일 조세조약 제20조: 일본 알바 급여는 면제 아님, 국외 송금은 검토 대상', () {
    expect(koreaJapanTreatyArticle20(TreatyIncome.japaneseEmployerPay), TreatyOutcome.notExempt);
    expect(koreaJapanTreatyArticle20(TreatyIncome.paymentFromAbroad), TreatyOutcome.reviewCandidate);
  });

  group('주민세(도쿄 23구)', () {
    test('2027년도(2026년 급여 200만, 학생 아님) → 85,500엔', () {
      final e = residentTaxEstimate(const ResidentTaxInput(fiscalYear: 2027, grossSalary: 2000000, socialInsurance: 0))
          .estimate!;
      expect(e.totalIncome, 1260000);
      expect(e.taxableIncome, 830000);
      expect(e.adjustmentCredit, 2500);
      expect(e.wardTotal, 51300);
      expect(e.metroTotal, 33200);
      expect(e.forestTax, 1000);
      expect(e.total, 85500);
    });

    test('2027년도 학생(급여 150만) → 9,000엔', () {
      final e = residentTaxEstimate(
        const ResidentTaxInput(fiscalYear: 2027, grossSalary: 1500000, socialInsurance: 0, isStudent: true),
      ).estimate!;
      expect(e.totalIncome, 760000);
      expect(e.studentDeduction, 260000);
      expect(e.taxableIncome, 70000);
      expect(e.wardTotal, 5400);
      expect(e.metroTotal, 2600);
      expect(e.total, 9000);
    });

    test('2026년도: 합계소득 45만 엔 이하면 비과세, 1엔 넘으면 과세', () {
      final exempt = residentTaxEstimate(
        const ResidentTaxInput(fiscalYear: 2026, grossSalary: 1100000, socialInsurance: 0),
      ).estimate!;
      expect(exempt.exempt, isTrue);
      expect(exempt.total, 0);
      final taxed = residentTaxEstimate(
        const ResidentTaxInput(fiscalYear: 2026, grossSalary: 1101000, socialInsurance: 0),
      ).estimate!;
      expect(taxed.exempt, isFalse);
      expect(taxed.taxableIncome, 21000);
      expect(taxed.wardTotal, 3600);
      expect(taxed.metroTotal, 1400);
      expect(taxed.total, 6000);
    });

    test('2026년도 학생 기준은 85만, 2027년도는 89만', () {
      final y2026 = residentTaxEstimate(
        const ResidentTaxInput(fiscalYear: 2026, grossSalary: 1500000, socialInsurance: 0, isStudent: true),
      ).estimate!;
      expect(y2026.totalIncome, 850000);
      expect(y2026.studentDeduction, 260000);
      final over = residentTaxEstimate(
        const ResidentTaxInput(fiscalYear: 2026, grossSalary: 1501000, socialInsurance: 0, isStudent: true),
      ).estimate!;
      expect(over.studentDeduction, 0);
    });

    test('Q31 1월 1일 주소가 23구 밖이면 숫자 없음, 부양가족·미확인 연도도 숫자 없음', () {
      const input = ResidentTaxInput(fiscalYear: 2027, grossSalary: 2000000, socialInsurance: 0);
      expect(residentTaxFor(jan1Ward: TokyoWard.setagaya, input: input).estimate!.total, 85500);
      final other = residentTaxFor(jan1Ward: null, input: input);
      expect(other.estimate, isNull);
      expect(other.gap, TaxGap.municipalityNotSupported);
      expect(
        residentTaxEstimate(
          const ResidentTaxInput(fiscalYear: 2027, grossSalary: 2000000, socialInsurance: 0, dependents: 1),
        ).gap,
        TaxGap.dependentsNotSupported,
      );
      expect(
        residentTaxEstimate(const ResidentTaxInput(fiscalYear: 2028, grossSalary: 2000000, socialInsurance: 0)).gap,
        TaxGap.yearNotSupported,
      );
    });
  });

  group('국민건강보험(세타가야구 2026년도)', () {
    test('Q47 22세·12개월·기초 100만 엔·경감 없음 → 172,873엔, 개호 0', () {
      final r = nhiFor(ward: TokyoWard.setagaya, fiscalYear: 2026, previousYearIncome: 1430000, age: 22);
      final e = r.estimate!;
      expect(e.assessmentBase, 1000000);
      expect(e.reduction, NhiReduction.none);
      expect(e.medical.total, 122700);
      expect(e.support.total, 45600);
      expect(e.care.total, 0);
      expect(e.child.total, 4573);
      expect(e.total, 172873);
    });

    test('균등할 경감 단계(1인, 급여소득자): 43만·74만·100만 엔 경계', () {
      NhiReduction red(int income) =>
          nhiFor(ward: TokyoWard.setagaya, fiscalYear: 2026, previousYearIncome: income, age: 22).estimate!.reduction;
      expect(red(430000), NhiReduction.seventy);
      expect(red(430001), NhiReduction.fifty);
      expect(red(740000), NhiReduction.fifty);
      expect(red(740001), NhiReduction.twenty);
      expect(red(1000000), NhiReduction.twenty);
      expect(red(1000001), NhiReduction.none);
      final low = nhiFor(ward: TokyoWard.setagaya, fiscalYear: 2026, previousYearIncome: 0, age: 22).estimate!;
      expect(low.medical.total, 14280, reason: '47,600엔의 3할');
      expect(low.support.total, 5280);
    });

    test('40~64세는 개호분이 붙음', () {
      final e = nhiFor(ward: TokyoWard.setagaya, fiscalYear: 2026, previousYearIncome: 1430000, age: 40).estimate!;
      expect(e.care.total, 24300 + 17800);
    });

    test('Q36 나이·전년 소득이 없거나 세타가야구가 아니면 숫자 없음', () {
      expect(
        nhiFor(ward: TokyoWard.setagaya, fiscalYear: 2026, previousYearIncome: null, age: 22).gap,
        TaxGap.missingInput,
      );
      expect(
        nhiFor(ward: TokyoWard.setagaya, fiscalYear: 2026, previousYearIncome: 1, age: null).gap,
        TaxGap.missingInput,
      );
      expect(
        nhiFor(ward: TokyoWard.nerima, fiscalYear: 2026, previousYearIncome: 1, age: 22).gap,
        TaxGap.municipalityNotSupported,
      );
      expect(
        nhiFor(ward: TokyoWard.setagaya, fiscalYear: 2027, previousYearIncome: 1, age: 22).gap,
        TaxGap.yearNotSupported,
      );
    });
  });

  group('국민연금', () {
    test('Q35 2026년 12월 17,920엔, 학생납부특례 승인 달은 유예(면제 아님)', () {
      final normal = pensionForMonth(LocalDate(2026, 12, 15))!;
      expect(normal.premium, 17920);
      expect(normal.dueNow, 17920);
      expect(normal.deferred, isFalse);
      final deferred = pensionForMonth(LocalDate(2026, 12, 1), studentDeferralApproved: true)!;
      expect(deferred.dueNow, 0);
      expect(deferred.premium, 17920, reason: '나중에 추납할 수 있는 금액으로 남김');
      expect(deferred.deferred, isTrue);
      expect(pensionForMonth(LocalDate(2026, 3, 1)), isNull);
      expect(pensionForMonth(LocalDate(2027, 3, 31))!.premium, 17920);
      expect(pensionForMonth(LocalDate(2027, 4, 1)), isNull);
    });

    test('학생납부특례 소득 기준 128만 엔', () {
      expect(studentPensionDeferralIncomeOk(previousYearIncome: 1280000), isTrue);
      expect(studentPensionDeferralIncomeOk(previousYearIncome: 1280001), isFalse);
      expect(studentPensionDeferralIncomeOk(previousYearIncome: 1600000, dependents: 1), isTrue);
    });
  });

  test('모든 출처에 확인일과 https 주소가 있음', () {
    final ids = <String>{};
    for (final s in officialSources) {
      expect(ids.add(s.id), isTrue, reason: '중복 ${s.id}');
      expect(s.url, startsWith('https://'));
      expect(s.checkedOn, '2026-12-06');
    }
    expect(TokyoWard.byName('setagaya'), TokyoWard.setagaya);
    expect(TokyoWard.byName('osaka'), isNull);
    expect(TokyoWard.values, hasLength(23));
  });
}
