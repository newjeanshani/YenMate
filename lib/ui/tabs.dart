import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../data/settings_repository.dart';
import '../i18n/i18n.dart';
import '../state/providers.dart';

/// 아래 메뉴의 탭 id. 언어와 상관없는 고정 이름이다(테스트 키 `tab-<id>`).
abstract final class TabId {
  static const home = '홈'; // i18n-ok: 탭 id(저장용 키)
  static const ledger = '가계부'; // i18n-ok: 탭 id(저장용 키)
  static const work = '알바'; // i18n-ok: 탭 id(저장용 키)
  static const plan = '재무계획'; // i18n-ok: 탭 id(저장용 키)
  static const more = '더보기'; // i18n-ok: 탭 id(저장용 키)
  static const travel = '여행'; // i18n-ok: 탭 id(저장용 키)
  static const fx = '환율'; // i18n-ok: 탭 id(저장용 키)
  static const taxFree = '면세'; // i18n-ok: 탭 id(저장용 키)
}

class NavTab {
  const NavTab(this.id, this.label, this.icon, this.selectedIcon);

  final String id;
  final String label;
  final IconData icon;
  final IconData selectedIcon;
}

/// 쓰는 방식별 탭. 유학: 홈·가계부·근무·급여·재무계획·더보기. 여행: 여행·가계부·환율·면세.
List<NavTab> tabsFor(AppMode mode) => switch (mode) {
  AppMode.student => [
    NavTab(TabId.home, tr('홈'), Icons.home_outlined, Icons.home),
    NavTab(TabId.ledger, tr('가계부'), Icons.receipt_long_outlined, Icons.receipt_long),
    NavTab(TabId.work, tr('근무·급여'), Icons.schedule_outlined, Icons.schedule),
    NavTab(TabId.plan, tr('재무계획'), Icons.insights_outlined, Icons.insights),
    NavTab(TabId.more, tr('더보기'), Icons.grid_view_outlined, Icons.grid_view),
  ],
  AppMode.traveler => [
    NavTab(TabId.travel, tr('여행'), Icons.luggage_outlined, Icons.luggage),
    NavTab(TabId.ledger, tr('가계부'), Icons.receipt_long_outlined, Icons.receipt_long),
    NavTab(TabId.fx, tr('환율'), Icons.swap_horizontal_circle_outlined, Icons.swap_horizontal_circle),
    NavTab(TabId.taxFree, tr('면세'), Icons.shopping_bag_outlined, Icons.shopping_bag),
  ],
};

/// [id] 탭으로 옮긴다. 지금 쓰는 방식에 그 탭이 없으면 그대로 둔다.
void goToTab(WidgetRef ref, String id) {
  final mode = ref.read(settingsProvider).value?.mode ?? AppMode.student;
  final index = tabsFor(mode).indexWhere((t) => t.id == id);
  if (index >= 0) ref.read(tabIndexProvider.notifier).go(index);
}
