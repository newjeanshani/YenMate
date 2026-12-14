import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/settings_repository.dart';
import '../../domain/money.dart';
import '../../domain/tax/jp_tax.dart';
import '../../state/providers.dart';
import '../i18n.dart';
import '../widgets/common.dart';
import '../widgets/fields.dart';
import 'tax_page.dart';

/// 세금 계산에 쓰는 기본 정보. 고르지 않은 항목은 "모름"으로 남겨 숫자를 만들지 않는다.
class TaxSettingsPage extends ConsumerStatefulWidget {
  const TaxSettingsPage({super.key});

  @override
  ConsumerState<TaxSettingsPage> createState() => _TaxSettingsPageState();
}

class _TaxSettingsPageState extends ConsumerState<TaxSettingsPage> {
  bool _loaded = false;
  bool _busy = false;
  String _residency = '';
  String _student = '';
  String _wardNow = '';
  String _wardNext = '';
  bool _deferral = false;
  final _age = TextEditingController();
  final _prevGross = TextEditingController();
  final _nonLabor = TextEditingController();
  final _selfPaid = TextEditingController();

  @override
  void dispose() {
    for (final c in [_age, _prevGross, _nonLabor, _selfPaid]) {
      c.dispose();
    }
    super.dispose();
  }

  void _load(AppSettings s) {
    _residency = s[SettingKey.residency] ?? '';
    _student = s[SettingKey.student] ?? '';
    _wardNow = s[SettingKey.wardNow] ?? '';
    _wardNext = s[SettingKey.wardNextJan1] ?? '';
    _deferral = s.pensionDeferral;
    _age.text = s.age?.toString() ?? '';
    String amount(int? v) => v == null ? '' : formatNumber(v, Currency.jpy);
    _prevGross.text = amount(s.previousGross);
    _nonLabor.text = amount(s.nonLaborIncome == 0 ? null : s.nonLaborIncome);
    _selfPaid.text = amount(int.tryParse(s['tax.self_paid_si'] ?? ''));
    _loaded = true;
  }

  String? _num(TextEditingController c) {
    final v = int.tryParse(c.text.replaceAll(RegExp(r'[^0-9]'), ''));
    return v?.toString();
  }

  Future<void> _save() async {
    setState(() => _busy = true);
    String? orNull(String v) => v.isEmpty ? null : v;
    await ref.read(settingsRepoProvider).setAll({
      SettingKey.residency: orNull(_residency),
      SettingKey.student: orNull(_student),
      SettingKey.wardNow: orNull(_wardNow),
      SettingKey.wardNextJan1: orNull(_wardNext),
      SettingKey.age: _num(_age),
      SettingKey.previousGross: _num(_prevGross),
      SettingKey.nonLaborIncome: _num(_nonLabor),
      'tax.self_paid_si': _num(_selfPaid),
      SettingKey.pensionDeferral: _deferral ? 'true' : null,
    });
    if (!mounted) return;
    ref.read(dataVersionProvider.notifier).bump();
    Navigator.of(context).pop();
    showMessage(context, tr('저장했어요'));
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(settingsProvider).value;
    if (s != null && !_loaded) _load(s);
    final wards = [for (final w in TokyoWard.values) (w.name, wardName(w)), ('other', tr('23구 밖'))];
    return FormScaffold(
      title: tr('기본 정보'),
      bottom: SaveButton(key: const ValueKey('tax-settings-save'), label: tr('저장'), busy: _busy, onPressed: _save),
      children: [
        Picker<String>(
          label: tr('거주 구분'),
          value: _residency,
          items: [('', tr('모름')), ('resident', tr('거주자')), ('nonResident', tr('비거주자'))],
          helperText: tr('일본에 1년 이상 머물 예정이면 대부분 거주자예요. 잘 모르겠으면 학교나 세무서에 물어보세요.'),
          onChanged: (v) => setState(() => _residency = v ?? ''),
        ),
        Picker<String>(
          label: tr('학생인가요'),
          value: _student,
          items: [('', tr('모름')), ('true', tr('학생')), ('false', tr('학생 아님'))],
          helperText: tr('대학·전문학교·일본어학교 등에 다니면 근로학생공제를 받을 수 있어요.'),
          onChanged: (v) => setState(() => _student = v ?? ''),
        ),
        Picker<String>(
          label: tr('지금 사는 곳'),
          value: _wardNow,
          items: [('', tr('모름')), ...wards],
          helperText: tr('국민건강보험료는 지금 사는 곳 기준이에요.'),
          onChanged: (v) => setState(() => _wardNow = v ?? ''),
        ),
        Picker<String>(
          label: tr('내년 1월 1일에 살 곳'),
          value: _wardNext,
          items: [('', tr('지금과 같음')), ...wards],
          helperText: tr('주민세는 1월 1일에 살던 곳에 내요.'),
          onChanged: (v) => setState(() => _wardNext = v ?? ''),
        ),
        TextField(
          controller: _age,
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          decoration: InputDecoration(labelText: tr('나이')),
        ),
        AmountField(
          controller: _prevGross,
          currency: Currency.jpy,
          label: tr('작년 급여 합계'),
          helperText: tr('국민건강보험료와 학생납부특례 판단에 써요.'),
        ),
        AmountField(controller: _nonLabor, currency: Currency.jpy, label: tr('올해 급여 말고 다른 소득')),
        AmountField(
          controller: _selfPaid,
          currency: Currency.jpy,
          label: tr('올해 직접 낸 국민건강보험료·국민연금'),
          helperText: tr('사회보험료공제에 더해요.'),
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(tr('국민연금 학생납부특례 승인됨')),
          value: _deferral,
          onChanged: (v) => setState(() => _deferral = v),
        ),
      ],
    );
  }
}
