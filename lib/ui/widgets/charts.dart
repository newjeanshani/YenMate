import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../domain/local_date.dart';
import '../../i18n/i18n.dart';
import '../format.dart';
import '../theme.dart';

/// 차트 색. 계열색은 검사 스크립트로 확인한 값(밝은 화면 #16876A·회색 #9AA6A0,
/// 어두운 화면 #36B087·회색 #5C6B64). 글자는 계열색을 쓰지 않고 본문 잉크를 쓴다.
class ChartColors {
  const ChartColors({
    required this.accent,
    required this.muted,
    required this.grid,
    required this.baseline,
    required this.surface,
    required this.text,
    required this.subText,
    required this.track,
  });

  factory ChartColors.of(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final c = AppColors.of(context);
    // 계열색은 검사 스크립트로 다시 확인했다(2026-12-08, 카드 바탕 #FFFFFF·#1C1F1C에서 통과).
    // 눈금·기준선은 데이터가 아니라 앱의 따뜻한 회색 선을 쓴다. 그래프는 이제 카드(paper) 위에 놓인다.
    return ChartColors(
      accent: dark ? const Color(0xFF36B087) : const Color(0xFF16876A),
      muted: dark ? const Color(0xFF5C6B64) : const Color(0xFF9AA6A0),
      grid: c.line,
      baseline: dark ? const Color(0xFF4A4F4A) : const Color(0xFFC9C5BC),
      surface: c.paper,
      text: c.ink,
      subText: c.subInk,
      track: c.sunken,
    );
  }

  final Color accent;
  final Color muted;
  final Color grid;
  final Color baseline;
  final Color surface;
  final Color text;
  final Color subText;
  final Color track;

  /// 상태색(경고·위험). 항상 아이콘과 글자를 함께 쓴다.
  static const warning = Color(0xFFFBB315);
  static const critical = Color(0xFFDC3C3D);
}

/// 날짜별 값 한 줄. [points]는 날짜순. 값은 정수(엔, 또는 환율×100).
class ChartSeries {
  const ChartSeries({required this.name, required this.points, this.emphasis = true, this.step = false});

  final String name;
  final List<(LocalDate, int)> points;

  /// false면 비교용 회색.
  final bool emphasis;

  /// 잔액처럼 다음 사건까지 값이 그대로면 계단선.
  final bool step;

  /// [d]의 값. 계단선은 d 이전 마지막 값, 아니면 그날 관측만.
  int? valueOn(LocalDate d) {
    if (!step) {
      for (final p in points) {
        if (p.$1 == d) return p.$2;
      }
      return null;
    }
    int? v;
    for (final p in points) {
      if (p.$1.isAfter(d)) break;
      v = p.$2;
    }
    return v;
  }
}

/// 시간축 선 차트. 누르거나 끌면(키보드는 ←/→, 화면 읽기는 위·아래 쓸기) 날짜별 값을 위에 보여 준다.
/// 값은 표에서도 볼 수 있게 화면마다 표 보기를 함께 둔다.
class TimeSeriesChart extends StatefulWidget {
  const TimeSeriesChart({
    super.key,
    required this.series,
    required this.formatValue,
    required this.formatAxis,
    required this.semanticsLabel,
    this.zeroLine = false,
    this.markMin = false,
    this.markLast = false,
    this.gapDays = 1,
    this.height = 180,
  });

  final List<ChartSeries> series;
  final String Function(int value) formatValue;
  final String Function(int value) formatAxis;
  final String semanticsLabel;

  /// 0을 범위에 넣고 기준선을 긋는다(잔액).
  final bool zeroLine;

  /// 첫 계열의 가장 낮은 점에 값을 적는다.
  final bool markMin;

  /// 첫 계열의 마지막 점에 값을 적는다.
  final bool markLast;

  /// 관측 사이가 이보다 길면(빠진 날) 점선으로 잇는다.
  final int gapDays;
  final double height;

  @override
  State<TimeSeriesChart> createState() => _TimeSeriesChartState();
}

class _TimeSeriesChartState extends State<TimeSeriesChart> {
  int? _selected;

  List<LocalDate> get _dates {
    final set = <LocalDate>{
      for (final s in widget.series)
        for (final p in s.points) p.$1,
    };
    return set.toList()..sort((a, b) => a.compareTo(b));
  }

