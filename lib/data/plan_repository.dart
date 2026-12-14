import '../domain/clock.dart';
import '../domain/forecast.dart';
import '../domain/ledger.dart';
import '../domain/local_date.dart';
import '../domain/money.dart';
import '../i18n/i18n.dart';
import 'database.dart';
import 'ledger_repository.dart';

enum PlanKind {
  tuition('tuition', '학비', Category.tuition, inflow: false),
  salary('salary', '급여', Category.salary, inflow: true),
  income('income', '예정 수입', Category.otherIncome, inflow: true),
  expense('expense', '예정 지출', Category.otherExpense, inflow: false);

  const PlanKind(this.code, this.koLabel, this.defaultCategory, {required this.inflow});

  final String code;
  final String koLabel;
  String get label => tr(koLabel);
  final Category defaultCategory;
  final bool inflow;

  static PlanKind fromCode(String code) =>
      values.firstWhere((k) => k.code == code, orElse: () => throw ArgumentError(code));

  CashEventSource get source => switch (this) {
    PlanKind.tuition => CashEventSource.tuition,
    PlanKind.salary => CashEventSource.salary,
    PlanKind.income => CashEventSource.plannedIncome,
    PlanKind.expense => CashEventSource.plannedExpense,
  };
}

/// 예정 발생분 하나(원액·연결액·남은 금액).
class PlanItem {
  const PlanItem({
    required this.occurrenceId,
    required this.planId,
    required this.kind,
    required this.title,
    required this.category,
    required this.currency,
    required this.dueDate,
    required this.expected,
    required this.matched,
    this.jobId,
    this.jobName,
    this.ordinal = 1,
    this.repeatCount = 1,
    this.cancelled = false,
  });

  final String occurrenceId;
  final String planId;
  final PlanKind kind;
  final String title;
  final Category category;
  final Currency currency;
  final LocalDate dueDate;

  /// 예정 원액(양수).
  final int expected;

  /// 실제 거래와 연결된 금액(취소된 거래 제외).
  final int matched;
  final String? jobId;
  final String? jobName;

  /// 반복 예정의 몇 번째 회차인가(1부터).
  final int ordinal;

  /// 반복 횟수. 1이면 한 번만.
  final int repeatCount;
  bool get recurring => repeatCount > 1;

  /// 이 회차를 뺐다. 이미 연결한 실제 거래가 있으면 그만큼만 처리된 것으로 남는다.
  final bool cancelled;

  int get remaining => cancelled ? 0 : expected - matched;
  bool get settled => remaining <= 0;
  int get signedRemaining => kind.inflow ? remaining : -remaining;
}

class PlanOverview {
  const PlanOverview({
    required this.asOf,
    required this.availableJpy,
    required this.forecast,
    required this.openItems,
    required this.settledItems,
    required this.wallets,
  });

  final LocalDate asOf;
  final int availableJpy;
  final ForecastResult forecast;
  final List<PlanItem> openItems;
  final List<PlanItem> settledItems;
  final List<AccountBalance> wallets;

  PlanItem? _next(PlanKind kind) {
    for (final i in openItems) {
      if (i.kind == kind && i.currency == Currency.jpy) return i;
    }
    return null;
  }

  PlanItem? get nextTuition => _next(PlanKind.tuition);
  PlanItem? get nextSalary => _next(PlanKind.salary);

  /// 다음 학비를 낸 날의 일말 예상 잔액.
  int? get balanceAfterNextTuition {
    final t = nextTuition;
    if (t == null) return null;
    return forecast.balanceOn(t.dueDate.isBefore(asOf) ? asOf : t.dueDate);
  }

  int? get balanceAfterNextSalary {
    final s = nextSalary;
    if (s == null) return null;
    return forecast.balanceOn(s.dueDate.isBefore(asOf) ? asOf : s.dueDate);
  }

  /// 엔화 예측에 넣지 않은 원화 등 외화 지갑 잔액.
  Map<Currency, int> get foreignLiquid {
    final out = <Currency, int>{};
    for (final w in wallets) {
      if (w.currency != Currency.jpy && w.type.liquid && w.active && w.balance != 0) {
        out[w.currency] = (out[w.currency] ?? 0) + w.balance;
      }
    }
    return out;
  }
}

/// 반복 예정은 최대 24회(2년).
const int maxRepeat = 24;

/// 매월 반복 날짜. 처음 날짜의 '일'을 기준으로 세고, 그 달에 없는 날이면 그 달 말일로 맞춘다
/// (1월 31일 → 2월 28일 → 3월 31일).
List<LocalDate> repeatDates(LocalDate first, int count) => [for (var i = 0; i < count; i++) first.addMonthsClamped(i)];

