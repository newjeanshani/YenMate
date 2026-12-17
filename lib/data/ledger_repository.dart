import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart' show QueryRow;

import '../domain/clock.dart';
import '../domain/ledger.dart';
import '../domain/local_date.dart';
import '../domain/money.dart';
import '../domain/report.dart';
import '../i18n/i18n.dart';
import 'database.dart';

/// 저장 결과. 실패도 예외 대신 값으로 돌려준다.
sealed class PostResult {
  const PostResult();
}

final class Posted extends PostResult {
  const Posted(this.entryId, {this.duplicate = false});

  final String entryId;

  /// 같은 키·같은 내용의 재시도라 새 분개를 만들지 않았다.
  final bool duplicate;
}

final class PostConflict extends PostResult {
  const PostConflict(this.message);

  final String message;
}

final class PostInvalid extends PostResult {
  const PostInvalid(this.errors);

  final List<String> errors;

  String get message => errors.join('\n');
}

String sha256Hex(String text) => sha256.convert(utf8.encode(text)).toString();

class PostingView {
  const PostingView({
    required this.accountId,
    required this.accountName,
    required this.type,
    required this.currency,
    required this.signedMinor,
    this.systemKey,
  });

  final String accountId;
  final String accountName;
  final AccountType type;
  final Currency currency;
  final int signedMinor;

  /// 분류 계정이면 'cat:<code>:<통화>'.
  final String? systemKey;
}

class EntryView {
  const EntryView({
    required this.id,
    required this.eventDate,
    required this.kind,
    required this.memo,
    required this.postings,
    required this.createdAtMs,
    this.reversalOf,
    this.reversedBy,
  });

  final String id;
  final LocalDate eventDate;
  final EntryKind kind;
  final String memo;
  final List<PostingView> postings;
  final int createdAtMs;
  final String? reversalOf;
  final String? reversedBy;

  bool get isReversed => reversedBy != null;

  PostingView? _firstOfKind(AccountKind k, {bool debit = true}) {
    for (final p in postings) {
      if (p.type.kind == k && (debit ? p.signedMinor > 0 : p.signedMinor < 0)) return p;
    }
    return null;
  }

  /// 받는 쪽이 카드인 이체 = 카드대금 납부.
  bool get isCardPayment =>
      kind == EntryKind.transfer && postings.any((p) => p.type == AccountType.card && p.signedMinor > 0);

  /// 카드로 결제한 지출.
  bool get isCardSpend =>
      kind == EntryKind.expense && postings.any((p) => p.type == AccountType.card && p.signedMinor < 0);

  /// 목록 제목(분류 또는 이동 방향).
  String get title {
    switch (kind) {
      case EntryKind.expense:
        return _firstOfKind(AccountKind.expense)?.accountName ?? tr('지출');
      case EntryKind.income:
        return _firstOfKind(AccountKind.income, debit: false)?.accountName ?? tr('수입');
      case EntryKind.transfer:
        return isCardPayment ? tr('카드값 결제') : tr('이체');
      case EntryKind.exchange:
        return tr('환전');
      case EntryKind.opening:
        return tr('기초잔액');
      case EntryKind.reversal:
        return tr('취소 기록');
    }
  }

  /// 부제(어느 지갑·카드에서 어디로).
  String get subtitle {
    final wallets = postings.where((p) => p.type.kind == AccountKind.asset || p.type.kind == AccountKind.liability);
    switch (kind) {
      case EntryKind.transfer:
      case EntryKind.exchange:
        final from = wallets.where((p) => p.signedMinor < 0).map((p) => p.accountName);
        final to = wallets.where((p) => p.signedMinor > 0).map((p) => p.accountName);
        return '${from.join(', ')} → ${to.join(', ')}';
      default:
        return wallets.map((p) => p.accountName).join(', ');
    }
  }

  /// 대표 금액(양수)과 통화. 환전은 받은 쪽.
  (int, Currency) get headline {
    switch (kind) {
      case EntryKind.expense:
        final p = _firstOfKind(AccountKind.expense);
        if (p != null) return (p.signedMinor, p.currency);
      case EntryKind.income:
        final p = _firstOfKind(AccountKind.income, debit: false);
        if (p != null) return (-p.signedMinor, p.currency);
      default:
        break;
    }
    final positive = postings.where(
      (p) => p.signedMinor > 0 && (p.type.kind == AccountKind.asset || p.type.kind == AccountKind.liability),
    );
    if (positive.isNotEmpty) return (positive.first.signedMinor, positive.first.currency);
    final any = postings.firstWhere((p) => p.signedMinor > 0, orElse: () => postings.first);
    return (any.signedMinor.abs(), any.currency);
  }
}

