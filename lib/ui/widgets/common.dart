import 'dart:async';

import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/gestures.dart' show PointerDeviceKind, kTouchSlop;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../domain/money.dart';
import '../../i18n/i18n.dart';
import '../../state/providers.dart';
import '../theme.dart';

export '../theme.dart' show Tone;

/// 이 위젯이 화면에서 차지하는 자리. iPad 공유 창을 누른 버튼에 붙여 띄울 때 쓴다. 아직 그려지지 않았으면 null.
Rect? globalRectOf(BuildContext context) {
  final box = context.findRenderObject();
  if (box is! RenderBox || !box.hasSize || !box.attached) return null;
  return box.localToGlobal(Offset.zero) & box.size;
}

/// iOS에서 입력칸 밖을 톡 누르면 키보드를 내린다. 끌어서 스크롤할 때는 그대로 둔다.
/// 아이폰 숫자 키패드에는 닫기·완료 키가 없어서, 금액을 넣고 나면 키보드를 내릴 방법이 없다.
/// Flutter는 휴대폰에서 바깥을 눌러도 키보드를 그대로 두는 것이 기본이라, Android는 그대로 둔다.
class CloseKeyboardOnTapOutside extends StatefulWidget {
  const CloseKeyboardOnTapOutside({super.key, required this.child});

  final Widget child;

  @override
  State<CloseKeyboardOnTapOutside> createState() => _CloseKeyboardOnTapOutsideState();
}

class _CloseKeyboardOnTapOutsideState extends State<CloseKeyboardOnTapOutside> {
  Offset? _down;

  late final Map<Type, Action<Intent>> _actions = {
    EditableTextTapOutsideIntent: CallbackAction<EditableTextTapOutsideIntent>(
      onInvoke: (intent) {
        final event = intent.pointerDownEvent;
        _down = event.position;
        // 마우스·펜은 Flutter 기본과 같이 누르는 순간 내린다.
        if (event.kind != PointerDeviceKind.touch) intent.focusNode.unfocus();
        return null;
      },
    ),
    EditableTextTapUpOutsideIntent: CallbackAction<EditableTextTapUpOutsideIntent>(
      onInvoke: (intent) {
        final down = _down;
        _down = null;
        if (down != null && (intent.pointerUpEvent.position - down).distance < kTouchSlop) {
          intent.focusNode.unfocus();
        }
        return null;
      },
    ),
  };

  @override
  Widget build(BuildContext context) {
    if (defaultTargetPlatform != TargetPlatform.iOS) return widget.child;
    return Actions(actions: _actions, child: widget.child);
  }
}

// ------------------------------------------------------------------ 상태 화면

/// 로딩·오류·데이터를 한곳에서 처리한다. 다시 계산하는 동안에는 이전 값을 유지한다.
class AsyncBody<T> extends StatelessWidget {
  const AsyncBody({super.key, required this.value, required this.builder, this.onRetry});

  final AsyncValue<T> value;
  final Widget Function(T data) builder;

  /// 있으면 오류 화면에 '다시 시도' 버튼을 둔다.
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    return value.when(
      skipLoadingOnReload: true,
      data: builder,
      loading: () => const LoadingState(),
      error: (e, _) => ErrorState(detail: '$e', onRetry: onRetry),
    );
  }
}

/// 불러오는 중. 기기 안 자료는 금방 열리므로, 잠깐 기다렸다가 표시해 화면이 깜빡이지 않게 한다.
class LoadingState extends StatefulWidget {
  const LoadingState({super.key});

  @override
  State<LoadingState> createState() => _LoadingStateState();
}

class _LoadingStateState extends State<LoadingState> {
  Timer? _timer;
  bool _visible = false;

  @override
  void initState() {
    super.initState();
    _timer = Timer(const Duration(milliseconds: 300), () {
      if (mounted) setState(() => _visible = true);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: tr('불러오는 중'),
      child: SizedBox(
        height: 120,
        child: Center(
          child: _visible
              ? const SizedBox.square(dimension: 24, child: CircularProgressIndicator(strokeWidth: 2.5))
              : null,
        ),
      ),
    );
  }
}

/// 비어 있을 때 보여 줄 것: 무엇이 없는지, 왜 쓰는지, 다음에 할 일 하나.
class EmptyState extends StatelessWidget {
  const EmptyState({
    super.key,
    required this.title,
    this.body,
    this.icon = Icons.inbox_outlined,
    this.action,
    this.dense = false,
  });

  final String title;
  final String? body;
  final IconData icon;
  final Widget? action;

  /// 화면 가운데가 아니라 구역 안에 작게 놓을 때.
  final bool dense;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final text = context.textStyles;
    if (dense) {
      return Semantics(
        container: true,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: Space.m),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              IconBadge(icon, size: 40),
              const SizedBox(width: Space.sm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const SizedBox(height: 2),
                    Text(title, style: text.titleSmall),
                    if (body != null) ...[
                      const SizedBox(height: 2),
                      Text(body!, style: text.bodyMedium?.copyWith(color: c.subInk)),
                    ],
                    if (action != null) ...[const SizedBox(height: Space.s), action!],
                  ],
                ),
              ),
            ],
          ),
        ),
      );
    }
    return Semantics(
      container: true,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: Space.xl, horizontal: Space.m),
        child: Column(
          children: [
            IconBadge(icon, size: 56),
            const SizedBox(height: Space.m),
            Text(title, style: text.titleSmall?.copyWith(fontSize: 17), textAlign: TextAlign.center),
            if (body != null) ...[
              const SizedBox(height: Space.xs),
              Text(
                body!,
                style: text.bodyMedium?.copyWith(color: c.subInk),
                textAlign: TextAlign.center,
              ),
            ],
            if (action != null) ...[const SizedBox(height: Space.l), action!],
          ],
        ),
      ),
    );
  }
}

