import 'dart:convert';

import '../i18n/i18n.dart';
import 'local_date.dart';
import 'money.dart';
import 'rational.dart';

/// 복식부기 계정 분류. 차변(debit)을 양수로 기록한다.
enum AccountKind { asset, liability, equity, income, expense }

/// 계정 종류. 사용자가 만드는 지갑·카드와 시스템이 만드는 계정을 구분한다.
enum AccountType {
  bank('bank', '은행', AccountKind.asset, liquid: true, userCreatable: true),
  cash('cash', '현금', AccountKind.asset, liquid: true, userCreatable: true),
  ewallet('ewallet', '전자지갑', AccountKind.asset, liquid: true, userCreatable: true),
  deposit('deposit', '보증금', AccountKind.asset, userCreatable: true),
  card('card', '카드', AccountKind.liability, userCreatable: true),
  openingEquity('opening_equity', '기초자본', AccountKind.equity),
  fxTrading('fx_trading', '환전 정산', AccountKind.equity),
  income('income', '수입 분류', AccountKind.income),
  expense('expense', '지출 분류', AccountKind.expense);

  const AccountType(this.code, this.koLabel, this.kind, {this.liquid = false, this.userCreatable = false});

  final String code;
  final String koLabel;
  String get label => tr(koLabel);
  final AccountKind kind;

  /// 즉시 사용 가능한 돈에 포함되는가(보증금·카드·미수·선급은 제외).
  final bool liquid;
  final bool userCreatable;

  static AccountType fromCode(String code) =>
      values.firstWhere((t) => t.code == code, orElse: () => throw ArgumentError(code));
}

/// 거래 분류. 지출·수입 분류는 통화별 손익 계정으로 원장에 기록된다.
/// 분류는 세법상 과세 분류와 독립적이다. [travelOnly]는 여행자 모드에서만 고를 수 있다.
enum Category {
  food('food', '식비'),
  housing('housing', '주거비'),
  tuition('tuition', '학비'),
  transport('transport', '교통비'),
  phone('phone', '통신비'),
  utilities('utilities', '공과금'),
  insurance('insurance', '보험·연금'),
  tax('tax', '세금'),
  fee('fee', '수수료'),
  daily('daily', '생활용품'),
  medical('medical', '의료'),
  study('study', '교재·학용품'),
  leisure('leisure', '여가'),
  lodging('lodging', '숙박', travelOnly: true),
  shopping('shopping', '쇼핑', travelOnly: true),
  sightseeing('sightseeing', '관광·입장료', travelOnly: true),
  otherExpense('other_expense', '기타 지출'),
  salary('salary', '급여', isIncome: true),
  scholarship('scholarship', '장학금', isIncome: true),
  family('family', '가족지원', isIncome: true),
  taxRefund('tax_refund', '면세 환급', isIncome: true, travelOnly: true),
  otherIncome('other_income', '기타 수입', isIncome: true);

  const Category(this.code, this.koLabel, {this.isIncome = false, this.travelOnly = false});

  final String code;

  /// 저장·키에 쓰는 한국어 원문. 화면에는 [label].
  final String koLabel;
  String get label => tr(koLabel);
  final bool isIncome;
  final bool travelOnly;

  static Category fromCode(String code) =>
      values.firstWhere((c) => c.code == code, orElse: () => throw ArgumentError(code));

  /// 유학생 모드에서 고르는 분류.
  static List<Category> get expenses => values.where((c) => !c.isIncome && !c.travelOnly).toList();
  static List<Category> get incomes => values.where((c) => c.isIncome && !c.travelOnly).toList();

  /// 여행자 모드에서 고르는 분류(자주 쓰는 순서).
  static const List<Category> travelExpenses = [
    food,
    lodging,
    transport,
    shopping,
    sightseeing,
    phone,
    daily,
    medical,
    fee,
    otherExpense,
  ];
  static const List<Category> travelIncomes = [taxRefund, family, otherIncome];

  String systemKey(Currency currency) => 'cat:$code:${currency.code}';
}

String openingEquityKey(Currency c) => 'opening:${c.code}';
String fxTradingKey(Currency c) => 'fx:${c.code}';

