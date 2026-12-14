// 여행 예산·환전 평균·면세 계산. 기대값은 손으로 계산해 적었다.
import 'package:flutter_test/flutter_test.dart';
import 'package:yenmate/domain/local_date.dart';
import 'package:yenmate/domain/travel.dart';

LocalDate d(int m, int day, [int y = 2026]) => LocalDate(y, m, day);

void main() {
  final trip = Trip(id: 't', title: '도쿄', start: d(12, 4), end: d(12, 8), budgetJpy: 100000);
  final spent = {
    d(12, 3): 9999, // 출발 전날: 여행 예산에 넣지 않음
    d(12, 4): 18000,
    d(12, 5): 25500,
    d(12, 6): 4200,
    d(12, 9): 7777, // 돌아온 다음 날: 넣지 않음
  };

  group('여행 예산', () {
    test('여행 셋째 날: 하루 몫은 어제까지 쓴 돈으로 나누고, 오늘 쓴 돈은 오늘 몫에서 뺀다', () {
      final b = tripBudget(trip: trip, today: d(12, 6), spentByDay: spent);
      expect(trip.days, 5);
      expect(b.phase, TripPhase.during);
      expect(b.dayNumber, 3);
      expect(b.daysLeft, 3);
      expect(b.spentBeforeToday, 43500);
      expect(b.spentToday, 4200);
      expect(b.spent, 47700);
      expect(b.remaining, 52300);
      expect(b.dailyShare, 18833); // 56,500 ÷ 3 = 18,833.3…
      expect(b.todayLeft, 14633);
      expect(b.projectedTotal, 108750); // 43,500 × 5 ÷ 2
      expect(b.overBudget, isFalse);
    });

    test('출발 전에는 예산을 전체 일수로 나눈다', () {
      final b = tripBudget(trip: trip, today: d(12, 1), spentByDay: const {});
      expect(b.phase, TripPhase.before);
      expect(b.daysLeft, 5);
      expect(b.dailyShare, 20000);
      expect(b.todayLeft, isNull);
      expect(b.projectedTotal, isNull);
    });

    test('첫날은 지난 날이 없어 끝까지 쓸 돈을 예측하지 않는다', () {
      final b = tripBudget(trip: trip, today: d(12, 4), spentByDay: spent);
      expect(b.dayNumber, 1);
      expect(b.spentToday, 18000);
      expect(b.dailyShare, 20000);
      expect(b.todayLeft, 2000);
      expect(b.projectedTotal, isNull);
    });

    test('돌아온 뒤에는 남은 돈만 보여 준다', () {
      final b = tripBudget(trip: trip, today: d(12, 10), spentByDay: spent);
      expect(b.phase, TripPhase.after);
      expect(b.daysLeft, 0);
      expect(b.spent, 47700);
      expect(b.remaining, 52300);
      expect(b.dailyShare, isNull);
      expect(b.todayLeft, isNull);
    });

    test('어제까지 이미 예산을 넘었으면 하루 몫은 0이고 오늘 쓴 만큼 마이너스', () {
      final tight = Trip(id: 't', title: '도쿄', start: d(12, 4), end: d(12, 8), budgetJpy: 40000);
      final b = tripBudget(trip: tight, today: d(12, 6), spentByDay: spent);
      expect(b.dailyShare, 0);
      expect(b.todayLeft, -4200);
      expect(b.remaining, -7700);
      expect(b.overBudget, isTrue);
    });

    test('예산이 없으면 예산 관련 값은 0이 아니라 null', () {
      final free = Trip(id: 't', title: '도쿄', start: d(12, 4), end: d(12, 8));
      final b = tripBudget(trip: free, today: d(12, 6), spentByDay: spent);
      expect(b.remaining, isNull);
      expect(b.dailyShare, isNull);
      expect(b.todayLeft, isNull);
      expect(b.spent, 47700);
      expect(b.projectedTotal, 108750);
    });
  });

  group('환전 평균', () {
    final lots = [
      ExchangeLot(date: d(11, 20), paidKrw: 500000, gotJpy: 53000),
      ExchangeLot(date: d(12, 1), paidKrw: 300000, gotJpy: 32000),
    ];

    test('실제로 낸 원화 ÷ 받은 엔화 (100엔당)', () {
      final avg = averageKrwPer100Jpy(lots)!;
      expect(avg.toDecimalString(2), '941.18'); // 80,000,000 ÷ 85,000
      expect(jpyToKrw(47700, avg), 448941); // 7,632,000 ÷ 17 = 448,941.17…
      expect(krwToJpy(10000, avg), 1063); // 1,062.5 → 반올림
    });

    test('바꾼 기록이 없으면 null', () {
      expect(averageKrwPer100Jpy(const []), isNull);
    });
  });

  group('면세', () {
    final purchases = [
      TaxFreePurchase(
        id: 'a',
        store: 'Bic Camera Shinjuku',
        date: d(12, 5),
        priceWithTax: 4400,
        rate: ConsumptionTaxRate.standard,
      ),
      TaxFreePurchase(
        id: 'b',
        store: ' bic camera  shinjuku ',
        date: d(12, 5),
        priceWithTax: 1100,
        rate: ConsumptionTaxRate.standard,
      ),
      TaxFreePurchase(
        id: 'c',
        store: 'Don Quijote',
        date: d(12, 5),
        priceWithTax: 3240,
        rate: ConsumptionTaxRate.reduced,
      ),
      TaxFreePurchase(
        id: 'd',
        store: 'Don Quijote',
        date: d(12, 6),
        priceWithTax: 3240,
        rate: ConsumptionTaxRate.reduced,
      ),
      TaxFreePurchase(id: 'e', store: 'Uniqlo', date: d(12, 6), priceWithTax: 5499, rate: ConsumptionTaxRate.standard),
    ];

    test('세금 포함 가격 안의 소비세(엔 미만 버림)', () {
      expect(purchases[0].tax, 400);
      expect(purchases[0].priceWithoutTax, 4000);
      expect(purchases[2].tax, 240); // 3,240 × 8 ÷ 108
      expect(purchases[2].priceWithoutTax, 3000);
      expect(purchases[4].tax, 499); // 499.9 → 499
      expect(purchases[4].priceWithoutTax, 5000);
    });

    test('같은 가게·같은 날로 묶어 세금 빼고 5,000엔 이상인지 본다', () {
      final groups = groupTaxFree(purchases);
      expect(
        [for (final g in groups) '${g.date.day} ${g.store}'],
        ['6 Don Quijote', '6 Uniqlo', '5 Bic Camera Shinjuku', '5 Don Quijote'],
      );
      final bic = groups[2];
      expect(bic.items, hasLength(2), reason: '대소문자·공백이 달라도 같은 가게');
      expect(bic.withoutTax, 5000);
      expect(bic.meetsMinimum, isTrue, reason: '5,000엔 이상(같으면 됨)');
      expect(bic.tax, 500);
      expect(groups[3].meetsMinimum, isFalse);
      expect(groups[3].shortBy, 2000);
      expect(groups[0].meetsMinimum, isFalse, reason: '다른 날 산 건 합치지 않음');
      expect(groups[1].meetsMinimum, isTrue);
    });

    test('돌려받을 세금 합계와 출국 마감일(구매일을 1일째로 90일째)', () {
      final s = TaxFreeSummary(groupTaxFree(purchases));
      expect(s.refundableTax, 999); // 500 + 499
      expect(s.earliestLeaveBy, LocalDate(2027, 3, 4));
      expect(s.qualifying.first.leaveBy, LocalDate(2027, 3, 5));
      expect(s.lateFor(LocalDate(2027, 3, 4)), isEmpty);
      expect([for (final g in s.lateFor(LocalDate(2027, 3, 5))) g.store], ['Bic Camera Shinjuku']);
    });

    test('2027년 4월부터는 식품 세율을 모르니 8% 품목은 계산하지 않는다', () {
      expect(ConsumptionTaxRate.reduced.knownOn(LocalDate(2027, 3, 31)), isTrue);
      expect(ConsumptionTaxRate.reduced.knownOn(LocalDate(2027, 4, 1)), isFalse);
      expect(ConsumptionTaxRate.standard.knownOn(LocalDate(2027, 4, 1)), isTrue);
    });
  });
}
