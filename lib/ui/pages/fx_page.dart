import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/fx_repository.dart';
import '../../domain/fx.dart';
import '../../domain/local_date.dart';
import '../../domain/money.dart';
import '../../domain/rational.dart';
import '../../domain/travel.dart';
import '../../state/providers.dart';
import '../format.dart';
import '../fx_actions.dart';
import '../i18n.dart';
import '../layout.dart';
import '../theme.dart';
import '../widgets/charts.dart';
import '../widgets/common.dart';
import '../widgets/fields.dart';
import '../widgets/detail_pane.dart';
import 'entry_form_page.dart';

/// 환율: 견줄 통화(기본 원화) → 100엔 = 그 통화 → 관측일·출처·수신시각 → 다시 조회 → 계산기 → 최근 관측.
/// 여행자 탭의 '내가 바꾼 환전'은 원화로 바꾼 기록이라 고른 통화와 상관없이 엔→원 환율과 견준다.
class FxPage extends ConsumerStatefulWidget {
  const FxPage({super.key, this.asTab = false});

  /// 여행자 탭으로 열 때: 내가 바꾼 평균 환율과 환전 적기를 위에 보여 준다.
  final bool asTab;

  @override
  ConsumerState<FxPage> createState() => _FxPageState();
}

class _FxPageState extends ConsumerState<FxPage> {
  bool _busy = false;

  /// 방금 고른 통화. 설정을 다시 읽기 전에도 칩이 바로 바뀌어 보이게 한다.
  Currency? _picked;