  @override
  void didUpdateWidget(TimeSeriesChart old) {
    super.didUpdateWidget(old);
    if (_selected != null && _selected! >= _dates.length) _selected = null;
  }

  void _select(int? i) => setState(() => _selected = i);

  int _nearest(double dx, double width, List<LocalDate> dates) {
    final geo = _Geometry(dates, width);
    var best = 0;
    var bestDist = double.infinity;
    for (var i = 0; i < dates.length; i++) {
      final d = (geo.x(dates[i]) - dx).abs();
      if (d < bestDist) {
        best = i;
        bestDist = d;
      }
    }
    return best;
  }

  String _readout(List<LocalDate> dates) {
    final i = _selected;
    if (i == null) return tr('그래프를 누르거나 끌면 날짜별 값이 나와요');
    final d = dates[i];
    final values = [
      for (final s in widget.series)
        if (s.valueOn(d) case final v?)
          widget.series.length == 1 ? widget.formatValue(v) : '${s.name} ${widget.formatValue(v)}',
    ];
    return '${fmtDate(d)} · ${values.join(' · ')}';
  }

  @override
  Widget build(BuildContext context) {
    final colors = ChartColors.of(context);
    final dates = _dates;
    if (dates.isEmpty) return const SizedBox.shrink();
    final textTheme = Theme.of(context).textTheme;
    final readout = _readout(dates);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.series.length > 1)
          Padding(
            padding: const EdgeInsets.only(bottom: Space.s),
            child: Wrap(
              spacing: Space.m,
              runSpacing: 4,
              children: [
                for (final s in widget.series)
                  _LegendItem(name: s.name, color: s.emphasis ? colors.accent : colors.muted),
              ],
            ),
          ),
        Text(
          readout,
          key: const ValueKey('chart-readout'),
          style: _selected == null
              ? textTheme.bodySmall?.copyWith(color: colors.subText)
              : textTheme.bodyMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
        ),
        const SizedBox(height: Space.s),
        Semantics(
          container: true,
          label: widget.semanticsLabel,
          value: _selected == null ? null : readout,
          onIncrease: () => _select(math.min((_selected ?? -1) + 1, dates.length - 1)),
          onDecrease: () => _select(math.max((_selected ?? dates.length) - 1, 0)),
          child: Focus(
            onKeyEvent: (node, event) {
              if (event is! KeyDownEvent && event is! KeyRepeatEvent) return KeyEventResult.ignored;
              if (event.logicalKey == LogicalKeyboardKey.arrowRight) {
                _select(math.min((_selected ?? -1) + 1, dates.length - 1));
                return KeyEventResult.handled;
              }
              if (event.logicalKey == LogicalKeyboardKey.arrowLeft) {
                _select(math.max((_selected ?? dates.length) - 1, 0));
                return KeyEventResult.handled;
              }
              return KeyEventResult.ignored;
            },
            child: LayoutBuilder(
              builder: (context, constraints) {
                final width = constraints.maxWidth;
                return GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTapDown: (d) => _select(_nearest(d.localPosition.dx, width, dates)),
                  onHorizontalDragStart: (d) => _select(_nearest(d.localPosition.dx, width, dates)),
                  onHorizontalDragUpdate: (d) => _select(_nearest(d.localPosition.dx, width, dates)),
                  child: CustomPaint(
                    size: Size(width, widget.height),
                    painter: _TimeSeriesPainter(
                      series: widget.series,
                      dates: dates,
                      colors: colors,
                      zeroLine: widget.zeroLine,
                      markMin: widget.markMin,
                      markLast: widget.markLast,
                      gapDays: widget.gapDays,
                      formatValue: widget.formatValue,
                      formatAxis: widget.formatAxis,
                      selected: _selected,
                      textScaler: MediaQuery.textScalerOf(context),
                      labelStyle: DefaultTextStyle.of(context).style,
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      ],
    );
  }
}

class _LegendItem extends StatelessWidget {
  const _LegendItem({required this.name, required this.color});

  final String name;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 16,
          height: 2,
          decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(1)),
        ),
        const SizedBox(width: 6),
        Text(name, style: Theme.of(context).textTheme.bodySmall),
      ],
    );
  }
}

/// 날짜 → x 좌표.
class _Geometry {
  _Geometry(this.dates, this.width);

  static const left = 52.0;
  static const right = 14.0;

