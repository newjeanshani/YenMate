import 'package:flutter/services.dart';

import '../domain/local_date.dart';
import '../domain/money.dart';
import '../domain/rational.dart';
import '../i18n/i18n.dart';

const _koWeekdays = ['월', '화', '수', '목', '금', '토', '일'];
const _jaWeekdays = ['月', '火', '水', '木', '金', '土', '日'];
const _enWeekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
const _enMonths = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
const _enMonthsLong = [
  'January', 'February', 'March', 'April', 'May', 'June', //
  'July', 'August', 'September', 'October', 'November', 'December',
];

/// 요일 한 글자(영어는 세 글자).
String weekdayName(LocalDate d) => switch (currentLang) {
  Lang.ko => _koWeekdays[d.weekday - 1],
  Lang.ja => _jaWeekdays[d.weekday - 1],
  Lang.en => _enWeekdays[d.weekday - 1],
};

/// "4월 20일 (화)" · "4月20日(火)" · "Apr 20 (Tue)". 올해가 아니면 연도를 붙인다.
String fmtDate(LocalDate d, {LocalDate? today, bool weekday = true}) {
  final showYear = today != null && today.year != d.year;
  final w = weekdayName(d);
  switch (currentLang) {
    case Lang.ko:
      final base = '${showYear ? '${d.year}년 ' : ''}${d.month}월 ${d.day}일';
      return weekday ? '$base ($w)' : base;
    case Lang.ja:
      final base = '${showYear ? '${d.year}年' : ''}${d.month}月${d.day}日';
      return weekday ? '$base($w)' : base;
    case Lang.en:
      final base = '${_enMonths[d.month - 1]} ${d.day}${showYear ? ', ${d.year}' : ''}';
      return weekday ? '$base ($w)' : base;
  }
}

/// "2027년 4월" · "2027年4月" · "April 2027".
String fmtMonth(LocalDate d) => switch (currentLang) {
  Lang.ko => '${d.year}년 ${d.month}월',
  Lang.ja => '${d.year}年${d.month}月',
  Lang.en => '${_enMonthsLong[d.month - 1]} ${d.year}',
};

/// 연도 없는 달: "4월" · "4月" · "April".
String fmtMonthName(LocalDate d) => switch (currentLang) {
  Lang.ko => '${d.month}월',
  Lang.ja => '${d.month}月',
  Lang.en => _enMonthsLong[d.month - 1],
};

/// 짧은 날짜: "4.13"(영어는 "4/13").
String fmtShortDate(LocalDate d) => '${d.month}${currentLang == Lang.en ? '/' : '.'}${d.day}';

/// "4.13 – 4.19"(영어는 "4/13 – 4/19").
String fmtRange(LocalDate from, LocalDate toInclusive) => '${fmtShortDate(from)} – ${fmtShortDate(toInclusive)}';

/// UTC epoch ms → 도쿄 "12월 6일 14:05" · "12月6日 14:05" · "Dec 6, 14:05".
String fmtTokyoDateTime(int utcMs) {
  final t = TokyoWallTime.fromUtcMs(utcMs);
  final hh = (t.minuteOfDay ~/ 60).toString().padLeft(2, '0');
  final mm = (t.minuteOfDay % 60).toString().padLeft(2, '0');
  final d = t.date;
  return switch (currentLang) {
    Lang.ko => '${d.month}월 ${d.day}일 $hh:$mm',
    Lang.ja => '${d.month}月${d.day}日 $hh:$mm',
    Lang.en => '${_enMonths[d.month - 1]} ${d.day}, $hh:$mm',
  };
}

/// 결제일·급여일: "15일"·"15日"·"15th". 31은 말일로 읽는다.
String dayOfMonthLabel(int d) => d == 31 ? tr('말일') : tr('{d}일', {'d': d});

/// 환율 숫자에 단위를 붙인다: "900원"·"900ウォン"·"₩900"·"160.75엔"·"0.6521 USD".
String formatRate(String number, Currency c) => switch (c) {
  Currency.krw => currentLang == Lang.en ? '₩$number' : '$number${unitName(c)}',
  Currency.jpy => currentLang == Lang.en ? '¥$number' : '$number${unitName(c)}',
  _ => '$number ${c.code}',
};

/// 100엔당 환율을 보여 줄 소수 자릿수: 원화 821.01, 대만 달러 20.517, 그 밖(미국 달러 0.6521 등)은 넷째 자리.
int per100Digits(Currency quote) => switch (quote) {
  Currency.jpy || Currency.krw => 2,
  Currency.twd => 3,
  _ => 4,
};

/// 100엔당 환율 숫자(끝의 0도 남긴다): 원화 "926.00", 미국 달러 "0.6521".
String per100Text(Rational per100, Currency quote) => per100.toDecimalString(per100Digits(quote));