class PlanRepository {
  PlanRepository(this.db, this.ledger, {required this.clock});

  final AppDatabase db;
  final LedgerRepository ledger;
  final Clock clock;

  /// 예정(학비·급여·기타)을 등록한다. 앱은 가짜 금액을 미리 저장하지 않는다.
  Future<PostResult> addPlan({
    required PlanKind kind,
    required String title,
    required int amount,
    required LocalDate dueDate,
    Currency currency = Currency.jpy,
    Category? category,
    String? jobId,
    int repeatCount = 1,
    required String key,
  }) async {
    final trimmed = title.trim();
    if (trimmed.isEmpty) return PostInvalid([tr('이름을 입력해 주세요')]);
    if (amount <= 0 || amount > maxEntryMinor) {
      return PostInvalid([tr('0보다 큰 금액을 입력해 주세요')]);
    }
    if (repeatCount < 1 || repeatCount > maxRepeat) {
      return PostInvalid([
        tr('반복은 {max}회까지 넣을 수 있어요', {'max': maxRepeat}),
      ]);
    }
    final cat = category ?? kind.defaultCategory;
    if (cat.isIncome != kind.inflow) return PostInvalid([tr('분류와 예정 종류가 맞지 않아요')]);
    return db.transaction(() async {
      final existing = await db.queryOne('SELECT id FROM plan WHERE creation_key = ?', [key]);
      if (existing != null) return Posted(existing.read<String>('id'), duplicate: true);
      final planId = newId();
      await db.exec(
        'INSERT INTO plan (id, kind, title, currency, category_code, job_id, recurrence, repeat_rule, repeat_count, '
        "creation_key, created_at) VALUES (?, ?, ?, ?, ?, ?, 'none', ?, ?, ?, ?)",
        [
          planId, kind.code, trimmed, currency.code, cat.code, jobId, //
          repeatCount > 1 ? 'monthly' : 'none', repeatCount, key, clock.nowMs(),
        ],
      );
      for (final (i, due) in repeatDates(dueDate, repeatCount).indexed) {
        await db.exec(
          'INSERT INTO occurrence (id, plan_id, due_date, ordinal, expected_minor) VALUES (?, ?, ?, ?, ?)',
          [newId(), planId, due.toIso(), i + 1, kind.inflow ? amount : -amount],
        );
      }
      return Posted(planId);
    });
  }

  Future<void> cancelPlan(String planId) =>
      db.exec('UPDATE plan SET cancelled_at = ? WHERE id = ? AND cancelled_at IS NULL', [clock.nowMs(), planId]);

  /// 반복 예정에서 이 회차만(또는 이 회차부터 끝까지) 뺀다. 이미 연결한 실제 거래는 그대로 둔다.
  Future<void> cancelOccurrence(String occurrenceId, {bool andLater = false}) => db.transaction(() async {
    final row = await db.queryOne('SELECT plan_id, ordinal FROM occurrence WHERE id = ?', [occurrenceId]);
    if (row == null) return;
    if (andLater) {
      await db.exec(
        'UPDATE occurrence SET cancelled_at = ? WHERE plan_id = ? AND ordinal >= ? AND cancelled_at IS NULL',
        [clock.nowMs(), row.read<String>('plan_id'), row.read<int>('ordinal')],
      );
    } else {
      await db.exec('UPDATE occurrence SET cancelled_at = ? WHERE id = ? AND cancelled_at IS NULL', [
        clock.nowMs(),
        occurrenceId,
      ]);
    }
  });

  Future<List<PlanItem>> items() async {
    final rows = await db.query(
      'SELECT o.id AS occ_id, o.plan_id, o.due_date, o.expected_minor, o.ordinal, o.cancelled_at, p.repeat_count, '
      'p.kind, p.title, p.currency, p.category_code, p.job_id, j.name AS job_name, '
      'COALESCE((SELECT SUM(m.matched_minor) FROM plan_match m WHERE m.occurrence_id = o.id '
      '  AND m.entry_id NOT IN (SELECT reversal_of FROM entry WHERE reversal_of IS NOT NULL)), 0) AS matched '
      'FROM occurrence o JOIN plan p ON p.id = o.plan_id LEFT JOIN job j ON j.id = p.job_id '
      'WHERE p.cancelled_at IS NULL ORDER BY o.due_date, p.created_at',
    );
    return [
      for (final r in rows)
        if (r.readNullable<int>('cancelled_at') == null || r.read<int>('matched') > 0)
          PlanItem(
            occurrenceId: r.read<String>('occ_id'),
            planId: r.read<String>('plan_id'),
            kind: PlanKind.fromCode(r.read<String>('kind')),
            title: r.read<String>('title'),
            category: Category.fromCode(r.read<String>('category_code')),
            currency: Currency.fromCode(r.read<String>('currency')),
            dueDate: LocalDate.parse(r.read<String>('due_date')),
            expected: r.read<int>('expected_minor').abs(),
            matched: r.read<int>('matched'),
            jobId: r.readNullable<String>('job_id'),
            jobName: r.readNullable<String>('job_name'),
            ordinal: r.read<int>('ordinal'),
            repeatCount: r.read<int>('repeat_count'),
            cancelled: r.readNullable<int>('cancelled_at') != null,
          ),
    ];
  }

