import 'package:material_ui/material_ui.dart';
import 'package:squared_core/squared_core.dart';

import '../data/models.dart';
import '../data/settle_view.dart';
import '../theme.dart';
import 'common.dart';

/// How "Simplify payments" got from the bills to the fewest payments, for
/// one group. Three steps:
///
/// 1. Where everyone stands: each person's net (paid minus their share) as a
///    bar left (owes) or right (is owed) of a centre line.
/// 2. From the bills: who owes whom straight from the expenses. Debts that
///    simplifying removes are crossed out.
/// 3. Simplified: the payments that bring everyone to zero.
///
/// Only for groups where [simplifies] is true; otherwise the bills and the
/// payments are the same list.
class SettleMathsCard extends StatelessWidget {
  const SettleMathsCard({super.key, required this.group, required this.view});

  final GroupDetail group;
  final SettleView view;

  /// Payments with and without simplifying, in the currency shown.
  static (List<SettlePayment>, List<SettlePayment>) plans(
    GroupDetail g,
    SettleView view,
  ) {
    SettleView copy(bool simplify) => SettleView(
      currency: view.currency,
      rates: view.rates,
      sampleRates: view.sampleRates,
      simplify: simplify,
    );
    return (copy(false).payments(g), copy(true).payments(g));
  }

  /// Whether simplifying changes anything in [g]. When it doesn't, the
  /// payments from the bills are the payments, so there's nothing to explain.
  static bool simplifies(GroupDetail g, SettleView view) {
    final (direct, simple) = plans(g, view);
    if (direct.length != simple.length) return true;
    String key(SettlePayment p) =>
        '${p.currency}|${p.transfer.from}|${p.transfer.to}|${p.transfer.amount}';
    final a = direct.map(key).toList()..sort();
    final b = simple.map(key).toList()..sort();
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return true;
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final sq = context.sq;
    final text = Theme.of(context).textTheme;
    final (direct, simple) = plans(group, view);
    final saved = direct.length - simple.length;

    // Net per currency shown, then member: what the simplified payments move.
    final nets = <String, Map<String, int>>{};
    for (final p in simple) {
      final n = nets[p.currency] ??= {
        for (final m in group.settleMembers) m.id: 0,
      };
      n[p.transfer.to] = (n[p.transfer.to] ?? 0) + p.transfer.amount;
      n[p.transfer.from] = (n[p.transfer.from] ?? 0) - p.transfer.amount;
    }
    final kept = {for (final p in simple) (p.transfer.from, p.transfer.to)};

    Widget label(String s, {String? trailing}) => Padding(
      padding: const EdgeInsets.only(top: 18, bottom: 8),
      child: Row(
        children: [
          Text(
            s.toUpperCase(),
            style: text.labelSmall?.copyWith(
              color: sq.mutedInk,
              letterSpacing: 1.1,
              fontWeight: FontWeight.w700,
            ),
          ),
          const Spacer(),
          if (trailing != null)
            Text(
              trailing,
              style: text.labelSmall?.copyWith(color: sq.mutedInk),
            ),
        ],
      ),
    );

    return SoftCard(
      key: Key('settle-maths-${group.summary.id}'),
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(Icons.calculate_rounded, color: sq.greenDark, size: 22),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  group.summary.name,
                  style: text.titleMedium,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              _SavedPill(saved: saved, before: direct.length),
            ],
          ),
          label('Where everyone stands'),
          for (final e in nets.entries)
            _NetBars(
              group: group,
              currency: e.key,
              // People who are already square have nothing to show.
              nets: {
                for (final n in e.value.entries)
                  if (n.value != 0) n.key: n.value,
              },
            ),
          for (final m in group.settleMembers.where((m) => m.isCouple))
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                '${m.youName} together: ${coupleParts(group, m, view)}',
                key: Key('settle-maths-couple-${m.id}'),
                style: text.bodySmall?.copyWith(color: sq.mutedInk),
              ),
            ),
          if (_square(nets).isNotEmpty)
            Padding(
              key: Key('settle-maths-square-${group.summary.id}'),
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                'Already square: ${_square(nets).join(', ')}',
                style: text.bodySmall?.copyWith(color: sq.mutedInk),
              ),
            ),
          label('From the bills', trailing: _count(direct.length)),
          for (final p in direct)
            _PaymentLine(
              group: group,
              payment: p,
              struck: !kept.contains((p.transfer.from, p.transfer.to)),
              muted: true,
            ),
          label('Simplified', trailing: _count(simple.length)),
          for (final p in simple) _PaymentLine(group: group, payment: p),
          const SizedBox(height: 10),
          Text(
            saved > 0
                ? 'Both ways leave everyone on zero. Simplifying just routes '
                      'the money through fewer people.'
                : 'Same number of payments, just routed differently. '
                      'Both ways leave everyone on zero.',
            key: Key('settle-maths-note-${group.summary.id}'),
            style: text.bodySmall?.copyWith(color: sq.mutedInk),
          ),
        ],
      ),
    );
  }

  /// Names of members who are square in every currency shown.
  List<String> _square(Map<String, Map<String, int>> nets) => [
    for (final m in group.settleMembers)
      if (nets.isNotEmpty && nets.values.every((n) => (n[m.id] ?? 0) == 0))
        m.youName,
  ];

  static String _count(int n) => n == 1 ? '1 payment' : '$n payments';
}

