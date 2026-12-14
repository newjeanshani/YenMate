/// 숫자를 원문 토큰 그대로 보존하는 작은 JSON 파서.
///
/// `dart:convert`의 jsonDecode는 숫자를 double로 바꾸므로, 환율 원문 decimal
/// 토큰을 이진 부동소수점 없이 읽기 위해 사용한다.
class JsonNumber {
  const JsonNumber(this.token);

  final String token;

  @override
  String toString() => token;
}

Object? parseJsonPreservingNumbers(String text, {int maxDepth = 32}) {
  final p = _Parser(text, maxDepth);
  p.skipWs();
  final value = p.value(0);
  p.skipWs();
  if (p.i != text.length) p.fail('JSON 뒤에 남은 문자');
  return value;
}

class _Parser {
  _Parser(this.s, this.maxDepth);

  final String s;
  final int maxDepth;
  int i = 0;

  static final RegExp _number = RegExp(r'-?(?:0|[1-9]\d*)(?:\.\d+)?(?:[eE][+-]?\d+)?');

  Never fail(String why) => throw FormatException(why, s, i);

  void skipWs() {
    while (i < s.length) {
      final c = s.codeUnitAt(i);
      if (c == 0x20 || c == 0x0A || c == 0x0D || c == 0x09) {
        i++;
      } else {
        break;
      }
    }
  }

  Object? value(int depth) {
    if (depth > maxDepth) fail('JSON 중첩이 너무 깊음');
    if (i >= s.length) fail('JSON이 끝남');
    final c = s[i];
    switch (c) {
      case '{':
        return object(depth);
      case '[':
        return array(depth);
      case '"':
        return string();
      case 't':
        return literal('true', true);
      case 'f':
        return literal('false', false);
      case 'n':
        return literal('null', null);
      default:
        final m = _number.matchAsPrefix(s, i);
        if (m == null) fail('알 수 없는 값');
        i = m.end;
        return JsonNumber(m.group(0)!);
    }
  }

  Object? literal(String word, Object? v) {
    if (!s.startsWith(word, i)) fail('잘못된 리터럴');
    i += word.length;
    return v;
  }

  Map<String, Object?> object(int depth) {
    final out = <String, Object?>{};
    i++; // {
    skipWs();
    if (i < s.length && s[i] == '}') {
      i++;
      return out;
    }
    while (true) {
      skipWs();
      if (i >= s.length || s[i] != '"') fail('객체 키는 문자열이어야 함');
      final key = string();
      skipWs();
      if (i >= s.length || s[i] != ':') fail(': 누락');
      i++;
      skipWs();
      out[key] = value(depth + 1);
      skipWs();
      if (i >= s.length) fail('객체가 끝나지 않음');
      if (s[i] == ',') {
        i++;
        continue;
      }
      if (s[i] == '}') {
        i++;
        return out;
      }
      fail(', 또는 } 누락');
    }
  }

  List<Object?> array(int depth) {
    final out = <Object?>[];
    i++; // [
    skipWs();
    if (i < s.length && s[i] == ']') {
      i++;
      return out;
    }
    while (true) {
      skipWs();
      out.add(value(depth + 1));
      skipWs();
      if (i >= s.length) fail('배열이 끝나지 않음');
      if (s[i] == ',') {
        i++;
        continue;
      }
      if (s[i] == ']') {
        i++;
        return out;
      }
      fail(', 또는 ] 누락');
    }
  }

  String string() {
    i++; // "
    final buf = StringBuffer();
    while (true) {
      if (i >= s.length) fail('문자열이 끝나지 않음');
      final c = s[i];
      if (c == '"') {
        i++;
        return buf.toString();
      }
      if (c == r'\') {
        if (i + 1 >= s.length) fail('잘못된 이스케이프');
        final e = s[i + 1];
        i += 2;
        switch (e) {
          case '"':
            buf.write('"');
          case r'\':
            buf.write(r'\');
          case '/':
            buf.write('/');
          case 'b':
            buf.write('\b');
          case 'f':
            buf.write('\f');
          case 'n':
            buf.write('\n');
          case 'r':
            buf.write('\r');
          case 't':
            buf.write('\t');
          case 'u':
            if (i + 4 > s.length) fail('잘못된 유니코드 이스케이프');
            final code = int.tryParse(s.substring(i, i + 4), radix: 16);
            if (code == null) fail('잘못된 유니코드 이스케이프');
            buf.writeCharCode(code);
            i += 4;
          default:
            fail('잘못된 이스케이프');
        }
        continue;
      }
      if (c.codeUnitAt(0) < 0x20) fail('문자열 안의 제어문자');
      buf.write(c);
      i++;
    }
  }
}