  final List<LocalDate> dates;
  final double width;

  double get plotWidth => math.max(1, width - left - right);

  double x(LocalDate d) {
    final span = dates.last.daysSince(dates.first);
    if (span <= 0) return left + plotWidth / 2;
    return left + plotWidth * d.daysSince(dates.first) / span;
  }
}

class _TimeSeriesPainter extends CustomPainter {
  _TimeSeriesPainter({
    required this.series,
    required this.dates,
    required this.colors,
    required this.zeroLine,
    required this.markMin,
    required this.markLast,
    required this.gapDays,
    required this.formatValue,
    required this.formatAxis,
    required this.selected,
    required this.textScaler,
    required this.labelStyle,
  });

  final List<ChartSeries> series;
  final List<LocalDate> dates;
  final ChartColors colors;
  final bool zeroLine;
  final bool markMin;
  final bool markLast;
  final int gapDays;
  final String Function(int) formatValue;
  final String Function(int) formatAxis;
  final int? selected;
  final TextScaler textScaler;

  /// 글꼴(웹은 번들 글꼴)을 물려받기 위한 바탕 글자 스타일.
  final TextStyle labelStyle;

  static const top = 22.0;
  static const bottom = 22.0;

  TextPainter _text(String s, Color color, {double size = 11, FontWeight weight = FontWeight.w500}) => TextPainter(
    text: TextSpan(
      text: s,
      style: labelStyle.copyWith(
        color: color,
        fontSize: size,
        fontWeight: weight,
        fontFeatures: const [FontFeature.tabularFigures()],
        height: 1.0,
        letterSpacing: 0,
        decoration: TextDecoration.none,
      ),
    ),
    textDirection: TextDirection.ltr,
    textScaler: textScaler,
    maxLines: 1,
  )..layout();

