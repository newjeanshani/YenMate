import '../i18n/i18n.dart';

/// 통화와 최소단위(minor unit) 정수 금액.
///
/// 금액은 항상 최소단위 정수로 저장한다. JPY·KRW는 소수 0자리,
/// USD·EUR·AUD·CNY·TWD는 장부 기본 2자리.
enum Currency {
  jpy('JPY', 0, '엔'),
  krw('KRW', 0, '원'),
  usd('USD', 2, 'USD'),
  eur('EUR', 2, 'EUR'),
  aud('AUD', 2, 'AUD'),
  cny('CNY', 2, 'CNY'),
  twd('TWD', 2, 'TWD');

  const Currency(this.code, this.minorDigits, this.koUnit);

  final String code;
  final int minorDigits;
  final String koUnit;

  static Currency? tryCode(String code) {
    for (final c in values) {
      if (c.code == code) return c;
    }
    return null;
  }

  static Currency fromCode(String code) {
    final c = tryCode(code);
    if (c == null) throw ArgumentError.value(code, 'code', '지원하지 않는 통화');
    return c;
  }

  int get minorPerMajor {
    var v = 1;
    for (var i = 0; i < minorDigits; i++) {
      v *= 10;
    }
    return v;
  }
}

/// 한 건 금액의 상한(최소단위). 웹(JS)의 안전 정수와 int64 안쪽에 넉넉히 둔다.
const int maxEntryMinor = 999999999999;

/// 표시용 마이너스 기호(U+2212).
const String displayMinus = '−';

class AmountParseResult {
  const AmountParseResult.ok(int this.minor) : error = null;
  const AmountParseResult.error(String this.error) : minor = null;

  final int? minor;
  final String? error;

  bool get isOk => minor != null;
}

/// 사용자가 입력한 양수 금액 문자열을 최소단위 정수로 바꾼다.
/// 쉼표·공백은 허용하고, 통화 정밀도를 넘는 소수는 거부한다.
/// [allowZero]는 잔액 칸처럼 0엔이 뜻이 있는 입력에만 쓴다(거래 금액은 0보다 커야 한다).
AmountParseResult parseAmountInput(String raw, Currency currency, {bool allowZero = false}) {
  final text = raw.replaceAll(',', '').replaceAll(' ', '').trim();
  if (text.isEmpty) return AmountParseResult.error(tr('금액을 입력해 주세요'));
  final match = RegExp(r'^(\d+)(?:\.(\d+))?$').firstMatch(text);
  if (match == null) {
    return AmountParseResult.error(tr('숫자만 입력해 주세요'));
  }
  final whole = match.group(1)!;
  final frac = match.group(2) ?? '';
  if (frac.length > currency.minorDigits) {
    return AmountParseResult.error(
      currency.minorDigits == 0
          ? tr('{unit} 금액은 소수점 없이 입력해 주세요', {'unit': unitName(currency)})
          : tr('소수점 아래 {n}자리까지 입력할 수 있어요', {'n': currency.minorDigits}),
    );
  }
  final padded = frac.padRight(currency.minorDigits, '0');
  final big = BigInt.parse(whole + padded);
  if (big == BigInt.zero && !allowZero) {
    return AmountParseResult.error(tr('0보다 큰 금액을 입력해 주세요'));
  }
  if (big > BigInt.from(maxEntryMinor)) {
    return AmountParseResult.error(tr('금액이 너무 커요'));
  }
  return AmountParseResult.ok(big.toInt());
}

String _groupDigits(String digits) {
  final buf = StringBuffer();
  for (var i = 0; i < digits.length; i++) {
    if (i > 0 && (digits.length - i) % 3 == 0) buf.write(',');
    buf.write(digits[i]);
  }
  return buf.toString();
}

/// 최소단위 금액을 천 단위 구분 숫자로. 예) 320000 → "320,000".
String formatNumber(int minor, Currency currency, {bool signed = false}) {
  final negative = minor < 0;
  final abs = minor.abs();
  final per = currency.minorPerMajor;
  var text = _groupDigits((abs ~/ per).toString());
  if (currency.minorDigits > 0) {
    text += '.${(abs % per).toString().padLeft(currency.minorDigits, '0')}';
  }
  if (negative) return '$displayMinus$text';
  if (signed && minor > 0) return '+$text';
  return text;
}

/// 예) 320000 JPY → "320,000엔", -30000 → "−30,000엔", 19569 USD → "195.69 USD".
String formatMoney(int minor, Currency currency, {bool signed = false}) {
  final number = formatNumber(minor, currency, signed: signed);
  final symbol = _englishSymbol(currency);
  if (currentLang == Lang.en && symbol != null) {
    // "−¥1,000", "+₩500"
    final sign = number.startsWith(displayMinus) || number.startsWith('+') ? number[0] : '';
    return '$sign$symbol${number.substring(sign.length)}';
  }
  return '$number${_unitAfter(currency)}';
}

/// 숫자 뒤 단위. 엔·원은 붙여 쓰고("500원"), 통화 코드는 띄어 쓴다("6.23 USD").
String _unitAfter(Currency c) => _englishSymbol(c) == null ? ' ${unitName(c)}' : unitName(c);

/// 금액 뒤에 붙이는 통화 단위(지금 언어). 엔·원이 아니면 통화 코드.
String unitName(Currency c) => switch (c) {
  Currency.jpy => tr('엔'),
  Currency.krw => tr('원'),
  _ => c.code,
};

/// 통화 이름(지금 언어): 원화·위안화·미국 달러…. 한국어 이름은 모두 받침 없이 끝나 '로'를 바로 붙인다.
String currencyName(Currency c) => switch (c) {
  Currency.jpy => tr('엔화'),
  Currency.krw => tr('원화'),
  Currency.usd => tr('미국 달러'),
  Currency.eur => tr('유로화'),
  Currency.aud => tr('호주 달러'),
  Currency.cny => tr('위안화'),
  Currency.twd => tr('대만 달러'),
};

String? _englishSymbol(Currency c) => switch (c) {
  Currency.jpy => '¥',
  Currency.krw => '₩',
  _ => null,
};

/// 금액 숨김 상태에서 쓰는 표시.
String maskedMoney(Currency currency) {
  final symbol = _englishSymbol(currency);
  if (currentLang == Lang.en && symbol != null) return '$symbol••••••';
  return '••••••${_unitAfter(currency)}';
}