/// 불러오지 못했을 때. 사용자가 할 수 있는 일을 먼저, 기술적인 내용은 작게 덧붙인다.
class ErrorState extends StatelessWidget {
  const ErrorState({super.key, this.title, this.body, this.detail, this.onRetry});

  final String? title;
  final String? body;

  /// 오류 원문. 문의할 때 화면을 찍어 보내기 쉽게 작게 보인다.
  final String? detail;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return EmptyState(
      icon: Icons.error_outline,
      title: title ?? tr('불러오지 못했어요'),
      body: body ?? tr('앱을 닫았다가 다시 열어 보세요. 기록은 기기에 그대로 있어요.'),
      action: Column(
        children: [
          if (onRetry != null) AppButton(label: tr('다시 시도'), kind: AppButtonKind.neutral, onPressed: onRetry),
          if (detail != null && detail!.isNotEmpty) ...[
            const SizedBox(height: Space.s),
            Text(
              detail!,
              style: context.textStyles.bodySmall?.copyWith(color: c.subInk),
              textAlign: TextAlign.center,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ],
      ),
    );
  }
}

// ------------------------------------------------------------------ 금액

/// 금액 표시. 숫자는 자릿수가 맞도록 고정폭이고, 금액 숨김이 켜져 있으면 가린다.
class MoneyText extends ConsumerWidget {
  const MoneyText(
    this.minor,
    this.currency, {
    super.key,
    this.style,
    this.signed = false,
    this.withUnit = true,
    this.textAlign,
  });

  final int minor;
  final Currency currency;
  final TextStyle? style;

  /// 양수에도 +를 붙인다.
  final bool signed;
  final bool withUnit;
  final TextAlign? textAlign;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final hidden = ref.watch(hideAmountsProvider);
    final text = hidden
        ? maskedMoney(currency)
        : withUnit
        ? formatMoney(minor, currency, signed: signed)
        : formatNumber(minor, currency, signed: signed);
    return Text(
      text,
      textAlign: textAlign,
      style: (style ?? const TextStyle()).merge(numberStyle),
      semanticsLabel: hidden ? tr('금액 숨김') : formatMoney(minor, currency, signed: signed),
    );
  }
}

/// 옛 이름.
typedef Money = MoneyText;

/// 카드 안 대표 금액: 큰 숫자 옆에 작은 단위(예: 1,500 엔). 화면 읽기는 '1,500엔'으로 한 번에 읽는다.
class BigMoney extends ConsumerWidget {
  const BigMoney(this.minor, this.currency, {super.key, this.fontSize = 28, this.color});