  /// 1·2·2.5·5 × 10^k 중 [raw]보다 크거나 같은 가장 작은 값.
  static double _niceStep(double raw) {
    if (raw <= 0) return 1;
    final exp = math.pow(10, (math.log(raw) / math.ln10).floor()).toDouble();
    for (final m in const [1.0, 2.0, 2.5, 5.0, 10.0]) {
      if (m * exp >= raw) return m * exp;
    }
    return 10 * exp;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final geo = _Geometry(dates, size.width);
    final plotTop = top;
    final plotBottom = size.height - bottom;
    final values = [
      for (final s in series)
        for (final p in s.points) p.$2,
    ];
    var lo = values.reduce(math.min).toDouble();
    var hi = values.reduce(math.max).toDouble();
    if (zeroLine) {
      lo = math.min(lo, 0);
      hi = math.max(hi, 0);
    }
    if (lo == hi) {
      final pad = lo == 0 ? 1.0 : lo.abs() * 0.1;
      lo -= pad;
      hi += pad;
    }
    final step = _niceStep((hi - lo) / 3);
    lo = (lo / step).floorToDouble() * step;
    hi = (hi / step).ceilToDouble() * step;
    double y(num v) => plotBottom - (plotBottom - plotTop) * (v - lo) / (hi - lo);

    // 눈금선(가는 실선)과 왼쪽 눈금 글자.
    final grid = Paint()
      ..color = colors.grid
      ..strokeWidth = 1;
    for (var v = lo; v <= hi + step / 2; v += step) {
      final yy = y(v).roundToDouble() + 0.5;
      final isZero = zeroLine && v.abs() < step / 1000;
      canvas.drawLine(
        Offset(_Geometry.left, yy),
        Offset(size.width - _Geometry.right, yy),
        isZero
            ? (Paint()
                ..color = colors.baseline
                ..strokeWidth = 1)
            : grid,
      );
      final label = _text(formatAxis(v.round()), colors.subText);
      label.paint(canvas, Offset(_Geometry.left - 6 - label.width, yy - label.height / 2));
    }

    // 아래 날짜(처음·끝).
    final first = _text(fmtShortDate(dates.first), colors.subText);
    first.paint(canvas, Offset(_Geometry.left, plotBottom + 6));
    if (dates.length > 1) {
      final last = _text(fmtShortDate(dates.last), colors.subText);
      last.paint(canvas, Offset(size.width - _Geometry.right - last.width, plotBottom + 6));
    }

    // 계열: 비교용(회색)을 먼저, 강조 계열을 위에.
    final ordered = [...series.where((s) => !s.emphasis), ...series.where((s) => s.emphasis)];
    for (final s in ordered) {
      if (s.points.isEmpty) continue;
      final color = s.emphasis ? colors.accent : colors.muted;
      final line = Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round;
      if (s.step) {
        final path = Path()..moveTo(geo.x(s.points.first.$1), y(s.points.first.$2));
        for (var i = 1; i < s.points.length; i++) {
          final x = geo.x(s.points[i].$1);
          path.lineTo(x, y(s.points[i - 1].$2));
          path.lineTo(x, y(s.points[i].$2));
        }
        path.lineTo(size.width - _Geometry.right, y(s.points.last.$2));
        if (s.emphasis && zeroLine) {
          final area = Path.from(path)
            ..lineTo(size.width - _Geometry.right, y(0))
            ..lineTo(geo.x(s.points.first.$1), y(0))
            ..close();
          canvas.drawPath(area, Paint()..color = color.withValues(alpha: 0.10));
        }
        canvas.drawPath(path, line);
      } else {
        for (var i = 1; i < s.points.length; i++) {
          final a = Offset(geo.x(s.points[i - 1].$1), y(s.points[i - 1].$2));
          final b = Offset(geo.x(s.points[i].$1), y(s.points[i].$2));
          if (s.points[i].$1.daysSince(s.points[i - 1].$1) > gapDays) {
            _dashed(canvas, a, b, line);
          } else {
            canvas.drawLine(a, b, line);
          }
        }
        if (s.points.length == 1) _dot(canvas, Offset(geo.x(s.points.first.$1), y(s.points.first.$2)), color);
      }
    }

    // 선택적 표시: 첫 계열의 최저점·마지막 점.
    final main = series.first;
    if (main.points.isNotEmpty) {
      if (markMin) {
        var m = main.points.first;
        for (final p in main.points) {
          if (p.$2 < m.$2) m = p;
        }
        final at = Offset(geo.x(m.$1), y(m.$2));
        _dot(canvas, at, colors.accent);
        _label(canvas, size, at, tr('최저 {value} · {date}', {'value': formatValue(m.$2), 'date': fmtShortDate(m.$1)}));
      }
      if (markLast) {
        final p = main.points.last;
        final at = Offset(geo.x(p.$1), y(p.$2));
        _dot(canvas, at, colors.accent);
        _label(canvas, size, at, formatValue(p.$2));
      }
    }

    // 고른 날짜: 세로 가는 선과 계열마다 점.
    if (selected != null && selected! < dates.length) {
      final d = dates[selected!];
      final x = geo.x(d);
      canvas.drawLine(
        Offset(x, plotTop - 6),
        Offset(x, plotBottom),
        Paint()
          ..color = colors.subText
          ..strokeWidth = 1,
      );
      for (final s in ordered) {
        final v = s.valueOn(d);
        if (v != null) _dot(canvas, Offset(x, y(v)), s.emphasis ? colors.accent : colors.muted);
      }
    }
  }

  void _dot(Canvas canvas, Offset at, Color color) {
    canvas.drawCircle(at, 6, Paint()..color = colors.surface);
    canvas.drawCircle(at, 4, Paint()..color = color);
  }

  void _label(Canvas canvas, Size size, Offset at, String text) {
    final tp = _text(text, colors.text, size: 12, weight: FontWeight.w700);
    var dx = at.dx - tp.width / 2;
    // 오른쪽 끝 점이면 글자가 그 점의 세로선에 닿지 않게 조금 띄운다.
    const edgeGap = 8.0;
    dx = dx
        .clamp(_Geometry.left, math.max(_Geometry.left, size.width - _Geometry.right - tp.width - edgeGap))
        .toDouble();
    final above = at.dy - 10 - tp.height;
    final dy = above >= 0 ? above : at.dy + 10;
    // 선이 글자 위를 지나가도 숫자가 읽히게 글자 뒤를 바탕색으로 살짝 덮는다.
    final backing = RRect.fromRectAndRadius(
      Rect.fromLTWH(dx, dy, tp.width, tp.height).inflate(3),
      const Radius.circular(4),
    );
    canvas.drawRRect(backing, Paint()..color = colors.surface);
    tp.paint(canvas, Offset(dx, dy));
  }