/// 화면에 보일 계정 이름. 분류·시스템 계정은 저장된 한국어 이름 대신 지금 언어로,
/// 사용자가 만든 지갑·카드는 적은 이름 그대로.
String displayAccountName(String stored, String? systemKey) {
  final parts = (systemKey ?? '').split(':');
  if (parts.length == 3 && parts[0] == 'cat') {
    final c = Category.values.where((c) => c.code == parts[1]).firstOrNull;
    if (c != null) return c.label;
  }
  if (parts.length == 2 && parts[0] == 'opening') return tr('기초자본({code})', {'code': parts[1]});
  if (parts.length == 2 && parts[0] == 'fx') return tr('환전 정산({code})', {'code': parts[1]});
  return stored;
}

enum EntryKind {
  opening('opening', '기초잔액'),
  expense('expense', '지출'),
  income('income', '수입'),
  transfer('transfer', '이체'),
  exchange('exchange', '환전'),
  reversal('reversal', '취소');

  const EntryKind(this.code, this.koLabel);

  final String code;
  final String koLabel;
  String get label => tr(koLabel);

  static EntryKind fromCode(String code) =>
      values.firstWhere((k) => k.code == code, orElse: () => throw ArgumentError(code));
}

/// 분개 작성에 필요한 계정 정보.
class AccountRef {
  const AccountRef({required this.id, required this.currency, required this.type});

  final String id;
  final Currency currency;
  final AccountType type;

  AccountKind get kind => type.kind;
}

class PostingDraft {
  const PostingDraft(this.accountId, this.currency, this.signedMinor);

  final String accountId;
  final Currency currency;

  /// 차변 양수, 대변 음수.
  final int signedMinor;

  Map<String, Object> toJson() => {'a': accountId, 'c': currency.code, 'm': signedMinor};
}

/// 예정(학비·급여 등) 발생분과 실제 거래의 연결.
class MatchDraft {
  const MatchDraft(this.occurrenceId, this.matchedMinor);

  final String occurrenceId;
  final int matchedMinor;
}

/// 저장 유스케이스에 들어가는 거래 명령.
class EntryCommand {
  const EntryCommand({
    required this.kind,
    required this.eventDate,
    required this.postings,
    this.memo = '',
    this.reversalOf,
    this.match,
  });

  final EntryKind kind;
  final LocalDate eventDate;
  final List<PostingDraft> postings;
  final String memo;
  final String? reversalOf;
  final MatchDraft? match;

  /// 같은 키의 재시도인지, 다른 내용인지 구분하는 결정론적 payload.
  String canonicalPayload() {
    final sorted = [...postings]
      ..sort((a, b) {
        final c = a.accountId.compareTo(b.accountId);
        if (c != 0) return c;
        final d = a.currency.code.compareTo(b.currency.code);
        if (d != 0) return d;
        return a.signedMinor.compareTo(b.signedMinor);
      });
    return jsonEncode({
      'kind': kind.code,
      'date': eventDate.toIso(),
      'memo': memo,
      'postings': [for (final p in sorted) p.toJson()],
      'reversalOf': reversalOf,
      'match': match == null ? null : {'o': match!.occurrenceId, 'm': match!.matchedMinor},
    });
  }
}

