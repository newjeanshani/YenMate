import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/database.dart';
import '../../data/ledger_repository.dart';
import '../../domain/local_date.dart';
import '../../domain/money.dart';
import '../../domain/tax/jp_tax.dart';
import '../../state/providers.dart';
import '../i18n.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/fields.dart';

/// 급여명세서 한 장 입력. 가계부와 따로 저장하고 세금 계산에만 쓴다.
class PayslipFormPage extends ConsumerStatefulWidget {
  const PayslipFormPage({super.key, required this.year});

  final int year;

  @override
  ConsumerState<PayslipFormPage> createState() => _PayslipFormPageState();
}

class _PayslipFormPageState extends ConsumerState<PayslipFormPage> {
  final _key = newId();
  LocalDate? _date;
  PayKind _kind = PayKind.monthly;
  WithholdingColumn _column = WithholdingColumn.kou;
  String _jobId = '';
  final _gross = TextEditingController();
  final _si = TextEditingController();
  final _tax = TextEditingController();
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    for (final c in [_gross, _si, _tax]) {
      c.dispose();
    }
    super.dispose();
  }

  int _v(TextEditingController c) => int.tryParse(c.text.replaceAll(RegExp(r'[^0-9]'), '')) ?? 0;

  Future<void> _save() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    final r = await ref
        .read(taxRepoProvider)
        .addPayslip(
          payDate: _date!,
          kind: _kind,
          column: _column,
          gross: _v(_gross),
          socialInsurance: _v(_si),
          withheld: _v(_tax),
          jobId: _jobId.isEmpty ? null : _jobId,
          key: _key,
        );
    if (!mounted) return;
    setState(() => _busy = false);
    switch (r) {
      case Posted():
        ref.read(dataVersionProvider.notifier).bump();
        Navigator.of(context).pop();
        showMessage(context, tr('명세서를 저장했어요'));
      case PostInvalid(:final errors):
        setState(() => _error = errors.map(tr).join('\n'));
      case PostConflict(:final message):
        setState(() => _error = message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final today = ref.watch(todayProvider);
    _date ??= today.year == widget.year ? today : LocalDate(widget.year, 1, 25);
    final settings = ref.watch(settingsProvider).value;
    final jobs = ref.watch(jobsProvider).value ?? const [];
    final gross = _v(_gross);
    final preview = gross <= 0
        ? null
        : expectedWithholding(
            residency: settings?.residency,
            kind: _kind,
            payDate: _date!,
            gross: gross,
            socialInsurance: _v(_si),
            column: _column,
          );
    return FormScaffold(
      title: tr('급여명세서 추가'),
      bottom: SaveButton(key: const ValueKey('payslip-save'), label: tr('저장'), busy: _busy, onPressed: _save),
      children: [
        DateField(label: tr('지급일'), value: _date!, today: today, onChanged: (d) => setState(() => _date = d)),
        if (jobs.isNotEmpty)
          Picker<String>(
            label: tr('근무처(선택)'),
            value: _jobId,
            items: [('', tr('선택 안 함')), for (final j in jobs) (j.id, j.name)],
            onChanged: (v) => setState(() => _jobId = v ?? ''),
          ),
        SegmentedButton<PayKind>(
          segments: [
            ButtonSegment(value: PayKind.monthly, label: Text(tr('월급'))),
            ButtonSegment(value: PayKind.daily, label: Text(tr('일급'))),
            ButtonSegment(value: PayKind.bonus, label: Text(tr('상여'))),
          ],
          selected: {_kind},
          showSelectedIcon: false,
          onSelectionChanged: (s) => setState(() => _kind = s.first),
        ),
        SegmentedButton<WithholdingColumn>(
          segments: [
            ButtonSegment(value: WithholdingColumn.kou, label: Text(tr('甲 주된 직장'))),
            ButtonSegment(value: WithholdingColumn.otsu, label: Text(tr('乙 둘째 직장'))),
          ],
          selected: {_column},
          showSelectedIcon: false,
          onSelectionChanged: (s) => setState(() => _column = s.first),
        ),
        Text(tr('회사에 扶養控除等申告書를 냈으면 甲이에요. 명세서에 乙이라고 적혀 있으면 乙을 골라 주세요.'), style: Theme.of(context).textTheme.bodySmall),
        AmountField(
          fieldKey: const ValueKey('payslip-gross'),
          controller: _gross,
          currency: Currency.jpy,
          label: tr('지급 총액'),
          helperText: tr('교통비처럼 세금이 붙지 않는 수당은 빼고 넣어 주세요.'),
          onChanged: (_) => setState(() {}),
        ),
        AmountField(
          fieldKey: const ValueKey('payslip-si'),
          controller: _si,
          currency: Currency.jpy,
          label: tr('사회보험료 합계'),
          helperText: tr('건강보험·후생연금·고용보험을 더한 금액이에요. 없으면 비워 두세요.'),
          onChanged: (_) => setState(() {}),
        ),
        AmountField(
          fieldKey: const ValueKey('payslip-tax'),
          controller: _tax,
          currency: Currency.jpy,
          label: tr('소득세'),
          onChanged: (_) => setState(() {}),
        ),
        if (preview?.value case final v?)
          StatusNote(
            key: const ValueKey('payslip-preview'),
            tone: v.amount == _v(_tax) ? Tone.ok : Tone.warn,
            icon: Icons.calculate_outlined,
            title: tr('표대로면 소득세 {n}', {'n': formatMoney(v.amount, Currency.jpy)}),
            body: tr('{table} 기준이에요.', {'table': v.table.id}),
          )
        else if (preview != null)
          StatusNote(
            key: const ValueKey('payslip-preview'),
            icon: Icons.info_outline,
            title: tr('표와 비교하지 않아요'),
            body: preview.gap == TaxGap.residencyUnknown
                ? tr('기본 정보에서 거주 구분을 고르면 비교해요.')
                : tr('일급·상여나 74만 엔이 넘는 달은 비교하지 않아요. 금액은 연말정산 계산에 그대로 써요.'),
          ),
        if (_error != null)
          StatusNote(tone: Tone.warn, icon: Icons.error_outline, title: tr('저장하지 못했어요'), body: _error),
        const SizedBox(height: Space.s),
      ],
    );
  }
}