/// 소수 없는 통화 입력에 천 단위 쉼표를 넣는다.
class ThousandsFormatter extends TextInputFormatter {
  const ThousandsFormatter();

  @override
  TextEditingValue formatEditUpdate(TextEditingValue oldValue, TextEditingValue newValue) {
    final digits = newValue.text.replaceAll(RegExp(r'[^0-9]'), '');
    if (digits.isEmpty) return const TextEditingValue(text: '');
    final trimmed = digits.replaceFirst(RegExp(r'^0+(?=\d)'), '');
    final buf = StringBuffer();
    for (var i = 0; i < trimmed.length; i++) {
      if (i > 0 && (trimmed.length - i) % 3 == 0) buf.write(',');
      buf.write(trimmed[i]);
    }
    final text = buf.toString();
    return TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }
}

List<TextInputFormatter> amountFormatters(Currency c) =>
    c.minorDigits == 0 ? const [ThousandsFormatter()] : [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))];

/// 한국어 조사: 마지막 글자에 받침이 있으면 [withFinal](을·은·이), 없으면 [withoutFinal](를·는·가).
/// 한글로 끝나지 않으면 [withFinal]을 쓴다. 일본어·영어 번역문에는 조사 자리가 없다.
String josa(String word, String withFinal, String withoutFinal) {
  if (word.isEmpty) return withFinal;
  final code = word.runes.last;
  if (code < 0xAC00 || code > 0xD7A3) return withFinal;
  return (code - 0xAC00) % 28 == 0 ? withoutFinal : withFinal;
}

/// 축 눈금용 짧은 엔 표기: 한국어 "30만", 일본어 "30万", 영어 "300K".
String compactYen(int v) {
  final sign = v < 0 ? '−' : '';
  final a = v.abs();
  String trim(double x) => x == x.roundToDouble() ? x.toStringAsFixed(0) : x.toStringAsFixed(1);
  switch (currentLang) {
    case Lang.en:
      if (a >= 1000000) return '$sign${trim(a / 1000000)}M';
      if (a >= 1000) return '$sign${trim(a / 1000)}K';
      return '$sign$a';
    case Lang.ko:
    case Lang.ja:
      final unit = currentLang == Lang.ko ? '만' : '万';
      if (a >= 10000) return '$sign${trim(a / 10000)}$unit';
      return '$sign$a';
  }
}

/// 문장에 넣는 읽기 쉬운 금액. 한국어는 "5,000엔"·"3만 엔"·"4만 5천 원"·"1만 2,345엔"·"1억 2,000만 원",
/// 일본어는 "3万円"·"4万5000ウォン", 영어와 소수 통화는 [formatMoney]와 같다.
String formatMoneyWords(int minor, Currency currency, {bool signed = false}) {
  if (currentLang == Lang.en || currency.minorDigits > 0 || minor.abs() < 10000) {
    return formatMoney(minor, currency, signed: signed);
  }
  final sign = minor < 0 ? displayMinus : (signed && minor > 0 ? '+' : '');
  final a = minor.abs();
  final unit = unitName(currency);
  final eok = a ~/ 100000000;
  final man = (a % 100000000) ~/ 10000;
  final rest = a % 10000;
  if (currentLang == Lang.ja) {
    return '$sign${eok > 0 ? '$eok億' : ''}${man > 0 ? '$man万' : ''}${rest > 0 ? '$rest' : ''}$unit';
  }
  String group(int n) => formatNumber(n, Currency.jpy);
  final words = [
    if (eok > 0) '${group(eok)}억',
    if (man > 0) '${group(man)}만',
    if (rest > 0 && rest % 1000 == 0) '${rest ~/ 1000}천',
  ];
  if (rest % 1000 != 0) return '$sign${words.join(' ')} ${group(rest)}$unit';
  return '$sign${words.join(' ')} $unit';
}

/// 100엔당 원화 숫자: 900 → "900", 855.5 → "855.5", 912.345 → "912.35". [digits]는 소수 자릿수.
String fmtPer100(Rational per100, {int digits = 2}) {
  final s = per100.toDecimalString(digits);
  return s.contains('.') ? s.replaceFirst(RegExp(r'\.?0+$'), '') : s;
}

/// 100엔당 환율 글자(끝의 0 없이): "900원"·"900ウォン"·"₩900", [quote]가 미국 달러면 "0.6521 USD".
String fmtRate(Rational per100, {Currency quote = Currency.krw}) =>
    formatRate(fmtPer100(per100, digits: per100Digits(quote)), quote);

/// 부호 없는 백분율 숫자: 5 → "5", 7.5 → "7.5", 2.345 → "2.35".
String fmtPercentNumber(Rational percent) => fmtPer100(percent.isNegative ? -percent : percent);
