import 'dart:async';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../data/settings_repository.dart';
import '../domain/money.dart';
import '../state/providers.dart';
import 'i18n.dart';
import 'layout.dart';
import 'pages/fx_page.dart';
import 'pages/home_page.dart';
import 'pages/ledger_page.dart';
import 'pages/more_page.dart';
import 'pages/onboarding_page.dart';
import 'pages/plan_page.dart';
import 'pages/tax_free_page.dart';
import 'pages/travel_home_page.dart';
import 'pages/work_page.dart';
import 'tabs.dart';
import 'theme.dart';
import 'web_fonts.dart';
import 'widgets/common.dart';
import 'widgets/detail_pane.dart';
import 'widgets/storage_notice.dart';
import 'widgets/update_notice.dart';

export 'tabs.dart' show NavTab, TabId, goToTab, tabsFor;

Locale localeFor(Lang lang) => switch (lang) {
  Lang.ko => const Locale('ko', 'KR'),
  Lang.ja => const Locale('ja', 'JP'),
  Lang.en => const Locale('en', 'US'),
};

class YenMateApp extends ConsumerStatefulWidget {
  const YenMateApp({super.key});

  @override
  ConsumerState<YenMateApp> createState() => _YenMateAppState();
}

class _YenMateAppState extends ConsumerState<YenMateApp> {
  Lang? _built;

  /// tr()는 전역 언어를 읽으므로 언어가 바뀌면 화면 전체를 다시 그린다.
  /// 위젯을 새로 만들지는 않아서 입력 중인 값과 열린 화면은 그대로 남는다.
  void _rebuildAll() {
    if (!mounted) return;
    void mark(Element e) {
      e.markNeedsBuild();
      e.visitChildren(mark);
    }

    (context as Element).visitChildren(mark);
  }

  @override
  Widget build(BuildContext context) {
    final lang = ref.watch(languageProvider);
    setLang(lang);
    if (_built != null && _built != lang) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _rebuildAll());
    }
    _built = lang;
    return MaterialApp(
      title: 'YenMate',
      debugShowCheckedModeBanner: false,
      theme: buildTheme(Brightness.light, fonts: appFontsFor(lang)),
      darkTheme: buildTheme(Brightness.dark, fonts: appFontsFor(lang)),
      locale: localeFor(lang),
      supportedLocales: const [Locale('ko', 'KR'), Locale('ja', 'JP'), Locale('en', 'US')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      // 웹판: 새 버전이 준비됐거나, 기록이 저장되지 않는 브라우저면 모든 화면 위에 알린다.
      builder: (context, child) => CloseKeyboardOnTapOutside(
        child: UpdateNotice(child: StorageNotice(child: child ?? const SizedBox.shrink())),
      ),
      home: const RootGate(),
    );
  }
}

/// 첫 실행이면 시작 화면, 아니면 쓰는 방식에 맞는 탭(유학 5개, 여행 4개).
class RootGate extends ConsumerWidget {
  const RootGate({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final onboarded = ref.watch(onboardedProvider);
    final settings = ref.watch(settingsProvider);
    // 언어를 읽기 전에는 글자를 그리지 않는다(한국어가 잠깐 보였다 바뀌지 않게).
    if (!settings.hasValue && !settings.hasError) return const Scaffold(body: StartupWait());
    final mode = settings.value?.mode ?? AppMode.student;
    // 탭 화면은 바깥 Scaffold로 감싸지 않는다. 겹치면 알림(스낵바)이 바깥 쪽에 떠서
    // 아래 탭 막대를 가린다.
    if (onboarded.value == true) return MainShell(mode: mode);
    return Scaffold(
      body: AsyncBody<bool>(
        value: onboarded,
        builder: (done) => done ? const SizedBox.shrink() : const OnboardingPage(),
      ),
    );
  }
}

/// 기록을 여는 동안 보이는 도는 표시. 언어를 아직 모르니 글자는 쓰지 않는다.
/// 웹은 index.html의 표시를 바로 이어받고, 휴대폰은 보통 금방 열리므로 [delay]가 지나도
/// 아직일 때만 보인다(깜빡임 방지).
class StartupWait extends StatefulWidget {
  const StartupWait({super.key, this.delay = kIsWeb ? Duration.zero : const Duration(milliseconds: 500)});