  final int minor;
  final Currency currency;
  final double fontSize;
  final Color? color;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final hidden = ref.watch(hideAmountsProvider);
    return Semantics(
      container: true,
      label: hidden ? tr('금액 숨김') : formatMoney(minor, currency),
      child: ExcludeSemantics(
        child: Wrap(
          crossAxisAlignment: WrapCrossAlignment.end,
          spacing: 4,
          children: [
            Text(
              hidden ? '••••••' : formatNumber(minor, currency),
              style: amountStyle.copyWith(fontSize: fontSize, color: color ?? c.ink),
            ),
            Padding(
              padding: EdgeInsets.only(bottom: fontSize * 0.14),
              child: Text(
                unitName(currency),
                style: context.textStyles.titleSmall?.copyWith(
                  color: c.subInk,
                  fontSize: (fontSize * 0.5).clamp(14, 17),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 화면의 주인공 숫자 하나: 이름 → 크고 가는 숫자 → 짧은 설명. 카드에 담지 않고 바탕 위에 바로 놓는다.
/// 한 화면에 하나만 쓴다. 나머지 숫자는 카드 안에서 더 작고 굵게 쓴다.
final _figureRun = RegExp(r'[\d,.:−+\-–%]+|[^\d,.:−+\-–%]+');
final _numericRun = RegExp(r'^[\d,.:−+\-–%]');

/// 숫자 묶음은 [big], 그 사이 글자(시간·분·일·h·m 등)는 [small]로 나눈다. 숫자와 글자가 바로 붙으면 조금 띄운다.
List<TextSpan> _figureSpans(String value, TextStyle big, TextStyle? small) {
  final runs = _figureRun.allMatches(value).map((m) => m[0]!).toList();
  return [
    for (var i = 0; i < runs.length; i++)
      ...() {
        final run = runs[i];
        final style = _numericRun.hasMatch(run) ? big : small;
        final touching = i < runs.length - 1 && !run.endsWith(' ') && !runs[i + 1].startsWith(' ');
        if (!touching) return [TextSpan(text: run, style: style)];
        final last = run.length - 1;
        return [
          if (last > 0) TextSpan(text: run.substring(0, last), style: style),
          TextSpan(text: run.substring(last), style: style?.copyWith(letterSpacing: 4)),
        ];
      }(),
  ];
}

class HeroCard extends ConsumerWidget {
  const HeroCard({
    super.key,
    required this.label,
    this.minor,
    this.currency,
    this.valueText,
    this.unitText,
    this.caption,
    this.footer,
    this.semanticsValue,
    this.trailing,
    this.onTap,
  });

  final String label;
  final int? minor;
  final Currency? currency;

  /// 금액이 아닌 대표값(예: "22시간 24분", "계산 안 함").
  final String? valueText;
  final String? unitText;
  final String? caption;
  final Widget? footer;
  final String? semanticsValue;

  /// 이름 줄 오른쪽(예: 상태 표시).
  final Widget? trailing;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final text = context.textStyles;
    final hidden = ref.watch(hideAmountsProvider) && minor != null;
    final value = minor != null && currency != null
        ? (hidden ? '••••••' : formatNumber(minor!, currency!))
        : (valueText ?? '');
    final unit = unitText ?? (currency == null ? '' : unitName(currency!));
    final spoken =
        semanticsValue ??
        (minor != null && currency != null ? (hidden ? tr('금액 숨김') : formatMoney(minor!, currency!)) : '$value $unit');
    // 대표값이 글자(예: '아직 몰라요')면 숫자 크기로 키우지 않는다.
    final numeric = minor != null || RegExp(r'^[\d\s,.:−+\-–%]+').hasMatch(value);
    final valueStyle = numeric
        ? heroAmountStyle.copyWith(color: c.ink)
        : (text.headlineSmall ?? const TextStyle()).copyWith(fontSize: 26, fontWeight: FontWeight.w600, color: c.ink);
    final unitStyle = text.titleMedium?.copyWith(
      fontSize: numeric ? 20 : 17,
      fontWeight: FontWeight.w500,
      letterSpacing: 0,
      color: c.subInk,
    );
    // 숫자와 단위는 따로 두되, 둘 다 숫자 기준의 같은 줄 높이(strut)를 강제해 같은 기준선에 앉힌다.
    // 글자를 크게 키워 한 줄에 안 들어가면 단위가 다음 줄로 내려간다.
    final strut = StrutStyle.fromTextStyle(valueStyle, forceStrutHeight: true);
    final figure = Wrap(
      spacing: numeric ? 6 : 8,
      children: [
        // '22시간 24분'·'12일'처럼 글자로 받은 값은 숫자만 크게, 단위 글자는 작게 쓴다(글자 내용은 그대로).
        Text.rich(
          TextSpan(
            children: minor == null && numeric
                ? _figureSpans(value, valueStyle, unitStyle)
                : [TextSpan(text: value, style: valueStyle)],
          ),
          strutStyle: strut,
        ),
        if (unit.isNotEmpty) Text(unit, style: unitStyle, strutStyle: strut),
      ],
    );
    final body = Padding(
      padding: const EdgeInsets.only(top: Space.s, bottom: Space.sm),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // 이름과 값은 '쓸 수 있는 돈, 12,000엔'처럼 한 번에 읽는다. 설명·아래 버튼은 따로 읽힌다.
          Semantics(
            container: true,
            label: '$label, $spoken',
            child: ExcludeSemantics(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Row(
                          children: [
                            Flexible(
                              child: Text(
                                label,
                                style: text.bodyMedium?.copyWith(color: c.subInk, fontWeight: FontWeight.w500),
                              ),
                            ),
                            if (onTap != null) Icon(Icons.chevron_right, color: c.subInk, size: 20),
                          ],
                        ),
                      ),
                      ?trailing,
                    ],
                  ),
                  const SizedBox(height: Space.xs),
                  figure,
                ],
              ),
            ),
          ),
          if (caption != null) ...[const SizedBox(height: Space.xs), Text(caption!, style: text.bodySmall)],
          if (footer != null) ...[const SizedBox(height: Space.sm), footer!],
        ],
      ),
    );
    return Semantics(
      container: true,
      button: onTap != null,
      child: onTap == null
          ? body
          : Material(
              type: MaterialType.transparency,
              child: InkWell(customBorder: smooth(Radii.control), onTap: onTap, child: body),
            ),
    );
  }
}

/// 수입·지출·남은 돈처럼 금액 몇 줄과 합계. 합계 위에는 장부처럼 두 줄을 긋는다.
class SummaryLine {
  const SummaryLine(this.label, this.minor, this.currency, {this.tone, this.signed = false, this.key});

  final String label;
  final int minor;
  final Currency currency;

  /// 금액 색. null이면 본문색.
  final Tone? tone;
  final bool signed;
  final Key? key;
}

class FinancialSummary extends StatelessWidget {
  const FinancialSummary({super.key, required this.lines, this.total});

