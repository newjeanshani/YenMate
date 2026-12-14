/// 검사용 Dart 문자열 리터럴 스캐너. 주석은 건너뛰고, 보간식(${…}) 안의 리터럴도 따로 모은다.
library;

class StringLiteral {
  StringLiteral(this.start, this.end, this.text);

  /// 여는 따옴표(raw 문자열이면 r) 위치.
  final int start;

  /// 닫는 따옴표 바로 다음.
  final int end;

  /// 보간식을 뺀 글자 부분(이스케이프는 대략 풀어 둔다).
  final String text;
}

bool _ident(String s, int i) => i >= 0 && i < s.length && RegExp(r'[A-Za-z0-9_]').hasMatch(s[i]);

List<StringLiteral> stringLiterals(String s) {
  final out = <StringLiteral>[];
  late int Function(int, {required bool raw}) str;

  int code(int i, {required bool inInterp}) {
    var depth = 0;
    while (i < s.length) {
      if (s.startsWith('//', i)) {
        final nl = s.indexOf('\n', i);
        i = nl < 0 ? s.length : nl;
        continue;
      }
      if (s.startsWith('/*', i)) {
        final e = s.indexOf('*/', i + 2);
        i = e < 0 ? s.length : e + 2;
        continue;
      }
      final c = s[i];
      if (c == "'" || c == '"') {
        i = str(i, raw: i > 0 && s[i - 1] == 'r' && !_ident(s, i - 2));
        continue;
      }
      if (inInterp) {
        if (c == '{') depth++;
        if (c == '}') {
          if (depth == 0) return i + 1;
          depth--;
        }
      }
      i++;
    }
    return i;
  }

  str = (int i, {required bool raw}) {
    final q = s[i];
    final close = s.startsWith(q * 3, i) ? q * 3 : q;
    final start = raw ? i - 1 : i;
    var j = i + close.length;
    final text = StringBuffer();
    while (j < s.length) {
      if (s.startsWith(close, j)) {
        out.add(StringLiteral(start, j + close.length, text.toString()));
        return j + close.length;
      }
      final c = s[j];
      if (!raw && c == r'\') {
        text.write(j + 1 < s.length ? s[j + 1] : '');
        j += 2;
        continue;
      }
      if (!raw && c == r'$') {
        if (j + 1 < s.length && s[j + 1] == '{') {
          j = code(j + 2, inInterp: true);
          continue;
        }
        j++;
        while (_ident(s, j)) {
          j++;
        }
        continue;
      }
      text.write(c);
      j++;
    }
    return j;
  };

  code(0, inInterp: false);
  out.sort((a, b) => a.start.compareTo(b.start));
  return out;
}

/// [lits]의 [k]번째 리터럴이 tr( 의 첫 인자(이어 붙인 리터럴 포함)인가.
bool isTrArgument(String s, List<StringLiteral> lits, int k) {
  var at = lits[k].start;
  var idx = k;
  while (true) {
    final pre = s.substring(0, at).trimRight();
    final prev = idx > 0 ? lits[idx - 1] : null;
    if (prev != null && prev.end == pre.length) {
      idx--;
      at = prev.start;
      continue;
    }
    return RegExp(r'(?<![\w.])tr\($').hasMatch(pre);
  }
}
