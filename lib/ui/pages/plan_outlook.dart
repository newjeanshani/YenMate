import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/plan_repository.dart';
import '../../domain/forecast.dart';
import '../../domain/local_date.dart';
import '../../domain/money.dart';
import '../../i18n/i18n.dart';
import '../../state/providers.dart';
import '../format.dart';
import '../theme.dart';
import '../widgets/charts.dart';
import '../widgets/common.dart';
import 'scenario_section.dart';

List<(LocalDate, int)> _points(ForecastResult f) => [
  (f.asOf, f.startBalance),
  for (final d in f.days) (d.date, d.endBalance),
];

/// 재무계획의 잔액 그래프와 '이런 일이 생기면'. 조건을 켜면 그래프에 원래 계획과 바꾼 계획을 겹쳐 그린다.
class BalanceOutlook extends ConsumerWidget {
  const BalanceOutlook({super.key, required this.overview, required this.today});

  final PlanOverview overview;
  final LocalDate today;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final base = overview.forecast;
    final outcome = ref.watch(scenarioProvider);
    final changed = outcome != null && outcome.comparable ? outcome : null;
    final hidden = ref.watch(hideAmountsProvider);
    final textTheme = Theme.of(context).textTheme;

    String money(int v) => hidden ? tr('숨김') : formatMoney(v, Currency.jpy);
    final series = [
      if (changed != null) ...[
        ChartSeries(name: tr('바꾼 계획'), points: _points(changed.adjusted), step: true),
        ChartSeries(name: tr('원래 계획'), points: _points(base), emphasis: false, step: true),
      ] else
        ChartSeries(name: tr('예상 잔액'), points: _points(base), step: true),
    ];
    final main = series.first.points;
    var low = main.first;
    for (final p in main) {
      if (p.$2 < low.$2) low = p;
    }
    final args = {'min': money(low.$2), 'date': fmtDate(low.$1, today: today)};
    final summary = hidden
        ? tr('날짜별 예상 잔액 그래프. 금액은 숨겨 두었어요.')
        : changed == null
        ? tr('날짜별 예상 잔액 그래프. 가장 적을 때 {min}, {date}', args)
        : tr('원래 계획과 바꾼 계획의 잔액을 겹친 그래프. 바꾼 계획에서 가장 적을 때 {min}, {date}', args);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (base.days.isNotEmpty) ...[
          SectionTitle(tr('잔액 흐름')),
          TimeSeriesChart(
            key: const ValueKey('plan-balance-chart'),
            series: series,
            zeroLine: true,
            markMin: !hidden,
            formatValue: money,
            formatAxis: hidden ? (_) => '' : compactYen,
            semanticsLabel: summary,
          ),
          const SizedBox(height: Space.xs),
          Text(changed == null ? tr('아래 날짜별 목록이 이 그래프의 표예요.') : tr('아래 날짜별 목록은 원래 계획이에요.'), style: textTheme.bodySmall),
        ],
        const ScenarioSection(),
      ],
    );
  }
}