  final List<SummaryLine> lines;
  final SummaryLine? total;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final text = context.textStyles;
    Color colorOf(SummaryLine l) => l.tone == null ? c.ink : c.toneColors(l.tone!).$2;
    return Column(
      children: [
        for (final l in lines)
          Semantics(
            key: l.key,
            container: true,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(
                children: [
                  Expanded(
                    child: Text(l.label, style: text.bodyMedium?.copyWith(color: c.subInk)),
                  ),
                  MoneyText(
                    l.minor,
                    l.currency,
                    signed: l.signed,
                    style: rowAmountStyle.copyWith(color: colorOf(l)),
                  ),
                ],
              ),
            ),
          ),
        if (total != null) ...[
          const SizedBox(height: Space.xs),
          const DoubleRule(),
          Semantics(
            key: total!.key,
            container: true,
            child: Padding(
              padding: const EdgeInsets.only(top: Space.s),
              child: Row(
                children: [
                  Expanded(child: Text(total!.label, style: text.titleSmall)),
                  MoneyText(
                    total!.minor,
                    total!.currency,
                    signed: total!.signed,
                    style: amountMediumStyle.copyWith(fontSize: 20, color: colorOf(total!)),
                  ),
                ],
              ),
            ),
          ),
        ],
      ],
    );
  }
}

/// 장부 합계선(가는 두 줄).
class DoubleRule extends StatelessWidget {
  const DoubleRule({super.key});

  @override
  Widget build(BuildContext context) {
    final color = context.colors.lineStrong.withValues(alpha: 0.7);
    return ExcludeSemantics(
      child: Column(
        children: [
          Container(height: 1, color: color),
          const SizedBox(height: 2),
          Container(height: 1, color: color),
        ],
      ),
    );
  }
}

/// 영수증 절취선(점선 한 줄).
class DashedRule extends StatelessWidget {
  const DashedRule({super.key});

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: SizedBox(
        height: 1,
        width: double.infinity,
        child: CustomPaint(painter: _DashPainter(context.colors.lineStrong)),
      ),
    );
  }
}

class _DashPainter extends CustomPainter {
  _DashPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1;
    for (var x = 0.0; x < size.width; x += 7) {
      canvas.drawLine(Offset(x, 0.5), Offset((x + 3.5).clamp(0, size.width), 0.5), paint);
    }
  }

  @override
  bool shouldRepaint(_DashPainter old) => old.color != color;
}

// ------------------------------------------------------------------ 카드·행

/// 흰 면: 테두리·그림자 없이 바탕과의 밝기 차이로만 구분한다. 모서리는 곡률이 이어진다. 카드 안에 카드를 넣지 않는다.
class AppCard extends StatelessWidget {
  const AppCard({
    super.key,
    required this.child,
    this.onTap,
    this.padding = const EdgeInsets.all(Space.card),
    this.semanticsLabel,
  });

  final Widget child;
  final VoidCallback? onTap;
  final EdgeInsetsGeometry padding;

  /// 카드 전체를 한 문장으로 읽힐 때. 주면 안쪽 글자는 따로 읽지 않는다.
  final String? semanticsLabel;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    Widget body = Padding(padding: padding, child: child);
    if (onTap != null) body = InkWell(onTap: onTap, child: body);
    // 카드 한 장을 화면 읽기의 한 칸으로: 누를 수 없는 카드도 옆 카드·제목과 섞여 읽히지 않게.
    return Semantics(
      container: true,
      button: onTap != null,
      label: semanticsLabel,
      child: Material(color: c.paper, shape: smooth(Radii.card), clipBehavior: Clip.antiAlias, child: body),
    );
  }
}

/// 카드: 이름 → 값 → 설명 → 행동.
class InfoCard extends StatelessWidget {
  const InfoCard({
    super.key,
    required this.title,
    this.value,
    this.caption,
    this.chip,
    this.action,
    this.onTap,
    this.children = const [],
  });

  final String title;
  final Widget? value;
  final String? caption;
  final Widget? chip;
  final Widget? action;
  final VoidCallback? onTap;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final text = context.textStyles;
    return AppCard(
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  style: text.bodyMedium?.copyWith(fontWeight: FontWeight.w500, color: c.subInk),
                ),
              ),
              ?chip,
              if (onTap != null) ...[const SizedBox(width: 4), Icon(Icons.chevron_right, color: c.subInk, size: 22)],
            ],
          ),
          if (value != null) ...[
            const SizedBox(height: Space.s),
            DefaultTextStyle.merge(
              style: amountMediumStyle.copyWith(fontSize: 24, color: c.ink),
              child: value!,
            ),
          ],
          if (caption != null) ...[
            const SizedBox(height: 6),
            Text(caption!, style: text.bodyMedium?.copyWith(color: c.subInk)),
          ],
          ...children,
          if (action != null) ...[const SizedBox(height: Space.m), action!],
        ],
      ),
    );
  }
}

/// 목록 행(제목·부제·오른쪽 값). 최소 높이 56.
class RowItem extends StatelessWidget {
  const RowItem({
    super.key,
    required this.title,
    this.subtitle,
    this.trailing,
    this.leading,
    this.onTap,
    this.badges = const [],
    this.divider = true,
  });

