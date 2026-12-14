import '../i18n/i18n.dart';
import 'local_date.dart';
import 'money.dart';
import 'rational.dart';

/// 공급자 원문 한 행. rate는 JSON 원문 숫자 토큰 그대로 보관한다.
class RawFxRow {
  const RawFxRow({required this.date, required this.base, required this.quote, required this.rateToken});

  final String date;
  final String base;
  final String quote;
  final String rateToken;
}

/// 검증을 통과한 관측값. rate는 1 base당 quote.
class FxObservation {
  const FxObservation({
    required this.provider,
    required this.base,
    required this.quote,
    required this.rateDate,
    required this.rate,
    required this.rateToken,
    required this.fetchedAtUtcMs,
  });

  final String provider;
  final Currency base;
  final Currency quote;
  final LocalDate rateDate;
  final Rational rate;
  final String rateToken;
  final int fetchedAtUtcMs;

  bool get isManual => provider == FxProvider.manual;

  /// 100 base 당 quote. 예) 100엔 = 821.01원.
  Rational get per100 => rate.timesInt(100);
}

abstract final class FxProvider {
  static const frankfurter = 'frankfurter-v2';
  static const manual = 'manual';
}

/// 환율 화면에서 엔화와 견줄 수 있는 통화. 첫째(원화)가 기본값이다.
/// 원화 지갑·재무계획·환전 기록 계산은 이 선택과 상관없이 언제나 원화를 쓴다.
const fxQuoteCurrencies = [Currency.krw, Currency.cny, Currency.usd, Currency.aud, Currency.eur, Currency.twd];

class FxBatchValidation {
  const FxBatchValidation.ok(this.rows) : error = null;
  const FxBatchValidation.rejected(String this.error) : rows = const [];

  final List<ValidatedFxRow> rows;
  final String? error;

  bool get isOk => error == null;
}

class ValidatedFxRow {
  const ValidatedFxRow(this.date, this.base, this.quote, this.rate, this.token);

  final LocalDate date;
  final Currency base;
  final Currency quote;
  final Rational rate;
  final String token;
}

/// 배치 하나에 이상 행이 하나라도 있으면 배치 전체를 거부한다(Q09).
/// 기존 정상 캐시는 호출자가 그대로 유지한다.
FxBatchValidation validateFxBatch(
  List<RawFxRow> rows, {
  required Currency base,
  required Set<Currency> quotes,
  required LocalDate today,
  int maxRows = 400,
}) {
  if (rows.isEmpty) return const FxBatchValidation.rejected('빈 응답');
  if (rows.length > maxRows) return const FxBatchValidation.rejected('응답 행이 너무 많음');
  final seen = <String>{};
  final out = <ValidatedFxRow>[];
  for (final row in rows) {
    final date = LocalDate.tryParse(row.date);
    if (date == null) return FxBatchValidation.rejected('잘못된 날짜: ${row.date}');
    if (date.isAfter(today)) {
      return FxBatchValidation.rejected('미래 날짜: ${row.date}');
    }
    final b = Currency.tryCode(row.base);
    final q = Currency.tryCode(row.quote);
    if (b != base) return FxBatchValidation.rejected('요청하지 않은 기준통화: ${row.base}');
    if (q == null || !quotes.contains(q)) {
      return FxBatchValidation.rejected('요청하지 않은 통화쌍: ${row.base}/${row.quote}');
    }
    final rate = Rational.tryParseDecimal(row.rateToken);
    if (rate == null || !rate.isPositive) {
      return FxBatchValidation.rejected('양수가 아닌 환율: ${row.rateToken}');
    }
    final key = '${row.date}|${row.quote}';
    if (!seen.add(key)) return FxBatchValidation.rejected('같은 날짜가 두 번: $key');
    out.add(ValidatedFxRow(date, b!, q, rate, row.rateToken));
  }
  return FxBatchValidation.ok(out);
}

/// 관측일과 오늘 차이가 4일 이상이면 '며칠 지난 환율'.
bool isStaleObservation(LocalDate observed, LocalDate today) => today.daysSince(observed) >= 4;

/// 휴장일에 관측치를 만들지 않는다. 조회일 이전(포함) 가장 최근 관측을 고른다.
/// 미래 관측은 고르지 않는다.
FxObservation? observationOnOrBefore(List<FxObservation> obs, LocalDate day) {
  FxObservation? best;
  for (final o in obs) {
    if (o.rateDate.isAfter(day)) continue;
    if (best == null ||
        o.rateDate.isAfter(best.rateDate) ||
        (o.rateDate == best.rateDate && o.fetchedAtUtcMs > best.fetchedAtUtcMs)) {
      best = o;
    }
  }
  return best;
}

class FxQuoteResult {
  const FxQuoteResult.ok(int this.minor) : error = null;
  const FxQuoteResult.error(String this.error) : minor = null;

  final int? minor;
  final String? error;

  bool get isOk => minor != null;
}

Rational _toMajor(int minor, Currency c) => Rational.of(minor, c.minorPerMajor);

