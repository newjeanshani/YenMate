import '../domain/clock.dart';
import '../domain/ledger.dart';
import '../domain/money.dart';
import '../i18n/i18n.dart';
import 'database.dart';

/// 지출 분류별 월 예산(엔화). 예산은 기록이 아니라 기준이라 바로 고치고 지울 수 있다.
class BudgetRepository {
  BudgetRepository(this.db, {required this.clock});

  final AppDatabase db;
  final Clock clock;

  Future<Map<Category, int>> budgets() async {
    final rows = await db.query("SELECT category_code, monthly_limit_minor FROM budget WHERE currency = 'JPY'");
    final out = <Category, int>{};
    for (final r in rows) {
      final c = Category.values.where((c) => c.code == r.read<String>('category_code')).firstOrNull;
      if (c != null && !c.isIncome) out[c] = r.read<int>('monthly_limit_minor');
    }
    return out;
  }

  /// 월 예산을 정한다. [monthlyLimit]이 null이면 지운다. 잘못된 값이면 이유를 돌려준다.
  Future<String?> setBudget(Category category, int? monthlyLimit) async {
    if (category.isIncome) return tr('지출 분류에만 예산을 정할 수 있어요');
    if (monthlyLimit == null) {
      await db.exec("DELETE FROM budget WHERE category_code = ? AND currency = 'JPY'", [category.code]);
      return null;
    }
    if (monthlyLimit <= 0 || monthlyLimit > maxEntryMinor) return tr('0보다 큰 금액을 입력해 주세요');
    await db.exec(
      'INSERT INTO budget (id, category_code, currency, monthly_limit_minor, updated_at) '
      "VALUES (?, ?, 'JPY', ?, ?) ON CONFLICT(category_code, currency) "
      'DO UPDATE SET monthly_limit_minor = excluded.monthly_limit_minor, updated_at = excluded.updated_at',
      [newId(), category.code, monthlyLimit, clock.nowMs()],
    );
    return null;
  }
}