/// "Sam −£100.00, Alex +£10.00": what each half of a couple brings to their
/// joint balance.
String coupleParts(GroupDetail g, Member couple, SettleView view) {
  final c = view.consolidated(g.balances);
  final byCurrency = c == null ? g.balances : {view.currency: c};
  String amounts(Member m) {
    final parts = [
      for (final e in byCurrency.entries)
        if ((e.value[m.id] ?? 0) case final v when v != 0)
          '${v < 0 ? '−' : '+'}${Money(v.abs(), e.key).format()}',
    ];
    return parts.isEmpty ? Money.zero(view.currency).format() : parts.join(' ');
  }

  return [for (final m in couple.people) '${m.youName} ${amounts(m)}']
      .join(', ');
}

/// "7 → 3" pill: payments from the bills against simplified.
class _SavedPill extends StatelessWidget {
  const _SavedPill({required this.saved, required this.before});

  final int saved;
  final int before;

  @override
  Widget build(BuildContext context) {
    final sq = context.sq;
    final text = Theme.of(context).textTheme;
    final active = saved > 0;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: active ? sq.mint : sq.canvas,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: active ? sq.mintStrong : sq.line),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            '$before',
            style: text.labelMedium?.copyWith(
              color: sq.mutedInk,
              decoration: active ? TextDecoration.lineThrough : null,
            ),
          ),
          if (active) ...[
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Icon(
                Icons.arrow_forward_rounded,
                size: 14,
                color: sq.greenDark,
              ),
            ),
            Text(
              '${before - saved}',
              style: text.labelMedium?.copyWith(
                color: sq.greenDark,
                fontWeight: FontWeight.w800,
              ),
            ),
          ],
          const SizedBox(width: 4),
          Text(
            active
                ? 'payments'
                : (before == 1 ? 'payment, as is' : 'payments, as is'),
            style: text.labelMedium?.copyWith(
              color: active ? sq.greenDark : sq.mutedInk,
            ),
          ),
        ],
      ),
    );
  }
}

/// One bar per person from a centre line: left and red when they owe,
/// right and green when they're owed, a dot when they're square.
class _NetBars extends StatelessWidget {
  const _NetBars({
    required this.group,
    required this.currency,
    required this.nets,
  });

  final GroupDetail group;
  final String currency;
  final Map<String, int> nets;