  final String title;
  final String? subtitle;
  final Widget? trailing;
  final Widget? leading;
  final VoidCallback? onTap;
  final List<Widget> badges;
  final bool divider;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final text = context.textStyles;
    final lined = Container(
      constraints: const BoxConstraints(minHeight: 56),
      padding: const EdgeInsets.symmetric(vertical: Space.sm + 1),
      decoration: divider
          ? BoxDecoration(
              border: Border(bottom: BorderSide(color: c.line)),
            )
          : null,
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: text.bodyLarge?.copyWith(fontWeight: FontWeight.w500, height: 1.4)),
                if (subtitle != null) ...[const SizedBox(height: 2), Text(subtitle!, style: text.bodySmall)],
                if (badges.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Wrap(spacing: 6, runSpacing: 4, children: badges),
                ],
              ],
            ),
          ),
          if (trailing != null) ...[
            const SizedBox(width: Space.sm),
            DefaultTextStyle.merge(
              style: rowAmountStyle.copyWith(color: c.ink),
              textAlign: TextAlign.end,
              child: trailing!,
            ),
          ],
          if (onTap != null && trailing == null) Icon(Icons.chevron_right, color: c.subInk, size: 22),
        ],
      ),
    );
    // 행 하나를 한 칸으로(누를 수 없는 행도 위아래 행과 섞이지 않게).
    // 구분선은 아이콘 아래가 아니라 글자가 시작하는 곳부터 긋는다.
    return Semantics(
      container: true,
      button: onTap != null,
      child: InkWell(
        onTap: onTap,
        child: leading == null
            ? lined
            : Row(
                children: [
                  leading!,
                  const SizedBox(width: Space.sm),
                  Expanded(child: lined),
                ],
              ),
      ),
    );
  }
}

/// 가계부 거래 한 줄: 분류 아이콘 → 이름·지갑 → 금액.
class LedgerTransactionRow extends StatelessWidget {
  const LedgerTransactionRow({
    super.key,
    required this.icon,
    required this.title,
    required this.amount,
    this.subtitle,
    this.badges = const [],
    this.onTap,
    this.dimmed = false,
    this.divider = true,
  });

  final IconData icon;
  final String title;
  final String? subtitle;

  /// 보통 [MoneyText]. 색과 부호는 부르는 쪽에서 정한다(지출은 본문색, 수입은 초록 +).
  final Widget amount;
  final List<Widget> badges;
  final VoidCallback? onTap;

  /// 취소된 거래처럼 흐리게.
  final bool dimmed;
  final bool divider;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final text = context.textStyles;
    // 글자를 크게 키우면(1.6배 이상) 금액을 오른쪽 대신 제목 아래에 둬서 넘치지 않게 한다.
    final stacked = MediaQuery.textScalerOf(context).scale(16) >= 16 * 1.6;
    final money = DefaultTextStyle.merge(
      style: rowAmountStyle.copyWith(color: c.ink),
      textAlign: stacked ? TextAlign.start : TextAlign.end,
      child: amount,
    );
    return Semantics(
      container: true,
      button: onTap != null,
      child: InkWell(
        onTap: onTap,
        child: Opacity(
          opacity: dimmed ? 0.55 : 1,
          child: Container(
            constraints: const BoxConstraints(minHeight: 64),
            padding: const EdgeInsets.symmetric(vertical: Space.sm),
            // 구분선은 분류 아이콘(40) 아래가 아니라 글자가 시작하는 곳부터 긋는다.
            foregroundDecoration: divider ? _InsetDivider(c.line, start: 40 + Space.sm) : null,
            child: Row(
              crossAxisAlignment: stacked ? CrossAxisAlignment.start : CrossAxisAlignment.center,
              children: [
                IconBadge(icon, size: 40),
                const SizedBox(width: Space.sm),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: text.bodyLarge?.copyWith(
                          fontWeight: FontWeight.w500,
                          height: 1.35,
                          decoration: dimmed ? TextDecoration.lineThrough : null,
                        ),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      if (subtitle != null && subtitle!.isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text(subtitle!, style: text.bodySmall, maxLines: 2, overflow: TextOverflow.ellipsis),
                      ],
                      if (stacked) ...[const SizedBox(height: 4), money],
                      if (badges.isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Wrap(spacing: 6, runSpacing: 4, children: badges),
                      ],
                    ],
                  ),
                ),
                if (!stacked) ...[const SizedBox(width: Space.sm), money],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 아래쪽에 [start]만큼 들여 그은 1px 구분선.
class _InsetDivider extends Decoration {
  const _InsetDivider(this.color, {required this.start});

  final Color color;
  final double start;

  @override
  BoxPainter createBoxPainter([VoidCallback? onChanged]) => _InsetDividerPainter(color, start);
}

class _InsetDividerPainter extends BoxPainter {
  _InsetDividerPainter(this.color, this.start);

  final Color color;
  final double start;

  @override
  void paint(Canvas canvas, Offset offset, ImageConfiguration configuration) {
    final size = configuration.size;
    if (size == null) return;
    final rtl = configuration.textDirection == TextDirection.rtl;
    final left = offset.dx + (rtl ? 0 : start);
    final right = offset.dx + size.width - (rtl ? start : 0);
    canvas.drawRect(
      Rect.fromLTRB(left, offset.dy + size.height - 1, right, offset.dy + size.height),
      Paint()..color = color,
    );
  }
}

/// 가계부 날짜 머리글: 날짜 왼쪽, 그날 합계 오른쪽.
class LedgerDayHeader extends StatelessWidget {
  const LedgerDayHeader({super.key, required this.label, this.trailing});

  final String label;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final style = context.textStyles.labelMedium?.copyWith(color: c.subInk);
    // 제목은 날짜만. 오른쪽 합계는 따로 읽히게 둔다(제목에 숫자가 섞이면 제목 목록에서 헷갈린다).
    return Padding(
      padding: const EdgeInsets.only(top: Space.l, bottom: Space.xs),
      child: Row(
        children: [
          Expanded(
            child: Semantics(container: true, header: true, child: Text(label, style: style)),
          ),
          if (trailing != null)
            Semantics(
              container: true,
              child: DefaultTextStyle.merge(style: style?.merge(numberStyle), child: trailing!),
            ),
        ],
      ),
    );
  }
}

/// 행 여러 개를 카드 한 장에 묶는다. 행 사이 선은 각 행의 divider로 정한다(마지막 행은 false).
class RowCard extends StatelessWidget {
  const RowCard({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return AppCard(
      padding: const EdgeInsets.symmetric(horizontal: Space.m),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
    );
  }
}

/// 자세한 내용을 접어 두었다가 눌러서 펼치는 카드(단계별 공개).
/// 처음에는 제목 한 줄만 보이고, 펼치면 아래에 행들이 나온다.
class Disclosure extends StatefulWidget {
  const Disclosure({
    super.key,
    required this.title,
    required this.children,
    this.subtitle,
    this.toggleKey,
    this.initiallyOpen = false,
  });

  final String title;
  final String? subtitle;
  final List<Widget> children;

  /// 제목 줄(누르는 곳)에 붙일 키.
  final Key? toggleKey;
  final bool initiallyOpen;

  @override
  State<Disclosure> createState() => _DisclosureState();
}

class _DisclosureState extends State<Disclosure> {
  late bool _open = widget.initiallyOpen;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final text = context.textStyles;
    final duration = Motion.of(context, Motion.standard);
    return AppCard(
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // 제목 줄 하나를 '펼침/접힘' 버튼으로 읽는다.
          Semantics(
            container: true,
            button: true,
            expanded: _open,
            child: InkWell(
              key: widget.toggleKey,
              onTap: () => setState(() => _open = !_open),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 56),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: Space.m, vertical: Space.sm),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(widget.title, style: text.titleSmall),
                            if (widget.subtitle != null) ...[
                              const SizedBox(height: 2),
                              Text(widget.subtitle!, style: text.bodySmall?.copyWith(color: c.subInk)),
                            ],
                          ],
                        ),
                      ),
                      const SizedBox(width: Space.s),
                      AnimatedRotation(
                        turns: _open ? 0.5 : 0,
                        duration: duration,
                        curve: Motion.curve,
                        child: Icon(Icons.expand_more, color: c.subInk),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          AnimatedSize(
            duration: duration,
            curve: Motion.curve,
            alignment: Alignment.topCenter,
            child: _open
                ? Padding(
                    padding: const EdgeInsets.symmetric(horizontal: Space.m),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Divider(height: 1, thickness: 1, color: c.line),
                        ...widget.children,
                      ],
                    ),
                  )
                : const SizedBox(width: double.infinity),
          ),
        ],
      ),
    );
  }
}

