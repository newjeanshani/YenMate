import 'package:drift/drift.dart' show QueryRow;

import '../domain/clock.dart';
import '../domain/ledger.dart';
import '../domain/local_date.dart';
import '../domain/money.dart';
import '../domain/travel.dart';
import '../i18n/i18n.dart';
import 'database.dart';
import 'ledger_repository.dart';

/// 여행·면세 기록. 지출 자체는 가계부 원장에 있고, 여기서는 여행 기간으로 모아 본다.
class TripRepository {
  TripRepository(this.db, this.ledger, {required this.clock});

  final AppDatabase db;
  final LedgerRepository ledger;
  final Clock clock;

  // ---------------------------------------------------------------- 여행

  static Trip _trip(QueryRow r) => Trip(
    id: r.read<String>('id'),
    title: r.read<String>('title'),
    start: LocalDate.parse(r.read<String>('start_date')),
    end: LocalDate.parse(r.read<String>('end_date')),
    budgetJpy: r.readNullable<int>('budget_jpy'),
  );

  static List<String> validate({
    required String title,
    required LocalDate start,
    required LocalDate end,
    int? budgetJpy,
  }) => [
    if (title.trim().isEmpty) tr('여행 이름을 적어 주세요'),
    if (end.isBefore(start)) tr('돌아오는 날이 출발일보다 빨라요'),
    if (end.daysSince(start) >= 366) tr('여행 기간은 1년까지만 넣을 수 있어요'),
    if (budgetJpy != null && budgetJpy <= 0) tr('예산은 0보다 커야 해요'),
  ];

  /// 같은 [key]로 다시 부르면 새로 만들지 않고 처음 만든 여행을 돌려준다.
  Future<(Trip?, List<String>)> addTrip({
    required String title,
    required LocalDate start,
    required LocalDate end,
    int? budgetJpy,
    required String key,
  }) async {
    final errors = validate(title: title, start: start, end: end, budgetJpy: budgetJpy);
    if (errors.isNotEmpty) return (null, errors);
    final existing = await db.queryOne('SELECT * FROM trip WHERE creation_key = ?', [key]);
    if (existing != null) return (_trip(existing), const <String>[]);
    final id = newId();
    await db.exec(
      'INSERT INTO trip (id, title, start_date, end_date, budget_jpy, home_currency, creation_key, created_at) '
      "VALUES (?, ?, ?, ?, ?, 'KRW', ?, ?)",
      [id, title.trim(), start.toIso(), end.toIso(), budgetJpy, key, clock.nowMs()],
    );
    return (await trip(id), const <String>[]);
  }

  Future<List<String>> updateTrip(Trip t) async {
    final errors = validate(title: t.title, start: t.start, end: t.end, budgetJpy: t.budgetJpy);
    if (errors.isNotEmpty) return errors;
    await db.exec('UPDATE trip SET title = ?, start_date = ?, end_date = ?, budget_jpy = ? WHERE id = ?', [
      t.title.trim(),
      t.start.toIso(),
      t.end.toIso(),
      t.budgetJpy,
      t.id,
    ]);
    return const [];
  }

  Future<Trip?> trip(String id) async {
    final r = await db.queryOne('SELECT * FROM trip WHERE id = ? AND archived_at IS NULL', [id]);
    return r == null ? null : _trip(r);
  }

  /// 보관하지 않은 여행(최근 출발 순).
  Future<List<Trip>> trips() async {
    final rows = await db.query(
      'SELECT * FROM trip WHERE archived_at IS NULL ORDER BY start_date DESC, created_at DESC',
    );
    return [for (final r in rows) _trip(r)];
  }

  Future<void> archiveTrip(String id) => db.exec('UPDATE trip SET archived_at = ? WHERE id = ?', [clock.nowMs(), id]);

  // ---------------------------------------------------------------- 지출·환전

  /// [from]~[to](포함) 날짜·통화별 지출. 취소한 거래는 반대분개로 상쇄된다.
  Future<Map<LocalDate, Map<Currency, int>>> expensesByDay(LocalDate from, LocalDate to) async {
    final rows = await db.query(
      'SELECT e.event_date AS d, p.currency AS c, SUM(p.signed_minor) AS s FROM posting p '
      'JOIN account a ON a.id = p.account_id JOIN entry e ON e.id = p.entry_id '
      "WHERE a.kind = 'expense' AND e.event_date >= ? AND e.event_date <= ? "
      'GROUP BY e.event_date, p.currency',
      [from.toIso(), to.toIso()],
    );
    final out = <LocalDate, Map<Currency, int>>{};
    for (final r in rows) {
      final amount = r.read<int>('s');
      if (amount == 0) continue;
      out.putIfAbsent(LocalDate.parse(r.read<String>('d')), () => {})[Currency.fromCode(r.read<String>('c'))] = amount;
    }
    return out;
  }

