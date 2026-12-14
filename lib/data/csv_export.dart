import 'dart:convert';
import 'dart:typed_data';

import '../domain/ledger.dart';
import '../domain/money.dart';
import '../i18n/i18n.dart';
import 'ledger_repository.dart';

/// 최소단위 정수 → 소수 문자열(엔·원은 정수, 소수 통화는 자릿수만큼). 쉼표·통화 기호 없이.
String minorToDecimal(int minor, Currency currency) {
  final digits = currency.minorDigits;
  final sign = minor < 0 ? '-' : '';
  final a = minor.abs().toString();
  if (digits == 0) return '$sign$a';
  final padded = a.padLeft(digits + 1, '0');
  return '$sign${padded.substring(0, padded.length - digits)}.${padded.substring(padded.length - digits)}';
}

/// CSV 칸 하나. 글자 칸이 = + - @ 또는 제어문자로 시작하면 앞에 '를 붙여 스프레드시트가
/// 수식으로 읽지 않게 하고, 쉼표·따옴표·줄바꿈·앞뒤 공백이 있으면 따옴표로 감싼다.
String csvField(String value, {bool text = true}) {
  var v = value;
  if (text && v.isNotEmpty && ('=+-@'.contains(v[0]) || v.codeUnitAt(0) < 0x20)) v = "'$v";
  if (v.contains(RegExp('[",\r\n]')) || v != v.trim()) v = '"${v.replaceAll('"', '""')}"';
  return v;
}

/// 거래 목록 CSV(UTF-8 BOM, CRLF, 오래된 순). 금액은 양수이고 방향은 '종류'로 읽는다.
/// [entries]는 최근 순(가계부 조회 순서)으로 받고, 날짜·시각이 같으면 넣은 순서를 지킨다.
Uint8List entriesCsv(List<EntryView> entries) {
  final header = [tr('날짜'), tr('종류'), tr('내용'), tr('지갑'), tr('통화'), tr('금액'), tr('메모'), tr('상태')];
  final lines = <String>[header.map(csvField).join(',')];
  final indexed = [...entries.reversed.indexed]
    ..sort((a, b) {
      final c = a.$2.eventDate.compareTo(b.$2.eventDate);
      if (c != 0) return c;
      final t = a.$2.createdAtMs.compareTo(b.$2.createdAtMs);
      return t != 0 ? t : a.$1.compareTo(b.$1);
    });
  for (final (_, e) in indexed) {
    final (amount, currency) = e.headline;
    final status = e.isReversed
        ? tr('취소됨')
        : e.kind == EntryKind.reversal
        ? tr('취소 기록')
        : '';
    lines.add(
      [
        csvField(e.eventDate.toIso(), text: false),
        csvField(e.kind.label),
        csvField(e.title),
        csvField(e.subtitle),
        csvField(currency.code, text: false),
        csvField(minorToDecimal(amount, currency), text: false),
        csvField(e.memo),
        csvField(status),
      ].join(','),
    );
  }
  return Uint8List.fromList([0xEF, 0xBB, 0xBF, ...utf8.encode('${lines.join('\r\n')}\r\n')]);
}
