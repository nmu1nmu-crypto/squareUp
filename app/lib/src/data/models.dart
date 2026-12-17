import 'package:squared_core/squared_core.dart';

/// A person in a group. [userId] is null for placeholders (friends who are
/// not on Squared yet).
class Member {
  const Member({
    required this.id,
    required this.name,
    this.userId,
    this.isMe = false,
  });

  final String id;
  final String name;
  final String? userId;
  final bool isMe;

  bool get isPlaceholder => userId == null;

  String get initials {
    final parts = name.trim().split(RegExp(r'\s+'))
      ..removeWhere((p) => p.isEmpty);
    if (parts.isEmpty) return '?';
    if (parts.length == 1) {
      final p = parts.first;
      return p.substring(0, p.length < 2 ? p.length : 2).toUpperCase();
    }
    return (parts.first[0] + parts.last[0]).toUpperCase();
  }
}

/// Card on the Home screen.
class GroupSummary {
  const GroupSummary({
    required this.id,
    required this.name,
    this.emoji,
    required this.myBalances,
    required this.memberCount,
  });

  final String id;
  final String name;

  /// Optional emoji shown on the group's tile; falls back to its initial.
  final String? emoji;

  /// What the group owes me (positive) or I owe (negative), per currency.
  final List<Money> myBalances;
  final int memberCount;
}

class ExpenseItem {
  const ExpenseItem({
    required this.id,
    required this.description,
    required this.categoryId,
    required this.amount,
    required this.date,
    required this.paidBy,
    required this.myShare,
    required this.iPaid,
  });

  final String id;
  final String description;
  final String categoryId;
  final Money amount;
  final DateTime date;

  /// Display text, e.g. "Tom" or "Tom and Sarah".
  final String paidBy;

  /// My effect on this expense: positive if I lent, negative if I borrowed.
  final Money myShare;
  final bool iPaid;
}

class PaymentItem {
  const PaymentItem({
    required this.id,
    required this.from,
    required this.to,
    required this.amount,
    required this.date,
  });

  final String id;
  final Member from;
  final Member to;
  final Money amount;
  final DateTime date;
}

class GroupDetail {
  const GroupDetail({
    required this.summary,
    required this.members,
    required this.expenses,
    required this.payments,
    required this.balances,
    required this.defaultCurrency,
  });

  final GroupSummary summary;
  final List<Member> members;
  final List<ExpenseItem> expenses;
  final List<PaymentItem> payments;

  /// Net balance by currency, then member id.
  final Map<String, Map<String, int>> balances;
  final String defaultCurrency;

  Member member(String id) => members.firstWhere((m) => m.id == id);
  Member? get me => members.where((m) => m.isMe).firstOrNull;

  /// "Who pays whom" to settle up, per currency.
  Map<String, List<Transfer<String>>> get suggestedPayments => {
    for (final e in balances.entries)
      if (e.value.values.any((v) => v != 0)) e.key: simplifyDebts(e.value),
  };
}

/// What the Add Expense screen sends to the repository. Amounts are minor
/// units and already split with the rounding rule.
class NewExpense {
  const NewExpense({
    required this.groupId,
    required this.description,
    required this.currency,
    required this.amountMinor,
    required this.method,
    required this.categoryId,
    required this.paid,
    required this.owed,
    this.notes,
    this.inputs = const {},
  });

  final String groupId;
  final String description;
  final String currency;
  final int amountMinor;
  final SplitMethod method;
  final String categoryId;
  final Map<String, int> paid;
  final Map<String, int> owed;
  final String? notes;

  /// The numbers the person typed per member (basis points or shares), kept
  /// so the split can be edited later.
  final Map<String, int> inputs;
}

class Category {
  const Category(this.id, this.name, this.emoji);
  final String id;
  final String name;
  final String emoji;
}

/// Mirrors the categories seeded in the database migration.
const categories = <Category>[
  Category('general', 'General', '🧾'),
  Category('food', 'Food & drink', '🍽️'),
  Category('groceries', 'Groceries', '🛒'),
  Category('transport', 'Transport', '🚕'),
  Category('accommodation', 'Accommodation', '🏨'),
  Category('entertainment', 'Entertainment', '🎟️'),
  Category('utilities', 'Bills & utilities', '💡'),
  Category('rent', 'Rent', '🏠'),
  Category('shopping', 'Shopping', '🛍️'),
  Category('travel', 'Travel', '✈️'),
  Category('sport', 'Sport', '⛳'),
  Category('gifts', 'Gifts', '🎁'),
  Category('other', 'Other', '•'),
];

Category categoryById(String id) =>
    categories.firstWhere((c) => c.id == id, orElse: () => categories.first);
