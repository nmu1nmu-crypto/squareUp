import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:squared/src/data/demo_repository.dart';
import 'package:squared/src/data/local_prefs.dart';
import 'package:squared/src/data/models.dart';
import 'package:squared/src/data/repository.dart';
import 'package:squared/src/data/settle_view.dart';
import 'package:squared_core/squared_core.dart';

/// Records every suggested payment the way the Settle up sheet does and
/// checks the groups really square up, for each mode the app offers:
/// simplified or not, per group or netted across groups, and in a settle
/// currency other than the group's.
void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  /// Everyone's balance in [g] is exactly zero: in every currency for a
  /// group kept in one currency or not simplified, and in [view]'s currency
  /// for a simplified group with bills in several (settled at today's
  /// rate).
  void expectSquare(GroupDetail g, SettleView view, String why) {
    final multi = {for (final e in g.expenses) e.amount.currency}.length > 1;
    // Not simplified, every pair's debt is saved in each currency it was
    // owed in, so even groups with several currencies square exactly.
    final balances = multi && view.simplify
        ? {view.currency: view.consolidated(g.balances)!}
        : g.balances;
    for (final e in balances.entries) {
      for (final b in e.value.entries) {
        expect(
          b.value,
          0,
          reason:
              '$why: ${g.summary.name} ${g.member(b.key).name} '
              '${e.key} ${b.value}',
        );
      }
    }
  }

  /// Record one suggested payment, as the sheet does.
  Future<void> record(DemoRepository repo, PendingPayment p) async {
    for (final part in p.ledger) {
      await repo.recordPayment(
        groupId: p.group.summary.id,
        fromMemberId: part.from,
        toMemberId: part.to,
        amount: part.amount,
      );
    }
  }

  /// Pays everything in every group until nothing is left. Returns rounds.
  Future<int> settleAll(DemoRepository repo) async {
    for (var round = 1; round <= 5; round++) {
      final view = await repo.loadSettleView();
      final all = [
        for (final g in await repo.loadAllGroups())
          ...PendingPayment.inGroup(g, view),
      ];
      if (all.isEmpty) return round - 1;
      for (final p in all) {
        await record(repo, p);
      }
    }
    return -1;
  }

  for (final simplify in [true, false]) {
    for (final currency in ['GBP', 'USD']) {
      final mode =
          '${simplify ? 'simplified' : 'not simplified'}, '
          'settling in $currency';
      test(
        'one round of suggested payments squares every group ($mode)',
        () async {
          await LocalPrefs.setSimplifyDebts(simplify);
          final repo = DemoRepository(settleCurrency: currency);
          final rounds = await settleAll(repo);
          expect(rounds, 1, reason: 'needed more than one round of payments');
          final view = await repo.loadSettleView();
          for (final g in await repo.loadAllGroups()) {
            expectSquare(g, view, mode);
          }
        },
      );
    }
  }

  for (final simplify in [true, false]) {
    test('settling across groups squares each group, and only the net changes '
        'hands (${simplify ? 'simplified' : 'not simplified'})', () async {
      await LocalPrefs.setSimplifyDebts(simplify);
      final repo = DemoRepository();
      final view = await repo.loadSettleView();
      final before = await repo.loadAllGroups();
      final (combined, _) = CombinedPayment.combine(
        PendingPayment.mine(before, view),
      );
      expect(combined, isNotEmpty);
      for (final c in combined) {
        // The net is what the legs add up to, from the payer's side.
        var net = 0;
        for (final l in c.legs) {
          net += l.from.userId == c.from.userId
              ? l.amount.minor
              : -l.amount.minor;
        }
        expect(net, c.amount.minor);
        for (final l in c.legs) {
          await record(repo, l);
        }
      }
      // Nothing left between me and anyone I settled across groups with.
      final left = PendingPayment.mine(
        await repo.loadAllGroups(),
        await repo.loadSettleView(),
      );
      for (final c in combined) {
        expect(
          left.where(
            (p) =>
                p.from.userId == c.other.userId ||
                p.to.userId == c.other.userId,
          ),
          isEmpty,
          reason: c.other.name,
        );
      }
    });
  }

  test('a group kept in one currency, settled in another, squares exactly '
      'for everyone, whatever their own settle currency', () async {
    final repo = DemoRepository(settleCurrency: 'USD');
    final view = await repo.loadSettleView();
    final golf = (await repo.loadAllGroups()).firstWhere(
      (g) => g.summary.name == 'Golf Weekend',
    );
    final pending = PendingPayment.inGroup(golf, view);
    expect(pending, isNotEmpty);
    for (final p in pending) {
      // Shown in dollars, saved in the group's pounds.
      expect(p.amount.currency, 'USD');
      expect(p.ledger.single.amount.currency, 'GBP');
      await record(repo, p);
    }
    final after = await repo.loadGroup(golf.summary.id);
    expect(after.balances.keys, ['GBP']);
    expectSquare(after, view, 'ledger');
    for (final other in ['USD', 'EUR', 'GBP', 'JPY']) {
      final theirs = SettleView(
        currency: other,
        rates: view.rates,
        simplify: view.simplify,
      );
      expect(
        PendingPayment.inGroup(after, theirs),
        isEmpty,
        reason: 'seen in $other',
      );
    }
  });

  test('a part payment is saved as the same share in the group currency', () {
    final shown = Money(5000, 'USD');
    final full = [(from: 'a', to: 'b', amount: Money(4000, 'GBP'))];
    expect(SettlePayment.toLedger(shown, shown, full), full);
    expect(SettlePayment.toLedger(Money(2500, 'USD'), shown, full), [
      (from: 'a', to: 'b', amount: Money(2000, 'GBP')),
    ]);
    // Owing each other in two currencies: both rows scale.
    final both = [
      (from: 'a', to: 'b', amount: Money(8000, 'EUR')),
      (from: 'b', to: 'a', amount: Money(1000, 'GBP')),
    ];
    expect(SettlePayment.toLedger(Money(2500, 'USD'), shown, both), [
      (from: 'a', to: 'b', amount: Money(4000, 'EUR')),
      (from: 'b', to: 'a', amount: Money(500, 'GBP')),
    ]);
  });

  for (final simplify in [true, false]) {
    test('the settle-up notice explains the amount '
        '(${simplify ? 'simplified' : 'bill by bill'})', () async {
      await LocalPrefs.setSimplifyDebts(simplify);
      final repo = DemoRepository();
      final view = await repo.loadSettleView();
      final golf = (await repo.loadAllGroups()).firstWhere(
        (g) => g.summary.name == 'Golf Weekend',
      );
      final p = PendingPayment.inGroup(
        golf,
        view,
      ).firstWhere((p) => p.from.isMe);
      final n = SettleNotice.build(
        from: p.from,
        to: p.to,
        paid: p.amount,
        legs: [p],
        view: view,
      );
      final json = n.toJson();
      final leg = (json['legs']! as List).single as Map<String, Object?>;
      final how = (leg['how']! as List).cast<String>();
      expect(json['simplified'], simplify);
      expect((json['amount']! as Map)['text'], p.amount.format());
      expect(leg['group_name'], 'Golf Weekend');
      if (simplify) {
        expect(
          how.any((l) => l.startsWith('James: paid £88.00, share £22.00')),
          isTrue,
          reason: '$how',
        );
      } else {
        expect(how.any((l) => l.contains('owes £')), isTrue, reason: '$how');
      }
      // James is on squareUp365 in the demo: he is told; I am not.
      expect(n.notify(me: p.from.userId), contains(p.to.userId));
      expect(n.notify(me: p.from.userId), isNot(contains(p.from.userId)));
    });
  }
}