/// 동그란 바탕 위 아이콘(목록 행·빈 화면·바로가기).
class IconBadge extends StatelessWidget {
  const IconBadge(this.icon, {super.key, this.size = 40, this.tone});

  final IconData icon;
  final double size;

  /// null이면 무채색.
  final Tone? tone;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    // 무채색은 바탕 없이 회색 아이콘만(목록마다 색 타일을 반복하지 않는다). 상태 색이 있을 때만 바탕을 깐다.
    final (bg, fg) = tone == null ? (Colors.transparent, c.subInk) : c.toneColors(tone!);
    return ExcludeSemantics(
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(color: bg, shape: BoxShape.circle),
        child: Icon(icon, size: size * (tone == null ? 0.6 : 0.5), color: fg),
      ),
    );
  }
}

/// 구역 제목. 오른쪽에 '전체 보기' 같은 행동을 하나 둘 수 있다.
class AppSectionHeader extends StatelessWidget {
  const AppSectionHeader(this.text, {super.key, this.trailing});

  final String text;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final style = context.textStyles.titleMedium?.copyWith(color: context.colors.ink);
    return Padding(
      padding: EdgeInsets.only(top: Space.l, bottom: trailing == null ? Space.s : 0),
      child: Row(
        children: [
          Expanded(
            child: Semantics(container: true, header: true, child: Text(text, style: style)),
          ),
          ?trailing,
        ],
      ),
    );
  }
}

/// 옛 이름.
typedef SectionTitle = AppSectionHeader;

/// 바탕 위 구역을 나누는 가는 선의 색(카드 테두리보다 조금 진하다).
Color sectionRule(AppColors c) => Color.lerp(c.line, c.lineStrong, 0.08)!;

/// 구역 머리글 오른쪽의 작은 이동 링크: '가계부 >', '거래 전체 보기 >'.
class SmallLink extends StatelessWidget {
  const SmallLink({super.key, required this.label, required this.onPressed, this.semanticsLabel});

