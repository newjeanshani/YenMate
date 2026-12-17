import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../layout.dart';

/// 넓은 창(폭 960 이상, 큰 브라우저 창·태블릿 가로)이면 탭에서 연 화면을 오른쪽 칸에 둔다.
/// 연 화면이 없으면 칸을 만들지 않고 탭 화면이 가운데 폭을 다 쓴다(빈 상세 칸을 보이지 않는다).
/// 높이가 낮으면(휴대폰 가로) 두 칸이 답답해 한 열로 둔다.
bool isWideLayout(Size size) => size.width >= Frame.twoColumns && size.height >= 500;

/// 넓은 창에서 왼쪽 목록 칸의 폭.
double listColumnWidth(double windowWidth) => (windowWidth * 0.4).clamp(360.0, 480.0);

/// 지금 탭의 오른쪽 칸. 좁은 창에서는 [navigatorKey]가 null이라 화면이 전체를 덮으며 열린다.
class DetailPane extends InheritedWidget {
  const DetailPane({super.key, required this.navigatorKey, required super.child});

  final GlobalKey<NavigatorState>? navigatorKey;

  @override
  bool updateShouldNotify(DetailPane oldWidget) => navigatorKey != oldWidget.navigatorKey;
}

/// 화면 하나를 연다.
/// - 좁은 창: 전처럼 지금 화면 위에 전체로 연다.
/// - 넓은 창, 왼쪽 목록이나 + 버튼에서: 오른쪽 칸을 이 화면으로 바꾼다.
/// - 넓은 창, 오른쪽 칸 안에서: 그 위에 쌓아 뒤로 가면 돌아온다.
Future<T?> openPage<T>(BuildContext context, WidgetBuilder builder) {
  final route = MaterialPageRoute<T>(builder: builder);
  final own = Navigator.of(context);
  final pane = context.getInheritedWidgetOfExactType<DetailPane>()?.navigatorKey?.currentState;
  if (pane == null || identical(pane, own)) return own.push(route);
  return pane.pushAndRemoveUntil(route, (r) => r.isFirst);
}

/// 탭 하나의 자리: 탭 화면, 그리고 거기서 연 화면의 칸.
/// - 넓은 창: 연 화면이 있으면 왼쪽에 탭 화면, 오른쪽에 연 화면. 없으면 탭 화면만.
/// - 좁은 창: 연 화면이 탭 화면을 덮는다.
/// 넓은 창과 좁은 창의 위젯 구조를 같게 두어, 창 크기가 바뀌어도 입력 중인 내용과 스크롤이 남는다.
class TabSlot extends StatelessWidget {
  const TabSlot({
    super.key,
    required this.wide,
    required this.active,
    required this.paneKey,
    required this.paneOpen,
    required this.onPaneChanged,
    required this.child,
  });

  final bool wide;
  final bool active;
  final GlobalKey<NavigatorState> paneKey;
  final bool paneOpen;
  final VoidCallback onPaneChanged;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final rtl = Directionality.of(context) == TextDirection.rtl;
    return LayoutBuilder(
      builder: (context, constraints) {
        final split = wide && paneOpen ? listColumnWidth(constraints.maxWidth) : constraints.maxWidth;
        return Stack(
          children: [
            PositionedDirectional(
              start: 0,
              top: 0,
              bottom: 0,
              width: split,
              child: MediaQuery.removePadding(
                context: context,
                removeLeft: wide && paneOpen && rtl,
                removeRight: wide && paneOpen && !rtl,
                child: child,
              ),
            ),
            PositionedDirectional(
              start: wide && paneOpen ? split : 0,
              top: 0,
              bottom: 0,
              end: 0,
              child: Offstage(
                offstage: !paneOpen,
                child: DecoratedBox(
                  position: DecorationPosition.foreground,
                  decoration: BoxDecoration(
                    border: wide && paneOpen
                        ? BorderDirectional(start: BorderSide(color: Theme.of(context).colorScheme.outlineVariant))
                        : null,
                  ),
                  child: MediaQuery.removePadding(
                    context: context,
                    removeLeft: wide && paneOpen && !rtl,
                    removeRight: wide && paneOpen && rtl,
                    child: NavigatorPopHandler<Object?>(
                      enabled: active,
                      // 안 보이는 탭의 칸까지 같이 닫히지 않게 지금 탭일 때만 닫는다.
                      onPopWithResult: (_) {
                        if (active) paneKey.currentState?.maybePop();
                      },
                      child: NotificationListener<NavigationNotification>(
                        onNotification: (_) {
                          onPaneChanged();
                          return false;
                        },
                        child: Navigator(
                          key: paneKey,
                          onGenerateRoute: (settings) =>
                              MaterialPageRoute<void>(settings: settings, builder: (_) => const PanePlaceholder()),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

/// 오른쪽 칸의 바닥 화면. 칸은 그 위에 화면을 열었을 때만 보이므로 아무것도 그리지 않는다.
class PanePlaceholder extends StatelessWidget {
  const PanePlaceholder({super.key});

  @override
  Widget build(BuildContext context) =>
      ColoredBox(key: const ValueKey('pane-placeholder'), color: Theme.of(context).scaffoldBackgroundColor);
}

/// 넓은 창의 + 버튼 자리: 왼쪽 목록 칸의 아래 끝. 오른쪽 칸에 연 입력 화면을 가리지 않는다.
class ListEndFabLocation extends StandardFabLocation with FabFloatOffsetY {
  const ListEndFabLocation(this.listWidth);

  final double listWidth;

  @override
  double getOffsetX(ScaffoldPrelayoutGeometry geometry, double adjustment) => switch (geometry.textDirection) {
    TextDirection.ltr => listWidth - kFloatingActionButtonMargin - geometry.floatingActionButtonSize.width,
    TextDirection.rtl => geometry.scaffoldSize.width - listWidth + kFloatingActionButtonMargin,
  };

  // 다시 그릴 때마다 새 객체라도 자리가 같으면 버튼이 사라졌다 나타나는 움직임을 하지 않게.
  @override
  bool operator ==(Object other) => other is ListEndFabLocation && other.listWidth == listWidth;

  @override
  int get hashCode => listWidth.hashCode;
}

/// 가운데 둔 본문의 오른쪽 끝에 + 버튼을 둔다(넓은 창에서 버튼이 본문과 멀리 떨어지지 않게).
class FrameEndFabLocation extends StandardFabLocation with FabFloatOffsetY {
  const FrameEndFabLocation(this.maxWidth);

  final double maxWidth;

  @override
  double getOffsetX(ScaffoldPrelayoutGeometry geometry, double adjustment) {
    final width = geometry.scaffoldSize.width;
    final inset = (width - math.min(maxWidth, width)) / 2;
    return switch (geometry.textDirection) {
      TextDirection.ltr => width - inset - kFloatingActionButtonMargin - geometry.floatingActionButtonSize.width,
      TextDirection.rtl => inset + kFloatingActionButtonMargin,
    };
  }

  @override
  bool operator ==(Object other) => other is FrameEndFabLocation && other.maxWidth == maxWidth;

  @override
  int get hashCode => maxWidth.hashCode;
}
