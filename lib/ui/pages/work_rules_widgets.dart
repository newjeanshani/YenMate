import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/ledger_repository.dart';
import '../../data/settings_repository.dart';
import '../../domain/local_date.dart';
import '../../domain/money.dart';
import '../../domain/rules.dart';
import '../../domain/work_rules.dart';
import '../../domain/worktime.dart';
import '../../state/providers.dart';
import '../format.dart';
import '../i18n.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/fields.dart';
import '../widgets/detail_pane.dart';
import 'tax_page.dart' show showRuleSources;

/// 도도부현 이름(화면 언어별).
String prefectureName(MinWage w) => switch (currentLang) {
  Lang.ja => w.japanese,
  Lang.en => w.english,
  Lang.ko => '${w.korean}(${w.japanese})',
};

/// 근무허가 카드: 허가 상태 → 최근 7일 합계 → 넘었거나 넘을 예정인 날.
class PermitCard extends ConsumerWidget {
  const PermitCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final view = ref.watch(workRulesProvider);
    return AsyncBody<WorkRulesView>(
      value: view,
      builder: (v) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: _children(context, ref, v)),
    );
  }

  List<Widget> _children(BuildContext context, WidgetRef ref, WorkRulesView v) {
    final change = TextButton(
      key: const ValueKey('permit-change'),
      onPressed: () => pickWorkPermit(context, ref),
      child: Text(tr('허가 상태 바꾸기')),
    );
    switch (permitStatus(v.permit)) {
      case PermitStatus.unknown:
        return [
          StatusNote(
            key: const ValueKey('work-permit'),
            icon: Icons.badge_outlined,
            title: tr('근무허가가 있나요?'),
            body: tr(
              '유학 비자로 알바하려면 자격외활동허가가 있어야 해요. '
              '허가가 있다고 알려 주면 최근 7일 근무시간을 28시간과 비교해요.',
            ),
            action: FilledButton.tonal(
              key: const ValueKey('permit-pick'),
              onPressed: () => pickWorkPermit(context, ref),
              child: Text(tr('허가 상태 고르기')),
            ),
          ),
        ];
      case PermitStatus.permitNeeded:
        return [
          StatusNote(
            key: const ValueKey('work-permit'),
            tone: Tone.warn,
            icon: Icons.block,
            title: tr('허가 없이는 일할 수 없어요'),
            body: tr(
              '자격외활동허가를 받기 전에 일하면 체류 자격에 문제가 생길 수 있어요. '
              '출입국재류관리청에 먼저 신청해 주세요.',
            ),
            action: change,
          ),
        ];
      case PermitStatus.covered:
        break;
    }
    final r = v.report;
    final w = r.current;
    final remaining = remainingMinutes(v.permit, w);
    final String caption;
    if (w.allVacation) {
      caption = tr('방학 중이에요. 이 기간은 하루 8시간까지 일할 수 있어요.');
    } else if (w.mixed) {
      caption = tr('방학과 학기가 섞인 7일이라 남은 시간은 계산하지 않아요.');
    } else if (remaining! > 0) {
      caption = tr('{left} 더 일할 수 있어요. 어느 요일부터 세도 7일 합계가 28시간을 넘으면 안 돼요.', {'left': formatMinutes(remaining)});
    } else if (remaining == 0) {
      caption = tr('딱 28시간이에요. 오늘 더 일하면 넘어요.');
    } else {
      caption = tr('28시간을 {over} 넘었어요.', {'over': formatMinutes(-remaining)});
    }
    final stage = w.stage;
    final worst = r.worst;
    final tone = switch (stage) {
      PermitStage.over => Tone.danger,
      PermitStage.warn80 || PermitStage.warn90 => Tone.warn,
      _ => Tone.ok,
    };
    final chip = switch (stage) {
      PermitStage.warn80 => StatusChip(tr('80% 넘음'), tone: Tone.warn, icon: Icons.schedule),
      PermitStage.warn90 => StatusChip(tr('90% 넘음'), tone: Tone.warn, icon: Icons.schedule),
      PermitStage.over => StatusChip(tr('28시간 초과'), tone: Tone.danger, icon: Icons.warning_amber),
      _ => null,
    };
    // 방학이 섞인 7일은 28시간 기준이 아니라 막대를 그리지 않는다.
    final showBar = !w.allVacation && !w.mixed;
    return [
      HeroCard(
        key: const ValueKey('work-permit'),
        label: tr('최근 7일 근무({from}~오늘)', {'from': fmtShortDate(w.start)}),
        valueText: formatMinutes(w.actual),
        unitText: tr('/ 28시간'),
        caption: caption,
        footer: !showBar && chip == null
            ? null
            : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (showBar)
                    AppProgressBar(value: w.actual / (28 * 60), tone: tone, semanticsLabel: tr('28시간 중 일한 몫')),
                  if (showBar && chip != null) const SizedBox(height: Space.sm),
                  ?chip,
                ],
              ),
      ),
      if (r.firstOverActual case final d?) ...[
        const SizedBox(height: Space.s),
        StatusNote(
          key: const ValueKey('permit-over'),
          tone: Tone.warn,
          icon: Icons.warning_amber,
          title: tr('{date}로 끝나는 7일이 28시간을 넘었어요', {'date': fmtDate(d, weekday: false)}),
          body: tr('실제 근무 기록 기준이에요. 기록이 틀렸다면 먼저 고쳐 주세요.'),
        ),
      ] else if (r.firstOverPlanned case final d?) ...[
        const SizedBox(height: Space.s),
        StatusNote(
          key: const ValueKey('permit-planned-over'),
          tone: Tone.warn,
          icon: Icons.event_busy,
          title: tr('예정대로 일하면 {date}에 28시간을 넘어요', {'date': fmtDate(d, weekday: false)}),
          body: worst == null
              ? null
              : tr('가장 바쁜 7일({from}~{to})이 예정 포함 {total}이에요. 예정 근무를 줄여 주세요.', {
                  'from': fmtShortDate(worst.start),
                  'to': fmtShortDate(worst.end),
                  'total': formatMinutes(worst.withPlanned),
                }),
        ),
      ],
      for (final o in r.vacationOver) ...[
        const SizedBox(height: Space.s),
        StatusNote(
          tone: Tone.warn,
          icon: Icons.beach_access,
          title: o.planned
              ? tr('{date}은 예정대로면 하루 8시간을 {n} 넘어요', {
                  'date': fmtDate(o.date, weekday: false),
                  'n': formatMinutes(o.minutes),
                })
              : tr('{date} 방학 중 하루 8시간을 {n} 넘었어요', {
                  'date': fmtDate(o.date, weekday: false),
                  'n': formatMinutes(o.minutes),
                }),
        ),
      ],
      Row(
        children: [
          change,
          const Spacer(),
          TextButton(onPressed: () => showRuleSources(context, ruleById('IM01')), child: Text(tr('기준 보기'))),
        ],
      ),
    ];
  }
}

