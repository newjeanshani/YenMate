import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/settings_repository.dart';
import '../../domain/ledger.dart';
import '../../domain/living_cost.dart';
import '../../domain/money.dart';
import '../../domain/rules.dart';
import '../../state/providers.dart';
import '../i18n.dart';
import '../theme.dart';
import '../widgets/common.dart';
import 'tax_page.dart' show RuleRow;

String regionName(LivingRegion r) => switch (r) {
  LivingRegion.hokkaido => tr('홋카이도'),
  LivingRegion.tohoku => tr('도호쿠'),
  LivingRegion.kanto => tr('간토(도쿄 포함)'),
  LivingRegion.chubu => tr('주부'),
  LivingRegion.kinki => tr('긴키(오사카·교토 등)'),
  LivingRegion.chugoku => tr('주고쿠'),
  LivingRegion.shikoku => tr('시코쿠'),
  LivingRegion.kyushu => tr('규슈'),
  LivingRegion.tokyo => tr('도쿄'),
  LivingRegion.national => tr('전국'),
};

/// 재무계획 아래쪽: 한 달 생활비 예상(학비 빼고).
/// 내 기록이 꽉 찬 한 달 이상 있으면 1년 뒤 예상을, 없으면 지역 유학생 평균을 지금 물가로 보여 준다.
class LivingCostSection extends ConsumerStatefulWidget {
  const LivingCostSection({super.key});

  @override
  ConsumerState<LivingCostSection> createState() => _LivingCostSectionState();
}

class _LivingCostSectionState extends ConsumerState<LivingCostSection> {
  bool _open = false;

  Future<void> _pickRegion(LivingRegion current) async {
    final picked = await showModalBottomSheet<LivingRegion>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (sheet) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            for (final r in LivingRegion.values)
              ListTile(
                key: ValueKey('region-${r.name}'),
                title: Text(regionName(r)),
                trailing: r == current ? const Icon(Icons.check) : null,
                onTap: () => Navigator.pop(sheet, r),
              ),
          ],
        ),
      ),
    );
    if (picked == null) return;
    await ref.read(settingsRepoProvider).set(SettingKey.livingRegion, picked.name);
    ref.read(dataVersionProvider.notifier).bump();
  }

  @override
  Widget build(BuildContext context) {
    final view = ref.watch(livingCostProvider);
    return AsyncBody<LivingCostView>(
      value: view,
      builder: (v) {
        final history = v.history;
        final survey = v.survey;
        final region = regionName(v.region);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SectionTitle(tr('한 달 생활비 예상')),
            InfoCard(
              key: const ValueKey('living-cost'),
              title: history != null ? tr('물가가 지금처럼 오르면 1년 뒤') : tr('{region} 유학생 평균을 지금 물가로', {'region': region}),
              value: Money(
                history?.after ?? survey.after,
                Currency.jpy,
                style: Theme.of(context).textTheme.headlineSmall,
              ),
              chip: StatusChip(tr('예상'), tone: Tone.ok, icon: Icons.check),
              caption: history != null
                  ? tr('최근 {n}개월 내 지출 월평균 {before}에 분류별 최근 1년 물가 오름폭을 곱했어요. 학비·보험·세금은 빼요.', {
                      'n': v.months.length,
                      'before': formatMoney(history.before, Currency.jpy),
                    })
                  : tr('2023년 조사 때 {before}였어요. 2026년 10월 물가로 바꿨고, 학비·교재비는 빼요.', {
                      'before': formatMoney(survey.before, Currency.jpy),
                    }),
              action: TextButton(
                key: const ValueKey('living-cost-lines'),
                onPressed: () => setState(() => _open = !_open),
                child: Text(_open ? tr('접기') : tr('항목별로 보기')),
              ),
            ),
            if (_open)
              for (final l in (history?.lines ?? survey.lines))
                RowItem(
                  title: l.item is Category ? (l.item as Category).label : (l.item as SurveyItem).label,
                  subtitle: tr('{before} → 물가 {group} 반영', {
                    'before': formatMoney(l.before, Currency.jpy),
                    'group': l.group.label,
                  }),
                  trailing: Money(l.after, Currency.jpy),
                ),
            if (history != null)
              RowItem(
                key: const ValueKey('living-survey'),
                title: tr('{region} 유학생 평균(지금 물가)', {'region': region}),
                subtitle: tr('2023년 조사 {before} · 학비 빼고', {'before': formatMoney(survey.before, Currency.jpy)}),
                trailing: Money(survey.after, Currency.jpy),
              ),
            RowItem(
              key: const ValueKey('living-region'),
              title: tr('비교할 지역'),
              subtitle: v.regionChosen ? region : tr('{region} · 바꾸려면 누르세요', {'region': region}),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => _pickRegion(v.region),
            ),
            for (final rule in rulesIn(RuleArea.living)) RuleRow(rule),
            const SizedBox(height: Space.s),
            Text(
              tr(
                '지수는 총무성 소비자물가지수(2026년 10월, 전국), 평균은 일본학생지원기구(JASSO) 2023년도 사비 유학생 생활 실태 조사예요. '
                '천 엔 단위로 발표된 값이라 몇백 엔쯤 차이가 날 수 있어요.',
              ),
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        );
      },
    );
  }
}