  final String label;
  final VoidCallback onPressed;
  final String? semanticsLabel;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Semantics(
      container: true,
      button: true,
      label: semanticsLabel ?? label,
      onTap: onPressed,
      child: ExcludeSemantics(
        child: InkWell(
          customBorder: smooth(Radii.small),
          onTap: onPressed,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: minTouch),
            child: Padding(
              padding: const EdgeInsetsDirectional.only(start: Space.s, end: 2),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Flexible(
                    child: Text(
                      label,
                      style: context.textStyles.bodySmall?.copyWith(color: c.subInk, fontWeight: FontWeight.w600),
                    ),
                  ),
                  Icon(Icons.chevron_right, size: 18, color: c.subInk),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 파란 바탕의 흰 ¥ 표시.
class YenMark extends StatelessWidget {
  const YenMark({super.key, this.size = 34});

  final double size;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return ExcludeSemantics(
      child: Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(color: c.brand, borderRadius: BorderRadius.circular(size * 0.35)),
        child: Text(
          '¥',
          style: TextStyle(
            color: c.onBrand,
            fontSize: size * 0.7,
            fontWeight: FontWeight.w800,
            height: 1,
            fontVariations: const [FontVariation.weight(800)],
          ),
        ),
      ),
    );
  }
}

/// ¥ 표시 + YenMate.
class YenLogo extends StatelessWidget {
  const YenLogo({super.key});

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    label: 'YenMate',
    child: ExcludeSemantics(
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const YenMark(),
          const SizedBox(width: 10),
          Text(
            'YenMate',
            style: TextStyle(
              color: context.colors.ink,
              fontSize: 22,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.6,
              fontVariations: const [FontVariation.weight(800)],
            ),
          ),
        ],
      ),
    ),
  );
}

// ------------------------------------------------------------------ 상태 표시

class StatusChip extends StatelessWidget {
  const StatusChip(this.label, {super.key, this.tone = Tone.neutral, this.icon});

  final String label;
  final Tone tone;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final (bg, fg) = context.colors.toneColors(tone);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(999)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[Icon(icon, size: 14, color: fg), const SizedBox(width: 4)],
          Flexible(
            child: Text(
              label,
              style: TextStyle(color: fg, fontSize: 13, fontWeight: FontWeight.w600, height: 1.3),
            ),
          ),
        ],
      ),
    );
  }
}

/// 아이콘·상태명·조치가 있는 안내(경고 포함).
class StatusNote extends StatelessWidget {
  const StatusNote({
    super.key,
    required this.title,
    this.body,
    this.icon = Icons.info_outline,
    this.tone = Tone.neutral,
    this.action,
    this.plain = false,
  });

  final String title;
  final String? body;
  final IconData icon;
  final Tone tone;
  final Widget? action;

  /// 카드 안에 놓을 때: 바탕 없이 아이콘·글자만(상자 안에 상자를 만들지 않게).
  final bool plain;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final (bg, fg) = c.toneColors(tone);
    // 경고 하나(아이콘·상태·조치)를 한 칸으로 읽는다.
    return Semantics(
      container: true,
      child: Container(
        width: double.infinity,
        padding: plain ? EdgeInsets.zero : const EdgeInsets.fromLTRB(14, 14, 16, 14),
        decoration: plain ? null : BoxDecoration(color: bg, borderRadius: BorderRadius.circular(Radii.control)),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 1),
              child: Icon(icon, color: fg, size: 20),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(color: fg, fontWeight: FontWeight.w700, fontSize: 15, height: 1.4),
                  ),
                  if (body != null) ...[
                    const SizedBox(height: 4),
                    Text(body!, style: TextStyle(color: c.ink, fontSize: 14, height: 1.5)),
                  ],
                  if (action != null) ...[const SizedBox(height: 6), action!],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 진행 막대. [value]는 0–1(넘으면 가득 찬 채로). [marker]는 한도 위치(0–1)에 세로선을 긋는다.
class AppProgressBar extends StatelessWidget {
  const AppProgressBar({
    super.key,
    required this.value,
    this.tone = Tone.ok,
    this.height = 8,
    this.marker,
    this.semanticsLabel,
    this.semanticsValue,
  });

