// 물가 연동 생활비. 지수와 조사값은 공표 자료에서 손으로 옮겼고(LC-1·LC-2),
// 기대값은 분수로 따로 계산해 적었다.
import 'package:flutter_test/flutter_test.dart';
import 'package:yenmate/domain/ledger.dart';
import 'package:yenmate/domain/living_cost.dart';
import 'package:yenmate/domain/local_date.dart';

void main() {
  group('물가 변화율', () {
    test('2026년 10월 ÷ 2023·2024년 평균의 중간', () {
      // 식료: 104.3 ÷ ((89.7 + 93.6) ÷ 2) = 1.13802…
      expect(CpiGroup.food.sinceSurvey.toDecimalString(4), '1.1380');
      expect(CpiGroup.housing.sinceSurvey.toDecimalString(4), '1.0268');
      expect(CpiGroup.utilities.sinceSurvey.toDecimalString(4), '1.0602');
      expect(CpiGroup.medical.sinceSurvey.toDecimalString(4), '1.0593');
      expect(CpiGroup.transport.sinceSurvey.toDecimalString(4), '1.0756');
      expect(CpiGroup.recreation.sinceSurvey.toDecimalString(4), '1.1088');
      expect(CpiGroup.all.sinceSurvey.toDecimalString(4), '1.0785');
      expect(CpiGroup.household.sinceSurvey.toDecimalString(4), '1.1257');
    });

    test('1년 뒤는 전년동월비를 그대로 한 번 더', () {
      expect(CpiGroup.food.nextYear.toDecimalString(3), '1.027');
      expect(CpiGroup.utilities.nextYear.toDecimalString(3), '1.034');
      expect(CpiGroup.household.nextYear.toDecimalString(3), '1.060');
    });
  });

  group('지역 유학생 평균(2023년 조사) → 지금 물가', () {
    test('도쿄: 13만 엔 → 139,562엔', () {
      final e = surveyEstimate(LivingRegion.tokyo);
      expect(e.before, 130000);
      expect(
        {for (final l in e.lines) l.item: l.after},
        {
          SurveyItem.commute: 6453,
          SurveyItem.food: 42107,
          SurveyItem.housing: 58530,
          SurveyItem.utilities: 7421,
          SurveyItem.medical: 3178,
          SurveyItem.leisure: 11088,
          SurveyItem.other: 10785,
        },
      );
      expect(e.after, 139562);
    });

    test('다른 지역 합계', () {
      expect(surveyEstimate(LivingRegion.national).before, 105000);
      expect(surveyEstimate(LivingRegion.national).after, 113055);
      expect(surveyEstimate(LivingRegion.kanto).after, 132245);
      expect(surveyEstimate(LivingRegion.kinki).after, 108780);
      expect(surveyEstimate(LivingRegion.shikoku).after, 86498);
    });
  });

  group('내 지출로 본 1년 뒤', () {
    test('처음 기록한 달이 중간부터면 빼고, 이번 달 전까지 최근 3개월', () {
      final today = LocalDate(2026, 12, 6);
      expect(historyMonths(today: today, firstExpense: null), isEmpty);
      expect(historyMonths(today: today, firstExpense: LocalDate(2026, 11, 20)), isEmpty);
      expect(historyMonths(today: today, firstExpense: LocalDate(2026, 11, 1)), [LocalDate(2026, 11, 1)]);
      expect(historyMonths(today: today, firstExpense: LocalDate(2026, 10, 15)), [LocalDate(2026, 11, 1)]);
      expect(historyMonths(today: today, firstExpense: LocalDate(2026, 3, 2)), [
        LocalDate(2026, 9, 1),
        LocalDate(2026, 10, 1),
        LocalDate(2026, 11, 1),
      ]);
    });

    test('월평균 × 분류별 최근 1년 오름폭, 학비·보험·세금은 뺀다', () {
      final e = historyEstimate({
        Category.food: 120000, // 3개월 → 월 40,000
        Category.housing: 180000,
        Category.utilities: 27000,
        Category.phone: 9000,
        Category.daily: 37035, // 월 12,345
        Category.tuition: 535000,
        Category.insurance: 53760,
        Category.tax: 3000,
      }, 3)!;
      expect(
        {for (final l in e.lines) l.item: (l.before, l.after)},
        {
          Category.food: (40000, 41080),
          Category.housing: (60000, 60660),
          Category.utilities: (9000, 9306),
          Category.phone: (3000, 3072),
          Category.daily: (12345, 13086),
        },
      );
      expect(e.before, 124345);
      expect(e.after, 127204);
    });

    test('기록이 없으면 null', () {
      expect(historyEstimate(const {}, 3), isNull);
      expect(historyEstimate({Category.food: 1000}, 0), isNull);
      expect(historyEstimate({Category.tuition: 500000}, 1), isNull);
    });
  });
}
