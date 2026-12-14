import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../domain/fx.dart';
import '../domain/local_date.dart';
import '../domain/money.dart';
import '../i18n/i18n.dart';
import 'json_tokens.dart';

sealed class FxFetchOutcome {
  const FxFetchOutcome();
}

final class FxFetchOk extends FxFetchOutcome {
  const FxFetchOk(this.rows);

  final List<RawFxRow> rows;
}

final class FxFetchRateLimited extends FxFetchOutcome {
  const FxFetchRateLimited(this.retryAfter);

  final Duration? retryAfter;
}

final class FxFetchFailed extends FxFetchOutcome {
  const FxFetchFailed(this.reason, {required this.retryable});

  final String reason;
  final bool retryable;
}

/// Frankfurter v2 HTTP 어댑터(무키·무료). 고정 host, 최소 파라미터, GET만 사용.
///
/// 5초 timeout, 일시 실패는 지연 후 1회만 재시도, 429는 Retry-After를 돌려주고
/// 재시도하지 않으며, 4xx 입력 오류도 재시도하지 않는다. 계좌·금액 등 개인 정보는
/// 보내지 않는다.
class FrankfurterClient {
  FrankfurterClient(
    this._http, {
    this.host = 'api.frankfurter.dev',
    this.timeout = const Duration(seconds: 5),
    this.retryDelay = const Duration(seconds: 1),
    Future<void> Function(Duration)? sleep,
  }) : _sleep = sleep ?? Future<void>.delayed;

  final http.Client _http;
  final String host;
  final Duration timeout;
  final Duration retryDelay;
  final Future<void> Function(Duration) _sleep;

  static const int maxBodyBytes = 256 * 1024;

  Uri latestUri(Currency base, List<Currency> quotes) =>
      Uri.https(host, '/v2/rates', {'base': base.code, 'quotes': quotes.map((q) => q.code).join(',')});

  /// 기간 관측(양 끝 포함). 날짜 말고는 latest와 같은 최소 파라미터만 보낸다.
  Uri rangeUri(Currency base, List<Currency> quotes, LocalDate from, LocalDate to) => Uri.https(host, '/v2/rates', {
    'base': base.code,
    'quotes': quotes.map((q) => q.code).join(','),
    'from': from.toIso(),
    'to': to.toIso(),
  });

  Future<FxFetchOutcome> latest({required Currency base, required List<Currency> quotes}) =>
      _withRetry(latestUri(base, quotes));

  Future<FxFetchOutcome> range({
    required Currency base,
    required List<Currency> quotes,
    required LocalDate from,
    required LocalDate to,
  }) => _withRetry(rangeUri(base, quotes, from, to));

  Future<FxFetchOutcome> _withRetry(Uri uri) async {
    final first = await _once(uri);
    if (first is FxFetchFailed && first.retryable) {
      await _sleep(retryDelay);
      return _once(uri);
    }
    return first;
  }

  Future<FxFetchOutcome> _once(Uri uri) async {
    try {
      final res = await _http.get(uri, headers: const {'Accept': 'application/json'}).timeout(timeout);
      if (res.statusCode == 429) {
        return FxFetchRateLimited(parseRetryAfter(res.headers['retry-after']));
      }
      if (res.statusCode >= 500) {
        return FxFetchFailed(tr('환율 서버에 문제가 생겼어요({code})', {'code': res.statusCode}), retryable: true);
      }
      if (res.statusCode != 200) {
        return FxFetchFailed(tr('환율을 받아 오지 못했어요({code})', {'code': res.statusCode}), retryable: false);
      }
      if (res.bodyBytes.length > maxBodyBytes) {
        return FxFetchFailed(tr('환율 응답이 너무 커요'), retryable: false);
      }
      return FxFetchOk(parseRateRows(utf8.decode(res.bodyBytes)));
    } on TimeoutException {
      return FxFetchFailed(tr('환율 서버가 답하지 않아요'), retryable: true);
    } on FormatException {
      return FxFetchFailed(tr('환율 서버에서 알 수 없는 답이 왔어요'), retryable: false);
    } catch (_) {
      return FxFetchFailed(tr('네트워크에 연결할 수 없어요'), retryable: true);
    }
  }
}

/// `[{"date":"…","base":"JPY","quote":"KRW","rate":8.2101}]` 형식. rate는 원문 토큰 보존.
List<RawFxRow> parseRateRows(String body) {
  final decoded = parseJsonPreservingNumbers(body);
  if (decoded is! List) throw const FormatException('배열이 아님');
  return [
    for (final item in decoded)
      if (item is Map<String, Object?> &&
          item['date'] is String &&
          item['base'] is String &&
          item['quote'] is String &&
          item['rate'] is JsonNumber)
        RawFxRow(
          date: item['date']! as String,
          base: item['base']! as String,
          quote: item['quote']! as String,
          rateToken: (item['rate']! as JsonNumber).token,
        )
      else
        throw const FormatException('행 형식이 다름'),
  ];
}

const _months = {
  'Jan': 1,
  'Feb': 2,
  'Mar': 3,
  'Apr': 4,
  'May': 5,
  'Jun': 6,
  'Jul': 7,
  'Aug': 8,
  'Sep': 9,
  'Oct': 10,
  'Nov': 11,
  'Dec': 12,
};

/// Retry-After: 초 또는 HTTP-date(IMF-fixdate). 해석할 수 없으면 null.
Duration? parseRetryAfter(String? value, {DateTime? now}) {
  if (value == null) return null;
  final v = value.trim();
  final secs = int.tryParse(v);
  if (secs != null) return secs >= 0 ? Duration(seconds: secs) : null;
  final m = RegExp(r'^\w{3}, (\d{2}) (\w{3}) (\d{4}) (\d{2}):(\d{2}):(\d{2}) GMT$').firstMatch(v);
  if (m == null) return null;
  final month = _months[m.group(2)];
  if (month == null) return null;
  final at = DateTime.utc(
    int.parse(m.group(3)!),
    month,
    int.parse(m.group(1)!),
    int.parse(m.group(4)!),
    int.parse(m.group(5)!),
    int.parse(m.group(6)!),
  );
  final diff = at.difference((now ?? DateTime.now()).toUtc());
  return diff.isNegative ? Duration.zero : diff;
}
