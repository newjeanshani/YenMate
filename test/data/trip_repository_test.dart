// 여행 저장소: 여행 저장, 기간별 지출, 환전 평균 재료, 면세 기록(가계부 연동).
import 'package:flutter_test/flutter_test.dart';
import 'package:yenmate/data/ledger_repository.dart';
import 'package:yenmate/domain/ledger.dart';
import 'package:yenmate/domain/local_date.dart';
import 'package:yenmate/domain/money.dart';
import 'package:yenmate/domain/travel.dart';

import '../support/harness.dart';

void main() {
  late Harness h;
  setUp(() => h = Harness.memory(today: LocalDate(2026, 12, 6)));
  tearDown(() => h.close());

  test('여행은 같은 키로 두 번 눌러도 하나만 생기고, 잘못된 날짜는 막는다', () async {
    final (t1, e1) = await h.trips.addTrip(
      title: ' 도쿄 ',
      start: LocalDate(2026, 12, 4),
      end: LocalDate(2026, 12, 8),
      budgetJpy: 100000,
      key: 'trip',
    );
    final (t2, _) = await h.trips.addTrip(
      title: '도쿄',
      start: LocalDate(2026, 12, 4),
      end: LocalDate(2026, 12, 8),
      budgetJpy: 100000,
      key: 'trip',
    );
    expect(e1, isEmpty);
    expect(t1!.id, t2!.id);
    expect(t1.title, '도쿄');
    expect(await h.trips.trips(), hasLength(1));

    final (bad, errors) = await h.trips.addTrip(
      title: '',
      start: LocalDate(2026, 12, 8),
      end: LocalDate(2026, 12, 4),
      budgetJpy: 0,
      key: 'bad',
    );
    expect(bad, isNull);
    expect(errors, ['여행 이름을 적어 주세요', '돌아오는 날이 출발일보다 빨라요', '예산은 0보다 커야 해요']);

    expect(
      await h.trips.updateTrip(
        Trip(id: t1.id, title: '도쿄·요코하마', start: t1.start, end: LocalDate(2026, 12, 9), budgetJpy: 120000),
      ),
      isEmpty,
    );
    final updated = await h.trips.trip(t1.id);
    expect(updated!.days, 6);
    expect(updated.budgetJpy, 120000);
  });

  test('기간 지출은 날짜·통화별로 모으고, 취소한 지출은 빠진다', () async {
    final cash = await h.wallet('엔화 현금', AccountType.cash, opening: 50000);
    final won = await h.wallet('원화 통장', AccountType.bank, opening: 900000, currency: Currency.krw);
    await h.ledger.recordExpense(
      category: Category.food,
      payFromId: cash,
      amount: 1200,
      date: LocalDate(2026, 12, 5),
      key: 'a',
    );
    final lodging = await h.ledger.recordExpense(
      category: Category.lodging,
      payFromId: cash,
      amount: 9000,
      date: LocalDate(2026, 12, 5),
      key: 'b',
    );
    await h.ledger.recordExpense(
      category: Category.sightseeing,
      payFromId: won,
      amount: 30000,
      date: LocalDate(2026, 12, 6),
      key: 'c',
    );
    await h.ledger.recordExpense(
      category: Category.food,
      payFromId: cash,
      amount: 999,
      date: LocalDate(2026, 12, 1),
      key: 'd',
    );
    await h.ledger.reverseEntry((lodging as Posted).entryId, key: 'undo');

    final byDay = await h.trips.expensesByDay(LocalDate(2026, 12, 4), LocalDate(2026, 12, 8));
    expect(byDay, {
      LocalDate(2026, 12, 5): {Currency.jpy: 1200},
      LocalDate(2026, 12, 6): {Currency.krw: 30000},
    });
  });

  test('원화 → 엔화 환전만 평균 환율 재료로 쓰고, 취소한 환전은 뺀다', () async {
    final won = await h.wallet('원화 통장', AccountType.bank, opening: 2000000, currency: Currency.krw);
    final cash = await h.wallet('엔화 현금', AccountType.cash);
    await h.ledger.recordExchange(
      fromId: won,
      fromAmount: 500000,
      toId: cash,
      toAmount: 53000,
      date: LocalDate(2026, 11, 20),
      key: 'x1',
    );
    final wrong = await h.ledger.recordExchange(
      fromId: won,
      fromAmount: 100000,
      toId: cash,
      toAmount: 1000,
      date: LocalDate(2026, 11, 25),
      key: 'x2',
    );
    await h.ledger.reverseEntry((wrong as Posted).entryId, key: 'undo');
    await h.ledger.recordExchange(
      fromId: won,
      fromAmount: 300000,
      toId: cash,
      toAmount: 32000,
      date: LocalDate(2026, 12, 1),
      key: 'x3',
    );
    // 엔 → 원은 평균에 넣지 않는다.
    await h.ledger.recordExchange(
      fromId: cash,
      fromAmount: 5000,
      toId: won,
      toAmount: 45000,
      date: LocalDate(2026, 12, 2),
      key: 'x4',
    );

    final lots = await h.trips.krwToJpyLots(LocalDate(2026, 9, 1), LocalDate(2026, 12, 8));
    expect([for (final l in lots) (l.paidKrw, l.gotJpy)], [(500000, 53000), (300000, 32000)]);
    expect(averageKrwPer100Jpy(lots)!.toDecimalString(2), '941.18');
  });

  test('면세 기록은 가계부 쇼핑 지출과 함께 저장되고, 한쪽이 실패하면 둘 다 저장하지 않는다', () async {
    final (trip, _) = await h.trips.addTrip(
      title: '도쿄',
      start: LocalDate(2026, 12, 4),
      end: LocalDate(2026, 12, 8),
      key: 'trip',
    );
    final cash = await h.wallet('엔화 현금', AccountType.cash, opening: 50000);

    final ok = await h.trips.addTaxFreePurchase(
      tripId: trip!.id,
      store: 'Uniqlo',
      date: LocalDate(2026, 12, 6),
      priceWithTax: 5500,
      rate: ConsumptionTaxRate.standard,
      payFromId: cash,
      key: 'tf1',
    );
    expect(ok, isA<Posted>());
    final again = await h.trips.addTaxFreePurchase(
      tripId: trip.id,
      store: 'Uniqlo',
      date: LocalDate(2026, 12, 6),
      priceWithTax: 5500,
      rate: ConsumptionTaxRate.standard,
      payFromId: cash,
      key: 'tf1',
    );
    expect((again as Posted).duplicate, isTrue);
    expect(await h.balanceOf(cash), 44500);
    final shopping = await h.ledger.categoryTotals(
      from: LocalDate(2026, 12, 1),
      toExclusive: LocalDate(2027, 1, 1),
      income: false,
    );
    expect([for (final t in shopping) (t.name, t.amount)], [('쇼핑', 5500)]);

    final countBefore = await h.ledger.entryCount();
    final broken = await h.trips.addTaxFreePurchase(
      tripId: trip.id,
      store: 'Loft',
      date: LocalDate(2026, 12, 6),
      priceWithTax: 3300,
      rate: ConsumptionTaxRate.standard,
      payFromId: 'no-such-wallet',
      key: 'tf2',
    );
    expect(broken, isA<PostInvalid>());
    expect(await h.ledger.entryCount(), countBefore);
    expect(await h.trips.taxFreePurchases(trip.id), hasLength(1), reason: '면세 기록도 남지 않음');

    final food2027 = await h.trips.addTaxFreePurchase(
      tripId: trip.id,
      store: '백화점 식품관',
      date: LocalDate(2027, 4, 1),
      priceWithTax: 5400,
      rate: ConsumptionTaxRate.reduced,
      key: 'tf3',
    );
    expect(food2027, isA<PostInvalid>());

    final list = await h.trips.taxFreePurchases(trip.id);
    await h.trips.deleteTaxFreePurchase(list.single.id);
    expect(await h.trips.taxFreePurchases(trip.id), isEmpty);
    expect(await h.balanceOf(cash), 44500, reason: '가계부 지출은 따로 취소');
  });
}
