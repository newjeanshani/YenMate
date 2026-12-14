// 환율 캐시: 네트워크는 고정 응답(fixture)으로 대체한다. 실제 Frankfurter 호출은 하지 않는다.
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:yenmate/data/frankfurter_client.dart';
import 'package:yenmate/data/fx_repository.dart';
import 'package:yenmate/data/settings_repository.dart';
import 'package:yenmate/domain/local_date.dart';
import 'package:yenmate/domain/money.dart';
import 'package:yenmate/domain/rational.dart';

import '../support/harness.dart';

/// 순서대로 응답을 돌려주는 가짜 서버. 요청 URL을 기록한다.
class FakeFrankfurter {
  FakeFrankfurter(this.responses);

  final List<Object> responses; // http.Response 또는 예외
  final requests = <Uri>[];

  late final client = MockClient((req) async {
    requests.add(req.url);
    final next = responses.isEmpty ? http.Response('[]', 200) : responses.removeAt(0);
    if (next is http.Response) return next;
    throw next;
  });

  int get calls => requests.length;
}

http.Response rates(List<(String date, String rate)> rows, {String quote = 'KRW'}) => http.Response(
  '[${rows.map((r) => '{"date":"${r.$1}","base":"JPY","quote":"$quote","rate":${r.$2}}').join(',')}]',
  200,
  headers: {'content-type': 'application/json'},
);