class CategoryTotal {
  const CategoryTotal(this.name, this.currency, this.amount);

  final String name;
  final Currency currency;
  final int amount;
}

class MonthLedger {
  const MonthLedger({
    required this.month,
    required this.entries,
    required this.expenseByCategory,
    required this.incomeByCategory,
  });

  final LocalDate month;
  final List<EntryView> entries;
  final List<CategoryTotal> expenseByCategory;
  final List<CategoryTotal> incomeByCategory;

  int expenseTotal(Currency c) => expenseByCategory.where((t) => t.currency == c).fold(0, (s, t) => s + t.amount);
  int incomeTotal(Currency c) => incomeByCategory.where((t) => t.currency == c).fold(0, (s, t) => s + t.amount);
}

/// 복식 원장 저장소. 분개·매칭·감사기록을 같은 SQLite 트랜잭션에서 검증 후 commit.
class LedgerRepository {
  LedgerRepository(this.db, {required this.clock});

  final AppDatabase db;
  final Clock clock;

  // ---------------------------------------------------------------- 계정

  Future<AccountRef> _ensureSystemAccount({
    required String key,
    required String name,
    required AccountType type,
    required Currency currency,
  }) async {
    await db.exec(
      'INSERT OR IGNORE INTO account (id, name, kind, type, currency, active, system_key, created_at) '
      'VALUES (?, ?, ?, ?, ?, 1, ?, ?)',
      [newId(), name, type.kind.name, type.code, currency.code, key, clock.nowMs()],
    );
    final row = await db.queryOne('SELECT id FROM account WHERE system_key = ?', [key]);
    return AccountRef(id: row!.read<String>('id'), currency: currency, type: type);
  }

  Future<AccountRef> categoryAccount(Category category, Currency currency) => _ensureSystemAccount(
    key: category.systemKey(currency),
    name: category.koLabel,
    type: category.isIncome ? AccountType.income : AccountType.expense,
    currency: currency,
  );

  Future<AccountRef> openingEquity(Currency currency) => _ensureSystemAccount(
    key: openingEquityKey(currency),
    name: '기초자본(${currency.code})',
    type: AccountType.openingEquity,
    currency: currency,
  );

  Future<AccountRef> fxTrading(Currency currency) => _ensureSystemAccount(
    key: fxTradingKey(currency),
    name: '환전 정산(${currency.code})',
    type: AccountType.fxTrading,
    currency: currency,
  );

  Future<AccountRef?> accountRef(String id) async {
    final row = await db.queryOne('SELECT id, type, currency, active FROM account WHERE id = ?', [id]);
    if (row == null) return null;
    return AccountRef(
      id: row.read<String>('id'),
      currency: Currency.fromCode(row.read<String>('currency')),
      type: AccountType.fromCode(row.read<String>('type')),
    );
  }

