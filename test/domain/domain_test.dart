// 순수 Dart 도메인 테스트(DB·네트워크 없음). 기대값은 명세 05_QA에서 손으로 옮겨 적었다.
import 'package:flutter_test/flutter_test.dart';
import 'package:yenmate/data/json_tokens.dart';
import 'package:yenmate/domain/forecast.dart';
import 'package:yenmate/domain/fx.dart';
import 'package:yenmate/domain/fx_cost.dart';
import 'package:yenmate/domain/ledger.dart';
import 'package:yenmate/domain/local_date.dart';
import 'package:yenmate/domain/money.dart';
import 'package:yenmate/domain/rational.dart';
import 'package:yenmate/domain/rules.dart';
import 'package:yenmate/domain/worktime.dart';

void main() {
  group('금액·유리수', () {
    test('입력 파싱: 쉼표 허용, JPY 소수 거부, 0 거부, 범위 확인', () {
      expect(parseAmountInput('3,000', Currency.jpy).minor, 3000);
      expect(parseAmountInput('320000', Currency.jpy).minor, 320000);
      expect(parseAmountInput('3000.5', Currency.jpy).isOk, isFalse);
      expect(parseAmountInput('0', Currency.jpy).isOk, isFalse);
      expect(parseAmountInput('-5', Currency.jpy).isOk, isFalse);
      expect(parseAmountInput('12.34', Currency.usd).minor, 1234);
      expect(parseAmountInput('12.345', Currency.usd).isOk, isFalse);
      expect(parseAmountInput('1000000000000', Currency.jpy).isOk, isFalse);
    });

    test('표시: 천 단위, 마이너스 기호, 통화 단위', () {
      expect(formatMoney(320000, Currency.jpy), '320,000엔');
      expect(formatMoney(-30000, Currency.jpy), '−30,000엔');
      expect(formatMoney(60000, Currency.jpy, signed: true), '+60,000엔');
      expect(formatMoney(282300, Currency.krw), '282,300원');
      expect(formatNumber(1234, Currency.usd), '12.34');
    });

    test('decimal 토큰을 부동소수점 없이 정확히 읽는다', () {
      expect(Rational.parseDecimal('8.2101'), Rational.of(82101, 10000));
      expect(Rational.parseDecimal('9.15'), Rational.of(183, 20));
      expect(Rational.parseDecimal('1.5e-3'), Rational.of(3, 2000));
      expect(Rational.tryParseDecimal('abc'), isNull);
      expect(Rational.tryParseDecimal('1,000'), isNull);
      // 0.1 + 0.2는 정확히 0.3
      expect(Rational.parseDecimal('0.1') + Rational.parseDecimal('0.2'), Rational.parseDecimal('0.3'));
      expect(Rational.parseDecimal('8.2101').timesInt(100).toDecimalString(2), '821.01');
    });

    test('반올림·내림·올림', () {
      expect(Rational.of(7, 2).floor(), BigInt.from(3));
      expect(Rational.of(-7, 2).floor(), BigInt.from(-4));
      expect(Rational.of(7, 2).ceil(), BigInt.from(4));
      expect(Rational.of(5, 2).roundHalfAwayFromZero(), BigInt.from(3));
      expect(Rational.of(-5, 2).roundHalfAwayFromZero(), BigInt.from(-3));
    });

    test('JSON 숫자 토큰 보존 파서', () {
      final v = parseJsonPreservingNumbers('[{"date":"2026-10-01","base":"JPY","quote":"KRW","rate":9.15}]');
      final row = (v! as List).first as Map<String, Object?>;
      expect((row['rate']! as JsonNumber).token, '9.15');
      expect(() => parseJsonPreservingNumbers('[1,]'), throwsFormatException);
      expect(() => parseJsonPreservingNumbers('{"a":1} x'), throwsFormatException);
    });
  });

  group('날짜(도쿄 기준)', () {
    test('도쿄 날짜는 기기 시간대와 무관', () {
      // 2027-04-19 15:30 UTC = 2027-04-20 00:30 JST
      expect(LocalDate.tokyoDateOf(DateTime.utc(2027, 4, 19, 15, 30)), LocalDate(2027, 4, 20));
      expect(LocalDate.tokyoDateOf(DateTime.utc(2027, 4, 19, 14, 59)), LocalDate(2027, 4, 19));
    });

    test('말일 clamp, 다음 급여일, 주 시작', () {
      expect(LocalDate(2027, 1, 31).addMonthsClamped(1), LocalDate(2027, 2, 28));
      expect(LocalDate(2027, 4, 19).nextDayOfMonth(25), LocalDate(2027, 4, 25));
      expect(LocalDate(2027, 4, 26).nextDayOfMonth(25), LocalDate(2027, 5, 25));
      expect(LocalDate(2027, 2, 10).nextDayOfMonth(31), LocalDate(2027, 2, 28));
      expect(LocalDate(2027, 4, 22).mondayOfWeek, LocalDate(2027, 4, 19));
      expect(() => LocalDate.parse('2027-02-30'), throwsFormatException);
    });
  });

  group('환율', () {
    test('Q06 송금 견적 88,209원, 역산 10,000엔', () {
      final q = quoteReceive(
        sendMinor: 10000,
        send: Currency.jpy,
        receive: Currency.krw,
        rate: Rational.of(9),
        feeSendMinor: 100,
        spread: Rational.of(1, 100),
      );
      expect(q.minor, 88209);
      final back = requiredSend(
        targetReceiveMinor: 88209,
        send: Currency.jpy,
        receive: Currency.krw,
        rate: Rational.of(9),
        feeSendMinor: 100,
        spread: Rational.of(1, 100),
      );
      expect(back.minor, 10000);
    });

    test('견적: 음수·범위 밖 거부', () {
      expect(
        quoteReceive(
          sendMinor: 100,
          send: Currency.jpy,
          receive: Currency.krw,
          rate: Rational.of(9),
          feeSendMinor: 100,
        ).isOk,
        isFalse,
      );
      expect(
        quoteReceive(
          sendMinor: 100,
          send: Currency.jpy,
          receive: Currency.krw,
          rate: Rational.of(9),
          spread: Rational.of(1),
        ).isOk,
        isFalse,
      );
    });

    FxObservation obs(LocalDate d, String token, {int fetched = 0}) => FxObservation(
      provider: FxProvider.frankfurter,
      base: Currency.jpy,
      quote: Currency.krw,
      rateDate: d,
      rate: Rational.parseDecimal(token),
      rateToken: token,
      fetchedAtUtcMs: fetched,
    );

    test('Q08 금요일 관측·일요일 조회는 금요일 값, 수요일이면 이전 기준일', () {
      final friday = LocalDate(2027, 4, 16);
      expect(friday.weekday, DateTime.friday);
      final list = [obs(LocalDate(2027, 4, 15), '9.01'), obs(friday, '9.05')];
      final sunday = LocalDate(2027, 4, 18);
      expect(observationOnOrBefore(list, sunday)!.rateDate, friday);
      expect(isStaleObservation(friday, sunday), isFalse);
      expect(isStaleObservation(friday, LocalDate(2027, 4, 21)), isTrue);
      // 휴일 표본을 만들지 않는다: 관측 목록은 그대로 2개.
      expect(list.length, 2);
      // 미래 관측은 고르지 않는다.
      expect(observationOnOrBefore([obs(LocalDate(2027, 4, 20), '9.9')], sunday), isNull);
    });

    test('Q09 rate=0·미래 일자·다른 쌍이 섞인 배치는 통째로 거부', () {
      final today = LocalDate(2027, 4, 19);
      RawFxRow row(String date, String quote, String rate) =>
          RawFxRow(date: date, base: 'JPY', quote: quote, rateToken: rate);
      final ok = validateFxBatch(
        [row('2027-04-19', 'KRW', '9.1')],
        base: Currency.jpy,
        quotes: {Currency.krw},
        today: today,
      );
      expect(ok.isOk, isTrue);
      for (final bad in [
        [row('2027-04-19', 'KRW', '9.1'), row('2027-04-18', 'KRW', '0')],
        [row('2027-04-20', 'KRW', '9.1')],
        [row('2027-04-19', 'KRW', '9.1'), row('2027-04-19', 'USD', '0.0068')],
        [row('2027-04-19', 'KRW', '9.1'), row('2027-04-19', 'KRW', '9.2')],
        <RawFxRow>[],
      ]) {
        expect(validateFxBatch(bad, base: Currency.jpy, quotes: {Currency.krw}, today: today).isOk, isFalse);
      }
    });

    test('Q05 외화 이동평균 원가·실현·미실현', () {
      var usd = const FxHolding.empty(Currency.usd).acquire(10000, 15000); // USD100 = ¥15,000
      final sale = usd.dispose(4000, 6400); // USD40을 ¥6,400에 처분
      const fee = 100; // 별도 수수료
      expect(sale.costRelieved, 6000);
      expect(sale.realizedGain, 400);
      expect(6400 - fee, 6300, reason: '은행 +6,300, 수수료비용 100');
      usd = sale.after;
      expect(usd.costJpy, 9000);
      expect(usd.foreignMinor, 6000);
      expect(usd.valuation(Rational.of(155)), 9300);
      expect(usd.unrealizedGain(Rational.of(155)), 300);
      expect(() => usd.dispose(6001, 1), throwsStateError, reason: '음수 외화 잔고 차단');
      expect(usd.dispose(6000, 9000).after.costJpy, 0, reason: '전량 처분 시 원가 잔여 없음');
    });
  });

  group('원장 규칙', () {
    test('Q01 차변 1,000·대변 999는 검증 실패', () {
      final errors = validatePostings(const [
        PostingDraft('a', Currency.jpy, 1000),
        PostingDraft('b', Currency.jpy, -999),
      ]);
      expect(errors, isNotEmpty);
    });

    test('카드 지출은 비용과 카드채무, 카드 납부는 채무와 현금', () {
      const food = AccountRef(id: 'food', currency: Currency.jpy, type: AccountType.expense);
      const card = AccountRef(id: 'card', currency: Currency.jpy, type: AccountType.card);
      const bank = AccountRef(id: 'bank', currency: Currency.jpy, type: AccountType.bank);
      final spend = buildExpense(category: food, payFrom: card, amount: 3000);
      expect(spend.map((p) => (p.accountId, p.signedMinor)), [('food', 3000), ('card', -3000)]);
      final pay = buildTransfer(from: bank, to: card, amount: 3000);
      expect(pay.map((p) => (p.accountId, p.signedMinor)), [('card', 3000), ('bank', -3000)]);
      expect(validatePostings(spend), isEmpty);
      expect(validatePostings(pay), isEmpty);
    });

    test('통화가 다르면 이체가 아니라 환전', () {
      const krw = AccountRef(id: 'k', currency: Currency.krw, type: AccountType.bank);
      const jpy = AccountRef(id: 'j', currency: Currency.jpy, type: AccountType.bank);
      expect(() => buildTransfer(from: krw, to: jpy, amount: 1), throwsA(isA<LedgerRuleException>()));
    });

    test('Q43 보증금 50,000·은행 10,000·무수입 → 순자산 60,000, 사용가능 10,000, 저축률 null', () {
      final s = BalanceSummary(const [
        AccountBalance(id: 'd', name: '보증금', type: AccountType.deposit, currency: Currency.jpy, balance: 50000),
        AccountBalance(id: 'b', name: '은행', type: AccountType.bank, currency: Currency.jpy, balance: 10000),
      ]);
      expect(s.netWorth[Currency.jpy], 60000);
      expect(s.availableJpy, 10000);
      expect(savingsRate(income: 0, expense: 0), isNull);
    });
  });

  group('현금흐름 예측', () {
    test('Q38 순수 계산: 20일 부족 30,000, 25일 30,000', () {
      final r = projectCash(
        asOf: LocalDate(2027, 4, 19),
        startBalance: 320000,
        events: [
          CashEvent(date: LocalDate(2027, 4, 25), signedMinor: 60000, label: '급여', source: CashEventSource.salary),
          CashEvent(date: LocalDate(2027, 4, 20), signedMinor: -350000, label: '학비', source: CashEventSource.tuition),
        ],
      );
      expect(r.firstShortDate, LocalDate(2027, 4, 20));
      expect(r.requiredTopUp, 30000);
      expect(r.balanceOn(LocalDate(2027, 4, 20)), -30000);
      expect(r.balanceOn(LocalDate(2027, 4, 25)), 30000);
      // 월합계(+30,000)만 보면 부족을 놓친다.
      expect(320000 - 350000 + 60000, 30000);
    });

    test('Q46 같은 날 지출 선행이면 일중 음수지만 일말 부족은 없음', () {
      final r = projectCash(
        asOf: LocalDate(2027, 4, 19),
        startBalance: 0,
        events: [
          CashEvent(date: LocalDate(2027, 4, 25), signedMinor: 50000, label: 'A', source: CashEventSource.salary),
          CashEvent(
            date: LocalDate(2027, 4, 25),
            signedMinor: -50000,
            label: '월세',
            source: CashEventSource.plannedExpense,
          ),
        ],
      );
      expect(r.firstShortDate, isNull);
      expect(r.requiredTopUp, 0);
      expect(r.intradayOnlyShortDates, [LocalDate(2027, 4, 25)]);
    });

    test('전날부터 이어진 부족에 입금만 있는 날은 같은 날 순서 경고를 내지 않는다', () {
      final r = projectCash(
        asOf: LocalDate(2027, 4, 19),
        startBalance: 320000,
        events: [
          CashEvent(date: LocalDate(2027, 4, 20), signedMinor: -350000, label: '학비', source: CashEventSource.tuition),
          CashEvent(date: LocalDate(2027, 4, 25), signedMinor: 60000, label: '급여', source: CashEventSource.salary),
        ],
      );
      expect(r.intradayOnlyShortDates, isEmpty);
    });

    test('납기 지난 미처리 예정은 기준일로 옮기고 표시, 결과는 결정론적', () {
      List<CashEvent> events() => [
        CashEvent(
          date: LocalDate(2027, 4, 1),
          signedMinor: -1000,
          label: '지난 예정',
          source: CashEventSource.plannedExpense,
        ),
      ];
      final a = projectCash(asOf: LocalDate(2027, 4, 19), startBalance: 500, events: events());
      final b = projectCash(asOf: LocalDate(2027, 4, 19), startBalance: 500, events: events());
      expect(a.days.single.date, LocalDate(2027, 4, 19));
      expect(a.days.single.events.single.overdue, isTrue);
      expect(a.requiredTopUp, 500);
      expect(a.requiredTopUp, b.requiredTopUp);
      expect(a.balanceOn(LocalDate(2027, 5, 1)), b.balanceOn(LocalDate(2027, 5, 1)));
    });

    test('비상목표 포함 부족 = max(0, target − min B)', () {
      final r = projectCash(asOf: LocalDate(2027, 4, 19), startBalance: 10000, events: const [], bufferTarget: 30000);
      expect(r.requiredTopUp, 0);
      expect(r.shortfallWithBuffer, 20000);
    });
  });

  group('근무시간', () {
    final date = LocalDate(2027, 4, 19);
    TimeSpan span(int startMin, int endMin) => TimeSpan(date.tokyoWallToUtcMs(startMin), date.tokyoWallToUtcMs(endMin));

    test('Q10 23:00~02:00, 휴게 00:30~01:00 → 150분, 근로일 유지', () {
      final shift = Shift(
        id: 's',
        jobId: 'j',
        status: ShiftStatus.actual,
        workDate: date,
        span: span(23 * 60, 26 * 60),
        breaks: [span(24 * 60 + 30, 25 * 60)],
      );
      expect(validateShiftShape(shift.span, shift.breaks), isEmpty);
      expect(shift.netMinutes, 150);
      expect(shift.workDate, date);
    });

    test('Q11 10–14와 13–16은 60분 충돌, 14:00 인접은 허용', () {
      final a = Shift(id: 'a', jobId: 'A', status: ShiftStatus.actual, workDate: date, span: span(600, 840));
      expect(findActualConflicts(span(780, 960), [a]).single.minutes, 60);
      expect(findActualConflicts(span(840, 960), [a]), isEmpty);
      final planned = Shift(id: 'p', jobId: 'A', status: ShiftStatus.planned, workDate: date, span: span(600, 840));
      expect(findActualConflicts(span(780, 960), [planned]), isEmpty, reason: '예정과는 충돌 판정 안 함');
    });

    test('휴게가 근무 밖이거나 서로 겹치면 저장 전 수정', () {
      expect(validateShiftShape(span(600, 840), [span(500, 620)]), isNotEmpty);
      expect(validateShiftShape(span(600, 840), [span(700, 760), span(750, 780)]), isNotEmpty);
      expect(validateShiftShape(span(840, 600), const []), isNotEmpty);
    });

    test('실제로 확정된 예정은 중복 집계하지 않음', () {
      final planned = Shift(id: 'p', jobId: 'A', status: ShiftStatus.planned, workDate: date, span: span(600, 840));
      final actual = Shift(
        id: 'x',
        jobId: 'A',
        status: ShiftStatus.actual,
        workDate: date,
        span: span(600, 840),
        replacesPlannedId: 'p',
      );
      final extra = Shift(
        id: 'q',
        jobId: 'A',
        status: ShiftStatus.planned,
        workDate: date.addDays(1),
        span: span(600, 720),
      );
      final s = WorkWindowSummary(date, date.addDays(7), [planned, actual, extra]);
      expect(s.actualMinutes, 240);
      expect(s.plannedMinutes, 120);
      expect(formatMinutes(22 * 60 + 24), '22시간 24분');
      expect(basicPayEstimate(minutes: 90, hourlyWage: 1201), 1801);
    });
  });

  group('규칙 레지스트리', () {
    test('켜진 규칙은 공식 출처·확인일이 있고, 꺼진 규칙은 0이 아니라 null을 돌려준다', () {
      expect(ruleRegistry.map((r) => r.id), containsAll(['IM01', 'TX02', 'TX04', 'SI03']));
      for (final rule in ruleRegistry) {
        if (rule.enabled) {
          expect(rule.sources, isNotEmpty, reason: rule.id);
          expect(rule.checkedOn, '2026-12-06', reason: rule.id);
          expect(rule.estimateOnly, isTrue, reason: '전문가 검토 전이라 추정 표시');
        } else {
          final outcome = evaluateRule(rule.id, compute: () => 123);
          expect(outcome.status, RuleOutcomeStatus.disabled, reason: rule.id);
          expect(outcome.value, isNull);
        }
      }
      for (final id in ['IM04', 'LB03', 'LB04', 'SI01', 'SI04']) {
        expect(ruleById(id).enabled, isFalse, reason: id);
      }
      expect(evaluateRule('TX04', compute: () => null).value, isNull, reason: '입력 부족이면 null');
      expect(evaluateRule('TX04', compute: () => 11200).value, 11200);
    });
  });
}