void main() {
  final today = LocalDate(2027, 4, 19); // 월요일

  Harness harness(FakeFrankfurter server) {
    final h = Harness.memory(today: today, httpClient: server.client);
    addTearDown(h.close);
    return h;
  }

  test('조회 성공: 1엔 8.2101원을 그대로 저장하고 100엔 기준 821.01원으로 보여준다', () async {
    final server = FakeFrankfurter([
      rates([('2027-04-16', '8.2101')]),
    ]);
    final h = harness(server);

    final outcome = await h.fx.refresh();
    expect(outcome.status, FxRefreshStatus.updated);
    final uri = server.requests.single;
    expect(uri.host, 'api.frankfurter.dev');
    expect(uri.path, '/v2/rates');
    expect(uri.queryParameters, {'base': 'JPY', 'quotes': 'KRW'}, reason: '통화쌍 외 정보는 보내지 않는다');

    final view = await h.fx.view();
    expect(view.latest!.rateToken, '8.2101');
    expect(view.latest!.rate, Rational.parseDecimal('8.2101'));
    expect(view.latest!.per100.toDecimalString(2), '821.01');
    expect(view.latest!.rateDate, LocalDate(2027, 4, 16));
    expect(view.freshness, FxFreshness.fresh, reason: '금요일 기준값을 월요일에 보는 것은 정상');
  });

  test('Q07 첫 실행이 오프라인이면 값 없음으로 표시하고 0을 만들지 않는다(재시도 1회)', () async {
    final server = FakeFrankfurter([http.ClientException('offline'), http.ClientException('offline')]);
    final h = harness(server);

    final outcome = await h.fx.refresh();
    expect(outcome.status, FxRefreshStatus.failed);
    expect(server.calls, 2, reason: '일시 실패는 1회만 재시도');
    final view = await h.fx.view();
    expect(view.latest, isNull);
    expect(view.freshness, FxFreshness.missing);
    expect(view.lastError, isNotNull);
    expect(await h.fx.observations(), isEmpty);
  });

  test('수동 입력 환율은 출처가 manual로 남는다', () async {
    final h = harness(FakeFrankfurter([http.ClientException('offline'), http.ClientException('offline')]));
    await h.fx.refresh();
    await h.fx.saveManual(rate: Rational.parseDecimal('9.2'), date: today);
    final view = await h.fx.view();
    expect(view.latest!.isManual, isTrue);
    expect(view.latest!.per100.toDecimalString(2), '920.00');
    expect(() => h.fx.saveManual(rate: Rational.zero, date: today), throwsArgumentError);
  });

  test('기존 9.00원이 있을 때 429면 기존 값과 기준일 유지, Retry-After 전에는 호출하지 않음', () async {
    final server = FakeFrankfurter([
      rates([('2027-04-16', '9')]),
      http.Response('', 429, headers: {'retry-after': '120'}),
      rates([('2027-04-19', '9.1')]),
    ]);
    final h = harness(server);
    expect((await h.fx.refresh()).status, FxRefreshStatus.updated);

    final limited = await h.fx.refresh(force: true);
    expect(limited.status, FxRefreshStatus.rateLimited);
    expect(server.calls, 2, reason: '429는 재시도하지 않는다');
    var view = await h.fx.view();
    expect(view.latest!.rateToken, '9');
    expect(view.latest!.rateDate, LocalDate(2027, 4, 16));
    expect(view.retryAfterUntilMs, isNotNull);

    expect((await h.fx.refresh(force: true)).status, FxRefreshStatus.rateLimited);
    expect(server.calls, 2, reason: '대기 시간 안에는 서버를 부르지 않는다');

    h.clock.advance(const Duration(seconds: 121));
    expect((await h.fx.refresh(force: true)).status, FxRefreshStatus.updated);
    expect(server.calls, 3);
    view = await h.fx.view();
    expect(view.latest!.rateToken, '9.1');
    expect(view.retryAfterUntilMs, isNull);
  });

  test('Q09 rate 0·미래 날짜·다른 통화가 섞인 응답은 통째로 버리고 캐시를 바꾸지 않는다', () async {
    final server = FakeFrankfurter([
      rates([('2027-04-16', '9')]),
      rates([('2027-04-19', '9.3'), ('2027-04-18', '0')]),
      rates([('2027-04-20', '9.3')]),
      http.Response('[{"date":"2027-04-19","base":"JPY","quote":"USD","rate":0.0068}]', 200),
      http.Response('{"rates":"not-a-list"}', 200),
    ]);
    final h = harness(server);
    await h.fx.refresh();
    final before = await h.fx.observations();

    for (var i = 0; i < 4; i++) {
      final outcome = await h.fx.refresh(force: true);
      expect(outcome.status, anyOf(FxRefreshStatus.rejected, FxRefreshStatus.failed), reason: '응답 $i');
    }
    final after = await h.fx.observations();
    expect(after.length, before.length);
    expect((await h.fx.view()).latest!.rateToken, '9');
    expect(server.calls, 5, reason: '형식 오류·검증 실패는 재시도하지 않는다');
  });

  test('12시간 안에는 다시 조회하지 않고, 지나면 다시 조회한다', () async {
    final server = FakeFrankfurter([
      rates([('2027-04-16', '9')]),
      rates([('2027-04-19', '9.05')]),
    ]);
    final h = harness(server);
    await h.fx.refresh();
    expect((await h.fx.refresh()).status, FxRefreshStatus.skippedFresh);
    expect(server.calls, 1);
    h.clock.advance(const Duration(hours: 13));
    expect((await h.fx.refresh()).status, FxRefreshStatus.updated);
    expect(server.calls, 2);
  });

  test('동시에 여러 번 눌러도 요청은 하나로 합친다', () async {
    final server = FakeFrankfurter([
      rates([('2027-04-16', '9')]),
    ]);
    final h = harness(server);
    final outcomes = await Future.wait([h.fx.refresh(), h.fx.refresh(), h.fx.refresh()]);
    expect(outcomes.map((o) => o.status).toSet(), {FxRefreshStatus.updated});
    expect(server.calls, 1);
  });

  test('5xx는 1회 재시도, 4xx(422 등)는 재시도하지 않는다', () async {
    final s1 = FakeFrankfurter([
      http.Response('', 503),
      rates([('2027-04-16', '9')]),
    ]);
    final h1 = harness(s1);
    expect((await h1.fx.refresh()).status, FxRefreshStatus.updated);
    expect(s1.calls, 2);

    final s2 = FakeFrankfurter([http.Response('{"message":"bad"}', 422)]);
    final h2 = harness(s2);
    expect((await h2.fx.refresh()).status, FxRefreshStatus.failed);
    expect(s2.calls, 1);
  });

  test('5일 지난 관측은 오래된 환율로 표시', () async {
    final h = harness(
      FakeFrankfurter([
        rates([('2027-04-14', '9')]),
      ]),
    );
    await h.fx.refresh();
    expect((await h.fx.view()).freshness, FxFreshness.stale);
  });

  group('견줄 통화(원화 말고 다른 통화)', () {
    test('미국 달러를 받아도 원화 환율·받은 시각은 그대로이고, 12시간 기한도 통화마다 따로 센다', () async {
      final server = FakeFrankfurter([
        rates([('2027-04-16', '8.2101')]),
        rates([('2027-04-16', '0.006523')], quote: 'USD'),
      ]);
      final h = harness(server);
      expect((await h.fx.refresh()).status, FxRefreshStatus.updated);
      h.clock.advance(const Duration(hours: 1));
      expect(
        (await h.fx.refresh(quote: Currency.usd)).status,
        FxRefreshStatus.updated,
        reason: '원화를 막 받았어도 달러는 받은 적이 없으니 받는다',
      );
      expect(server.requests.last.queryParameters, {'base': 'JPY', 'quotes': 'USD'}, reason: '고른 통화 하나만 묻는다');

      final usd = await h.fx.view(quote: Currency.usd);
      expect(usd.quote, Currency.usd);
      expect(usd.latest!.quote, Currency.usd);
      expect(usd.latest!.per100.toDecimalString(4), '0.6523');
      final krw = await h.fx.view();
      expect(krw.quote, Currency.krw);
      expect(krw.latest!.rateToken, '8.2101', reason: '달러 행이 원화 환율로 섞이지 않는다');
      expect(krw.lastSuccessAtMs, isNot(usd.lastSuccessAtMs), reason: '받은 시각도 통화마다 따로');
      expect((await h.fx.observations()).map((o) => o.quote).toSet(), {Currency.krw});
      expect((await h.fx.observations(quote: Currency.usd)).map((o) => o.quote).toSet(), {Currency.usd});

      expect((await h.fx.refresh()).status, FxRefreshStatus.skippedFresh);
      expect((await h.fx.refresh(quote: Currency.usd)).status, FxRefreshStatus.skippedFresh);
      expect(server.calls, 2);
    });

    test('원화와 달러를 동시에 요청하면 하나로 합치지 않고 따로 받는다', () async {
      final server = FakeFrankfurter([
        rates([('2027-04-16', '8.2101')]),
        rates([('2027-04-16', '0.006523')], quote: 'USD'),
      ]);
      final h = harness(server);
      final outcomes = await Future.wait([h.fx.refresh(), h.fx.refresh(quote: Currency.usd)]);
      expect(outcomes.map((o) => o.status), [FxRefreshStatus.updated, FxRefreshStatus.updated]);
      expect(server.requests.map((u) => u.queryParameters['quotes']), ['KRW', 'USD']);
    });

    test('달러 요청에 원화 행이 오면 버리고, 달러에서 난 오류·429는 원화에 번지지 않는다', () async {
      final server = FakeFrankfurter([
        rates([('2027-04-16', '8.2101')]),
        rates([('2027-04-16', '8.3')]), // USD를 물었는데 KRW가 옴
        http.Response('', 429, headers: {'retry-after': '120'}),
        rates([('2027-04-16', '8.25')]),
      ]);
      final h = harness(server);
      await h.fx.refresh();
      expect((await h.fx.refresh(quote: Currency.usd)).status, FxRefreshStatus.rejected);
      expect((await h.fx.view(quote: Currency.usd)).latest, isNull);
      expect((await h.fx.view(quote: Currency.usd)).lastError, isNotNull);
      expect((await h.fx.refresh(quote: Currency.usd, force: true)).status, FxRefreshStatus.rateLimited);

      final krw = await h.fx.view();
      expect(krw.lastError, isNull);
      expect(krw.retryAfterUntilMs, isNull);
      expect((await h.fx.refresh(force: true)).status, FxRefreshStatus.updated, reason: '달러 429 대기와 상관없이 원화는 받는다');
      expect((await h.fx.view()).latest!.rateToken, '8.25');
    });

    test('기간 환율도 통화마다 따로 받고 따로 보여 준다', () async {
      final server = FakeFrankfurter([
        rates([('2027-04-15', '8.1'), ('2027-04-16', '8.2')]),
        rates([('2027-04-15', '0.0065'), ('2027-04-16', '0.0066')], quote: 'USD'),
      ]);
      final h = harness(server);
      expect((await h.fx.fetchHistory(30)).status, FxRefreshStatus.updated);
      expect((await h.fx.fetchHistory(30, quote: Currency.usd)).status, FxRefreshStatus.updated);
      expect(server.requests.last.queryParameters, {
        'base': 'JPY',
        'quotes': 'USD',
        'from': '2027-03-20',
        'to': '2027-04-19',
      });
      expect((await h.fx.fetchHistory(30)).status, FxRefreshStatus.skippedFresh);
      expect((await h.fx.fetchHistory(30, quote: Currency.usd)).status, FxRefreshStatus.skippedFresh);
      expect(server.calls, 2);

      final from = today.addDays(-30);
      expect((await h.fx.history(from, today)).map((o) => o.rateToken), ['8.1', '8.2']);
      expect((await h.fx.history(from, today, quote: Currency.usd)).map((o) => o.rateToken), ['0.0065', '0.0066']);
    });

    test('직접 넣은 환율도 그 통화에만 들어간다', () async {
      final h = harness(FakeFrankfurter([http.ClientException('offline'), http.ClientException('offline')]));
      await h.fx.saveManual(rate: Rational.parseDecimal('0.0065'), date: today, quote: Currency.usd);
      expect((await h.fx.view(quote: Currency.usd)).latest!.per100.toDecimalString(2), '0.65');
      expect((await h.fx.view()).latest, isNull, reason: '원화 환율로 쓰이지 않는다');
    });

    test('설정: 고르지 않았거나 고를 수 없는 값이면 원화, 저장한 통화는 그대로', () async {
      final h = harness(FakeFrankfurter([]));
      expect((await h.settings.load()).fxQuote, Currency.krw);
      await h.settings.set(SettingKey.fxQuote, 'USD');
      expect((await h.settings.load()).fxQuote, Currency.usd);
      for (final bad in ['JPY', 'XYZ', '']) {
        await h.settings.set(SettingKey.fxQuote, bad);
        expect((await h.settings.load()).fxQuote, Currency.krw, reason: bad);
      }
    });
  });

  test('Retry-After 해석: 초와 HTTP 날짜', () {
    expect(parseRetryAfter('120'), const Duration(seconds: 120));
    expect(
      parseRetryAfter('Mon, 19 Apr 2027 03:02:00 GMT', now: DateTime.utc(2027, 4, 19, 3, 0, 0)),
      const Duration(minutes: 2),
    );
    expect(parseRetryAfter('soon'), isNull);
  });
}
