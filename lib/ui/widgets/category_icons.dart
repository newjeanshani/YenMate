import 'package:material_ui/material_ui.dart';

import '../../data/ledger_repository.dart';
import '../../domain/ledger.dart';

/// 분류 아이콘. 목록에서 글자를 읽기 전에 무슨 거래인지 알아보게 돕는다(이름은 늘 함께 보인다).
IconData categoryIcon(Category c) => switch (c) {
  Category.food => Icons.restaurant_outlined,
  Category.housing => Icons.home_outlined,
  Category.tuition => Icons.school_outlined,
  Category.transport => Icons.train_outlined,
  Category.phone => Icons.smartphone_outlined,
  Category.utilities => Icons.bolt_outlined,
  Category.insurance => Icons.health_and_safety_outlined,
  Category.tax => Icons.account_balance_outlined,
  Category.fee => Icons.receipt_outlined,
  Category.daily => Icons.shopping_basket_outlined,
  Category.medical => Icons.local_hospital_outlined,
  Category.study => Icons.menu_book_outlined,
  Category.leisure => Icons.local_activity_outlined,
  Category.lodging => Icons.hotel_outlined,
  Category.shopping => Icons.shopping_bag_outlined,
  Category.sightseeing => Icons.photo_camera_outlined,
  Category.otherExpense => Icons.more_horiz,
  Category.salary => Icons.work_outline,
  Category.scholarship => Icons.workspace_premium_outlined,
  Category.family => Icons.family_restroom_outlined,
  Category.taxRefund => Icons.price_check_outlined,
  Category.otherIncome => Icons.add_card_outlined,
};

/// 분류 계정 키('cat:<code>:<통화>')의 분류.
Category? categoryOfKey(String? systemKey) {
  final parts = (systemKey ?? '').split(':');
  if (parts.length != 3 || parts[0] != 'cat') return null;
  return Category.values.where((c) => c.code == parts[1]).firstOrNull;
}

/// 거래의 분류(지출·수입만).
Category? categoryOfEntry(EntryView e) {
  if (e.kind != EntryKind.expense && e.kind != EntryKind.income) return null;
  for (final p in e.postings) {
    final c = categoryOfKey(p.systemKey);
    if (c != null) return c;
  }
  return null;
}

/// 거래 목록의 아이콘.
IconData entryIcon(EntryView e) {
  switch (e.kind) {
    case EntryKind.transfer:
      return e.isCardPayment ? Icons.credit_card_outlined : Icons.swap_horiz;
    case EntryKind.exchange:
      return Icons.swap_horizontal_circle_outlined;
    case EntryKind.opening:
      return Icons.account_balance_wallet_outlined;
    case EntryKind.reversal:
      return Icons.undo;
    case EntryKind.expense:
    case EntryKind.income:
      final c = categoryOfEntry(e);
      if (c != null) return categoryIcon(c);
      return e.kind == EntryKind.income ? Icons.savings_outlined : Icons.payments_outlined;
  }
}

/// 지갑 종류 아이콘(지갑 목록·고르기).
IconData walletIcon(AccountType type) => switch (type) {
  AccountType.bank => Icons.account_balance_outlined,
  AccountType.cash => Icons.payments_outlined,
  AccountType.ewallet => Icons.phone_iphone_outlined,
  AccountType.deposit => Icons.lock_clock_outlined,
  AccountType.card => Icons.credit_card_outlined,
  _ => Icons.account_balance_wallet_outlined,
};
