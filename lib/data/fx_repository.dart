import 'package:drift/drift.dart' show QueryRow;

import '../domain/clock.dart';
import '../domain/fx.dart';
import '../domain/local_date.dart';
import '../domain/money.dart';
import '../domain/rational.dart';
import '../i18n/i18n.dart';
import 'database.dart';
import 'frankfurter_client.dart';
import 'ledger_repository.dart' show sha256Hex;

enum FxFreshness { fresh, stale, missing }

class FxView {
  const FxView({
    required this.base,
    required this.quote,
    required this.latest,
    required this.freshness,
    required this.recent,
    this.lastSuccessAtMs,
    this.lastAttemptAtMs,
    this.lastError,
    this.retryAfterUntilMs,
  });

  final Currency base;
  final Currency quote;
  final FxObservation? latest;
  final FxFreshness freshness;

  /// 최근 관측(최신순). 휴장일 관측은 만들지 않는다.
  final List<FxObservation> recent;
  final int? lastSuccessAtMs;
  final int? lastAttemptAtMs;
  final String? lastError;
  final int? retryAfterUntilMs;
}

enum FxRefreshStatus { updated, skippedFresh, rateLimited, failed, rejected }

class FxRefreshOutcome {
  const FxRefreshOutcome(this.status, [this.message]);

  final FxRefreshStatus status;
  final String? message;
}

/// 환율 캐시. 실패·빈 응답·오염 배치는 기존 정상값을 그대로 둔다.
///
/// 통화쌍(엔→원, 엔→미국 달러 …)마다 따로 받고, 받은 시각·오류도 따로 적는다.
/// [quote]를 말하지 않으면 원화: 지갑·재무계획·여행 환전 계산은 언제나 원화를 쓴다.
class FxRepository {
  FxRepository(this.db, this.client, {required this.clock, this.ttl = const Duration(hours: 12)});

  final AppDatabase db;
  final FrankfurterClient client;
  final Clock clock;
  final Duration ttl;

  static const Currency base = Currency.jpy;

  /// 받은 시각·오류를 적는 열쇠. 예) 'JPY/KRW'.
  static String pairKey(Currency quote) => '${base.code}/${quote.code}';

  final _inFlight = <Currency, Future<FxRefreshOutcome>>{};

  /// 같은 통화쌍을 같은 시점에 또 요청하면 하나로 합친다.
  Future<FxRefreshOutcome> refresh({bool force = false, Currency quote = Currency.krw}) {
    final running = _inFlight[quote];
    if (running != null) return running;
    // 블록으로 쓴다: remove()가 돌려주는 Future(바로 이 요청)를 whenComplete가 기다리면 끝나지 않는다.
    final future = _refresh(force: force, quote: quote).whenComplete(() {
      _inFlight.remove(quote);
    });
    _inFlight[quote] = future;
    return future;
  }

  Future<FxRefreshOutcome> _refresh({required bool force, required Currency quote}) async {
    final pair = pairKey(quote);
    final now = clock.nowMs();
    final state = await db.queryOne('SELECT * FROM fx_fetch_state WHERE pair = ?', [pair]);
    final retryUntil = state?.readNullable<int>('retry_after_until');
    if (retryUntil != null && retryUntil > now) {
      return FxRefreshOutcome(FxRefreshStatus.rateLimited, tr('요청이 많아 잠시 막혔어요. 조금 뒤에 다시 불러와 주세요'));
    }
    final lastSuccess = state?.readNullable<int>('last_success_at');
    if (!force && lastSuccess != null && now - lastSuccess < ttl.inMilliseconds) {
      return const FxRefreshOutcome(FxRefreshStatus.skippedFresh);
    }
    await _saveState(pair, lastAttemptAt: now);

    final outcome = await client.latest(base: base, quotes: [quote]);
    switch (outcome) {
      case FxFetchOk(:final rows):
        final checked = validateFxBatch(rows, base: base, quotes: {quote}, today: clock.todayTokyo());
        if (!checked.isOk) {
          await _saveState(pair, lastError: tr('받은 환율이 이상해서 쓰지 않았어요({error})', {'error': checked.error}));
          return FxRefreshOutcome(FxRefreshStatus.rejected, checked.error);
        }
        await db.transaction(() async {
          for (final r in checked.rows) {
            await _insert(
              provider: FxProvider.frankfurter,
              quote: quote,
              date: r.date,
              rate: r.rate,
              token: r.token,
              fetchedAt: now,
            );
          }
        });
        await _saveState(pair, lastSuccessAt: now, clearError: true, clearRetry: true);
        return const FxRefreshOutcome(FxRefreshStatus.updated);
      case FxFetchRateLimited(:final retryAfter):
        final wait = retryAfter ?? const Duration(hours: 1);
        await _saveState(pair, lastError: tr('환율 서버가 요청을 잠시 막았어요(429)'), retryAfterUntil: now + wait.inMilliseconds);
        return FxRefreshOutcome(FxRefreshStatus.rateLimited, tr('환율 서버가 요청을 잠시 막았어요'));
      case FxFetchFailed(:final reason):
        await _saveState(pair, lastError: reason);
        return FxRefreshOutcome(FxRefreshStatus.failed, reason);
    }
  }