  Future<void> _refresh(Currency quote) async {
    setState(() => _busy = true);
    await refreshFxRate(context, ref, quote: quote);
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _manual(Currency quote) => enterFxRate(context, ref, quote: quote);

  Future<void> _pick(Currency quote) async {
    setState(() {
      _picked = quote;
      _busy = true;
    });
    await changeFxQuote(ref, quote);
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final view = ref.watch(fxQuoteViewProvider);
    final Currency picked = _picked ?? ref.watch(fxQuoteProvider);
    // 여행자 탭의 '내가 바꾼 환전'은 원화로 바꾼 기록이라 엔→원 환율과 견준다.
    final krwMarket = widget.asTab ? ref.watch(fxViewProvider).value?.latest : null;
    return Scaffold(
      appBar: AppBar(title: Text(tr('환율'))),
      body: AsyncBody<FxView>(
        value: view,
        builder: (v) {
          // 숫자·단위·계산은 모두 불러온 환율의 통화(v.quote)를 따른다. 칩만 고른 즉시 바뀐다.
          final q = v.quote;
          final latest = v.latest;
          return LayoutBuilder(
            builder: (context, frame) => ListView(
              padding: framePadding(frame.maxWidth, Frame.body, bottom: Space.xl),
              children: [
                _QuotePicker(selected: picked, onSelected: _pick),
                const SizedBox(height: Space.sm),
                if (latest == null)
                  // 받아 둔 환율도 없으면 다시 시도와 직접 입력을 바로 아래에 둔다. 예시 환율을 넣지 않는다.
                  HeroCard(
                    key: const ValueKey('fx-empty'),
                    label: tr('100엔 기준환율'),
                    valueText: tr('아직 없음'),
                    caption: _busy
                        ? tr('불러오는 중')
                        : q == Currency.krw
                        ? tr('아직 환율을 불러오지 못했어요. 인터넷 연결을 확인하고 다시 불러오거나, 환율을 직접 넣어 주세요. 환율이 없을 때는 원화 금액을 0원으로 보여 주지 않아요.')
                        : tr('아직 환율을 불러오지 못했어요. 인터넷 연결을 확인하고 다시 불러오거나, 환율을 직접 넣어 주세요.'),
                    footer: Wrap(
                      spacing: Space.s,
                      runSpacing: Space.s,
                      children: [
                        AppButton(
                          key: const ValueKey('fx-retry'),
                          label: tr('다시 시도'),
                          icon: Icons.refresh,
                          busy: _busy,
                          onPressed: () => _refresh(q),
                        ),
                        AppButton(
                          key: const ValueKey('fx-manual'),
                          label: tr('직접 입력'),
                          icon: Icons.edit_outlined,
                          kind: AppButtonKind.neutral,
                          onPressed: () => _manual(q),
                        ),
                      ],
                    ),
                  )
                else
                  HeroCard(
                    key: const ValueKey('fx-hero'),
                    label: tr('100엔 기준환율'),
                    valueText: per100Text(latest.per100, q),
                    // 다른 화면의 '100엔 819.27원 기준'과 같은 단위(ko 원, ja ウォン, en won). 그 밖은 통화 코드.
                    unitText: unitName(q),
                    semanticsValue: tr('100엔당 {rate}', {'rate': formatRate(per100Text(latest.per100, q), q)}),
                    caption: [
                      // 달러·유로처럼 1단위가 큰 통화는 '1 USD = 153.35엔'으로 보는 편이 익숙하다.
                      if (q != Currency.krw)
                        '1 ${q.code} = ${fmtRate(Rational.fromInt(100) / latest.per100, quote: Currency.jpy)}',
                      latest.isManual
                          ? tr('{date} 기준 · 직접 넣은 환율 · {received}에 넣었어요', {
                              'date': fmtDate(latest.rateDate, weekday: false),
                              'received': fmtTokyoDateTime(latest.fetchedAtUtcMs),
                            })
                          : tr('{date} 기준 · Frankfurter · {received}에 받아 왔어요', {
                              'date': fmtDate(latest.rateDate, weekday: false),
                              'received': fmtTokyoDateTime(latest.fetchedAtUtcMs),
                            }),
                    ].join('\n'),
                    // 상태·다시 불러오기·직접 입력을 환율 덩어리 안에 작게 둔다.
                    footer: Wrap(
                      spacing: Space.s,
                      runSpacing: Space.xs,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        StatusChip(
                          // 새 환율을 못 받았으면 지금 보이는 값은 받아 둔 것이다.
                          v.lastError != null
                              ? tr('저장된 환율')
                              : switch (v.freshness) {
                                  FxFreshness.fresh => tr('최신 환율'),
                                  FxFreshness.stale => tr('며칠 지난 환율'),
                                  FxFreshness.missing => tr('없음'),
                                },
                          tone: v.freshness == FxFreshness.fresh && v.lastError == null ? Tone.ok : Tone.warn,
                          icon: v.freshness == FxFreshness.fresh && v.lastError == null ? Icons.check : Icons.history,
                        ),
                        AppButton(
                          key: const ValueKey('fx-refresh'),
                          label: tr('다시 불러오기'),
                          icon: Icons.refresh,
                          kind: AppButtonKind.text,
                          busy: _busy,
                          onPressed: () => _refresh(q),
                        ),
                        AppButton(
                          key: const ValueKey('fx-manual'),
                          label: tr('직접 입력'),
                          icon: Icons.edit_outlined,
                          kind: AppButtonKind.text,
                          onPressed: () => _manual(q),
                        ),
                      ],
                    ),
                  ),
                if (v.lastError != null) ...[
                  const SizedBox(height: Space.m),
                  StatusNote(
                    tone: Tone.warn,
                    icon: Icons.cloud_off_outlined,
                    title: tr('새 환율을 불러오지 못했어요'),
                    body: [
                      if (latest != null)
                        tr('지금은 {date} 환율로 계산했어요.', {'date': fmtDate(latest.rateDate, weekday: false)}),
                      '${v.lastError}${v.lastAttemptAtMs == null ? '' : ' (${fmtTokyoDateTime(v.lastAttemptAtMs!)})'}',
                    ].join(' '),
                  ),
                ],
                if (widget.asTab) _MyExchanges(market: krwMarket),
                _RateHistory(quote: q),
                if (latest != null) _Calculator(rate: latest.rate, quote: q),
                if (v.recent.length > 1) ...[
                  SectionTitle(tr('최근 환율(100엔당 {unit})', {'unit': unitName(q)})),
                  RowCard(
                    children: [
                      for (var i = 0; i < v.recent.length; i++)
                        RowItem(
                          title: fmtDate(v.recent[i].rateDate),
                          subtitle: v.recent[i].isManual ? tr('직접 입력') : 'Frankfurter',
                          trailing: Text(per100Text(v.recent[i].per100, q), style: numberStyle),
                          divider: i < v.recent.length - 1,
                        ),
                    ],
                  ),
                ],
                const SizedBox(height: Space.l),
                Text(
                  tr(
                    '여러 기관이 발표한 환율을 모은 기준값이라 생활비를 가늠할 때 쓰기 좋아요. '
                    '실제로 송금·환전할 때 가격이나 세금 계산에 쓰는 환율과는 다를 수 있어요. '
                    '환율이 없는 날은 바로 전 환율을 쓰고, 기준일이 4일 이상 지나면 \'며칠 지난 환율\'로 표시해요. '
                    '환율을 받아 올 때는 통화와 날짜만 보내고, 개인 정보는 보내지 않아요.',
                  ),
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: Space.s),
                Text(
                  tr('환율: Frankfurter (frankfurter.dev)'),
                  key: const ValueKey('fx-source'),
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

/// 엔화와 견줄 통화. 고른 통화는 저장해 두고 홈의 환율 줄·환산에도 쓴다.
class _QuotePicker extends StatelessWidget {
  const _QuotePicker({required this.selected, required this.onSelected});

  final Currency selected;
  final ValueChanged<Currency> onSelected;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(tr('견줄 통화'), style: Theme.of(context).textTheme.bodySmall),
        const SizedBox(height: Space.xs),
        Wrap(
          spacing: Space.s,
          runSpacing: Space.s,
          children: [
            for (final c in fxQuoteCurrencies)
              ChoiceChip(
                key: ValueKey('fx-quote-${c.code}'),
                label: Text(currencyName(c)),
                selected: c == selected,
                onSelected: (_) {
                  if (c != selected) onSelected(c);
                },
              ),
          ],
        ),
      ],
    );
  }
}

/// 여행 중 내가 실제로 바꾼 환전과 평균 환율.
class _MyExchanges extends ConsumerWidget {
  const _MyExchanges({required this.market});

  final FxObservation? market;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final view = ref.watch(travelViewProvider).value;
    final lots = view?.lots ?? const <ExchangeLot>[];
    final average = view?.averageRate;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionTitle(tr('내가 바꾼 환전')),
        if (average == null)
          StatusNote(
            icon: Icons.swap_horizontal_circle_outlined,
            title: tr('아직 적은 환전이 없어요'),
            body: tr('원화를 엔화로 바꿀 때마다 적으면 평균 환율과 수수료가 보여요.'),
          )
        else
          RowCard(
            children: [
              RowItem(
                key: const ValueKey('fx-my-average'),
                title: tr('평균 100엔 = {r}원', {'r': average.toDecimalString(2)}),
                subtitle: market == null
                    ? tr('{n}번 바꿨어요', {'n': lots.length})
                    : tr('{n}번 바꿨어요 · 기준환율과 100엔당 {d}원 차이', {
                        'n': lots.length,
                        'd': (average - market!.per100).toDecimalString(2),
                      }),
              ),
              for (final (i, l) in lots.reversed.indexed)
                RowItem(
                  title: '${formatMoney(l.paidKrw, Currency.krw)} → ${formatMoney(l.gotJpy, Currency.jpy)}',
                  subtitle: tr('{date} · 100엔 = {r}원', {
                    'date': fmtDate(l.date, today: view?.today),
                    'r': Rational.of(l.paidKrw * 100, l.gotJpy).toDecimalString(2),
                  }),
                  divider: i < lots.length - 1,
                ),
            ],
          ),
        const SizedBox(height: Space.s),
        AppButton(
          key: const ValueKey('fx-add-exchange'),
          label: tr('환전 적기'),
          icon: Icons.add,
          kind: AppButtonKind.tonal,
          onPressed: () => openPage<void>(context, (_) => const EntryFormPage(initialType: EntryType.exchange)),
        ),
      ],
    );
  }
}

/// 엔 ↔ 고른 통화(기본 원화) 계산기. 받는 금액은 받는 통화 최소단위로 내림한다.
class _Calculator extends StatefulWidget {
  const _Calculator({required this.rate, required this.quote});

  /// 1엔당 [quote].
  final Rational rate;
  final Currency quote;

  @override
  State<_Calculator> createState() => _CalculatorState();
}

class _CalculatorState extends State<_Calculator> {
  bool _jpyToQuote = false;
  final _amount = TextEditingController(text: '30,000');
  final _spread = TextEditingController(text: '0');

  @override
  void dispose() {
    _amount.dispose();
    _spread.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final quote = widget.quote;
    final send = _jpyToQuote ? Currency.jpy : quote;
    final receive = _jpyToQuote ? quote : Currency.jpy;
    final rate = _jpyToQuote ? widget.rate : Rational.one / widget.rate;
    final spreadPct = Rational.tryParseDecimal(_spread.text.isEmpty ? '0' : _spread.text);
    final spread = spreadPct == null ? null : spreadPct / Rational.fromInt(100);
    final amount = parseAmountInput(_amount.text, Currency.jpy);
    String result;
    if (!amount.isOk) {
      result = amount.error!;
    } else if (spread == null) {
      result = tr('환전 수수료는 숫자로 넣어 주세요');
    } else if (_jpyToQuote) {
      final q = quoteReceive(sendMinor: amount.minor!, send: send, receive: receive, rate: rate, spread: spread);
      result = q.isOk ? tr('받는 금액 약 {amount} (내림)', {'amount': formatMoney(q.minor!, receive)}) : q.error!;
    } else {
      final q = requiredSend(
        targetReceiveMinor: amount.minor!,
        send: send,
        receive: receive,
        rate: rate,
        spread: spread,
      );
      result = q.isOk
          ? tr('보낼 {currency} 약 {amount} (올림)', {'currency': currencyName(send), 'amount': formatMoney(q.minor!, send)})
          : q.error!;
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionTitle(tr('계산기')),
        AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SegmentedButton<bool>(
                segments: [
                  // 사려면: 원화(고른 통화)를 내고 엔화를 받는다. 수수료만큼 더 내야 해서 올림.
                  ButtonSegment(value: false, label: Text(tr('엔화를 사려면'))),
                  // 팔면: 엔화를 내고 원화(고른 통화)를 받는다. 수수료만큼 덜 받아서 내림.
                  ButtonSegment(value: true, label: Text(tr('엔화를 팔면'))),
                ],
                selected: {_jpyToQuote},
                showSelectedIcon: false,
                onSelectionChanged: (s) => setState(() => _jpyToQuote = s.first),
              ),
              const SizedBox(height: Space.m),
              AmountField(
                fieldKey: const ValueKey('fx-calc-amount'),
                controller: _amount,
                currency: Currency.jpy,
                label: _jpyToQuote ? tr('팔 엔화') : tr('살 엔화'),
                onChanged: (_) => setState(() {}),
              ),
              const SizedBox(height: Space.m),
              Semantics(
                container: true,
                child: TextField(
                  controller: _spread,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(
                    labelText: tr('환전 수수료'),
                    suffixText: '%',
                    helperText: tr('은행·앱이 환율에서 떼는 비율이에요. 직접 넣은 환율에 이미 들어 있다면 0으로 두세요.'),
                  ),
                ),
              ),
              const SizedBox(height: Space.m),
              StatusNote(
                key: const ValueKey('fx-calc-result'),
                tone: Tone.ok,
                icon: Icons.calculate_outlined,
                title: result,
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// 기간별 환율 흐름(100엔당 [quote]). 환율이 없는 날은 점선으로 잇고, 표로도 볼 수 있다.
class _RateHistory extends ConsumerStatefulWidget {
  const _RateHistory({required this.quote});

  final Currency quote;

  @override
  ConsumerState<_RateHistory> createState() => _RateHistoryState();
}

class _RateHistoryState extends ConsumerState<_RateHistory> {
  int _days = 30;
  bool _table = false;

  // 그래프는 정수 눈금을 쓴다: 100엔당 값 × 10^자릿수(원화 821.01 → 82101, 미국 달러 0.6521 → 6521).
  int get _digits => per100Digits(widget.quote);
  int get _scale => [1, 10, 100, 1000, 10000][_digits];

  String _rate(int scaled) => formatRate(Rational.of(scaled, _scale).toDecimalString(_digits), widget.quote);

  String _axis(int scaled) => fmtPer100(Rational.of(scaled, _scale), digits: _digits);

  @override
  Widget build(BuildContext context) {
    final history = ref.watch(fxHistoryProvider((widget.quote, _days)));
    final today = ref.watch(todayProvider);
    final textTheme = Theme.of(context).textTheme;
    final ranges = [(7, tr('7일')), (30, tr('1개월')), (90, tr('3개월')), (180, tr('6개월')), (365, tr('1년'))];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionTitle(
          tr('기간별 흐름(100엔당 {unit})', {'unit': unitName(widget.quote)}),
          trailing: TextButton(
            key: const ValueKey('fx-history-toggle'),
            onPressed: () => setState(() => _table = !_table),
            child: Text(_table ? tr('그래프로 보기') : tr('표로 보기')),
          ),
        ),
        Wrap(
          spacing: Space.s,
          runSpacing: Space.s,
          children: [
            for (final (days, label) in ranges)
              ChoiceChip(
                key: ValueKey('fx-range-$days'),
                label: Text(label),
                selected: _days == days,
                onSelected: (_) => setState(() => _days = days),
              ),
          ],
        ),
        const SizedBox(height: Space.m),
        switch (history) {
          AsyncData(:final value) when value.length >= 2 => _content(value, today, textTheme),
          AsyncData() => Text(tr('이 기간에 받은 환율이 아직 없어요.'), style: textTheme.bodyMedium),
          AsyncError() => Text(tr('기간 환율을 불러오지 못했어요.'), style: textTheme.bodyMedium),
          _ => const Padding(
            padding: EdgeInsets.symmetric(vertical: Space.l),
            child: Center(child: SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2.5))),
          ),
        },
      ],
    );
  }

  Widget _content(List<FxObservation> obs, LocalDate today, TextTheme textTheme) {
    final points = [for (final o in obs) (o.rateDate, o.per100.timesInt(_scale).roundHalfAwayFromZero().toInt())];
    var low = points.first;
    var high = points.first;
    for (final p in points) {
      if (p.$2 < low.$2) low = p;
      if (p.$2 > high.$2) high = p;
    }
    final summary = tr('최저 {low}({lowDate}) · 최고 {high}({highDate})', {
      'low': _rate(low.$2),
      'lowDate': fmtShortDate(low.$1),
      'high': _rate(high.$2),
      'highDate': fmtShortDate(high.$1),
    });
    if (_table) {
      return Column(
        key: const ValueKey('fx-history-table'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(summary, style: textTheme.bodySmall),
          const SizedBox(height: Space.s),
          RowCard(
            children: [
              for (final (i, o) in obs.reversed.indexed)
                RowItem(
                  title: fmtDate(o.rateDate, today: today),
                  subtitle: o.isManual ? tr('직접 입력') : null,
                  trailing: Text(per100Text(o.per100, widget.quote), style: numberStyle),
                  divider: i < obs.length - 1,
                ),
            ],
          ),
        ],
      );
    }
    return AppCard(
      padding: const EdgeInsets.fromLTRB(Space.m, Space.m, Space.m, Space.sm),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TimeSeriesChart(
            key: const ValueKey('fx-history-chart'),
            series: [
              ChartSeries(name: tr('100엔당 {unit}', {'unit': unitName(widget.quote)}), points: points),
            ],
            formatValue: _rate,
            formatAxis: _axis,
            markLast: true,
            semanticsLabel: tr('100엔당 {currency} 환율 그래프, {from}부터 {to}까지. {summary}', {
              'currency': currencyName(widget.quote),
              'from': fmtDate(points.first.$1, today: today),
              'to': fmtDate(points.last.$1, today: today),
              'summary': summary,
            }),
          ),
          const SizedBox(height: Space.xs),
          Text(summary, style: textTheme.bodySmall),
          Text(tr('환율이 없는 날은 점선으로 이었어요.'), style: textTheme.bodySmall),
        ],
      ),
    );
  }
}