/// 송금 견적: 받는 금액 = (X − f) × (1 − p) × r × (1 − s) − g, 받는 통화 최소단위 내림.
///
/// [rate]는 보내는 통화 1단위당 받는 통화. [feeSendMinor]=f(보내는 통화 정액),
/// [percentFee]=p, [spread]=s(실제 환전율에 이미 포함되면 0),
/// [feeReceiveMinor]=g(받는 통화 정액).
FxQuoteResult quoteReceive({
  required int sendMinor,
  required Currency send,
  required Currency receive,
  required Rational rate,
  int feeSendMinor = 0,
  Rational? percentFee,
  Rational? spread,
  int feeReceiveMinor = 0,
}) {
  final p = percentFee ?? Rational.zero;
  final s = spread ?? Rational.zero;
  if (!rate.isPositive) return FxQuoteResult.error(tr('환율이 없어요'));
  if (sendMinor <= 0) return FxQuoteResult.error(tr('보낼 금액을 입력해 주세요'));
  if (feeSendMinor < 0 || feeReceiveMinor < 0 || p.isNegative || s.isNegative) {
    return FxQuoteResult.error(tr('비용은 0 이상이어야 해요'));
  }
  if (p >= Rational.one || s >= Rational.one) {
    return FxQuoteResult.error(tr('비율 비용은 100% 미만이어야 해요'));
  }
  final value =
      (_toMajor(sendMinor, send) - _toMajor(feeSendMinor, send)) * (Rational.one - p) * rate * (Rational.one - s) -
      _toMajor(feeReceiveMinor, receive);
  final minor = value.timesInt(receive.minorPerMajor).floor();
  if (minor <= BigInt.zero) return FxQuoteResult.error(tr('비용을 빼면 받을 금액이 없어요'));
  if (minor > BigInt.from(maxEntryMinor)) return FxQuoteResult.error(tr('금액이 너무 커요'));
  return FxQuoteResult.ok(minor.toInt());
}

/// 목표 수령액 Y에 필요한 원금 = (Y + g) / [(1 − p) × r × (1 − s)] + f,
/// 보내는 통화 최소단위로 올림.
FxQuoteResult requiredSend({
  required int targetReceiveMinor,
  required Currency send,
  required Currency receive,
  required Rational rate,
  int feeSendMinor = 0,
  Rational? percentFee,
  Rational? spread,
  int feeReceiveMinor = 0,
}) {
  final p = percentFee ?? Rational.zero;
  final s = spread ?? Rational.zero;
  if (!rate.isPositive) return FxQuoteResult.error(tr('환율이 없어요'));
  if (targetReceiveMinor <= 0) return FxQuoteResult.error(tr('받을 금액을 입력해 주세요'));
  if (p >= Rational.one || s >= Rational.one || p.isNegative || s.isNegative) {
    return FxQuoteResult.error(tr('비율 비용은 0% 이상 100% 미만이어야 해요'));
  }
  final value =
      (_toMajor(targetReceiveMinor, receive) + _toMajor(feeReceiveMinor, receive)) /
          ((Rational.one - p) * rate * (Rational.one - s)) +
      _toMajor(feeSendMinor, send);
  final minor = value.timesInt(send.minorPerMajor).ceil();
  if (minor > BigInt.from(maxEntryMinor)) return FxQuoteResult.error(tr('금액이 너무 커요'));
  return FxQuoteResult.ok(minor.toInt());
}

// ------------------------------------------------------------ 원화로 준비하기
// 홈·재무계획·'이런 일이 생기면'이 같은 계산을 쓴다. 수수료는 없다고 본다. [per100]은 100엔당 원.

/// 엔화 [jpy]를 원화로 사는 데 드는 원화(원 단위 올림). 살 엔화가 없으면 0, 너무 커서 계산할 수 없으면 null.
int? krwToBuyJpy(int jpy, Rational per100) => quoteToBuyJpy(jpy, per100, Currency.krw);

/// 엔화 [jpy]를 [quote] 통화로 사는 데 드는 금액([quote] 최소단위 올림). [per100]은 100엔당 [quote].
/// 홈의 환산(환율 화면에서 고른 통화)이 쓴다. 살 엔화가 없으면 0, 너무 커서 계산할 수 없으면 null.
int? quoteToBuyJpy(int jpy, Rational per100, Currency quote) {
  if (jpy <= 0) return 0;
  return requiredSend(
    targetReceiveMinor: jpy,
    send: quote,
    receive: Currency.jpy,
    rate: Rational.fromInt(100) / per100,
  ).minor;
}

/// 원화 [krw]를 엔화로 바꾸면 받는 엔화(엔 단위 내림).
int jpyFromKrw(int krw, Rational per100) {
  if (krw <= 0) return 0;
  return quoteReceive(
        sendMinor: krw,
        send: Currency.krw,
        receive: Currency.jpy,
        rate: Rational.fromInt(100) / per100,
      ).minor ??
      0;
}

/// 원화로 [krw]를 내는 데 드는 엔화(엔 단위 올림). 너무 커서 계산할 수 없으면 null.
int? jpyToPayKrw(int krw, Rational per100) {
  if (krw <= 0) return 0;
  return requiredSend(
    targetReceiveMinor: krw,
    send: Currency.jpy,
    receive: Currency.krw,
    rate: per100 / Rational.fromInt(100),
  ).minor;
}