/// 원장 규칙 위반(사용자에게 보여줄 한국어 메시지).
class LedgerRuleException implements Exception {
  const LedgerRuleException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// 저장 전 분개 검증: 최소 2행, 0원 행 금지, 통화별 차변·대변 합계 0.
List<String> validatePostings(List<PostingDraft> postings) {
  final errors = <String>[];
  if (postings.length < 2) errors.add(tr('돈이 오간 곳이 두 줄 이상 있어야 해요'));
  final sums = <Currency, int>{};
  for (final p in postings) {
    if (p.signedMinor == 0) errors.add(tr('0원인 줄은 저장할 수 없어요'));
    if (p.signedMinor.abs() > maxEntryMinor) errors.add(tr('금액이 허용 범위를 넘어요'));
    sums[p.currency] = (sums[p.currency] ?? 0) + p.signedMinor;
  }
  sums.forEach((currency, sum) {
    if (sum != 0) {
      errors.add(
        tr('{code}: 들어간 돈과 나온 돈이 {amount}만큼 안 맞아요', {
          'code': currency.code,
          'amount': formatNumber(sum.abs(), currency),
        }),
      );
    }
  });
  return errors;
}

void _requirePositive(int amount) {
  if (amount <= 0) throw LedgerRuleException(tr('0보다 큰 금액을 입력해 주세요'));
  if (amount > maxEntryMinor) throw LedgerRuleException(tr('금액이 너무 커요'));
}

void _requireSameCurrency(AccountRef a, AccountRef b) {
  if (a.currency != b.currency) {
    throw LedgerRuleException(tr('두 지갑의 통화가 달라요. 통화가 다르면 환전으로 넣어 주세요'));
  }
}

/// 기초잔액. 자산은 차변, 카드 미납 같은 부채는 대변. 상대계정은 기초자본.
List<PostingDraft> buildOpening({required AccountRef account, required AccountRef openingEquity, required int amount}) {
  _requirePositive(amount);
  _requireSameCurrency(account, openingEquity);
  final sign = switch (account.kind) {
    AccountKind.asset => 1,
    AccountKind.liability => -1,
    _ => throw LedgerRuleException(tr('지갑·카드만 기초잔액을 넣을 수 있어요')),
  };
  return [
    PostingDraft(account.id, account.currency, sign * amount),
    PostingDraft(openingEquity.id, openingEquity.currency, -sign * amount),
  ];
}

/// 지출. 카드로 결제하면 비용과 카드채무가 함께 생기고 현금은 움직이지 않는다.
List<PostingDraft> buildExpense({required AccountRef category, required AccountRef payFrom, required int amount}) {
  _requirePositive(amount);
  if (category.kind != AccountKind.expense) {
    throw LedgerRuleException(tr('지출 분류를 골라 주세요'));
  }
  if (payFrom.kind != AccountKind.asset && payFrom.kind != AccountKind.liability) {
    throw LedgerRuleException(tr('결제 수단은 지갑이나 카드여야 해요'));
  }
  _requireSameCurrency(category, payFrom);
  return [PostingDraft(category.id, category.currency, amount), PostingDraft(payFrom.id, payFrom.currency, -amount)];
}

/// 수입. 받은 지갑이 차변, 수입 분류가 대변.
List<PostingDraft> buildIncome({required AccountRef category, required AccountRef receiveTo, required int amount}) {
  _requirePositive(amount);
  if (category.kind != AccountKind.income) {
    throw LedgerRuleException(tr('수입 분류를 골라 주세요'));
  }
  if (receiveTo.kind != AccountKind.asset) {
    throw LedgerRuleException(tr('받는 곳은 지갑이어야 해요'));
  }
  _requireSameCurrency(category, receiveTo);
  return [
    PostingDraft(receiveTo.id, receiveTo.currency, amount),
    PostingDraft(category.id, category.currency, -amount),
  ];
}

/// 같은 통화 계정 사이 이체. 받는 쪽이 카드면 카드대금 납부(채무 감소)다.
List<PostingDraft> buildTransfer({required AccountRef from, required AccountRef to, required int amount}) {
  _requirePositive(amount);
  if (from.id == to.id) throw LedgerRuleException(tr('보내는 곳과 받는 곳이 같아요'));
  for (final a in [from, to]) {
    if (a.kind != AccountKind.asset && a.kind != AccountKind.liability) {
      throw LedgerRuleException(tr('이체는 지갑·카드 사이에서만 할 수 있어요'));
    }
  }
  _requireSameCurrency(from, to);
  return [PostingDraft(to.id, to.currency, amount), PostingDraft(from.id, from.currency, -amount)];
}

/// 환전. 통화별로 환전 정산 계정을 거쳐 각 통화 안에서 대차가 맞는다.
/// 실제 체결 금액(보낸 금액·받은 금액)을 그대로 보존한다.
List<PostingDraft> buildExchange({
  required AccountRef from,
  required int fromAmount,
  required AccountRef fromTrading,
  required AccountRef to,
  required int toAmount,
  required AccountRef toTrading,
}) {
  _requirePositive(fromAmount);
  _requirePositive(toAmount);
  if (from.currency == to.currency) {
    throw LedgerRuleException(tr('같은 통화끼리는 이체로 입력해 주세요'));
  }
  if (from.kind != AccountKind.asset || to.kind != AccountKind.asset) {
    throw LedgerRuleException(tr('환전은 지갑 사이에서만 할 수 있어요'));
  }
  _requireSameCurrency(from, fromTrading);
  _requireSameCurrency(to, toTrading);
  return [
    PostingDraft(fromTrading.id, from.currency, fromAmount),
    PostingDraft(from.id, from.currency, -fromAmount),
    PostingDraft(to.id, to.currency, toAmount),
    PostingDraft(toTrading.id, to.currency, -toAmount),
  ];
}

/// 반대분개(취소). 원 거래 행의 부호를 모두 뒤집는다.
List<PostingDraft> buildReversal(List<PostingDraft> original) => [
  for (final p in original) PostingDraft(p.accountId, p.currency, -p.signedMinor),
];

/// 계정 성격에 맞춘 표시 잔액. 자산·비용은 차변 합, 부채·자본·수입은 대변 합.
int naturalBalance(AccountKind kind, int debitPositiveSum) => switch (kind) {
  AccountKind.asset || AccountKind.expense => debitPositiveSum,
  _ => -debitPositiveSum,
};

class AccountBalance {
  const AccountBalance({
    required this.id,
    required this.name,
    required this.type,
    required this.currency,
    required this.balance,
    this.active = true,
    this.cardPayDay,
    this.balanceUnset = false,
  });