Future<void> pickWorkPermit(BuildContext context, WidgetRef ref) async {
  final choice = await showModalBottomSheet<String>(
    context: context,
    showDragHandle: true,
    builder: (sheet) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            key: const ValueKey('permit-comprehensive'),
            leading: const Icon(Icons.verified_outlined),
            title: Text(tr('포괄허가 있음')),
            subtitle: Text(tr('재류카드 뒷면에 "許可（原則週28時間以内・風俗営業等の従事を除く）"라고 적혀 있어요.')),
            onTap: () => Navigator.pop(sheet, 'comprehensive'),
          ),
          ListTile(
            key: const ValueKey('permit-none'),
            leading: const Icon(Icons.block),
            title: Text(tr('허가 없음')),
            onTap: () => Navigator.pop(sheet, 'none'),
          ),
          ListTile(
            key: const ValueKey('permit-unknown'),
            leading: const Icon(Icons.help_outline),
            title: Text(tr('잘 모르겠어요')),
            onTap: () => Navigator.pop(sheet, ''),
          ),
        ],
      ),
    ),
  );
  if (choice == null) return;
  await ref.read(settingsRepoProvider).set(SettingKey.workPermit, choice.isEmpty ? null : choice);
  ref.read(dataVersionProvider.notifier).bump();
}

/// 이번 달 실제 근무로 계산한 가산 포함 급여와 최저임금 비교.
class PaySection extends ConsumerWidget {
  const PaySection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final v = ref.watch(workRulesProvider).value;
    if (v == null || v.pay.isEmpty) return const SizedBox.shrink();
    return Column(
      key: const ValueKey('work-pay'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionTitle(tr('{month} 예상 급여(가산 포함)', {'month': fmtMonthName(v.today)})),
        RowCard(
          children: [
            for (final (i, (job, est)) in v.pay.indexed)
              () {
                final pref = MinWage.byCode(job.prefecture);
                final short = minimumWageShortfall(wage: pref, date: v.today, hourlyWage: job.hourlyWage!);
                return RowItem(
                  key: ValueKey('pay-${job.name}'),
                  title: job.name,
                  subtitle: [
                    tr('기본 {basic} + 가산 {premium}', {
                      'basic': formatMoney(est.basic, Currency.jpy),
                      'premium': formatMoney(est.premium, Currency.jpy),
                    }),
                    if (est.nightMinutes > 0) tr('심야 {t}', {'t': formatMinutes(est.nightMinutes)}),
                    if (est.overtimeMinutes > 0) tr('시간외 {t}', {'t': formatMinutes(est.overtimeMinutes)}),
                    if (pref == null) tr('지역을 넣으면 최저임금과 비교해요'),
                  ].join(' · '),
                  badges: [
                    if (short != null && short > 0)
                      StatusChip(tr('최저임금보다 시간당 {n} 낮아요', {'n': formatMoney(short, Currency.jpy)}), tone: Tone.warn),
                  ],
                  trailing: Text(formatMoney(est.total, Currency.jpy), style: numberStyle),
                  divider: i < v.pay.length - 1,
                );
              }(),
          ],
        ),
        for (final (day, minutes) in v.longDays)
          Padding(
            padding: const EdgeInsets.only(top: Space.s),
            child: StatusNote(
              icon: Icons.merge_type,
              title: tr('{date} 여러 곳 합계 {t}', {'date': fmtDate(day, weekday: false), 't': formatMinutes(minutes)}),
              body: tr('여러 곳에서 일하면 시간을 합쳐 8시간을 따져요. 어느 회사가 가산을 줄지는 계약 순서에 따라 달라서 계산하지 않아요.'),
            ),
          ),
        Padding(
          padding: const EdgeInsets.only(top: Space.s),
          child: Text(
            tr(
              '같은 곳에서 하루 8시간을 넘긴 시간 25%, 밤 10시~새벽 5시 25%, 법정휴일 35%를 더했어요. '
              '주 40시간 초과와 변형근로시간제는 넣지 않았어요. 세금·보험료를 빼기 전 금액이에요.',
            ),
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ),
      ],
    );
  }
}