  @override
  Widget build(BuildContext context) {
    final sq = context.sq;
    final text = Theme.of(context).textTheme;
    final entries = nets.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final most = entries.fold<int>(
      1,
      (m, e) => e.value.abs() > m ? e.value.abs() : m,
    );

    return Column(
      children: [
        for (final e in entries)
          Padding(
            key: Key('settle-maths-net-${e.key}'),
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(
              children: [
                MemberAvatar(group.settleMember(e.key), radius: 12),
                const SizedBox(width: 8),
                SizedBox(
                  width: group.summary.couples.isEmpty ? 64 : 88,
                  child: Text(
                    group.settleMember(e.key).youName,
                    style: text.bodySmall?.copyWith(
                      fontWeight: group.settleMember(e.key).isMe
                          ? FontWeight.w700
                          : null,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                Expanded(
                  child: LayoutBuilder(
                    builder: (context, box) {
                      final half = box.maxWidth / 2;
                      final w = half * e.value.abs() / most;
                      final up = e.value > 0;
                      final colour = up ? sq.greenDark : sq.owe;
                      final amount = Money(e.value, currency);
                      final tag = Text(
                        e.value == 0
                            ? 'square'
                            : '${up ? '+' : '−'}${amount.abs().format()}',
                        style: text.labelSmall?.copyWith(
                          color: e.value == 0 ? sq.mutedInk : colour,
                          fontWeight: FontWeight.w700,
                        ),
                      );
                      return SizedBox(
                        height: 22,
                        child: Stack(
                          clipBehavior: Clip.none,
                          children: [
                            // Centre line.
                            Positioned(
                              left: half - 0.5,
                              top: 0,
                              bottom: 0,
                              child: Container(width: 1, color: sq.line),
                            ),
                            if (e.value == 0)
                              Positioned(
                                left: half - 3,
                                top: 8,
                                child: CircleAvatar(
                                  radius: 3,
                                  backgroundColor: sq.mutedInk,
                                ),
                              )
                            else
                              Positioned(
                                left: up ? half : half - w,
                                top: 4,
                                child: Container(
                                  width: w,
                                  height: 14,
                                  decoration: BoxDecoration(
                                    gradient: LinearGradient(
                                      begin: up
                                          ? Alignment.centerLeft
                                          : Alignment.centerRight,
                                      end: up
                                          ? Alignment.centerRight
                                          : Alignment.centerLeft,
                                      colors: [
                                        colour.withValues(alpha: 0.35),
                                        colour,
                                      ],
                                    ),
                                    borderRadius: BorderRadius.horizontal(
                                      left: Radius.circular(up ? 2 : 7),
                                      right: Radius.circular(up ? 7 : 2),
                                    ),
                                  ),
                                ),
                              ),
                            // Amount sits on the empty side of the line.
                            Positioned(
                              top: 3,
                              left: up || e.value == 0 ? null : half + 6,
                              right: up || e.value == 0 ? half + 6 : null,
                              child: tag,
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

/// "Manoj owes Sue  £10.00", crossed out when simplifying removes it.
class _PaymentLine extends StatelessWidget {
  const _PaymentLine({
    required this.group,
    required this.payment,
    this.struck = false,
    this.muted = false,
  });

  final GroupDetail group;
  final SettlePayment payment;
  final bool struck;
  final bool muted;

  @override
  Widget build(BuildContext context) {
    final sq = context.sq;
    final text = Theme.of(context).textTheme;
    final from = group.settleMember(payment.transfer.from);
    final to = group.settleMember(payment.transfer.to);
    final mine = from.isMe || to.isMe;
    final colour = struck
        ? sq.mutedInk
        : from.isMe
        ? sq.owe
        : to.isMe
        ? sq.greenDark
        : (muted ? sq.mutedInk : sq.ink);
    final style = text.bodyMedium?.copyWith(
      color: struck || muted ? sq.mutedInk : sq.ink,
      fontWeight: mine && !struck && !muted ? FontWeight.w600 : null,
      decoration: struck ? TextDecoration.lineThrough : null,
      decorationColor: sq.mutedInk,
    );
    return Padding(
      key: Key(
        '${muted ? 'settle-maths-bill' : 'settle-maths-pay'}-'
        '${payment.transfer.from}-${payment.transfer.to}',
      ),
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Opacity(
        opacity: struck ? 0.6 : 1,
        child: Row(
          children: [
            MemberAvatar(from, radius: 10),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Icon(
                Icons.arrow_forward_rounded,
                size: 14,
                color: struck ? sq.mutedInk : sq.greenDark,
              ),
            ),
            MemberAvatar(to, radius: 10),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                '${from.youName} ${from.owes} ${to.youName}',
                style: style,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            Text(
              Money(payment.transfer.amount, payment.currency).format(),
              style: style?.copyWith(
                color: colour,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