  final Duration delay;

  @override
  State<StartupWait> createState() => _StartupWaitState();
}

class _StartupWaitState extends State<StartupWait> {
  late bool _visible = widget.delay == Duration.zero;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    if (!_visible) _timer = Timer(widget.delay, () => setState(() => _visible = true));
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _visible
      ? const Center(
          child: SizedBox(
            key: ValueKey('startup-wait'),
            width: 32,
            height: 32,
            child: CircularProgressIndicator(strokeWidth: 4),
          ),
        )
      : const SizedBox.shrink();
}

class MainShell extends ConsumerStatefulWidget {
  const MainShell({super.key, this.mode = AppMode.student});

  final AppMode mode;

  @override
  ConsumerState<MainShell> createState() => _MainShellState();
}

class _MainShellState extends ConsumerState<MainShell> {
  /// 탭마다 오른쪽 칸(넓은 창). 쓰는 방식을 바꿔도 같은 자리의 칸은 이어 쓴다:
  /// 설정 화면에서 방식을 바꾼 뒤에도 그 설정 화면이 그대로 열려 있게.
  final _panes = <GlobalKey<NavigatorState>>[];

  GlobalKey<NavigatorState> _pane(int i) {
    while (_panes.length <= i) {
      _panes.add(GlobalKey<NavigatorState>(debugLabel: 'pane-${_panes.length}'));
    }
    return _panes[i];
  }

  bool _paneOpen(int i) => _pane(i).currentState?.canPop() ?? false;

  @override
  void didUpdateWidget(MainShell oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.mode == widget.mode) return;
    // 방식을 바꾸면 탭 구성이 달라지므로, 지금 탭이 아닌 칸에 열려 있던 화면은 닫는다.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final index = ref.read(tabIndexProvider);
      for (var i = 0; i < _panes.length; i++) {
        if (i != index) _panes[i].currentState?.popUntil((r) => r.isFirst);
      }
    });
  }

  @override
  void initState() {
    super.initState();
    // 앱을 열 때 12시간 TTL이 지났으면 환율을 갱신한다(실패해도 기존 값 유지).
    // 원화는 지갑·재무계획 계산에 늘 쓰고, 환율 화면에서 다른 통화를 골랐으면 그 통화도 받는다.
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final repo = ref.read(fxRepoProvider);
      final quote = (await ref.read(settingsRepoProvider).load()).fxQuote;
      await Future.wait([repo.refresh(), if (quote != Currency.krw) repo.refresh(quote: quote)]);
      if (mounted) ref.read(dataVersionProvider.notifier).bump();
    });
  }

  /// 탭별 + 버튼. Scaffold가 하나라 알림(스낵바)이 뜨면 버튼이 그 위로 비켜난다.
  static Widget? _fabFor(String tabId) => switch (tabId) {
    TabId.ledger => const LedgerFab(),
    TabId.work => const WorkFab(),
    TabId.plan => const PlanFab(),
    _ => null,
  };

  @override
  Widget build(BuildContext context) {
    final tabs = tabsFor(widget.mode);
    final index = ref.watch(tabIndexProvider).clamp(0, tabs.length - 1);
    final pages = switch (widget.mode) {
      AppMode.student => const [HomePage(), LedgerPage(), WorkPage(), PlanPage(), MorePage()],
      AppMode.traveler => const [TravelHomePage(), LedgerPage(), FxPage(asTab: true), TaxFreePage()],
    };
    final width = MediaQuery.sizeOf(context).width;
    final wide = isWideLayout(MediaQuery.sizeOf(context));
    final paneOpen = _paneOpen(index);
    // 넓은 창과 좁은 창의 구조를 같게 둔다(DetailPane은 늘 있고, 좁은 창에서는 칸 없이 넘긴다).
    return DetailPane(
      navigatorKey: wide ? _pane(index) : null,
      child: Scaffold(
        body: IndexedStack(
          key: ValueKey(widget.mode),
          index: index,
          children: [
            // 안 보이는 탭은 멈춰 둔다(TickerMode). 애니메이션이 돌지 않고, Riverpod도 그 탭의 구독을 잠시 멈췄다가
            // 다시 보일 때 밀린 변경을 한 번에 반영한다. 숨은 탭이 뒤에서 다시 그려지며 화면 읽기 트리가
            // 꼬이는 일(Flutter 시맨틱 갱신 오류)도 막는다.
            for (var i = 0; i < pages.length; i++)
              TickerMode(
                enabled: i == index,
                child: TabSlot(
                  wide: wide,
                  active: i == index,
                  paneKey: _pane(i),
                  paneOpen: _paneOpen(i),
                  onPaneChanged: () => setState(() {}),
                  child: pages[i],
                ),
              ),
          ],
        ),
        // 좁은 창에서 넓을 때 열어 둔 화면이 탭을 덮고 있으면, + 버튼이 그 화면을 가리지 않게 숨긴다.
        floatingActionButton: !wide && paneOpen ? null : _fabFor(tabs[index].id),
        floatingActionButtonLocation: wide && paneOpen
            ? ListEndFabLocation(listColumnWidth(width))
            : const FrameEndFabLocation(Frame.body),
        bottomNavigationBar: YenNavBar(
          tabs: tabs,
          index: index,
          onSelect: (i) => ref.read(tabIndexProvider.notifier).go(i),
        ),
      ),
    );
  }
}