  /// 지갑·카드 개설. 기초잔액이 있으면 기초자본 상대계정으로 같은 트랜잭션에 기록한다.
  ///
  /// [openingMinor]가 null이면 잔액을 아직 넣지 않은 지갑('잔액 미입력')으로 만든다. 잔액은 나중에
  /// [setWalletBalance]로 넣는다. 카드(부채)는 비워 두면 지금까지처럼 0(아직 안 낸 돈 없음)으로 본다.
  Future<PostResult> createWallet({
    required String name,
    required AccountType type,
    required Currency currency,
    int? openingMinor = 0,
    int? cardPayDay,
    required String key,
  }) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return PostInvalid([tr('이름을 입력해 주세요')]);
    if (!type.userCreatable) return PostInvalid([tr('만들 수 없는 지갑 종류예요')]);
    final opening = openingMinor ?? 0;
    final unset = openingMinor == null && type.kind == AccountKind.asset;
    if (opening < 0 || opening > maxEntryMinor) {
      return PostInvalid([tr('기초잔액은 0 이상이어야 해요')]);
    }
    if (cardPayDay != null && (type != AccountType.card || cardPayDay < 1 || cardPayDay > 31)) {
      return PostInvalid([tr('결제일은 카드에만 1~31일로 넣을 수 있어요')]);
    }
    final equity = await openingEquity(currency);
    try {
      return await db.transaction(() async {
        final existing = await db.queryOne('SELECT id FROM account WHERE creation_key = ?', [key]);
        if (existing != null) return Posted(existing.read<String>('id'), duplicate: true);
        final id = newId();
        await db.exec(
          'INSERT INTO account (id, name, kind, type, currency, active, creation_key, card_pay_day, balance_unset, created_at) '
          'VALUES (?, ?, ?, ?, ?, 1, ?, ?, ?, ?)',
          [id, trimmed, type.kind.name, type.code, currency.code, key, cardPayDay, unset ? 1 : 0, clock.nowMs()],
        );
        if (opening > 0) {
          final postings = buildOpening(
            account: AccountRef(id: id, currency: currency, type: type),
            openingEquity: equity,
            amount: opening,
          );
          final result = await _postInTransaction(
            EntryCommand(
              kind: EntryKind.opening,
              eventDate: clock.todayTokyo(),
              postings: postings,
              memo: tr('{name} 기초잔액', {'name': trimmed}),
            ),
            '$key:opening',
          );
          if (result is! Posted) throw _Abort(result);
        }
        await _audit('account.create', id, null);
        return Posted(id);
      });
    } on _Abort catch (a) {
      return a.result;
    } on LedgerRuleException catch (e) {
      return PostInvalid([e.message]);
    }
  }

  Future<void> closeAccount(String id) =>
      db.exec('UPDATE account SET active = 0 WHERE id = ? AND system_key IS NULL', [id]);

  Future<void> setCardPayDay(String id, int? day) =>
      db.exec("UPDATE account SET card_pay_day = ? WHERE id = ? AND type = 'card'", [day, id]);

  /// 지갑의 지금 잔액을 [balanceMinor]로 맞춘다(은행·현금·전자지갑·보증금). 이미 기록한 거래는 그대로 두고,
  /// 기록한 금액과의 차이만 기초잔액(상대계정 기초자본)으로 남긴 뒤 '잔액 미입력' 표시를 지운다.
  ///
  /// 잔액을 처음 넣는 지갑은 지갑을 만든 날(그보다 앞선 거래가 있으면 그날)에, 이미 넣은 지갑은 오늘 날짜로
  /// 남긴다. 차이가 0이면 분개 없이 표시만 지운다. 결과의 id는 지갑 id.
  Future<PostResult> setWalletBalance({
    required String accountId,
    required int balanceMinor,
    required String key,
  }) async {
    if (balanceMinor < 0 || balanceMinor > maxEntryMinor) return PostInvalid([tr('잔액은 0 이상이어야 해요')]);
    final account = await db.queryOne(
      'SELECT name, type, currency, active, system_key, balance_unset, created_at FROM account WHERE id = ?',
      [accountId],
    );
    if (account == null || account.readNullable<String>('system_key') != null) {
      return PostInvalid([tr('없는 지갑이에요')]);
    }
    final type = AccountType.fromCode(account.read<String>('type'));
    if (type.kind != AccountKind.asset) return PostInvalid([tr('은행·현금·전자지갑·보증금만 잔액을 맞출 수 있어요')]);
    if (account.read<int>('active') != 1) return PostInvalid([tr('닫은 지갑에는 기록할 수 없어요')]);
    final name = account.read<String>('name');
    final currency = Currency.fromCode(account.read<String>('currency'));
    final equity = await openingEquity(currency);
    try {
      return await db.transaction(() async {
        final row = await db.queryOne(
          'SELECT a.balance_unset AS unset, '
          '(SELECT COALESCE(SUM(p.signed_minor), 0) FROM posting p WHERE p.account_id = a.id) AS s, '
          '(SELECT MIN(e.event_date) FROM posting p JOIN entry e ON e.id = p.entry_id WHERE p.account_id = a.id) AS first '
          'FROM account a WHERE a.id = ?',
          [accountId],
        );
        final unset = row!.read<int>('unset') == 1;
        final diff = balanceMinor - row.read<int>('s');
        if (diff.abs() > maxEntryMinor) throw _Abort(PostInvalid([tr('금액이 너무 커요')]));
        if (diff != 0) {
          final today = clock.todayTokyo();
          var date = today;
          if (unset) {
            final created = LocalDate.tokyoDateOf(
              DateTime.fromMillisecondsSinceEpoch(account.read<int>('created_at'), isUtc: true),
            );
            final first = row.readNullable<String>('first');
            date = first != null && LocalDate.parse(first).isBefore(created) ? LocalDate.parse(first) : created;
            if (date.isAfter(today)) date = today;
          }
          final result = await _postInTransaction(
            EntryCommand(
              kind: EntryKind.opening,
              eventDate: date,
              postings: [PostingDraft(accountId, currency, diff), PostingDraft(equity.id, currency, -diff)],
              memo: unset ? tr('{name} 기초잔액', {'name': name}) : tr('{name} 잔액 맞추기', {'name': name}),
            ),
            key,
          );
          if (result is! Posted) throw _Abort(result);
        }
        if (unset) await db.exec('UPDATE account SET balance_unset = 0 WHERE id = ?', [accountId]);
        await _audit('account.balance', accountId, null);
        return Posted(accountId);
      });
    } on _Abort catch (a) {
      return a.result;
    } on LedgerRuleException catch (e) {
      return PostInvalid([e.message]);
    }
  }

  /// 사용자 지갑·카드의 [asOf](포함)까지 잔액.
  Future<List<AccountBalance>> walletBalances({LocalDate? asOf}) async {
    final day = (asOf ?? clock.todayTokyo()).toIso();
    final rows = await db.query(
      'SELECT a.id, a.name, a.type, a.kind, a.currency, a.active, a.card_pay_day, a.balance_unset, '
      'COALESCE((SELECT SUM(p.signed_minor) FROM posting p JOIN entry e ON e.id = p.entry_id '
      '  WHERE p.account_id = a.id AND e.event_date <= ?), 0) AS s '
      'FROM account a WHERE a.system_key IS NULL ORDER BY a.created_at, a.name',
      [day],
    );
    return [for (final r in rows) _balanceFromRow(r)];
  }

  AccountBalance _balanceFromRow(QueryRow r) {
    final type = AccountType.fromCode(r.read<String>('type'));
    return AccountBalance(
      id: r.read<String>('id'),
      name: r.read<String>('name'),
      type: type,
      currency: Currency.fromCode(r.read<String>('currency')),
      balance: naturalBalance(type.kind, r.read<int>('s')),
      active: r.read<int>('active') == 1,
      cardPayDay: r.readNullable<int>('card_pay_day'),
      balanceUnset: r.read<int>('balance_unset') == 1,
    );
  }

  Future<bool> hasAnyWallet() async {
    final row = await db.queryOne('SELECT COUNT(*) AS n FROM account WHERE system_key IS NULL');
    return row!.read<int>('n') > 0;
  }

  /// 시작 화면을 끝냈는지(지갑 없이 건너뛴 경우 포함). 잔액은 저장하지 않는다.
  Future<bool> isOnboarded() async {
    final row = await db.queryOne('SELECT onboarded_at FROM profile WHERE id = 1');
    return row?.readNullable<int>('onboarded_at') != null;
  }

  Future<void> markOnboarded() => db.exec(
    'INSERT INTO profile (id, onboarded_at) VALUES (1, ?) '
    'ON CONFLICT(id) DO UPDATE SET onboarded_at = excluded.onboarded_at',
    [clock.nowMs()],
  );

  // ---------------------------------------------------------------- 분개

  /// 분개 저장 유스케이스. 같은 키·같은 내용은 기존 id, 같은 키·다른 내용은 conflict.
  Future<PostResult> postEntry(EntryCommand command, String key, {bool skipPreValidation = false}) async {
    if (!skipPreValidation) {
      final errors = validatePostings(command.postings);
      if (errors.isNotEmpty) return PostInvalid(errors);
    }
    try {
      return await db.transaction(() async {
        final result = await _postInTransaction(command, key);
        if (result is! Posted) throw _Abort(result);
        return result;
      });
    } on _Abort catch (a) {
      return a.result;
    } on LedgerRuleException catch (e) {
      return PostInvalid([e.message]);
    } catch (e) {
      // UNIQUE 경합 등으로 실패했으면 같은 키의 기존 분개를 다시 확인한다.
      final row = await db.queryOne('SELECT id, payload_hash FROM entry WHERE idempotency_key = ?', [key]);
      if (row != null) {
        final same = row.read<String>('payload_hash') == sha256Hex(command.canonicalPayload());
        return same
            ? Posted(row.read<String>('id'), duplicate: true)
            : PostConflict(tr('같은 기록이 다른 내용으로 이미 저장돼 있어요. 화면을 닫았다가 다시 해 주세요'));
      }
      return PostInvalid([
        tr('저장하지 못했어요: {error}', {'error': _shortError(e)}),
      ]);
    }
  }

  String _shortError(Object e) {
    final text = e.toString();
    return text.length > 160 ? '${text.substring(0, 160)}…' : text;
  }

  /// 트랜잭션 안에서만 호출한다. 실패하면 [_Abort]나 예외로 전체 rollback.
  Future<PostResult> _postInTransaction(EntryCommand command, String key) async {
    final payloadHash = sha256Hex(command.canonicalPayload());
    final existing = await db.queryOne('SELECT id, payload_hash FROM entry WHERE idempotency_key = ?', [key]);
    if (existing != null) {
      if (existing.read<String>('payload_hash') == payloadHash) {
        return Posted(existing.read<String>('id'), duplicate: true);
      }
      return PostConflict(tr('같은 기록이 다른 내용으로 이미 저장돼 있어요. 화면을 닫았다가 다시 해 주세요'));
    }
    if (command.eventDate.isAfter(clock.todayTokyo())) {
      return PostInvalid([tr('미래 날짜의 실제 거래는 저장할 수 없어요. 재무계획에서 예정으로 등록해 주세요')]);
    }
    if (command.reversalOf != null) {
      final original = await db.queryOne(
        'SELECT kind, (SELECT id FROM entry r WHERE r.reversal_of = e.id) AS rev '
        'FROM entry e WHERE e.id = ?',
        [command.reversalOf],
      );
      if (original == null) return PostInvalid([tr('취소할 거래가 없어요')]);
      if (original.read<String>('kind') == EntryKind.reversal.code) {
        return PostInvalid([tr('취소 기록은 다시 취소할 수 없어요')]);
      }
      if (original.readNullable<String>('rev') != null) {
        return PostInvalid([tr('이미 취소된 거래예요')]);
      }
    } else {
      for (final p in command.postings) {
        final acc = await db.queryOne('SELECT active FROM account WHERE id = ?', [p.accountId]);
        if (acc == null) return PostInvalid([tr('없는 지갑이에요')]);
        if (acc.read<int>('active') != 1) return PostInvalid([tr('닫은 지갑에는 기록할 수 없어요')]);
      }
    }

    final id = newId();
    await db.exec(
      'INSERT INTO entry (id, event_date, kind, memo, idempotency_key, payload_hash, reversal_of, created_at) '
      'VALUES (?, ?, ?, ?, ?, ?, ?, ?)',
      [
        id,
        command.eventDate.toIso(),
        command.kind.code,
        command.memo.trim(),
        key,
        payloadHash,
        command.reversalOf,
        clock.nowMs(),
      ],
    );
    for (final p in command.postings) {
      await db.exec(
        'INSERT INTO posting (id, entry_id, account_id, currency, signed_minor, signed_base_jpy) '
        'VALUES (?, ?, ?, ?, ?, ?)',
        [newId(), id, p.accountId, p.currency.code, p.signedMinor, p.currency == Currency.jpy ? p.signedMinor : null],
      );
    }

    // commit 직전 질의로 대차를 다시 확인한다(최소 2행, 통화별 합계 0).
    final sums = await db.query(
      'SELECT currency, SUM(signed_minor) AS s, COUNT(*) AS n FROM posting WHERE entry_id = ? GROUP BY currency',
      [id],
    );
    final rowCount = sums.fold<int>(0, (s, r) => s + r.read<int>('n'));
    final unbalanced = sums.any((r) => r.read<int>('s') != 0);
    if (rowCount < 2 || unbalanced) {
      throw LedgerRuleException(tr('금액이 서로 맞지 않아 저장하지 않았어요'));
    }

    final match = command.match;
    if (match != null) {
      final error = await _validateMatch(match, command.postings.first.currency);
      if (error != null) throw LedgerRuleException(error);
      await db.exec(
        'INSERT INTO plan_match (id, occurrence_id, entry_id, matched_minor, created_at) VALUES (?, ?, ?, ?, ?)',
        [newId(), match.occurrenceId, id, match.matchedMinor, clock.nowMs()],
      );
    }
    await _audit('entry.post', id, payloadHash);
    return Posted(id);
  }

  Future<String?> _validateMatch(MatchDraft match, Currency currency) async {
    if (match.matchedMinor <= 0) return tr('연결 금액은 0보다 커야 해요');
    final row = await db.queryOne(
      'SELECT o.expected_minor, p.currency, p.cancelled_at, '
      'COALESCE((SELECT SUM(m.matched_minor) FROM plan_match m WHERE m.occurrence_id = o.id '
      '  AND m.entry_id NOT IN (SELECT reversal_of FROM entry WHERE reversal_of IS NOT NULL)), 0) AS matched '
      'FROM occurrence o JOIN plan p ON p.id = o.plan_id WHERE o.id = ?',
      [match.occurrenceId],
    );
    if (row == null) return tr('연결할 예정이 없어요');
    if (row.readNullable<int>('cancelled_at') != null) return tr('취소한 예정이에요');
    if (row.read<String>('currency') != currency.code) return tr('예정과 통화가 달라요');
    final expected = row.read<int>('expected_minor').abs();
    final matched = row.read<int>('matched');
    if (matched + match.matchedMinor > expected) {
      return tr('예정액보다 많이 연결할 수 없어요(남은 금액 {amount})', {'amount': formatMoney(expected - matched, currency)});
    }
    return null;
  }

  Future<void> _audit(String action, String targetId, String? afterHash) => db.exec(
    'INSERT INTO audit (id, at, actor, action, target_id, after_hash) VALUES (?, ?, ?, ?, ?, ?)',
    [newId(), clock.nowMs(), 'local', action, targetId, afterHash],
  );

  Future<PostResult> _build(Future<EntryCommand> Function() make, String key) async {
    try {
      return await postEntry(await make(), key);
    } on LedgerRuleException catch (e) {
      return PostInvalid([e.message]);
    }
  }

  Future<AccountRef> _requireAccount(String id) async {
    final ref = await accountRef(id);
    if (ref == null) throw LedgerRuleException(tr('없는 지갑이에요'));
    return ref;
  }

  /// 지출. 카드를 고르면 비용과 카드채무, 지갑을 고르면 비용과 현금 감소.
  Future<PostResult> recordExpense({
    required Category category,
    required String payFromId,
    required int amount,
    required LocalDate date,
    String memo = '',
    MatchDraft? match,
    required String key,
  }) => _build(() async {
    final payFrom = await _requireAccount(payFromId);
    final cat = await categoryAccount(category, payFrom.currency);
    return EntryCommand(
      kind: EntryKind.expense,
      eventDate: date,
      memo: memo,
      match: match,
      postings: buildExpense(category: cat, payFrom: payFrom, amount: amount),
    );
  }, key);

  Future<PostResult> recordIncome({
    required Category category,
    required String receiveToId,
    required int amount,
    required LocalDate date,
    String memo = '',
    MatchDraft? match,
    required String key,
  }) => _build(() async {
    final to = await _requireAccount(receiveToId);
    final cat = await categoryAccount(category, to.currency);
    return EntryCommand(
      kind: EntryKind.income,
      eventDate: date,
      memo: memo,
      match: match,
      postings: buildIncome(category: cat, receiveTo: to, amount: amount),
    );
  }, key);

  /// 이체. 받는 쪽이 카드면 카드대금 납부(채무 감소, 비용 아님).
  Future<PostResult> recordTransfer({
    required String fromId,
    required String toId,
    required int amount,
    required LocalDate date,
    String memo = '',
    required String key,
  }) => _build(() async {
    final from = await _requireAccount(fromId);
    final to = await _requireAccount(toId);
    return EntryCommand(
      kind: EntryKind.transfer,
      eventDate: date,
      memo: memo,
      postings: buildTransfer(from: from, to: to, amount: amount),
    );
  }, key);

  /// 환전. 실제로 보낸 금액과 받은 금액을 그대로 기록한다.
  Future<PostResult> recordExchange({
    required String fromId,
    required int fromAmount,
    required String toId,
    required int toAmount,
    required LocalDate date,
    String memo = '',
    required String key,
  }) => _build(() async {
    final from = await _requireAccount(fromId);
    final to = await _requireAccount(toId);
    return EntryCommand(
      kind: EntryKind.exchange,
      eventDate: date,
      memo: memo,
      postings: buildExchange(
        from: from,
        fromAmount: fromAmount,
        fromTrading: await fxTrading(from.currency),
        to: to,
        toAmount: toAmount,
        toTrading: await fxTrading(to.currency),
      ),
    );
  }, key);

  /// 거래 취소: 원 거래는 지우지 않고 같은 날짜의 반대분개를 남긴다.
  Future<PostResult> reverseEntry(String entryId, {required String key}) async {
    final original = await db.queryOne('SELECT event_date, kind FROM entry WHERE id = ?', [entryId]);
    if (original == null) return PostInvalid([tr('취소할 거래가 없어요')]);
    final rows = await db.query('SELECT account_id, currency, signed_minor FROM posting WHERE entry_id = ?', [entryId]);
    final postings = [
      for (final r in rows)
        PostingDraft(
          r.read<String>('account_id'),
          Currency.fromCode(r.read<String>('currency')),
          r.read<int>('signed_minor'),
        ),
    ];
    return postEntry(
      EntryCommand(
        kind: EntryKind.reversal,
        eventDate: LocalDate.parse(original.read<String>('event_date')),
        postings: buildReversal(postings),
        reversalOf: entryId,
        memo: tr('거래 취소'),
      ),
      key,
    );
  }

  // ---------------------------------------------------------------- 조회

  Future<int> entryCount() async => (await db.queryOne('SELECT COUNT(*) AS n FROM entry'))!.read<int>('n');

  Future<int> postingCount() async => (await db.queryOne('SELECT COUNT(*) AS n FROM posting'))!.read<int>('n');

  /// 원장 전체의 통화별 차변·대변 합계(시산표 검사). 정상이면 모두 0.
  Future<Map<Currency, int>> trialBalance() async {
    final rows = await db.query('SELECT currency, SUM(signed_minor) AS s FROM posting GROUP BY currency');
    return {for (final r in rows) Currency.fromCode(r.read<String>('currency')): r.read<int>('s')};
  }

  /// 기간 [from, toExclusive) 분류별 합계. 카드대금 납부·이체는 비용이 아니다.
  Future<List<CategoryTotal>> categoryTotals({
    required LocalDate from,
    required LocalDate toExclusive,
    required bool income,
  }) async {
    final rows = await db.query(
      'SELECT a.name, a.system_key, a.currency, SUM(p.signed_minor) AS s FROM posting p '
      'JOIN account a ON a.id = p.account_id JOIN entry e ON e.id = p.entry_id '
      'WHERE a.kind = ? AND e.event_date >= ? AND e.event_date < ? '
      'GROUP BY a.id HAVING SUM(p.signed_minor) <> 0 ORDER BY ABS(SUM(p.signed_minor)) DESC',
      [income ? 'income' : 'expense', from.toIso(), toExclusive.toIso()],
    );
    return [
      for (final r in rows)
        CategoryTotal(
          displayAccountName(r.read<String>('name'), r.readNullable<String>('system_key')),
          Currency.fromCode(r.read<String>('currency')),
          income ? -r.read<int>('s') : r.read<int>('s'),
        ),
    ];
  }

  /// 기간 [from, toExclusive) 분류별 지출([currency]만). 취소한 거래는 반대분개로 빠진다.
  Future<Map<Category, int>> expenseByCategory({
    required LocalDate from,
    required LocalDate toExclusive,
    Currency currency = Currency.jpy,
  }) => categorySums(income: false, from: from, toExclusive: toExclusive, currency: currency);

  /// 기간 분류별 합계(양수 = 지출 또는 수입 금액). 취소로 0이 된 분류도 0으로 들어간다.
  Future<Map<Category, int>> categorySums({
    required bool income,
    required LocalDate from,
    required LocalDate toExclusive,
    Currency currency = Currency.jpy,
  }) async {
    final rows = await db.query(
      'SELECT a.system_key AS k, SUM(p.signed_minor) AS s FROM posting p '
      'JOIN account a ON a.id = p.account_id JOIN entry e ON e.id = p.entry_id '
      'WHERE a.kind = ? AND a.currency = ? AND e.event_date >= ? AND e.event_date < ? '
      'GROUP BY a.id',
      [income ? 'income' : 'expense', currency.code, from.toIso(), toExclusive.toIso()],
    );
    final out = <Category, int>{};
    for (final r in rows) {
      final parts = (r.readNullable<String>('k') ?? '').split(':');
      if (parts.length != 3 || parts[0] != 'cat') continue;
      final category = Category.values.where((c) => c.code == parts[1]).firstOrNull;
      if (category == null) continue;
      final s = r.read<int>('s');
      out[category] = (out[category] ?? 0) + (income ? -s : s);
    }
    return out;
  }

  /// 기간 보고서(엔화 합계). 다른 통화 지출은 통화별로 따로 담는다.
  Future<PeriodReport> report({
    required LocalDate from,
    required LocalDate toExclusive,
    required Map<Category, int> budgets,
  }) async {
    Map<Category, int> positive(Map<Category, int> m) => {
      for (final e in m.entries)
        if (e.value > 0) e.key: e.value,
    };
    final others = <Currency, int>{};
    for (final t in await categoryTotals(from: from, toExclusive: toExclusive, income: false)) {
      if (t.currency != Currency.jpy && t.amount > 0) others[t.currency] = (others[t.currency] ?? 0) + t.amount;
    }
    return PeriodReport(
      from: from,
      toExclusive: toExclusive,
      expenses: positive(await categorySums(income: false, from: from, toExclusive: toExclusive)),
      incomes: positive(await categorySums(income: true, from: from, toExclusive: toExclusive)),
      budgets: budgets,
      otherCurrencyExpense: others,
    );
  }

  /// 원장 지문: 계정·분개·분개행을 id 순으로 이어 붙인 SHA-256.
  /// 백업에서 복원하거나 화면 언어를 바꿔도 같아야 한다.
  Future<String> ledgerHash() async {
    const tables = [
      ('account', 'id, name, kind, type, currency, active, system_key, card_pay_day'),
      ('entry', 'id, event_date, kind, memo, idempotency_key, payload_hash, reversal_of, replaces, created_at'),
      ('posting', 'id, entry_id, account_id, currency, signed_minor, signed_base_jpy, rate_id, cost_basis_jpy'),
    ];
    final lines = <String>[];
    for (final (table, columns) in tables) {
      for (final r in await db.query('SELECT $columns FROM $table ORDER BY id')) {
        lines.add('$table|${r.data.values.map((v) => v == null ? '\u2205' : '$v').join('|')}');
      }
    }
    return sha256Hex(lines.join('\n'));
  }

  /// 처음 적은 지출 날짜(지운 지출은 빼고). 없으면 null.
  Future<LocalDate?> firstExpenseDate() async {
    // 지운(되돌린) 지출은 기록이 시작된 날로 치지 않는다.
    final r = await db.queryOne(
      'SELECT MIN(e.event_date) AS d FROM entry e '
      "WHERE e.kind = 'expense' AND NOT EXISTS (SELECT 1 FROM entry r WHERE r.reversal_of = e.id)",
    );
    final d = r?.readNullable<String>('d');
    return d == null ? null : LocalDate.parse(d);
  }

  Future<MonthLedger> month(LocalDate anyDayInMonth) async {
    final from = anyDayInMonth.firstOfMonth;
    final to = from.addMonthsClamped(1);
    return MonthLedger(
      month: from,
      entries: await entriesBetween(from, to),
      expenseByCategory: await categoryTotals(from: from, toExclusive: to, income: false),
      incomeByCategory: await categoryTotals(from: from, toExclusive: to, income: true),
    );
  }

  /// 기간 [from, to)의 거래(최근 순. 같은 시각이면 나중에 넣은 것이 먼저).
  Future<List<EntryView>> entriesBetween(LocalDate from, LocalDate to) async {
    final entryRows = await db.query(
      'SELECT e.id, e.event_date, e.kind, e.memo, e.reversal_of, e.created_at, '
      '(SELECT r.id FROM entry r WHERE r.reversal_of = e.id) AS reversed_by '
      'FROM entry e WHERE e.event_date >= ? AND e.event_date < ? '
      'ORDER BY e.event_date DESC, e.created_at DESC, e.rowid DESC',
      [from.toIso(), to.toIso()],
    );
    final postingRows = await db.query(
      'SELECT p.entry_id, p.account_id, a.name, a.system_key, a.type, p.currency, p.signed_minor '
      'FROM posting p JOIN account a ON a.id = p.account_id JOIN entry e ON e.id = p.entry_id '
      'WHERE e.event_date >= ? AND e.event_date < ? ORDER BY p.rowid',
      [from.toIso(), to.toIso()],
    );
    final byEntry = <String, List<PostingView>>{};
    for (final r in postingRows) {
      byEntry
          .putIfAbsent(r.read<String>('entry_id'), () => [])
          .add(
            PostingView(
              accountId: r.read<String>('account_id'),
              accountName: displayAccountName(r.read<String>('name'), r.readNullable<String>('system_key')),
              type: AccountType.fromCode(r.read<String>('type')),
              currency: Currency.fromCode(r.read<String>('currency')),
              signedMinor: r.read<int>('signed_minor'),
              systemKey: r.readNullable<String>('system_key'),
            ),
          );
    }
    return [
      for (final r in entryRows)
        EntryView(
          id: r.read<String>('id'),
          eventDate: LocalDate.parse(r.read<String>('event_date')),
          kind: EntryKind.fromCode(r.read<String>('kind')),
          memo: r.read<String>('memo'),
          postings: byEntry[r.read<String>('id')] ?? const [],
          createdAtMs: r.read<int>('created_at'),
          reversalOf: r.readNullable<String>('reversal_of'),
          reversedBy: r.readNullable<String>('reversed_by'),
        ),
    ];
  }
}

class _Abort implements Exception {
  const _Abort(this.result);

  final PostResult result;
}
