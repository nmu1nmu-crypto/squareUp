import 'package:material_ui/material_ui.dart';
import 'package:squared_core/squared_core.dart';

import 'models.dart';
import 'settle_view.dart';

/// Everything the screens need from the backend. Two implementations:
/// DemoRepository (sample data, no network) and SupabaseRepository.
///
/// Listeners are notified after any write so open screens can reload.
abstract class SquaredRepository extends ChangeNotifier {
  /// Groups I'm in, newest first.
  Future<List<GroupSummary>> loadGroups();
  Future<GroupDetail> loadGroup(String groupId);
  Future<void> addExpense(NewExpense expense);
  Future<void> recordPayment({
    required String groupId,
    required String fromMemberId,
    required String toMemberId,
    required Money amount,
  });

  Future<UserSettings> loadSettings();

  /// [auto] is true when the app picked it from the device's country.
  Future<void> setSettleCurrency(String currency, {bool auto = false});

  /// Latest daily rates (null if none are available yet).
  Future<ExchangeRates?> loadRates();

  /// Settings plus rates, ready for the screens.
  Future<SettleView> loadSettleView();
}

/// Totals across all groups for the Home header.
class OverallBalance {
  OverallBalance(this.owedToMe, this.iOwe);
  final Money owedToMe;
  final Money iOwe;
  Money get net => owedToMe - iOwe;

  /// One entry in the settle currency, plus extra entries only for groups
  /// whose currencies could not be converted.
  static List<OverallBalance> from(List<GroupSummary> groups, SettleView view) {
    final owed = <String, int>{};
    final owe = <String, int>{};
    void add(Money m) {
      if (m.isPositive) owed[m.currency] = (owed[m.currency] ?? 0) + m.minor;
      if (m.isNegative) owe[m.currency] = (owe[m.currency] ?? 0) - m.minor;
    }

    for (final g in groups) {
      final total = view.myTotal(g);
      if (total != null) {
        add(total);
      } else {
        g.myBalances.forEach(add);
      }
    }
    final currencies = {...owed.keys, ...owe.keys}.toList()
      ..sort(
        (a, b) =>
            a == view.currency ? -1 : (b == view.currency ? 1 : a.compareTo(b)),
      );
    return [
      for (final c in currencies)
        OverallBalance(Money(owed[c] ?? 0, c), Money(owe[c] ?? 0, c)),
    ];
  }
}
