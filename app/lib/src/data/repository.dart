import 'package:material_ui/material_ui.dart';
import 'package:squared_core/squared_core.dart';

import 'models.dart';

/// Everything the screens need from the backend. Two implementations:
/// [DemoRepository] (sample data, no network) and SupabaseRepository.
///
/// Listeners are notified after any write so open screens can reload.
abstract class SquaredRepository extends ChangeNotifier {
  Future<List<GroupSummary>> loadGroups();
  Future<GroupDetail> loadGroup(String groupId);
  Future<void> addExpense(NewExpense expense);
  Future<void> recordPayment({
    required String groupId,
    required String fromMemberId,
    required String toMemberId,
    required Money amount,
  });
}

/// Totals across all groups for the Home header, per currency.
class OverallBalance {
  OverallBalance(this.owedToMe, this.iOwe);
  final Money owedToMe;
  final Money iOwe;
  Money get net => owedToMe - iOwe;

  static List<OverallBalance> from(List<GroupSummary> groups) {
    final owed = <String, int>{};
    final owe = <String, int>{};
    for (final g in groups) {
      for (final b in g.myBalances) {
        if (b.isPositive) owed[b.currency] = (owed[b.currency] ?? 0) + b.minor;
        if (b.isNegative) owe[b.currency] = (owe[b.currency] ?? 0) - b.minor;
      }
    }
    final currencies = {...owed.keys, ...owe.keys}.toList()..sort();
    return [
      for (final c in currencies)
        OverallBalance(Money(owed[c] ?? 0, c), Money(owe[c] ?? 0, c)),
    ];
  }
}
