import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/settings_repository.dart';
import '../../domain/money.dart';
import '../../domain/rules.dart';
import '../../domain/tax/jp_tax.dart';
import '../../state/providers.dart';
import '../../state/tax_overview.dart';
import '../format.dart';
import '../i18n.dart';
import '../layout.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/detail_pane.dart';
import 'payslip_form_page.dart';
import 'tax_settings_page.dart';

String _yen(int v) => formatMoney(v, Currency.jpy);

/// 세금: 급여명세서로 연말정산·원천징수를 확인하고, 주민세·국민건강보험·국민연금을 미리 본다.
/// 숫자는 모두 공식 자료와 대조한 "예상"이고, 모르는 값은 0이 아니라 빈칸으로 둔다.
/// 세금·보험 화면을 연다(더보기, 근무·급여에서).
void openTaxPage(BuildContext context) => openPage<void>(context, (_) => const TaxPage());

class TaxPage extends ConsumerWidget {
  const TaxPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final overview = ref.watch(taxOverviewProvider);
    return Scaffold(
      appBar: AppBar(title: Text(tr('세금·보험'))),
      body: AsyncBody<TaxOverview>(
        value: overview,
        builder: (o) => LayoutBuilder(
          builder: (context, frame) => ListView(
            key: const PageStorageKey('tax'),
            padding: framePadding(frame.maxWidth, Frame.body, bottom: Space.xl),
            children: [
              Padding(
                padding: const EdgeInsets.only(bottom: Space.sm),
                child: Text(
                  tr('{year}년분 · 2026년 12월 6일 자료 기준', {'year': o.year}),
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
              _YearSwitch(year: o.year),
              const SizedBox(height: Space.m),
              _Hero(o),
              if (o.slips.hasOtsu) ...[
                const SizedBox(height: Space.m),
                StatusNote(
                  tone: Tone.warn,
                  icon: Icons.assignment_late_outlined,
                  title: tr('乙 명세서가 있어요'),
                  body: tr(
                    '둘째 직장 급여는 회사 연말정산에 들어가지 않아요. '
                    '다음 해 3월 15일까지 확정신고를 해야 할 수 있어요.',
                  ),
                ),
              ],
              const SizedBox(height: Space.m),
              RowCard(children: [_SettingsRow(o.settings)]),
              SectionTitle(
                tr('{year}년 급여명세서', {'year': o.year}),
                trailing: TextButton.icon(
                  key: const ValueKey('add-payslip'),
                  onPressed: () => openPage<void>(context, (_) => PayslipFormPage(year: o.year)),
                  icon: const Icon(Icons.add),
                  label: Text(tr('명세서'), semanticsLabel: tr('급여명세서 추가')),
                ),
              ),
              if (o.checks.isEmpty)
                EmptyState(
                  dense: true,
                  icon: Icons.receipt_long_outlined,
                  title: tr('아직 넣은 명세서가 없어요'),
                  body: tr('명세서에 있는 지급 총액, 사회보험료, 소득세 세 숫자만 있으면 돼요.'),
                )
              else
                RowCard(
                  children: [for (final (i, c) in o.checks.indexed) _SlipRow(c, divider: i < o.checks.length - 1)],
                ),
              // 어떻게 계산했는지는 접어 두고, 궁금할 때 펼친다.
              if (o.yearEnd.estimate case final e? when o.checks.isNotEmpty) ...[
                const SizedBox(height: Space.sm),
                _Breakdown(e),
              ],
              _ResidentTaxSection(o),
              _NhiSection(o),
              _PensionSection(o),
              SectionTitle(tr('한국에서 오는 돈')),
              StatusNote(
                icon: Icons.public,
                title: tr('알바 급여는 조세조약으로 면제되지 않아요'),
                body: tr(
                  '한일 조세조약 제20조는 생활비·학비로 일본 밖에서 보내 오는 돈에만 해당해요. '
                  '일본 회사가 주는 급여는 일반 규칙대로 세금이 붙어요. 앱은 조약 면제를 자동으로 넣지 않아요.',
                ),
              ),
              const SizedBox(height: Space.l),
              Builder(
                builder: (context) {
                  final rules = [
                    for (final area in [RuleArea.tax, RuleArea.insurance]) ...rulesIn(area),
                  ];
                  return Disclosure(
                    key: const ValueKey('tax-rules'),
                    toggleKey: const ValueKey('tax-rules-toggle'),
                    title: tr('계산 기준'),
                    subtitle: tr('어떤 규칙과 공식 자료로 계산했는지 볼 수 있어요'),
                    children: [for (final (i, rule) in rules.indexed) RuleRow(rule, divider: i < rules.length - 1)],
                  );
                },
              ),
              const SizedBox(height: Space.m),
              Text(
                tr(
                  '국세청·구청·일본연금기구 자료를 2026년 12월 6일에 직접 대조했어요. 세무사 검토는 받지 않았어요. '
                  '실제로 낼 금액은 원천징수표와 고지서가 기준이에요.',
                ),
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _YearSwitch extends ConsumerWidget {
  const _YearSwitch({required this.year});

  final int year;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return SegmentedButton<int>(
      segments: [
        for (final y in const [2026, 2027]) ButtonSegment(value: y, label: Text(tr('{year}년분', {'year': y}))),
      ],
      selected: {year},
      showSelectedIcon: false,
      onSelectionChanged: (s) => ref.read(taxYearProvider.notifier).set(s.first),
    );
  }
}

class _Hero extends StatelessWidget {
  const _Hero(this.o);

  final TaxOverview o;

  @override
  Widget build(BuildContext context) {
    final label = tr('{year}년 연말정산 예상', {'year': o.year});
    Widget setup() => Align(
      alignment: Alignment.centerLeft,
      child: AppButton(
        key: const ValueKey('tax-setup'),
        label: tr('기본 정보 넣기'),
        icon: Icons.badge_outlined,
        kind: AppButtonKind.tonal,
        onPressed: () => openTaxSettings(context),
      ),
    );
    final gap = o.yearEnd.gap;
    if (gap != null) {
      final (value, caption) = switch (gap) {
        TaxGap.residencyUnknown => (tr('거주 구분 필요'), tr('거주자인지 먼저 골라 주세요. 일본에 1년 이상 머물 예정이면 대부분 거주자예요.')),
        TaxGap.nonResident => (tr('연말정산 없음'), tr('비거주자는 급여에서 20.42%를 떼는 것으로 끝나요. 돌려받는 절차가 없어요.')),
        TaxGap.incomeTooHigh => (tr('계산 안 함'), tr('급여가 850만 엔을 넘으면 공제 방식이 달라져서 계산하지 않아요.')),
        _ => (tr('계산 안 함'), tr('{year}년분 세율표는 아직 넣지 않았어요. 2026년분을 골라 보세요.', {'year': o.year})),
      };
      return HeroCard(
        key: const ValueKey('tax-hero'),
        label: label,
        valueText: value,
        unitText: '',
        caption: caption,
        footer: gap == TaxGap.residencyUnknown ? setup() : null,
      );
    }
    final e = o.yearEnd.estimate!;
    if (o.checks.isEmpty) {
      return HeroCard(
        key: const ValueKey('tax-hero'),
        label: label,
        valueText: tr('명세서 없음'),
        unitText: '',
        caption: tr('급여명세서를 넣으면 돌려받을 돈이나 더 낼 돈을 계산해요.'),
      );
    }
    final diff = e.difference;
    return HeroCard(
      key: const ValueKey('tax-hero'),
      label: label,
      minor: diff,
      currency: Currency.jpy,
      unitText: diff > 0
          ? tr('엔 돌려받을 것 같아요')
          : diff < 0
          ? tr('엔 더 낼 것 같아요')
          : tr('엔 · 딱 맞아요'),
      caption: tr('올해 소득세 {annual} · 지금까지 뗀 세금 {withheld}', {
        'annual': _yen(e.annualTax),
        'withheld': _yen(o.slips.withheld),
      }),
    );
  }
}

class _SettingsRow extends StatelessWidget {
  const _SettingsRow(this.s);

  final AppSettings s;

  @override
  Widget build(BuildContext context) {
    final parts = [
      switch (s.residency) {
        Residency.resident => tr('거주자'),
        Residency.nonResident => tr('비거주자'),
        null => tr('거주 구분 모름'),
      },
      switch (s.isStudent) {
        true => tr('학생'),
        false => tr('학생 아님'),
        null => tr('학생 여부 모름'),
      },
      wardLabel(s.wardNowCode),
      if (s.age != null) tr('{age}세', {'age': s.age}),
    ];
    return RowItem(
      key: const ValueKey('tax-settings'),
      leading: const IconBadge(Icons.badge_outlined, size: 36),
      title: tr('기본 정보'),
      subtitle: parts.join(' · '),
      onTap: () => openTaxSettings(context),
      divider: false,
    );
  }
}

String wardLabel(String? code) {
  if (code == null) return tr('사는 곳 모름');
  if (code == 'other') return tr('23구 밖');
  final w = TokyoWard.byName(code);
  return w == null ? tr('사는 곳 모름') : wardName(w);
}

/// 구 이름: 한국어 화면은 "세타가야구(世田谷区)", 일본어는 한자만.
String wardName(TokyoWard w) => switch (currentLang) {
  Lang.ja => w.japanese,
  Lang.en => '${w.name[0].toUpperCase()}${w.name.substring(1)}',
  Lang.ko => '${_wardKo[w]!}(${w.japanese})',
};

// i18n-ok:begin 한국어 화면에서만 쓰는 구 이름
const _wardKo = {
  TokyoWard.chiyoda: '지요다구',
  TokyoWard.chuo: '주오구',
  TokyoWard.minato: '미나토구',
  TokyoWard.shinjuku: '신주쿠구',
  TokyoWard.bunkyo: '분쿄구',
  TokyoWard.taito: '다이토구',
  TokyoWard.sumida: '스미다구',
  TokyoWard.koto: '고토구',
  TokyoWard.shinagawa: '시나가와구',
  TokyoWard.meguro: '메구로구',
  TokyoWard.ota: '오타구',
  TokyoWard.setagaya: '세타가야구',
  TokyoWard.shibuya: '시부야구',
  TokyoWard.nakano: '나카노구',
  TokyoWard.suginami: '스기나미구',
  TokyoWard.toshima: '도시마구',
  TokyoWard.kita: '기타구',
  TokyoWard.arakawa: '아라카와구',
  TokyoWard.itabashi: '이타바시구',
  TokyoWard.nerima: '네리마구',
  TokyoWard.adachi: '아다치구',
  TokyoWard.katsushika: '가쓰시카구',
  TokyoWard.edogawa: '에도가와구',
};
// i18n-ok:end

class _SlipRow extends ConsumerWidget {
  const _SlipRow(this.c, {this.divider = true});

  final SlipCheck c;
  final bool divider;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = c.slip;
    final kind = switch (p.kind) {
      PayKind.monthly => tr('월급'),
      PayKind.daily => tr('일급'),
      PayKind.bonus => tr('상여'),
    };
    final diff = c.difference;
    final chip = switch (diff) {
      null => StatusChip(_gapShort(c.expected.gap), tone: Tone.off),
      0 => StatusChip(tr('표와 같음'), tone: Tone.ok, icon: Icons.check),
      final d when d > 0 => StatusChip(tr('{n} 더 뗌', {'n': _yen(d)}), tone: Tone.warn),
      final d => StatusChip(tr('{n} 덜 뗌', {'n': _yen(-d)}), tone: Tone.warn),
    };
    return RowItem(
      key: ValueKey('payslip-${p.payDate.toIso()}'),
      title: '${fmtDate(p.payDate)} · $kind · ${p.column == WithholdingColumn.kou ? '甲' : '乙'}',
      subtitle: tr('지급 {gross} · 보험료 {si} · 소득세 {tax}', {
        'gross': _yen(p.gross),
        'si': _yen(p.socialInsurance),
        'tax': _yen(p.withheld),
      }),
      trailing: chip,
      onTap: () => _showSlip(context, ref),
      divider: divider,
    );
  }

  void _showSlip(BuildContext context, WidgetRef ref) {
    final v = c.expected.value;
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheet) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(Space.side, 0, Space.side, Space.l),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(fmtDate(c.slip.payDate), style: Theme.of(sheet).textTheme.titleLarge),
              const SizedBox(height: Space.s),
              Text(
                v == null
                    ? _gapLong(c.expected.gap)
                    : tr('{table} 기준으로 이 달 소득세는 {amount}예요. 명세서에는 {actual}이 찍혀 있어요.', {
                        'table': v.table.id,
                        'amount': _yen(v.amount),
                        'actual': _yen(c.slip.withheld),
                      }),
              ),
              const SizedBox(height: Space.m),
              AppButton(
                key: const ValueKey('payslip-delete'),
                label: tr('이 명세서 지우기'),
                icon: Icons.delete_outline,
                kind: AppButtonKind.neutral,
                expand: true,
                onPressed: () async {
                  await ref.read(taxRepoProvider).deletePayslip(c.slip.id);
                  ref.read(dataVersionProvider.notifier).bump();
                  if (sheet.mounted) Navigator.of(sheet).pop();
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}

String _gapShort(TaxGap? gap) => switch (gap) {
  TaxGap.residencyUnknown => tr('거주 구분 필요'),
  TaxGap.tableNotInstalled => tr('표 없음'),
  TaxGap.overTableRange => tr('표 범위 밖'),
  TaxGap.yearNotSupported => tr('이 해 표 없음'),
  _ => tr('계산 안 함'),
};

String _gapLong(TaxGap? gap) => switch (gap) {
  TaxGap.residencyUnknown => tr('거주 구분을 고르면 표와 맞는지 확인해 줘요.'),
  TaxGap.tableNotInstalled => tr('일급·상여 세액표는 아직 넣지 않았어요. 명세서 금액은 연말정산 계산에 그대로 써요.'),
  TaxGap.overTableRange => tr('사회보험료를 뺀 금액이 74만 엔을 넘으면 계산식이 달라서 확인하지 않아요.'),
  TaxGap.yearNotSupported => tr('이 해의 세액표는 아직 넣지 않았어요.'),
  _ => tr('이 명세서는 계산하지 않았어요.'),
};

class _Breakdown extends StatelessWidget {
  const _Breakdown(this.e);

  final YearEndEstimate e;

  @override
  Widget build(BuildContext context) {
    final lines = <(String, int, bool, String?)>[
      (tr('급여 합계'), e.input.grossSalary, false, null),
      (tr('급여소득(급여소득공제 뒤)'), e.salaryIncome, false, null),
      (tr('사회보험료공제'), e.input.socialInsurance, true, null),
      (tr('기초공제'), e.basicDeduction, true, null),
      if (e.studentDeduction > 0) (tr('근로학생공제'), e.studentDeduction, true, null),
      if (e.input.otherDeductions > 0) (tr('그 밖의 공제'), e.input.otherDeductions, true, null),
      (tr('과세소득(1,000엔 미만 버림)'), e.taxableIncome, false, null),
      (tr('올해 소득세'), e.annualTax, false, tr('세율표 금액 × 102.1%, 100엔 미만 버림')),
    ];
    return Disclosure(
      key: const ValueKey('tax-breakdown'),
      toggleKey: const ValueKey('tax-breakdown-toggle'),
      title: tr('계산 내역'),
      subtitle: tr('급여에서 공제를 빼고 세금을 구한 과정이에요'),
      children: [
        for (final (i, (title, value, minus, note)) in lines.indexed)
          RowItem(
            title: title,
            subtitle: note,
            trailing: Text('${minus ? '−' : ''}${_yen(value)}', style: numberStyle),
            divider: i < lines.length - 1,
          ),
      ],
    );
  }
}

class _ResidentTaxSection extends StatelessWidget {
  const _ResidentTaxSection(this.o);

  final TaxOverview o;

  @override
  Widget build(BuildContext context) {
    final fy = o.year + 1;
    final title = tr('{fy}년도 주민세(내년 6월부터)', {'fy': fy});
    final r = o.residentTax;
    final e = r.estimate;
    if (e == null) {
      final body = switch (r.gap) {
        TaxGap.municipalityNotSupported when o.settings.wardNextJan1Code == null => tr(
          '기본 정보에서 내년 1월 1일에 살 곳을 고르면 계산해요.',
        ),
        TaxGap.municipalityNotSupported => tr('도쿄 23구만 계산해요. 다른 곳은 6월에 오는 고지서 금액을 가계부에 넣어 주세요.'),
        TaxGap.nonResident => tr('비거주자는 계산하지 않아요.'),
        TaxGap.residencyUnknown => tr('거주 구분을 고르면 계산해요.'),
        TaxGap.incomeTooHigh => tr('급여가 850만 엔을 넘으면 계산하지 않아요.'),
        _ => tr('{fy}년도 주민세는 아직 계산하지 않아요.', {'fy': fy}),
      };
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SectionTitle(title),
          StatusNote(key: const ValueKey('resident-tax'), title: tr('계산 안 함'), body: body),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionTitle(title),
        InfoCard(
          key: const ValueKey('resident-tax'),
          title: tr('1년 합계 예상'),
          value: Text(e.exempt ? tr('0엔(비과세)') : _yen(e.total), style: numberStyle),
          caption: e.exempt
              ? tr('합계소득이 45만 엔 이하라 주민세가 없어요.')
              : tr('구민세 {ward} · 도민세 {metro} · 삼림환경세 {forest}. 보통 6월부터 나눠 내요.', {
                  'ward': _yen(e.wardTotal),
                  'metro': _yen(e.metroTotal),
                  'forest': _yen(e.forestTax),
                }),
        ),
      ],
    );
  }
}

class _NhiSection extends StatelessWidget {
  const _NhiSection(this.o);

  final TaxOverview o;

  @override
  Widget build(BuildContext context) {
    final title = tr('{fy}년도 국민건강보험료', {'fy': o.nhiFiscalYear});
    final e = o.nhi.estimate;
    final note = tr('회사 건강보험에 들어 있으면 국민건강보험료는 내지 않아요.');
    if (e == null) {
      final body = switch (o.nhi.gap) {
        TaxGap.missingInput => tr('나이와 작년 급여 합계를 넣으면 계산해요.'),
        TaxGap.municipalityNotSupported when o.settings.wardNowCode == null => tr('기본 정보에서 사는 곳, 나이, 작년 급여를 넣으면 계산해요.'),
        TaxGap.municipalityNotSupported => tr('세타가야구만 계산해요. 다른 곳은 고지서 금액을 가계부에 넣어 주세요.'),
        _ => tr('이 연도는 아직 계산하지 않아요.'),
      };
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SectionTitle(title),
          StatusNote(key: const ValueKey('nhi'), title: tr('계산 안 함'), body: '$body $note'),
        ],
      );
    }
    final reduction = e.reduction == NhiReduction.none ? tr('경감 없음') : tr('균등할 {p}% 경감', {'p': e.reduction.percent});
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionTitle(title),
        InfoCard(
          key: const ValueKey('nhi'),
          title: tr('세타가야구 1년분 예상'),
          value: Text(_yen(e.total), style: numberStyle),
          caption: tr('의료 {m} · 지원금 {s} · 개호 {c} · 어린이 지원 {k} · {r}. 원 단위까지 계산해서 고지서와 끝자리가 다를 수 있어요.', {
            'm': _yen(e.medical.total),
            's': _yen(e.support.total),
            'c': _yen(e.care.total),
            'k': _yen(e.child.total),
            'r': reduction,
          }),
        ),
        Padding(
          padding: const EdgeInsets.only(top: Space.s),
          child: Text(note, style: Theme.of(context).textTheme.bodySmall),
        ),
      ],
    );
  }
}

class _PensionSection extends StatelessWidget {
  const _PensionSection(this.o);

  final TaxOverview o;

  @override
  Widget build(BuildContext context) {
    final p = o.pension;
    final age = o.settings.age;
    final Widget body;
    if (age != null && (age < 20 || age >= 60)) {
      body = StatusNote(key: const ValueKey('pension'), title: tr('국민연금 대상 아님'), body: tr('국민연금은 20살부터 59살까지 내요.'));
    } else if (p == null) {
      body = StatusNote(key: const ValueKey('pension'), title: tr('계산 안 함'), body: tr('2026년 4월~2027년 3월분 보험료만 넣었어요.'));
    } else if (p.deferred) {
      body = InfoCard(
        key: const ValueKey('pension'),
        title: tr('이번 달 낼 돈'),
        value: Text(_yen(0), style: numberStyle),
        caption: tr('학생납부특례로 미뤄 둔 달이에요(원래 {n}). 면제가 아니라 유예라서 10년 안에 나중에 낼 수 있어요.', {'n': _yen(p.premium)}),
      );
    } else {
      final ok = o.pensionIncomeOk;
      body = InfoCard(
        key: const ValueKey('pension'),
        title: tr('이번 달 낼 돈'),
        value: Text(_yen(p.dueNow), style: numberStyle),
        caption: (o.settings.isStudent ?? false) && ok == true
            ? tr('작년 소득이 128만 엔 이하라 학생납부특례를 신청할 수 있어요. 구청이나 연금사무소에서 신청해요.')
            : tr('2026년 4월~2027년 3월분 월 보험료예요.'),
      );
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [SectionTitle(tr('국민연금')), body]);
  }
}

class RuleRow extends StatelessWidget {
  const RuleRow(this.rule, {super.key, this.divider = true});

  final RuleInfo rule;
  final bool divider;

  @override
  Widget build(BuildContext context) {
    return RowItem(
      key: ValueKey('rule-${rule.id}'),
      title: '${rule.id} ${rule.title}',
      subtitle: rule.enabled ? tr('자료 확인 {date}', {'date': rule.checkedOn ?? '-'}) : tr('자료를 다 확인하지 못해 계산하지 않아요'),
      trailing: StatusChip(
        rule.enabled ? tr('예상') : tr('꺼짐'),
        tone: rule.enabled ? Tone.ok : Tone.off,
        icon: rule.enabled ? Icons.check : Icons.toggle_off_outlined,
      ),
      onTap: () => showRuleSources(context, rule),
      divider: divider,
    );
  }
}

/// 규칙의 범위와 출처(기관·문서·주소)를 보여 준다. 주소는 길게 눌러 복사.
void showRuleSources(BuildContext context, RuleInfo rule) {
  showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (sheet) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(Space.side, 0, Space.side, Space.l),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('${rule.id} ${rule.title}', style: Theme.of(sheet).textTheme.titleLarge),
            const SizedBox(height: Space.s),
            if (rule.scope.isNotEmpty) Text(rule.scope),
            const SizedBox(height: Space.m),
            if (rule.sources.isEmpty) Text(tr('아직 확인한 공식 자료가 없어요.')),
            for (final s in rule.sources)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text('${s.publisher} · ${s.title}'),
                subtitle: Text('${s.url}\n${tr('확인 {date}', {'date': s.checkedOn})}'),
                isThreeLine: true,
                trailing: IconButton(
                  tooltip: tr('주소 복사'),
                  icon: const Icon(Icons.copy),
                  onPressed: () {
                    Clipboard.setData(ClipboardData(text: s.url));
                    showMessage(sheet, tr('주소를 복사했어요'));
                  },
                ),
              ),
          ],
        ),
      ),
    ),
  );
}

void openTaxSettings(BuildContext context) => openPage<void>(context, (_) => const TaxSettingsPage());