  final String id;
  final String name;
  final AccountType type;
  final Currency currency;

  /// 자연 부호 잔액. 카드는 양수가 미납액.
  final int balance;
  final bool active;
  final int? cardPayDay;

  /// 잔액을 아직 넣지 않은 지갑(만들 때 잔액 칸을 비움). [balance]는 기록한 거래만 더한 값이라 지금 잔액이 아니다.
  final bool balanceUnset;

  AccountRef get ref => AccountRef(id: id, currency: currency, type: type);
}

/// 재무상태 요약(Q43): 순자산, 사용가능액, 통화별 합계.
///
/// 잔액을 아직 넣지 않은 지갑은 합계에 넣지 않고 [unset](닫지 않은 것)에 따로 모은다.
class BalanceSummary {
  BalanceSummary(List<AccountBalance> balances) {
    for (final b in balances) {
      if (b.balanceUnset) {
        if (b.active) unset.add(b);
        continue;
      }
      if (b.type.kind == AccountKind.asset) {
        assets[b.currency] = (assets[b.currency] ?? 0) + b.balance;
        if (b.type.liquid && b.active) {
          liquid[b.currency] = (liquid[b.currency] ?? 0) + b.balance;
        }
      } else if (b.type.kind == AccountKind.liability) {
        liabilities[b.currency] = (liabilities[b.currency] ?? 0) + b.balance;
      }
    }
  }

  final Map<Currency, int> assets = {};
  final Map<Currency, int> liabilities = {};
  final Map<Currency, int> liquid = {};

  /// 잔액을 아직 넣지 않아 합계에서 뺀 지갑(닫지 않은 것).
  final List<AccountBalance> unset = [];

  /// 즉시 사용 가능한 엔화(은행·현금·전자지갑). 보증금·카드 한도·원화는 제외.
  int get availableJpy => liquid[Currency.jpy] ?? 0;

  Map<Currency, int> get netWorth {
    final out = <Currency, int>{};
    for (final c in {...assets.keys, ...liabilities.keys}) {
      out[c] = (assets[c] ?? 0) - (liabilities[c] ?? 0);
    }
    return out;
  }
}

/// 저축률 = (수입 − 비용) / 수입. 수입이 0 이하이면 산출 불가(null).
Rational? savingsRate({required int income, required int expense}) {
  if (income <= 0) return null;
  return Rational.of(income - expense, income);
}