  /// 원화 → 엔화 환전 기록. 취소한 환전은 뺀다.
  Future<List<ExchangeLot>> krwToJpyLots(LocalDate from, LocalDate to) async {
    final rows = await db.query(
      'SELECT e.event_date AS d, '
      "SUM(CASE WHEN a.type <> 'fx_trading' AND p.currency = 'KRW' AND p.signed_minor < 0 "
      'THEN -p.signed_minor ELSE 0 END) AS krw, '
      "SUM(CASE WHEN a.type <> 'fx_trading' AND p.currency = 'JPY' AND p.signed_minor > 0 "
      'THEN p.signed_minor ELSE 0 END) AS jpy '
      'FROM entry e JOIN posting p ON p.entry_id = e.id JOIN account a ON a.id = p.account_id '
      "WHERE e.kind = 'exchange' AND e.event_date >= ? AND e.event_date <= ? "
      'AND NOT EXISTS (SELECT 1 FROM entry r WHERE r.reversal_of = e.id) '
      'GROUP BY e.id ORDER BY e.event_date',
      [from.toIso(), to.toIso()],
    );
    return [
      for (final r in rows)
        if (r.read<int>('krw') > 0 && r.read<int>('jpy') > 0)
          ExchangeLot(
            date: LocalDate.parse(r.read<String>('d')),
            paidKrw: r.read<int>('krw'),
            gotJpy: r.read<int>('jpy'),
          ),
    ];
  }

  // ---------------------------------------------------------------- 면세

  static TaxFreePurchase _purchase(QueryRow r) => TaxFreePurchase(
    id: r.read<String>('id'),
    store: r.read<String>('store'),
    date: LocalDate.parse(r.read<String>('purchase_date')),
    priceWithTax: r.read<int>('price_with_tax_minor'),
    rate: ConsumptionTaxRate.fromPercent(r.read<int>('tax_percent')),
    memo: r.read<String>('memo'),
  );

  Future<List<TaxFreePurchase>> taxFreePurchases(String tripId) async {
    final rows = await db.query(
      'SELECT * FROM tax_free_purchase WHERE trip_id = ? AND deleted_at IS NULL '
      'ORDER BY purchase_date DESC, created_at DESC',
      [tripId],
    );
    return [for (final r in rows) _purchase(r)];
  }

  /// 면세로 산 것 기록. [payFromId]를 주면 같은 금액을 가계부에 쇼핑 지출로도 남긴다
  /// (둘 다 저장되거나 둘 다 안 된다).
  Future<PostResult> addTaxFreePurchase({
    required String tripId,
    required String store,
    required LocalDate date,
    required int priceWithTax,
    required ConsumptionTaxRate rate,
    String memo = '',
    String? payFromId,
    required String key,
  }) async {
    final errors = [
      if (store.trim().isEmpty) tr('가게 이름을 적어 주세요'),
      if (priceWithTax <= 0) tr('금액을 입력해 주세요'),
      if (!rate.knownOn(date)) tr('2027년 4월부터 식품 세율이 바뀌어요. 새 세율을 확인하기 전이라 8% 품목은 아직 계산하지 않아요'),
    ];
    if (errors.isNotEmpty) return PostInvalid(errors);
    final existing = await db.queryOne('SELECT id, entry_id FROM tax_free_purchase WHERE creation_key = ?', [key]);
    if (existing != null) {
      return Posted(existing.readNullable<String>('entry_id') ?? existing.read<String>('id'), duplicate: true);
    }
    try {
      return await db.transaction(() async {
        String? entryId;
        if (payFromId != null) {
          final posted = await ledger.recordExpense(
            category: Category.shopping,
            payFromId: payFromId,
            amount: priceWithTax,
            date: date,
            memo: tr('{store} 면세', {'store': store.trim()}),
            key: '$key:entry',
          );
          if (posted is! Posted) throw _Rollback(posted);
          entryId = posted.entryId;
        }
        final id = newId();
        await db.exec(
          'INSERT INTO tax_free_purchase (id, trip_id, store, purchase_date, price_with_tax_minor, '
          'tax_percent, memo, entry_id, creation_key, created_at) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)',
          [id, tripId, store.trim(), date.toIso(), priceWithTax, rate.percent, memo, entryId, key, clock.nowMs()],
        );
        return Posted(entryId ?? id);
      });
    } on _Rollback catch (r) {
      return r.result;
    }
  }

  /// 면세 기록만 지운다(가계부 지출은 가계부에서 따로 취소).
  Future<void> deleteTaxFreePurchase(String id) =>
      db.exec('UPDATE tax_free_purchase SET deleted_at = ? WHERE id = ?', [clock.nowMs(), id]);
}

class _Rollback implements Exception {
  const _Rollback(this.result);

  final PostResult result;
}
