import 'dart:ui' show ImageFilter;

import 'package:material_ui/material_ui.dart';
import 'package:squared_core/squared_core.dart';

import '../data/repository.dart';
import '../theme.dart';
import 'common.dart';
import 'settle_sheet.dart';

/// Opens the "who owes what" window for one of Home's balance cards.
///
/// [owed] true lists everyone who owes me; false lists everyone I owe.
/// [payments] can hold payments in either direction; only the matching
/// side is shown. Tapping a row closes the window and opens the settle
/// sheet for that payment.
Future<void> showBalanceBreakdown(
  BuildContext context, {
  required bool owed,
  required Money total,
  required List<PendingPayment> payments,
}) async {
  final picked = await showDialog<PendingPayment>(
    context: context,
    // Light dim, so the page shows through the frosted glass.
    barrierColor: Colors.black.withValues(alpha: 0.35),
    builder: (_) =>
        BalanceBreakdown(owed: owed, total: total, payments: payments),
  );
  if (picked == null || !context.mounted) return;
  await showSettleSheet(
    context,
    groupId: picked.group.summary.id,
    from: picked.from,
    to: picked.to,
    amount: picked.amount,
    groupName: picked.group.summary.name,
  );
}

/// A window, at most 80% of the screen each way, with a table of each
/// person, their group and the amount, one row per group. Pops with the
/// payment whose row was tapped.
class BalanceBreakdown extends StatelessWidget {
  const BalanceBreakdown({
    super.key,
    required this.owed,
    required this.total,
    required this.payments,
  });

  final bool owed;
  final Money total;
  final List<PendingPayment> payments;

  /// Rows for this side, biggest first.
  List<PendingPayment> get rows => [
    for (final p in payments)
      if (owed ? p.to.isMe : p.from.isMe) p,
  ]..sort((a, b) => b.amount.minor.compareTo(a.amount.minor));

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final screen = MediaQuery.sizeOf(context);
    final list = rows;
    final amountColor = owed ? owedColor(context) : oweColor(context);
    // Very faint grid lines.
    final dark = context.sq.isDark;
    final grid = dark
        ? Colors.white.withValues(alpha: 0.08)
        : context.sq.ink.withValues(alpha: 0.07);
    final head = text.labelMedium?.copyWith(
      color: context.sq.mutedInk,
      fontWeight: FontWeight.w600,
    );

