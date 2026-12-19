import 'package:material_ui/material_ui.dart';
import 'package:squared_core/squared_core.dart';

import '../data/models.dart';
import '../theme.dart';
import 'common.dart';
import 'settle_sheet.dart';

/// "Priya pays You £55.00   [Settle up]"
class SettleRow extends StatelessWidget {
  const SettleRow({
    super.key,
    required this.groupId,
    required this.from,
    required this.to,
    required this.amount,
    this.groupName,
    this.groupLabel,
  });

  final String groupId;
  final Member from;
  final Member to;
  final Money amount;

  /// Shown under the amount on the cross-group settle-up screen.
  final String? groupName;

  /// The group's name for the settle sheet and pay-link reference, when
  /// [groupName] is not shown (on the group's own page).
  final String? groupLabel;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    String name(Member m) => m.isMe ? 'You' : m.name;
    final verb = from.isMe ? 'pay' : 'pays';
    final iPay = from.isMe;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Row(
        children: [
          SizedBox(
            width: 70,
            height: 41,
            child: Stack(
              children: [
                MemberAvatar(from, radius: 18, ring: true),
                Positioned(
                  left: 29,
                  child: MemberAvatar(to, radius: 18, ring: true),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('${name(from)} $verb ${name(to)}', style: text.titleSmall),
                Text(
                  groupName == null
                      ? amount.format()
                      : '${amount.format()} · $groupName',
                  style: text.bodySmall?.copyWith(
                    color: iPay ? context.sq.owe : context.sq.greenDark,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
          FilledButton.tonal(
            style: FilledButton.styleFrom(
              minimumSize: const Size(0, 38),
              padding: const EdgeInsets.symmetric(horizontal: 14),
              backgroundColor: context.sq.mint,
              foregroundColor: context.sq.greenDark,
              textStyle: text.labelLarge?.copyWith(
                fontWeight: FontWeight.w600,
                fontSize: 14,
              ),
            ),
            onPressed: () => showSettleSheet(
              context,
              groupId: groupId,
              from: from,
              to: to,
              amount: amount,
              groupName: groupName ?? groupLabel,
            ),
            child: const Text('Settle up'),
          ),
        ],
      ),
    );
  }
}
