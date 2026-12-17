import 'package:material_ui/material_ui.dart';

import '../i18n.dart';
import '../layout.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/detail_pane.dart';
import 'backup_page.dart';
import 'budget_page.dart';
import 'fx_page.dart';
import 'report_page.dart';
import 'settings_page.dart';
import 'tax_page.dart';
import 'wallets_page.dart';

/// 더보기: 매일 쓰지는 않는 기능을 한곳에 모은다. 돈 관리 → 일본 생활 → 앱.
class MorePage extends StatelessWidget {
  const MorePage({super.key});

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: LayoutBuilder(
        builder: (context, frame) => ListView(
          key: const PageStorageKey('more'),
          padding: framePadding(frame.maxWidth, Frame.body, bottom: Space.xl),
          children: [
            PageHeader(title: tr('더보기')),
            AppSectionHeader(tr('돈 관리')),
            _Group([
              _MoreRow(
                key: const ValueKey('more-wallets'),
                icon: Icons.account_balance_wallet_outlined,
                title: tr('지갑'),
                subtitle: tr('현금·은행·카드 잔액'),
                onTap: () => openPage<void>(context, (_) => const WalletsPage()),
              ),
              _MoreRow(
                key: const ValueKey('more-budget'),
                icon: Icons.savings_outlined,
                title: tr('월 예산'),
                subtitle: tr('분류별로 한 달에 쓸 돈'),
                onTap: () => openBudgetPage(context),
              ),
              _MoreRow(
                key: const ValueKey('more-report'),
                icon: Icons.bar_chart,
                title: tr('보고서'),
                subtitle: tr('기간별 지출·수입과 저축률'),
                onTap: () => openReportPage(context),
              ),
              _MoreRow(
                key: const ValueKey('more-fx'),
                icon: Icons.swap_horiz,
                title: tr('환율'),
                subtitle: tr('100엔 기준환율과 환전 계산'),
                onTap: () => openPage<void>(context, (_) => const FxPage()),
              ),
            ]),
            AppSectionHeader(tr('일본 생활')),
            _Group([
              _MoreRow(
                key: const ValueKey('more-tax'),
                icon: Icons.account_balance_outlined,
                title: tr('세금·보험'),
                subtitle: tr('연말정산·주민세·건강보험·연금'),
                onTap: () => openTaxPage(context),
              ),
            ]),
            AppSectionHeader(tr('앱')),
            _Group([
              _MoreRow(
                key: const ValueKey('more-backup'),
                icon: Icons.lock_outline,
                title: tr('백업·복원'),
                subtitle: tr('비밀번호로 잠근 파일로 옮기거나 되살리기'),
                onTap: () => openBackupPage(context),
              ),
              _MoreRow(
                key: const ValueKey('more-settings'),
                icon: Icons.settings_outlined,
                title: tr('설정'),
                subtitle: tr('언어·쓰는 방식·오픈소스 라이선스'),
                onTap: () => openSettings(context),
              ),
            ]),
          ],
        ),
      ),
    );
  }
}

/// 행 몇 개를 카드 한 장에 묶는다(행 사이에만 선).
class _Group extends StatelessWidget {
  const _Group(this.rows);

  final List<_MoreRow> rows;

  @override
  Widget build(BuildContext context) {
    return AppCard(
      padding: const EdgeInsets.symmetric(horizontal: Space.m),
      child: Column(children: [for (var i = 0; i < rows.length; i++) rows[i].copyWith(divider: i < rows.length - 1)]),
    );
  }
}

class _MoreRow extends StatelessWidget {
  const _MoreRow({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.divider = true,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  final bool divider;

  _MoreRow copyWith({required bool divider}) =>
      _MoreRow(key: key, icon: icon, title: title, subtitle: subtitle, onTap: onTap, divider: divider);

  @override
  Widget build(BuildContext context) {
    return RowItem(
      leading: IconBadge(icon, size: 36),
      title: title,
      subtitle: subtitle,
      onTap: onTap,
      divider: divider,
    );
  }
}
