import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/settings_repository.dart';
import '../../state/providers.dart';
import '../i18n.dart';
import '../layout.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/detail_pane.dart';
import 'backup_page.dart';
import 'budget_page.dart';
import 'trip_form_page.dart';

void openSettings(BuildContext context) => openPage<void>(context, (_) => const SettingsPage());

/// 설정: 언어, 쓰는 방식(유학·생활 / 여행), 예산, 백업·복원, 오픈소스 라이선스.
class SettingsPage extends ConsumerWidget {
  const SettingsPage({super.key});

  Future<void> _setMode(BuildContext context, WidgetRef ref, AppMode mode) async {
    await ref.read(settingsRepoProvider).set(SettingKey.mode, mode.name);
    ref.read(tabIndexProvider.notifier).go(0);
    ref.read(dataVersionProvider.notifier).bump();
    if (mode != AppMode.traveler) return;
    final trips = await ref.read(tripRepoProvider).trips();
    if (trips.isEmpty && context.mounted) {
      await openPage<void>(context, (_) => const TripFormPage());
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider);
    return Scaffold(
      appBar: AppBar(title: Text(tr('설정'))),
      body: AsyncBody<AppSettings>(
        value: settings,
        builder: (s) => LayoutBuilder(
          builder: (context, frame) => ListView(
            padding: framePadding(frame.maxWidth, Frame.body, bottom: Space.xl),
            children: [
              SectionTitle(tr('언어')),
              _Group([
                for (final lang in Lang.values)
                  _Choice(
                    key: ValueKey('lang-${lang.name}'),
                    selected: Lang.fromCode(s.language) == lang,
                    title: lang.nativeName,
                    onTap: () => changeLanguage(ref, lang),
                  ),
              ]),
              SectionTitle(tr('어떻게 쓰나요')),
              _Group([
                _Choice(
                  key: const ValueKey('mode-student'),
                  selected: s.mode == AppMode.student,
                  title: tr('일본에서 공부하며 지내요'),
                  subtitle: tr('학비·알바·세금·생활비'),
                  onTap: () => _setMode(context, ref, AppMode.student),
                ),
                _Choice(
                  key: const ValueKey('mode-traveler'),
                  selected: s.mode == AppMode.traveler,
                  title: tr('일본을 여행해요'),
                  subtitle: tr('여행 예산·환전·면세'),
                  onTap: () => _setMode(context, ref, AppMode.traveler),
                ),
              ]),
              const SizedBox(height: Space.sm),
              StatusNote(
                icon: Icons.sync_alt,
                title: tr('바꿔도 기록은 그대로예요'),
                body: tr('지갑과 가계부는 두 방식이 같이 써요. 첫 화면과 아래 메뉴만 바뀌어요.'),
              ),
              SectionTitle(tr('기록')),
              _Group([
                ListTile(
                  key: const ValueKey('settings-budget'),
                  contentPadding: EdgeInsets.zero,
                  minTileHeight: 64,
                  leading: const IconBadge(Icons.savings_outlined, size: 36),
                  title: Text(tr('월 예산')),
                  subtitle: Text(tr('분류별로 한 달에 쓸 돈')),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => openBudgetPage(context),
                ),
                ListTile(
                  key: const ValueKey('settings-backup'),
                  contentPadding: EdgeInsets.zero,
                  minTileHeight: 64,
                  leading: const IconBadge(Icons.lock_outline, size: 36),
                  title: Text(tr('백업·복원')),
                  subtitle: Text(tr('비밀번호로 잠근 파일로 옮기거나 되살리기')),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => openBackupPage(context),
                ),
              ]),
              SectionTitle(tr('앱 정보')),
              _Group([
                ListTile(
                  key: const ValueKey('settings-licenses'),
                  contentPadding: EdgeInsets.zero,
                  minTileHeight: 64,
                  leading: const IconBadge(Icons.description_outlined, size: 36),
                  title: Text(tr('오픈소스 라이선스')),
                  subtitle: Text(tr('앱이 쓰는 공개 소프트웨어 목록')),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => showLicensePage(
                    context: context,
                    applicationName: 'YenMate',
                    applicationLegalese: tr('환율: Frankfurter (frankfurter.dev)'),
                  ),
                ),
              ]),
            ],
          ),
        ),
      ),
    );
  }
}

/// 설정 행 몇 개를 카드 한 장에 묶는다(행 사이에 옅은 선).
class _Group extends StatelessWidget {
  const _Group(this.rows);

  final List<Widget> rows;

  @override
  Widget build(BuildContext context) {
    return AppCard(
      padding: const EdgeInsets.symmetric(horizontal: Space.m),
      child: Column(
        children: [
          for (var i = 0; i < rows.length; i++) ...[
            if (i > 0) Divider(height: 1, thickness: 1, color: context.colors.line),
            rows[i],
          ],
        ],
      ),
    );
  }
}

class _Choice extends StatelessWidget {
  const _Choice({super.key, required this.selected, required this.title, this.subtitle, required this.onTap});

  final bool selected;
  final String title;
  final String? subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    // ListTile은 안에서 자기 의미 칸을 따로 만든다. MergeSemantics로 제목·설명·누르기 동작과
    // '골라짐' 상태를 한 칸에 모아 화면 읽기가 라디오 단추 하나로 읽게 한다.
    return MergeSemantics(
      child: Semantics(
        inMutuallyExclusiveGroup: true,
        checked: selected,
        child: ListTile(
          contentPadding: EdgeInsets.zero,
          minTileHeight: 64,
          leading: Icon(
            selected ? Icons.radio_button_checked : Icons.radio_button_unchecked,
            color: selected ? c.brand : c.subInk,
          ),
          title: Text(title, style: TextStyle(fontWeight: selected ? FontWeight.w700 : FontWeight.w500)),
          subtitle: subtitle == null ? null : Text(subtitle!),
          onTap: onTap,
        ),
      ),
    );
  }
}