    Widget cell(Widget child, {bool end = false}) => Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
      child: Align(
        alignment: end ? Alignment.centerRight : Alignment.centerLeft,
        child: child,
      ),
    );

    // One tappable cell. All cells of a row share its height, so the whole
    // row responds and highlights together.
    Widget tapCell(PendingPayment p, Widget child, {bool end = false}) =>
        TableCell(
          verticalAlignment: TableCellVerticalAlignment.intrinsicHeight,
          child: TableRowInkWell(
            onTap: () => Navigator.of(context).pop(p),
            child: cell(child, end: end),
          ),
        );

    return Dialog(
      key: Key(owed ? 'breakdown-owed' : 'breakdown-owe'),
      // The glass draws its own translucent background.
      backgroundColor: Colors.transparent,
      surfaceTintColor: Colors.transparent,
      shadowColor: Colors.transparent,
      elevation: 0,
      insetPadding: EdgeInsets.symmetric(
        horizontal: screen.width * 0.1,
        vertical: screen.height * 0.1,
      ),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: screen.width * 0.8,
          maxHeight: screen.height * 0.8,
        ),
        child: EmeraldGlass(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 8, 4),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            owed ? 'You are owed' : 'You owe',
                            style: text.bodyMedium?.copyWith(
                              color: context.sq.mutedInk,
                            ),
                          ),
                          Text(
                            total.abs().format(),
                            style: text.headlineSmall?.copyWith(
                              fontWeight: FontWeight.w800,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      key: const Key('breakdown-close'),
                      tooltip: 'Close',
                      icon: const Icon(Icons.close_rounded),
                      onPressed: () => Navigator.of(context).pop(),
                    ),
                  ],
                ),
              ),
              if (list.isEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
                  child: Text(
                    owed
                        ? 'Nobody owes you anything right now.'
                        : "You don't owe anyone right now.",
                    style: text.bodyMedium?.copyWith(
                      color: context.sq.mutedInk,
                    ),
                  ),
                )
              else
                Flexible(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(14, 6, 14, 16),
                    child: DecoratedBox(
                      // Rows sit on a slightly deeper pane of the glass.
                      decoration: BoxDecoration(
                        color: dark
                            ? Colors.black.withValues(alpha: 0.22)
                            : Colors.white.withValues(alpha: 0.55),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      // Lets the tap highlight show above the pane.
                      child: Material(
                        type: MaterialType.transparency,
                        borderRadius: BorderRadius.circular(10),
                        clipBehavior: Clip.antiAlias,
                        child: Table(
                          key: const Key('breakdown-table'),
                          border: TableBorder.all(
                            color: grid,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          columnWidths: const {
                            0: FlexColumnWidth(1.25),
                            1: FlexColumnWidth(1),
                            2: IntrinsicColumnWidth(),
                          },
                          defaultVerticalAlignment:
                              TableCellVerticalAlignment.middle,
                          children: [
                            TableRow(
                              decoration: BoxDecoration(
                                color: dark
                                    ? Colors.white.withValues(alpha: 0.05)
                                    : context.sq.green.withValues(alpha: 0.08),
                              ),
                              children: [
                                cell(
                                  Text(
                                    owed ? 'Who owes you' : 'You owe',
                                    style: head,
                                  ),
                                ),
                                cell(Text('Group', style: head)),
                                cell(Text('Amount', style: head), end: true),
                              ],
                            ),
                            for (final p in list)
                              TableRow(
                                children: [
                                  tapCell(
                                    p,
                                    Row(
                                      children: [
                                        MemberAvatar(
                                          owed ? p.from : p.to,
                                          radius: 12,
                                        ),
                                        const SizedBox(width: 8),
                                        Flexible(
                                          child: Text(
                                            (owed ? p.from : p.to).name,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: text.bodyMedium?.copyWith(
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  tapCell(
                                    p,
                                    Text(
                                      p.group.summary.name,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: text.bodyMedium?.copyWith(
                                        color: context.sq.mutedInk,
                                      ),
                                    ),
                                  ),
                                  tapCell(
                                    p,
                                    Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Text(
                                          p.amount.format(),
                                          style: text.bodyMedium?.copyWith(
                                            color: amountColor,
                                            fontWeight: FontWeight.w700,
                                            fontFeatures: const [
                                              FontFeature.tabularFigures(),
                                            ],
                                          ),
                                        ),
                                        const SizedBox(width: 2),
                                        Icon(
                                          Icons.chevron_right_rounded,
                                          size: 16,
                                          color: context.sq.mutedInk,
                                        ),
                                      ],
                                    ),
                                    end: true,
                                  ),
                                ],
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Translucent emerald frosted glass: the page behind is blurred and tinted
/// deep green, with a soft glow at the top and a fine light edge.
class EmeraldGlass extends StatelessWidget {
  const EmeraldGlass({super.key, required this.child});

  final Widget child;

  static const radius = 22.0;

  @override
  Widget build(BuildContext context) {
    final dark = context.sq.isDark;
    final shape = BorderRadius.circular(radius);
    return DecoratedBox(
      key: const Key('emerald-glass'),
      decoration: BoxDecoration(
        borderRadius: shape,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: dark ? 0.30 : 0.10),
            blurRadius: 30,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: shape,
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 22, sigmaY: 22),
          child: Container(
            decoration: BoxDecoration(
              borderRadius: shape,
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: dark
                    ? [
                        const Color(0xFF1B4536).withValues(alpha: 0.78),
                        const Color(0xFF13251F).withValues(alpha: 0.82),
                        const Color(0xFF0E1B17).withValues(alpha: 0.86),
                      ]
                    : [
                        const Color(0xFFE6F6EE).withValues(alpha: 0.82),
                        const Color(0xFFF4FBF8).withValues(alpha: 0.80),
                        const Color(0xFFDDF1E8).withValues(alpha: 0.84),
                      ],
              ),
            ),
            foregroundDecoration: BoxDecoration(
              borderRadius: shape,
              border: Border.all(
                color: dark
                    ? Colors.white.withValues(alpha: 0.12)
                    : const Color(0xFF3F987C).withValues(alpha: 0.25),
              ),
            ),
            child: Stack(
              children: [
                // Emerald glow near the top.
                Positioned(
                  top: -70,
                  left: 40,
                  child: IgnorePointer(
                    child: Container(
                      width: 200,
                      height: 140,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: RadialGradient(
                          colors: [
                            const Color(0xFF34D399)
                                .withValues(alpha: dark ? 0.30 : 0.22),
                            const Color(0xFF34D399).withValues(alpha: 0),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                child,
              ],
            ),
          ),
        ),
      ),
    );
  }
}