  Future<PlanItem?> item(String occurrenceId) async {
    for (final i in await items()) {
      if (i.occurrenceId == occurrenceId) return i;
    }
    return null;
  }

  /// 예정 → 실제. '실제로 납부'/'입금 확인'하면 같은 트랜잭션에서 분개와 연결을 만든다.
  /// 같은 키로 다시 눌러도 결과는 한 번만 반영된다.
  Future<PostResult> settle({
    required String occurrenceId,
    required String accountId,
    required int amount,
    required LocalDate date,
    String memo = '',
    required String key,
  }) async {
    final item = await this.item(occurrenceId);
    if (item == null) return PostInvalid([tr('예정을 찾을 수 없어요')]);
    final match = MatchDraft(occurrenceId, amount);
    final note = memo.isEmpty ? item.title : memo;
    if (item.kind.inflow) {
      return ledger.recordIncome(
        category: item.category,
        receiveToId: accountId,
        amount: amount,
        date: date,
        memo: note,
        match: match,
        key: key,
      );
    }
    return ledger.recordExpense(
      category: item.category,
      payFromId: accountId,
      amount: amount,
      date: date,
      memo: note,
      match: match,
      key: key,
    );
  }

  /// 기준일 사용가능 잔액에서 시작해 남은 예정·카드 결제일을 날짜순으로 더한다.
  Future<PlanOverview> overview({LocalDate? asOf}) async {
    final day = asOf ?? clock.todayTokyo();
    final wallets = await ledger.walletBalances(asOf: day);
    final summary = BalanceSummary(wallets);
    final all = await items();
    final open = all.where((i) => !i.settled).toList();
    final settled = all.where((i) => i.settled).toList();

    final events = <CashEvent>[];
    final notes = <String>[];
    var overdue = 0;
    for (final i in open) {
      if (i.currency != Currency.jpy) {
        notes.add(tr('{title}({code})은 엔화가 아니라서 재무계획에 넣지 않았어요', {'title': i.title, 'code': i.currency.code}));
        continue;
      }
      if (i.dueDate.isBefore(day)) overdue++;
      events.add(
        CashEvent(
          date: i.dueDate,
          signedMinor: i.signedRemaining,
          label: i.title,
          source: i.kind.source,
          refId: i.occurrenceId,
        ),
      );
    }
    for (final w in wallets) {
      if (w.type != AccountType.card || !w.active || w.balance <= 0) continue;
      if (w.currency != Currency.jpy) continue;
      if (w.cardPayDay == null) {
        notes.add(
          tr('{name} 카드값 {amount}은 결제일이 없어서 재무계획에서 빠졌어요', {
            'name': w.name,
            'amount': formatMoney(w.balance, w.currency),
          }),
        );
        continue;
      }
      events.add(
        CashEvent(
          date: day.nextDayOfMonth(w.cardPayDay!),
          signedMinor: -w.balance,
          label: tr('{name} 결제', {'name': w.name}),
          source: CashEventSource.cardPayment,
          refId: w.id,
        ),
      );
    }
    if (overdue > 0) notes.add(tr('날짜가 지났지만 아직 처리하지 않은 예정 {n}건은 오늘 날짜로 계산했어요', {'n': overdue}));
    summary.liquid.forEach((currency, amount) {
      if (currency != Currency.jpy && amount != 0) {
        notes.add(
          tr('{code} 지갑 {amount}은 아직 엔화로 바꾸지 않아서 재무계획에 넣지 않았어요', {
            'code': currency.code,
            'amount': formatMoney(amount, currency),
          }),
        );
      }
    });

    final forecast = projectCash(asOf: day, startBalance: summary.availableJpy, events: events, notes: notes);
    return PlanOverview(
      asOf: day,
      availableJpy: summary.availableJpy,
      forecast: forecast,
      openItems: open,
      settledItems: settled,
      wallets: wallets,
    );
  }
}
