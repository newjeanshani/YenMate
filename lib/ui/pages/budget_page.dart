import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/settings_repository.dart';
import '../../domain/ledger.dart';
import '../../domain/money.dart';
import '../../domain/report.dart';
import '../../domain/rational.dart';
import '../../i18n/i18n.dart';
import '../../state/providers.dart';
import '../layout.dart';
import '../theme.dart';
import '../widgets/category_icons.dart';
import '../widgets/charts.dart';
import '../widgets/common.dart';
import '../widgets/fields.dart';
import '../widgets/detail_pane.dart';

void openBudgetPage(BuildContext context) => openPage<void>(context, (_) => const BudgetPage());

/// 분류별 월 예산. 예산은 기록이 아니라 기준이라 언제든 고치거나 지울 수 있다.
class BudgetPage extends ConsumerWidget {
  const BudgetPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final budgets = ref.watch(budgetsProvider);
    final report = ref.watch(reportProvider(ReportRange.thisMonth)).value;
    final traveler = ref.watch(settingsProvider).value?.mode == AppMode.traveler;
    final hidden = ref.watch(hideAmountsProvider);
    final categories = traveler ? Category.travelExpenses : Category.expenses;
    final textTheme = Theme.of(context).textTheme;
    final colors = context.colors;
    return Scaffold(
      appBar: AppBar(title: Text(tr('월 예산'))),
      body: AsyncBody<Map<Category, int>>(
        value: budgets,
        builder: (b) {
          final total = b.values.fold(0, (s, v) => s + v);
          return LayoutBuilder(
            builder: (context, frame) => ListView(
              padding: framePadding(frame.maxWidth, Frame.body, bottom: Space.xl),
              children: [
                Text(tr('분류마다 한 달에 쓸 돈을 정해 두면 가계부와 보고서에서 얼마나 썼는지 보여 줘요. 엔화 지출만 세요.'), style: textTheme.bodyMedium),
                const SizedBox(height: Space.m),
                InfoCard(
                  title: tr('한 달 예산 합계'),
                  value: b.isEmpty ? Text(tr('아직 없어요')) : Money(total, Currency.jpy),
                  caption: report == null || b.isEmpty
                      ? null
                      : tr('이번 달 예산 잡은 분류에서 {spent} 썼어요', {
                          'spent': hidden
                              ? tr('숨김')
                              : formatMoney(b.keys.fold(0, (s, c) => s + (report.expenses[c] ?? 0)), Currency.jpy),
                        }),
                ),
                SectionTitle(tr('분류별')),
                RowCard(
                  children: [
                    for (final (i, c) in categories.indexed)
                      RowItem(
                        key: ValueKey('budget-${c.code}'),
                        leading: IconBadge(categoryIcon(c), size: 36),
                        title: c.label,
                        subtitle: tr('이번 달 {spent} 씀', {
                          'spent': hidden ? tr('숨김') : formatMoney(report?.expenses[c] ?? 0, Currency.jpy),
                        }),
                        trailing: b[c] == null
                            ? Text(
                                tr('정하기'),
                                style: textTheme.bodyMedium?.copyWith(color: colors.brand, fontWeight: FontWeight.w600),
                              )
                            : Money(b[c]!, Currency.jpy),
                        onTap: () => _edit(context, ref, c, b[c]),
                        divider: i < categories.length - 1,
                      ),
                  ],
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Future<void> _edit(BuildContext context, WidgetRef ref, Category category, int? current) async {
    final result = await showDialog<_BudgetEdit>(
      context: context,
      builder: (_) => _BudgetDialog(category: category, current: current),
    );
    if (result == null) return;
    final error = await ref.read(budgetRepoProvider).setBudget(category, result.limit);
    ref.read(dataVersionProvider.notifier).bump();
    if (!context.mounted) return;
    showMessage(
      context,
      error ??
          (result.limit == null
              ? tr('{category} 예산을 지웠어요', {'category': category.label})
              : tr('{category} 예산을 {amount}으로 정했어요', {
                  'category': category.label,
                  'amount': formatMoney(result.limit!, Currency.jpy),
                })),
    );
  }
}

class _BudgetEdit {
  const _BudgetEdit(this.limit);

  final int? limit;
}

class _BudgetDialog extends StatefulWidget {
  const _BudgetDialog({required this.category, required this.current});

  final Category category;
  final int? current;

  @override
  State<_BudgetDialog> createState() => _BudgetDialogState();
}

class _BudgetDialogState extends State<_BudgetDialog> {
  late final _amount = TextEditingController(
    text: widget.current == null ? '' : formatNumber(widget.current!, Currency.jpy),
  );
  String? _error;

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  void _save() {
    final parsed = parseAmountInput(_amount.text, Currency.jpy);
    if (!parsed.isOk) return setState(() => _error = parsed.error);
    Navigator.of(context).pop(_BudgetEdit(parsed.minor));
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(tr('{category} 한 달 예산', {'category': widget.category.label})),
      content: AmountField(
        fieldKey: const ValueKey('budget-amount'),
        controller: _amount,
        currency: Currency.jpy,
        autofocus: true,
        errorText: _error,
      ),
      actions: [
        if (widget.current != null)
          TextButton(
            key: const ValueKey('budget-clear'),
            onPressed: () => Navigator.of(context).pop(const _BudgetEdit(null)),
            child: Text(tr('예산 지우기')),
          ),
        TextButton(onPressed: () => Navigator.of(context).pop(), child: Text(tr('닫기'))),
        FilledButton(key: const ValueKey('budget-save'), onPressed: _save, child: Text(tr('저장'))),
      ],
    );
  }
}

/// 예산 한 줄: 분류, 쓴 돈 / 예산, 막대, 남은 돈 또는 넘은 돈(넘으면 아이콘과 글자로도 알린다).
class BudgetRow extends StatelessWidget {
  const BudgetRow({super.key, required this.category, required this.spent, required this.limit, this.hidden = false});

  final Category category;
  final int spent;
  final int limit;
  final bool hidden;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    String money(int v) => hidden ? tr('숨김') : formatMoney(v, Currency.jpy);
    final over = spent > limit;
    final near = !over && limit > 0 && spent * 10 >= limit * 8;
    final status = over
        ? tr('{amount} 넘었어요', {'amount': money(spent - limit)})
        : tr('{amount} 남았어요', {'amount': money(limit - spent)});
    return Semantics(
      container: true,
      label: '${category.label}, ${money(spent)} / ${money(limit)}, $status',
      child: ExcludeSemantics(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(category.label, style: textTheme.bodyLarge?.copyWith(fontWeight: FontWeight.w600)),
                  ),
                  Text('${money(spent)} / ${money(limit)}', style: textTheme.bodyMedium?.merge(numberStyle)),
                ],
              ),
              const SizedBox(height: 6),
              MeterBar(value: spent, limit: limit),
              const SizedBox(height: 6),
              Align(
                alignment: Alignment.centerLeft,
                child: over
                    ? StatusChip(status, tone: Tone.danger, icon: Icons.warning_amber_rounded)
                    : near
                    ? StatusChip(
                        tr('{percent} 썼어요 · {left}', {
                          'percent': formatPercent(Rational.of(spent, limit)),
                          'left': status,
                        }),
                        tone: Tone.warn,
                        icon: Icons.error_outline,
                      )
                    : Text(status, style: textTheme.bodySmall),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
