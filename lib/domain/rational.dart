/// BigInt 분자·분모로 표현한 정확한 유리수.
///
/// 환율 원문 decimal 토큰을 이진 부동소수점을 거치지 않고 읽고, 중간 곱을
/// 정확히 유지하기 위해 쓴다. 분모는 항상 양수이고 기약분수로 정규화된다.
class Rational implements Comparable<Rational> {
  factory Rational(BigInt numerator, BigInt denominator) {
    if (denominator == BigInt.zero) {
      throw ArgumentError('분모는 0일 수 없습니다');
    }
    if (denominator.isNegative) {
      numerator = -numerator;
      denominator = -denominator;
    }
    final g = numerator.gcd(denominator);
    if (g > BigInt.one) {
      numerator = numerator ~/ g;
      denominator = denominator ~/ g;
    }
    return Rational._(numerator, denominator);
  }

  const Rational._(this.numerator, this.denominator);

  factory Rational.fromInt(int value) => Rational._(BigInt.from(value), BigInt.one);

  /// 정수 분자/분모 편의 생성자.
  factory Rational.of(int numerator, [int denominator = 1]) =>
      Rational(BigInt.from(numerator), BigInt.from(denominator));

  static final Rational zero = Rational._(BigInt.zero, BigInt.one);
  static final Rational one = Rational._(BigInt.one, BigInt.one);

  final BigInt numerator;
  final BigInt denominator;

  static final RegExp _decimalToken = RegExp(r'^(-)?(\d+)(?:\.(\d+))?(?:[eE]([+-]?\d+))?$');

  /// JSON 숫자 토큰 또는 사용자가 입력한 10진수 문자열을 정확히 읽는다.
  static Rational parseDecimal(String token) {
    final m = _decimalToken.firstMatch(token.trim());
    if (m == null) throw FormatException('10진수 형식이 아닙니다', token);
    final negative = m.group(1) != null;
    final whole = m.group(2)!;
    final frac = m.group(3) ?? '';
    final exp = int.parse(m.group(4) ?? '0');
    if (exp.abs() > 30) throw FormatException('지수가 너무 큽니다', token);
    var num = BigInt.parse(whole + frac);
    var den = BigInt.from(10).pow(frac.length);
    if (exp > 0) num *= BigInt.from(10).pow(exp);
    if (exp < 0) den *= BigInt.from(10).pow(-exp);
    return Rational(negative ? -num : num, den);
  }

  static Rational? tryParseDecimal(String token) {
    try {
      return parseDecimal(token);
    } on FormatException {
      return null;
    }
  }

  bool get isPositive => numerator > BigInt.zero;
  bool get isNegative => numerator < BigInt.zero;
  bool get isZero => numerator == BigInt.zero;

  Rational operator +(Rational o) =>
      Rational(numerator * o.denominator + o.numerator * denominator, denominator * o.denominator);
  Rational operator -(Rational o) =>
      Rational(numerator * o.denominator - o.numerator * denominator, denominator * o.denominator);
  Rational operator *(Rational o) => Rational(numerator * o.numerator, denominator * o.denominator);
  Rational operator /(Rational o) {
    if (o.isZero) throw ArgumentError('0으로 나눌 수 없습니다');
    return Rational(numerator * o.denominator, denominator * o.numerator);
  }

  Rational operator -() => Rational._(-numerator, denominator);

  Rational timesInt(int v) => this * Rational.fromInt(v);

  /// 음의 무한대 방향 내림.
  BigInt floor() {
    final q = numerator ~/ denominator; // 0 방향 절삭
    if (numerator.isNegative && q * denominator != numerator) {
      return q - BigInt.one;
    }
    return q;
  }

  /// 양의 무한대 방향 올림.
  BigInt ceil() {
    final f = floor();
    return f * denominator == numerator ? f : f + BigInt.one;
  }

  /// 0.5는 0에서 먼 쪽으로 반올림.
  BigInt roundHalfAwayFromZero() {
    final twice = Rational(numerator * BigInt.two, denominator);
    final absTwice = twice.isNegative ? -twice : twice;
    final rounded = (absTwice + Rational.one).floor() ~/ BigInt.two;
    return isNegative ? -rounded : rounded;
  }

  /// 소수 [digits]자리까지 반올림한 표시 문자열(천 단위 구분 없음).
  String toDecimalString(int digits) {
    final scale = BigInt.from(10).pow(digits);
    final scaled = Rational(numerator * scale, denominator).roundHalfAwayFromZero();
    final negative = scaled.isNegative;
    final abs = negative ? -scaled : scaled;
    var whole = (abs ~/ scale).toString();
    var text = whole;
    if (digits > 0) {
      text += '.${(abs % scale).toString().padLeft(digits, '0')}';
    }
    return negative ? '-$text' : text;
  }

  @override
  int compareTo(Rational other) => (numerator * other.denominator).compareTo(other.numerator * denominator);

  bool operator <(Rational o) => compareTo(o) < 0;
  bool operator <=(Rational o) => compareTo(o) <= 0;
  bool operator >(Rational o) => compareTo(o) > 0;
  bool operator >=(Rational o) => compareTo(o) >= 0;

  @override
  bool operator ==(Object other) =>
      other is Rational && other.numerator == numerator && other.denominator == denominator;

  @override
  int get hashCode => Object.hash(numerator, denominator);

  @override
  String toString() => '$numerator/$denominator';
}