/// 아래 메뉴. 선택된 탭은 채운 아이콘 + 파란 굵은 글자(색만으로 구분하지 않는다).
/// 넓은 창에서도 탭 하나가 180을 넘지 않게 가운데로 모아 본문 폭과 어긋나지 않게 한다.
class YenNavBar extends StatelessWidget {
  const YenNavBar({super.key, required this.tabs, required this.index, required this.onSelect});

  final List<NavTab> tabs;
  final int index;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Semantics(
      container: true,
      label: tr('메인 메뉴'),
      child: Container(
        decoration: BoxDecoration(
          color: c.paper,
          border: Border(top: BorderSide(color: c.line)),
        ),
        child: SafeArea(
          top: false,
          child: Center(
            heightFactor: 1,
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: 180.0 * tabs.length),
              child: Row(
                children: [
                  for (var i = 0; i < tabs.length; i++)
                    Expanded(
                      // 안쪽 InkWell은 화면 읽기에서 가리므로 누르기 동작을 여기서 따로 준다.
                      child: Semantics(
                        container: true,
                        button: true,
                        selected: i == index,
                        label: tabs[i].label,
                        onTap: () => onSelect(i),
                        child: ExcludeSemantics(
                          child: InkWell(
                            key: ValueKey('tab-${tabs[i].id}'),
                            onTap: () => onSelect(i),
                            child: Container(
                              constraints: const BoxConstraints(minHeight: 56),
                              padding: const EdgeInsets.only(top: 8, bottom: 6),
                              child: Column(
                                // 탭 막대가 화면 높이를 차지하지 않도록 내용 높이만 쓴다.
                                mainAxisSize: MainAxisSize.min,
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Icon(
                                    i == index ? tabs[i].selectedIcon : tabs[i].icon,
                                    color: i == index ? c.brand : c.subInk,
                                    size: 24,
                                  ),
                                  const SizedBox(height: 4),
                                  // 글자를 크게 키워도 '재무…'처럼 잘리지 않게, 칸이 모자라면 그만큼만 줄인다.
                                  FittedBox(
                                    fit: BoxFit.scaleDown,
                                    child: Text(
                                      tabs[i].label,
                                      maxLines: 1,
                                      style: TextStyle(
                                        fontSize: 13,
                                        height: 1.2,
                                        color: i == index ? c.brand : c.subInk,
                                        fontWeight: i == index ? FontWeight.w700 : FontWeight.w500,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