  Future<void> _insert({
    required String provider,
    required Currency quote,
    required LocalDate date,
    required Rational rate,
    required String token,
    required int fetchedAt,
  }) => db.exec(
    'INSERT OR IGNORE INTO fx_rate (id, provider, base, quote, rate_date, fetched_at, num, den, rate_token, revision_hash) '
    'VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)',
    [
      newId(),
      provider,
      base.code,
      quote.code,
      date.toIso(),
      fetchedAt,
      rate.numerator.toString(),
      rate.denominator.toString(),
      token,
      sha256Hex('$provider|${base.code}|${quote.code}|${date.toIso()}|$token'),
    ],
  );

  /// 첫 실행이 오프라인일 때 등 사용자가 직접 넣는 환율(1엔당 [quote], 기본 원).
  Future<void> saveManual({required Rational rate, required LocalDate date, Currency quote = Currency.krw}) async {
    if (!rate.isPositive) throw ArgumentError(tr('환율은 0보다 큰 숫자로 넣어 주세요'));
    if (date.isAfter(clock.todayTokyo())) throw ArgumentError(tr('오늘 뒤 날짜의 환율은 넣을 수 없어요'));
    await _insert(
      provider: FxProvider.manual,
      quote: quote,
      date: date,
      rate: rate,
      token: rate.toDecimalString(6),
      fetchedAt: clock.nowMs(),
    );
  }

  Future<void> _saveState(
    String pair, {
    int? lastAttemptAt,
    int? lastSuccessAt,
    String? lastError,
    int? retryAfterUntil,
    bool clearError = false,
    bool clearRetry = false,
  }) async {
    await db.exec('INSERT OR IGNORE INTO fx_fetch_state (pair) VALUES (?)', [pair]);
    if (lastAttemptAt != null) {
      await db.exec('UPDATE fx_fetch_state SET last_attempt_at = ? WHERE pair = ?', [lastAttemptAt, pair]);
    }
    if (lastSuccessAt != null) {
      await db.exec('UPDATE fx_fetch_state SET last_success_at = ? WHERE pair = ?', [lastSuccessAt, pair]);
    }
    if (lastError != null || clearError) {
      await db.exec('UPDATE fx_fetch_state SET last_error = ? WHERE pair = ?', [lastError, pair]);
    }
    if (retryAfterUntil != null || clearRetry) {
      await db.exec('UPDATE fx_fetch_state SET retry_after_until = ? WHERE pair = ?', [retryAfterUntil, pair]);
    }
  }

  FxObservation _fromRow(QueryRow r) => FxObservation(
    provider: r.read<String>('provider'),
    base: Currency.fromCode(r.read<String>('base')),
    quote: Currency.fromCode(r.read<String>('quote')),
    rateDate: LocalDate.parse(r.read<String>('rate_date')),
    rate: Rational(BigInt.parse(r.read<String>('num')), BigInt.parse(r.read<String>('den'))),
    rateToken: r.read<String>('rate_token'),
    fetchedAtUtcMs: r.read<int>('fetched_at'),
  );

