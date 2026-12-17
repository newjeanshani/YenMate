import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'theme.dart';

/// 화면 폭 기준.
/// - 320–599: 한 열, 좌우 여백 16.
/// - 600–959: 본문 최대 640을 가운데에. 입력 양식·시작 화면은 최대 520.
/// - 960 이상: 홈은 최대 1,080에 두 열(1.15 : 1, 사이 32). 다른 탭은 고른 것이 있을 때만 오른쪽 칸을 연다.
abstract final class Frame {
  /// 본문(탭 화면·상세 화면) 최대 폭.
  static const body = 640.0;

  /// 입력 양식·시작 화면 최대 폭.
  static const form = 520.0;

  /// 넓은 창의 홈 최대 폭.
  static const home = 1080.0;

  /// 홈을 두 열로 나누는 폭.
  static const twoColumns = 960.0;

  /// 두 열 사이.
  static const gutter = 32.0;
}

/// [width] 안에 최대 [maxWidth]의 본문을 가운데 두는 좌우 여백(최소 [Space.side]).
/// 스크롤 막대는 창 끝에 남도록 목록 바깥이 아니라 목록의 안쪽 여백으로 쓴다.
EdgeInsets framePadding(double width, double maxWidth, {double top = 0, double bottom = 0}) {
  final side = math.max(Space.side, (width - maxWidth) / 2);
  return EdgeInsets.fromLTRB(side, top, side, bottom);
}

/// 자식 폭을 [maxWidth]로 묶어 가운데 둔다(스크롤하지 않는 화면용).
class FrameBox extends StatelessWidget {
  const FrameBox({super.key, this.maxWidth = Frame.body, required this.child});

  final double maxWidth;
  final Widget child;

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.topCenter,
    child: ConstrainedBox(
      constraints: BoxConstraints(maxWidth: maxWidth),
      child: child,
    ),
  );
}

/// 스크롤 목록을 [maxWidth] 폭으로 가운데 둔다. 좌우 여백은 창이 좁으면 [Space.side].
class FramedListView extends StatelessWidget {
  const FramedListView({
    super.key,
    this.maxWidth = Frame.body,
    this.top = 0,
    this.bottom = Space.xl,
    this.storageKey,
    required this.children,
  });

  final double maxWidth;
  final double top;
  final double bottom;
  final Key? storageKey;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) => ListView(
      key: storageKey,
      padding: framePadding(box.maxWidth, maxWidth, top: top, bottom: bottom),
      children: children,
    ),
  );
}
