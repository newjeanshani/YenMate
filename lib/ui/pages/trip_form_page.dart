import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/database.dart';
import '../../data/settings_repository.dart';
import '../../domain/local_date.dart';
import '../../domain/money.dart';
import '../../domain/rational.dart';
import '../../domain/travel.dart';
import '../../state/providers.dart';
import '../i18n.dart';
import '../widgets/common.dart';
import '../widgets/fields.dart';

/// 여행 만들기·고치기. 새로 만들면 그 여행을 지금 여행으로 정하고 여행자 모드로 바꾼다.
class TripFormPage extends ConsumerStatefulWidget {
  const TripFormPage({super.key, this.trip});

  final Trip? trip;

  @override
  ConsumerState<TripFormPage> createState() => _TripFormPageState();
}

class _TripFormPageState extends ConsumerState<TripFormPage> {
  final String _key = newId();
  late final _title = TextEditingController(text: widget.trip?.title ?? tr('일본 여행'));
  late final _budget = TextEditingController(
    text: widget.trip?.budgetJpy == null ? '' : formatNumber(widget.trip!.budgetJpy!, Currency.jpy),
  );
  late LocalDate _start = widget.trip?.start ?? ref.read(todayProvider);
  late LocalDate _end = widget.trip?.end ?? ref.read(todayProvider).addDays(4);
  List<String> _errors = const [];
  bool _busy = false;

  @override
  void dispose() {
    _title.dispose();
    _budget.dispose();
    super.dispose();
  }

  int? get _budgetValue => _budget.text.trim().isEmpty ? null : parseAmountInput(_budget.text, Currency.jpy).minor;

  Future<void> _save() async {
    final budgetText = _budget.text.trim();
    final parsed = budgetText.isEmpty ? null : parseAmountInput(budgetText, Currency.jpy);
    if (parsed != null && !parsed.isOk) return setState(() => _errors = [parsed.error!]);
    setState(() => _busy = true);
    final repo = ref.read(tripRepoProvider);
    List<String> errors;
    if (widget.trip == null) {
      final (trip, e) = await repo.addTrip(
        title: _title.text,
        start: _start,
        end: _end,
        budgetJpy: parsed?.minor,
        key: _key,
      );
      errors = e;
      if (trip != null) {
        await ref.read(settingsRepoProvider).setAll({
          SettingKey.activeTrip: trip.id,
          SettingKey.mode: AppMode.traveler.name,
        });
      }
    } else {
      errors = await repo.updateTrip(
        Trip(id: widget.trip!.id, title: _title.text, start: _start, end: _end, budgetJpy: parsed?.minor),
      );
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _errors = errors;
    });
    if (errors.isNotEmpty) return;
    ref.read(dataVersionProvider.notifier).bump();
    Navigator.of(context).pop();
  }

  Future<void> _archive() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: Text(tr('이 여행을 보관할까요?')),
        content: Text(tr('여행 목록에서만 빠지고 가계부 기록은 그대로 남아요.')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: Text(tr('닫기'))),
          FilledButton(onPressed: () => Navigator.pop(d, true), child: Text(tr('보관'))),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    await ref.read(tripRepoProvider).archiveTrip(widget.trip!.id);
    await ref.read(settingsRepoProvider).set(SettingKey.activeTrip, null);
    ref.read(dataVersionProvider.notifier).bump();
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final rate = ref.watch(fxViewProvider).value?.latest?.per100;
    final budget = _budgetValue;
    final nights = _end.daysSince(_start);
    return FormScaffold(
      title: widget.trip == null ? tr('여행 만들기') : tr('여행 정보'),
      bottom: SaveButton(key: const ValueKey('trip-save'), label: tr('저장'), busy: _busy, onPressed: _save),
      children: [
        TextField(
          key: const ValueKey('trip-title'),
          controller: _title,
          maxLength: 40,
          decoration: InputDecoration(labelText: tr('여행 이름')),
        ),
        DateField(
          label: tr('출발일(일본 도착)'),
          value: _start,
          onChanged: (d) => setState(() {
            _start = d;
            if (_end.isBefore(d)) _end = d;
          }),
        ),
        DateField(label: tr('돌아오는 날(일본 출국)'), value: _end, first: _start, onChanged: (d) => setState(() => _end = d)),
        if (nights >= 0)
          Text(
            nights == 0 ? tr('당일치기') : tr('{n}박 {d}일', {'n': nights, 'd': nights + 1}),
            style: Theme.of(context).textTheme.bodySmall,
          ),
        AmountField(
          fieldKey: const ValueKey('trip-budget'),
          controller: _budget,
          currency: Currency.jpy,
          label: tr('일본에서 쓸 예산(선택)'),
          helperText: budget != null && rate != null
              ? tr('지금 기준환율로 약 {krw}원', {
                  'krw': formatNumber(
                    (Rational.fromInt(budget) * rate / Rational.fromInt(100)).roundHalfAwayFromZero().toInt(),
                    Currency.krw,
                  ),
                })
              : tr('항공권·미리 낸 숙소비는 빼고, 일본에서 쓸 돈만 넣어요.'),
          onChanged: (_) => setState(() {}),
        ),
        if (_errors.isNotEmpty)
          StatusNote(
            tone: Tone.warn,
            icon: Icons.error_outline,
            title: tr('다시 확인해 주세요'),
            body: _errors.map(tr).join('\n'),
          ),
        if (widget.trip != null)
          TextButton(key: const ValueKey('trip-archive'), onPressed: _archive, child: Text(tr('이 여행 보관하기'))),
      ],
    );
  }
}