  /// [days]일 전부터 오늘까지의 관측을 받아 둔다(이미 받았으면 [ttl] 동안 다시 받지 않는다).
  /// 실패해도 이미 받은 관측은 그대로 둔다. 통화마다 따로 받는다(열쇠 예: 'JPY/USD:history:30').
  Future<FxRefreshOutcome> fetchHistory(int days, {bool force = false, Currency quote = Currency.krw}) async {
    final pair = pairKey(quote);
    final now = clock.nowMs();
    final today = clock.todayTokyo();
    final from = today.addDays(-days);
    final key = '$pair:history:$days';
    final state = await db.queryOne('SELECT * FROM fx_fetch_state WHERE pair = ?', [key]);
    final lastSuccess = state?.readNullable<int>('last_success_at');
    if (!force && lastSuccess != null && now - lastSuccess < ttl.inMilliseconds) {
      return const FxRefreshOutcome(FxRefreshStatus.skippedFresh);
    }
    final retryUntil = (await db.queryOne('SELECT retry_after_until FROM fx_fetch_state WHERE pair = ?', [
      pair,
    ]))?.readNullable<int>('retry_after_until');
    if (retryUntil != null && retryUntil > now) {
      return FxRefreshOutcome(FxRefreshStatus.rateLimited, tr('요청이 많아 잠시 막혔어요. 조금 뒤에 다시 불러와 주세요'));
    }
    final outcome = await client.range(base: base, quotes: [quote], from: from, to: today);
    switch (outcome) {
      case FxFetchOk(:final rows):
        final checked = validateFxBatch(rows, base: base, quotes: {quote}, today: today);
        if (!checked.isOk) return FxRefreshOutcome(FxRefreshStatus.rejected, checked.error);
        await db.transaction(() async {
          for (final r in checked.rows) {
            await _insert(
              provider: FxProvider.frankfurter,
              quote: quote,
              date: r.date,
              rate: r.rate,
              token: r.token,
              fetchedAt: now,
            );
          }
          await db.exec(
            'INSERT INTO fx_fetch_state (pair, last_attempt_at, last_success_at) VALUES (?, ?, ?) '
            'ON CONFLICT(pair) DO UPDATE SET last_attempt_at = excluded.last_attempt_at, '
            'last_success_at = excluded.last_success_at',
            [key, now, now],
          );
        });
        return const FxRefreshOutcome(FxRefreshStatus.updated);
      case FxFetchRateLimited(:final retryAfter):
        await _saveState(pair, retryAfterUntil: now + (retryAfter ?? const Duration(hours: 1)).inMilliseconds);
        return FxRefreshOutcome(FxRefreshStatus.rateLimited, tr('환율 서버가 요청을 잠시 막았어요'));
      case FxFetchFailed(:final reason):
        return FxRefreshOutcome(FxRefreshStatus.failed, reason);
    }
  }

  /// 기간 [from, to](양 끝 포함)의 관측. 날짜마다 가장 최근에 받은 값 하나, 오래된 순.
  Future<List<FxObservation>> history(LocalDate from, LocalDate to, {Currency quote = Currency.krw}) async {
    final rows = await db.query(
      'SELECT * FROM fx_rate WHERE base = ? AND quote = ? AND rate_date >= ? AND rate_date <= ? '
      'ORDER BY rate_date, fetched_at DESC',
      [base.code, quote.code, from.toIso(), to.toIso()],
    );
    final out = <FxObservation>[];
    for (final r in rows) {
      final o = _fromRow(r);
      if (out.isEmpty || out.last.rateDate != o.rateDate) out.add(o);
    }
    return out;
  }

  Future<List<FxObservation>> observations({int limit = 30, Currency quote = Currency.krw}) async {
    final rows = await db.query(
      'SELECT * FROM fx_rate WHERE base = ? AND quote = ? AND rate_date <= ? '
      'ORDER BY rate_date DESC, fetched_at DESC LIMIT ?',
      [base.code, quote.code, clock.todayTokyo().toIso(), limit],
    );
    return [for (final r in rows) _fromRow(r)];
  }

  Future<FxView> view({Currency quote = Currency.krw}) async {
    final obs = await observations(limit: 60, quote: quote);
    final today = clock.todayTokyo();
    final latest = observationOnOrBefore(obs, today);
    final state = await db.queryOne('SELECT * FROM fx_fetch_state WHERE pair = ?', [pairKey(quote)]);
    // 날짜별로 가장 최근 수신값 하나만 보여준다.
    final seen = <LocalDate>{};
    final recent = <FxObservation>[];
    for (final o in obs) {
      if (seen.add(o.rateDate)) recent.add(o);
    }
    return FxView(
      base: base,
      quote: quote,
      latest: latest,
      freshness: latest == null
          ? FxFreshness.missing
          : isStaleObservation(latest.rateDate, today)
          ? FxFreshness.stale
          : FxFreshness.fresh,
      recent: recent.take(14).toList(),
      lastSuccessAtMs: state?.readNullable<int>('last_success_at'),
      lastAttemptAtMs: state?.readNullable<int>('last_attempt_at'),
      lastError: state?.readNullable<String>('last_error'),
      retryAfterUntilMs: state?.readNullable<int>('retry_after_until'),
    );
  }
}