  void _dashed(Canvas canvas, Offset a, Offset b, Paint paint) {
    const dash = 4.0;
    const gap = 4.0;
    final total = (b - a).distance;
    if (total == 0) return;
    final dir = (b - a) / total;
    for (var t = 0.0; t < total; t += dash + gap) {
      canvas.drawLine(a + dir * t, a + dir * math.min(t + dash, total), paint);
    }
  }

  @override
  bool shouldRepaint(_TimeSeriesPainter old) =>
      old.series != series ||
      old.selected != selected ||
      old.colors.accent != colors.accent ||
      old.dates.length != dates.length ||
      old.labelStyle.fontFamily != labelStyle.fontFamily;
}

/// 한도 대비 비율 막대(예산). 80% 미만은 계열색, 80~100%는 경고색, 넘으면 위험색.
/// 색만으로 뜻을 전하지 않도록 넘었을 때는 부르는 쪽이 아이콘과 글자를 함께 둔다.
class MeterBar extends StatelessWidget {
  const MeterBar({super.key, required this.value, required this.limit, this.height = 8});

  final int value;
  final int limit;
  final double height;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final ratio = limit <= 0 ? 0.0 : value / limit;
    final fill = ratio > 1
        ? colors.danger
        : ratio >= 0.8
        ? colors.warn
        : colors.brand;
    return ExcludeSemantics(
      child: LayoutBuilder(
        builder: (context, c) => Stack(
          children: [
            Container(
              height: height,
              decoration: BoxDecoration(color: colors.sunken, borderRadius: BorderRadius.circular(height / 2)),
            ),
            Container(
              height: height,
              width: c.maxWidth * ratio.clamp(0.0, 1.0),
              decoration: BoxDecoration(color: fill, borderRadius: BorderRadius.circular(height / 2)),
            ),
          ],
        ),
      ),
    );
  }
}

/// 순위 막대 한 줄: 이름·금액, 그 아래 막대(같은 기준선에서 자라고 끝만 둥글게). 예산이 있으면 그 자리에 눈금.
class RankedBar extends StatelessWidget {
  const RankedBar({
    super.key,
    required this.name,
    required this.valueText,
    required this.value,
    required this.maxValue,
    this.budget,
    this.caption,
    this.badge,
    this.onTap,
  });

  final String name;
  final String valueText;
  final int value;
  final int maxValue;
  final int? budget;
  final String? caption;
  final Widget? badge;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = ChartColors.of(context);
    final textTheme = Theme.of(context).textTheme;
    final scale = maxValue <= 0 ? 0.0 : 1 / maxValue;
    return Semantics(
      container: true,
      button: onTap != null,
      label: [name, valueText, ?caption].join(', '),
      onTap: onTap,
      child: ExcludeSemantics(
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(8),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(name, style: textTheme.bodyLarge?.copyWith(fontWeight: FontWeight.w600)),
                    ),
                    if (badge != null) ...[badge!, const SizedBox(width: Space.s)],
                    Text(
                      valueText,
                      style: textTheme.bodyLarge?.copyWith(fontWeight: FontWeight.w700).merge(numberStyle),
                    ),
                    if (onTap != null) Icon(Icons.chevron_right, size: 20, color: colors.subText),
                  ],
                ),
                const SizedBox(height: 6),
                LayoutBuilder(
                  builder: (context, c) {
                    final w = c.maxWidth;
                    return SizedBox(
                      height: 12,
                      child: Stack(
                        clipBehavior: Clip.none,
                        children: [
                          Positioned(
                            left: 0,
                            top: 1,
                            child: Container(
                              width: math.max(2, w * (value * scale).clamp(0.0, 1.0)),
                              height: 10,
                              decoration: BoxDecoration(
                                color: colors.accent,
                                borderRadius: const BorderRadius.horizontal(right: Radius.circular(4)),
                              ),
                            ),
                          ),
                          if (budget != null)
                            Positioned(
                              left: (w * (budget! * scale).clamp(0.0, 1.0) - 1).clamp(0.0, math.max(0.0, w - 2)),
                              top: -2,
                              child: Container(width: 2, height: 16, color: colors.text),
                            ),
                        ],
                      ),
                    );
                  },
                ),
                if (caption != null) ...[
                  const SizedBox(height: 4),
                  Text(caption!, style: textTheme.bodySmall?.copyWith(color: colors.subText)),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