/// 학교가 정한 장기 방학. 이 기간은 하루 8시간 기준으로 본다.
class VacationSection extends ConsumerWidget {
  const VacationSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final v = ref.watch(workRulesProvider).value;
    if (v == null || permitStatus(v.permit) != PermitStatus.covered) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionTitle(
          tr('방학 기간'),
          trailing: TextButton.icon(
            key: const ValueKey('add-vacation'),
            onPressed: () => openPage<void>(context, (_) => const VacationFormPage()),
            icon: const Icon(Icons.add),
            label: Text(tr('방학'), semanticsLabel: tr('방학 기간 추가')),
          ),
        ),
        if (v.vacations.isEmpty)
          Text(
            tr('학교가 정한 장기 방학을 넣으면 그 기간은 하루 8시간 기준으로 봐요. 개인적으로 쉬는 날은 넣지 마세요.'),
            style: Theme.of(context).textTheme.bodyMedium,
          ),
        if (v.vacations.isNotEmpty)
          RowCard(
            children: [
              for (final (i, vac) in v.vacations.indexed)
                RowItem(
                  key: ValueKey('vacation-${vac.start.toIso()}'),
                  divider: i < v.vacations.length - 1,
                  leading: const Icon(Icons.beach_access_outlined),
                  title: '${fmtDate(vac.start, weekday: false)} ~ ${fmtDate(vac.end, weekday: false)}',
                  subtitle: vac.label.isEmpty ? null : vac.label,
                  trailing: IconButton(
                    tooltip: tr('지우기'),
                    icon: const Icon(Icons.delete_outline),
                    onPressed: () async {
                      await ref.read(workRepoProvider).deleteVacation(vac.id);
                      ref.read(dataVersionProvider.notifier).bump();
                    },
                  ),
                ),
            ],
          ),
      ],
    );
  }
}

class VacationFormPage extends ConsumerStatefulWidget {
  const VacationFormPage({super.key});

  @override
  ConsumerState<VacationFormPage> createState() => _VacationFormPageState();
}

class _VacationFormPageState extends ConsumerState<VacationFormPage> {
  LocalDate? _start;
  LocalDate? _end;
  final _label = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _label.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final r = await ref.read(workRepoProvider).addVacation(start: _start!, end: _end!, label: _label.text);
    if (!mounted) return;
    if (r case PostInvalid(:final errors)) return setState(() => _error = errors.map(tr).join('\n'));
    ref.read(dataVersionProvider.notifier).bump();
    Navigator.of(context).pop();
    showMessage(context, tr('방학 기간을 저장했어요'));
  }

  @override
  Widget build(BuildContext context) {
    final today = ref.watch(todayProvider);
    _start ??= today;
    _end ??= today.addDays(30);
    return FormScaffold(
      title: tr('방학 기간 추가'),
      bottom: SaveButton(key: const ValueKey('vacation-save'), label: tr('저장'), onPressed: _save),
      children: [
        DateField(label: tr('시작하는 날'), value: _start!, today: today, onChanged: (d) => setState(() => _start = d)),
        DateField(label: tr('끝나는 날'), value: _end!, today: today, onChanged: (d) => setState(() => _end = d)),
        TextField(
          controller: _label,
          decoration: InputDecoration(labelText: tr('이름(선택)'), hintText: tr('예) 여름방학')),
        ),
        Text(tr('학교 학사일정에 적힌 날짜를 그대로 넣어 주세요.'), style: Theme.of(context).textTheme.bodySmall),
        if (_error != null)
          StatusNote(tone: Tone.warn, icon: Icons.error_outline, title: tr('저장하지 못했어요'), body: _error),
      ],
    );
  }
}

/// 근무 한 건에 붙는 규칙 배지(휴게 부족·법정휴일).
List<Widget> shiftRuleBadges(Shift s) => [
  if (s.status == ShiftStatus.actual && breakShortfall(s) > 0)
    StatusChip(tr('휴게 {n} 부족', {'n': formatMinutes(breakShortfall(s))}), tone: Tone.warn),
  if (s.legalHoliday) StatusChip(tr('법정휴일'), tone: Tone.neutral),
];