  final double value;
  final Tone tone;
  final double height;
  final double? marker;
  final String? semanticsLabel;
  final String? semanticsValue;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final v = value.isNaN ? 0.0 : value.clamp(0.0, 1.0);
    return Semantics(
      container: true,
      label: semanticsLabel,
      value: semanticsValue ?? '${(v * 100).round()}%',
      child: ExcludeSemantics(
        child: SizedBox(
          height: height,
          child: LayoutBuilder(
            builder: (context, box) {
              final w = box.maxWidth;
              return Stack(
                clipBehavior: Clip.none,
                children: [
                  Container(
                    decoration: BoxDecoration(color: c.track, borderRadius: BorderRadius.circular(height / 2)),
                  ),
                  TweenAnimationBuilder<double>(
                    tween: Tween(begin: 0, end: v),
                    duration: Motion.of(context, Motion.slow),
                    curve: Motion.curve,
                    builder: (context, t, _) => Container(
                      width: w * t,
                      decoration: BoxDecoration(
                        color: c.toneAccent(tone),
                        borderRadius: BorderRadius.circular(height / 2),
                      ),
                    ),
                  ),
                  if (marker != null)
                    Positioned(
                      left: (w * marker!.clamp(0.0, 1.0)) - 1,
                      top: -3,
                      bottom: -3,
                      child: Container(width: 2, color: c.ink),
                    ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

// ------------------------------------------------------------------ 버튼

enum AppButtonKind {
  /// 화면의 주 행동(한 화면에 하나).
  primary,

  /// 녹색 옅은 바탕: 보조 행동.
  tonal,

  /// 무채색 바탕: 덜 중요한 행동.
  neutral,

  /// 글자만.
  text,

  /// 글자만, 왼쪽 끝을 위 글자와 맞춘다(카드 안에서 설명 아래에 놓는 행동).
  inline,

  /// 지우기·취소처럼 되돌리기 어려운 행동.
  danger,
}

class AppButton extends StatelessWidget {
  const AppButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.kind = AppButtonKind.primary,
    this.expand = false,
    this.busy = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final AppButtonKind kind;

  /// 가로로 가득.
  final bool expand;

  /// 저장 중: 누를 수 없고 작은 원이 돈다.
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final pressed = busy ? null : onPressed;
    final child = busy
        ? const SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2.5))
        : Text(label, textAlign: TextAlign.center);
    final iconWidget = icon == null || busy ? null : Icon(icon, size: 20);
    final Widget button = switch (kind) {
      AppButtonKind.primary => FilledButton.icon(onPressed: pressed, icon: iconWidget, label: child),
      AppButtonKind.tonal => FilledButton.icon(
        style: FilledButton.styleFrom(backgroundColor: c.brandSoft, foregroundColor: c.onBrandSoft),
        onPressed: pressed,
        icon: iconWidget,
        label: child,
      ),
      AppButtonKind.neutral => FilledButton.icon(
        style: FilledButton.styleFrom(backgroundColor: c.sunken, foregroundColor: c.ink),
        onPressed: pressed,
        icon: iconWidget,
        label: child,
      ),
      AppButtonKind.text => TextButton.icon(onPressed: pressed, icon: iconWidget, label: child),
      AppButtonKind.inline => TextButton.icon(
        style: TextButton.styleFrom(
          padding: const EdgeInsets.only(right: Space.s),
          minimumSize: const Size(0, minTouch),
          alignment: AlignmentDirectional.centerStart,
        ),
        onPressed: pressed,
        icon: iconWidget,
        label: child,
      ),
      AppButtonKind.danger => FilledButton.icon(
        style: FilledButton.styleFrom(
          backgroundColor: c.danger,
          foregroundColor: Theme.of(context).colorScheme.onError,
        ),
        onPressed: pressed,
        icon: iconWidget,
        label: child,
      ),
    };
    return expand ? SizedBox(width: double.infinity, child: button) : button;
  }
}

/// 옅은 녹색 보조 버튼(가로로 가득).
class SoftButton extends StatelessWidget {
  const SoftButton({super.key, required this.label, required this.onPressed, this.icon});

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;

  @override
  Widget build(BuildContext context) =>
      AppButton(label: label, onPressed: onPressed, icon: icon, kind: AppButtonKind.tonal, expand: true);
}

// ------------------------------------------------------------------ 머리글·시트

/// 탭 화면 머리글: 작은 설명 → 제목.
class PageHeader extends StatelessWidget {
  const PageHeader({super.key, required this.title, this.overline, this.actions = const []});

  final String title;
  final String? overline;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final text = context.textStyles;
    return Padding(
      padding: const EdgeInsets.only(top: Space.m, bottom: Space.s),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (overline != null) ...[
                  Text(overline!, style: text.bodySmall?.copyWith(fontWeight: FontWeight.w500)),
                  const SizedBox(height: 2),
                ],
                Semantics(container: true, header: true, child: Text(title, style: text.headlineMedium)),
              ],
            ),
          ),
          ...actions,
        ],
      ),
    );
  }
}

/// 아래에서 올라오는 시트. 제목·본문을 같은 여백으로 놓고, 길면 스크롤한다.
Future<T?> showAppSheet<T>(BuildContext context, {String? title, required WidgetBuilder builder}) =>
    showModalBottomSheet<T>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (context) => SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(Space.side, 0, Space.side, Space.m),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (title != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: Space.sm),
                  child: Semantics(header: true, child: Text(title, style: context.textStyles.titleLarge)),
                ),
              builder(context),
            ],
          ),
        ),
      ),
    );

void showMessage(BuildContext context, String text) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text)));
}

/// 날짜 선택(최대 [last]).
Future<DateTime?> pickDate(BuildContext context, {required DateTime initial, DateTime? first, DateTime? last}) =>
    showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: first ?? DateTime(2000),
      lastDate: last ?? DateTime(2100),
    );

/// 대화상자 안 입력칸의 컨트롤러를 대화상자와 함께 만들고 없앤다.
/// 닫히는 애니메이션 동안에도 입력칸이 그려지므로, showDialog가 끝난 직후에 없애면 안 된다.
class DialogTextController extends StatefulWidget {
  const DialogTextController({super.key, required this.builder});

  final Widget Function(BuildContext context, TextEditingController controller) builder;

  @override
  State<DialogTextController> createState() => _DialogTextControllerState();
}

class _DialogTextControllerState extends State<DialogTextController> {
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, _controller);
}
