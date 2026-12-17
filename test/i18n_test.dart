// 번역 사전 검사: 화면·안내 문구(tr('…'))와 분류·규칙 이름이 일본어·영어 사전에 모두 있는지,
// 자리표시자({name})가 원문과 맞는지, 안 쓰는 번역이나 한글이 섞인 번역이 없는지 본다.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:yenmate/data/plan_repository.dart';
import 'package:yenmate/domain/forecast.dart';
import 'package:yenmate/domain/ledger.dart';
import 'package:yenmate/domain/living_cost.dart';
import 'package:yenmate/domain/local_date.dart';
import 'package:yenmate/domain/money.dart';
import 'package:yenmate/domain/report.dart';
import 'package:yenmate/domain/rules.dart';
import 'package:yenmate/domain/worktime.dart';
import 'package:yenmate/i18n/en.dart';
import 'package:yenmate/i18n/i18n.dart';
import 'package:yenmate/i18n/ja.dart';
import 'package:yenmate/ui/format.dart';
import 'package:yenmate/ui/pages/entry_form_page.dart' show EntryType;

import 'support/dart_strings.dart';

const _escapes = {'n': '\n', 't': '\t', "'": "'", '"': '"', r'\': r'\', r'$': r'$', 'r': '\r'};

/// [s]의 [i]에서 시작하는 문자열 리터럴. 보간(`$`)이 있으면 null.
(String?, int) _literal(String s, int i) {
  final quote = s[i];
  final out = StringBuffer();
  var j = i + 1;
  while (j < s.length) {
    final c = s[j];
    if (c == r'\') {
      out.write(_escapes[s[j + 1]] ?? s[j + 1]);
      j += 2;
      continue;
    }
    if (c == r'$') return (null, j);
    if (c == quote) return (out.toString(), j + 1);
    out.write(c);
    j++;
  }
  throw StateError('끝나지 않은 문자열');
}

int _skipSpace(String s, int i) {
  while (i < s.length) {
    if (' \t\r\n'.contains(s[i])) {
      i++;
    } else if (s.startsWith('//', i)) {
      final nl = s.indexOf('\n', i);
      i = nl < 0 ? s.length : nl;
    } else {
      break;
    }
  }
  return i;
}

/// lib/에서 tr('…' '…')의 첫 인자를 모은다(값: 처음 나온 파일).
Map<String, String> trLiterals() {
  final keys = <String, String>{};
  final call = RegExp(r'(?<![\w.])tr\(');
  for (final f in Directory('lib').listSync(recursive: true).whereType<File>()) {
    if (!f.path.endsWith('.dart') || f.path.endsWith('i18n/ja.dart') || f.path.endsWith('i18n/en.dart')) {
      continue;
    }
    final s = f.readAsStringSync();
    for (final m in call.allMatches(s)) {
      var i = _skipSpace(s, m.end);
      final parts = <String>[];
      var interpolated = false;
      while (i < s.length && (s[i] == "'" || s[i] == '"')) {
        final (value, next) = _literal(s, i);
        if (value == null) {
          interpolated = true;
          break;
        }
        parts.add(value);
        i = _skipSpace(s, next);
      }
      if (interpolated) fail('${f.path}: tr() 원문에 \$보간을 쓰지 말고 {자리표시자}를 쓰세요');
      if (parts.isNotEmpty) keys.putIfAbsent(parts.join(), () => f.path);
    }
  }
  return keys;
}

/// 상수로 둔 한국어 이름(분류·종류·규칙). 화면에는 getter가 tr()로 바꿔 보여 준다.
Set<String> labelKeys() => {
  for (final v in AccountType.values) v.koLabel,
  for (final v in Category.values) v.koLabel,
  for (final v in EntryKind.values) v.koLabel,
  for (final v in EntryType.values) v.koLabel,
  for (final v in CashEventSource.values) v.koLabel,
  for (final v in PlanKind.values) v.koLabel,
  for (final v in ShiftStatus.values) v.koLabel,
  for (final v in RuleArea.values) v.koLabel,
  for (final v in SurveyItem.values) v.koLabel,
  for (final v in CpiGroup.values) v.koLabel,
  for (final v in ReportRange.values) v.koLabel,
  for (final r in ruleRegistry) ...[r.koTitle, if (r.koScope.isNotEmpty) r.koScope],
};

Set<String> placeholders(String s) => {for (final m in RegExp(r'\{(\w+)\}').allMatches(s)) m[1]!};

final _hangul = RegExp('[가-힣]');

void main() {
  final keys = {...trLiterals().keys, ...labelKeys()};

  test('번역할 문구가 충분히 모였다(검사기 자체 확인)', () {
    expect(keys.length, greaterThan(700));
    expect(keys, containsAll(['홈', '{date} · 도쿄', '식비', '학기 중 연속 7일 28시간']));
  });

  for (final (name, dict) in [('ja', jaStrings), ('en', enStrings)]) {
    test('$name: 모든 문구에 번역이 있다', () {
      final missing = keys.where((k) => !dict.containsKey(k)).toList()..sort();
      if (missing.isNotEmpty) {
        Directory('build').createSync(recursive: true);
        File('build/i18n_missing_$name.json').writeAsStringSync(const JsonEncoder.withIndent(' ').convert(missing));
      }
      expect(missing, isEmpty, reason: '번역 없음 ${missing.length}개(build/i18n_missing_$name.json)');
    });

    test('$name: 번역문의 자리표시자가 원문과 같다(한국어 조사 자리만 빼도 된다)', () {
      final bad = <String>[];
      dict.forEach((ko, text) {
        final want = placeholders(ko)..removeWhere((p) => RegExp(r'^josa\d*$').hasMatch(p));
        final got = placeholders(text);
        if (!got.containsAll(want) || !placeholders(ko).containsAll(got)) bad.add('$ko → $text');
      });
      expect(bad, isEmpty);
    });

    test('$name: 쓰지 않는 번역이 남아 있지 않고, 번역문에 한글이 섞이지 않는다', () {
      final unused = dict.keys.where((k) => !keys.contains(k)).toList();
      if (unused.isNotEmpty) {
        Directory('build').createSync(recursive: true);
        File('build/i18n_unused_$name.json').writeAsStringSync(const JsonEncoder.withIndent(' ').convert(unused));
      }
      expect(unused, isEmpty, reason: '안 쓰는 번역 ${unused.length}개(build/i18n_unused_$name.json)');
      expect(
        dict.entries.where((e) => _hangul.hasMatch(e.value)).map((e) => e.key).toList(),
        isEmpty,
        reason: '한글이 남은 번역',
      );
    });
  }

  test('화면 코드(lib/ui·lib/state)에 tr() 밖 한국어 문자열이 없다', () {
    const particles = {'이', '가', '을', '를', '은', '는', '과', '와', '으로', '로'};
    final bad = <String>[];
    final dirs = [Directory('lib/ui'), Directory('lib/state')];
    for (final f in dirs.expand((d) => d.listSync(recursive: true)).whereType<File>()) {
      if (!f.path.endsWith('.dart') || f.path.endsWith('ui/format.dart')) continue;
      final s = f.readAsStringSync();
      final lines = s.split('\n');
      final allowed = <int>{};
      var inRegion = false;
      for (var i = 0; i < lines.length; i++) {
        if (lines[i].contains('i18n-ok:begin')) inRegion = true;
        if (inRegion || lines[i].contains('i18n-ok')) allowed.add(i + 1);
        if (lines[i].contains('i18n-ok:end')) inRegion = false;
      }
      final lits = stringLiterals(s);
      for (var k = 0; k < lits.length; k++) {
        final l = lits[k];
        if (!_hangul.hasMatch(l.text) || particles.contains(l.text.trim())) continue;
        if (isTrArgument(s, lits, k)) continue;
        final line = '\n'.allMatches(s.substring(0, l.start)).length + 1;
        if (allowed.contains(line)) continue;
        bad.add('${f.path}:$line ${l.text}');
      }
    }
    expect(bad, isEmpty, reason: 'tr()로 감싸거나, 저장용 키라면 줄 끝에 // i18n-ok 를 붙이세요');
  });

  test('언어를 바꾸면 tr·금액·날짜 표기가 바뀌고, 사전에 없는 문구는 한국어로 남는다', () {
    addTearDown(() => setLang(Lang.ko));
    final d = LocalDate(2027, 4, 20);
    expect(formatMoney(-1000, Currency.jpy), '−1,000엔');
    expect(formatMoney(500000, Currency.krw), '500,000원');
    expect(fmtDate(d), '4월 20일 (화)');

    setLang(Lang.ja);
    expect(tr('식비'), '食費');
    expect(tr('사전에 없는 문장'), '사전에 없는 문장');
    expect(formatMoney(-1000, Currency.jpy), '−1,000円');
    expect(formatMoney(500000, Currency.krw), '500,000ウォン');
    expect(fmtDate(d), '4月20日(火)');
    expect(fmtMonthName(d), '4月');

    setLang(Lang.en);
    expect(formatMoney(-1000, Currency.jpy), '−¥1,000');
    expect(formatMoney(500, Currency.krw), '₩500');
    expect(fmtDate(d), 'Apr 20 (Tue)');
    expect(fmtDate(d, today: LocalDate(2026, 12, 6)), 'Apr 20, 2027 (Tue)');
    expect(fmtMonthName(d), 'April');
    expect(fmtShortDate(d), '4/20');
    expect(tr('{date} · 도쿄 기준', {'date': fmtDate(d)}), 'Apr 20 (Tue) · Tokyo time');
  });
}
