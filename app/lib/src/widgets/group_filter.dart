import 'package:material_ui/material_ui.dart';

import '../theme.dart';

/// Pill that opens a menu: "All groups", then each group listed. Used on
/// Activity and Settle up.
class GroupFilter extends StatelessWidget {
  const GroupFilter({
    super.key,
    required this.groups,
    required this.selected,
    required this.onChanged,
    this.allLabel = 'All groups',
    this.tooltip = 'Filter by group',
    this.icon = Icons.filter_list_rounded,
  });

  /// The choices, id to label. Null [selected] means [allLabel].
  final Map<String, String> groups;
  final String allLabel;
  final String tooltip;
  final IconData icon;
  final String? selected;
  final ValueChanged<String?> onChanged;

  static const _all = '';

  @override
  Widget build(BuildContext context) {
    final sq = context.sq;
    final active = selected != null;
    final label = active ? groups[selected]! : allLabel;
    final ink = active ? sq.greenDark : sq.ink;
    return PopupMenuButton<String>(
      tooltip: tooltip,
      position: PopupMenuPosition.under,
      offset: const Offset(0, 6),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      initialValue: selected ?? _all,
      onSelected: (v) => onChanged(v == _all ? null : v),
      itemBuilder: (context) => [
        CheckedPopupMenuItem(
          value: _all,
          checked: !active,
          child: Text(allLabel),
        ),
        const PopupMenuDivider(),
        for (final e in groups.entries)
          CheckedPopupMenuItem(
            value: e.key,
            checked: e.key == selected,
            child: Text(e.value, overflow: TextOverflow.ellipsis),
          ),
      ],
      child: Container(
        padding: const EdgeInsets.fromLTRB(14, 8, 10, 8),
        decoration: BoxDecoration(
          color: active ? sq.mint : sq.card,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: active ? sq.mintStrong : sq.line),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 18, color: ink),
            const SizedBox(width: 6),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 220),
              child: Text(
                label,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.titleSmall
                    ?.copyWith(color: ink, fontWeight: FontWeight.w600),
              ),
            ),
            const SizedBox(width: 2),
            Icon(Icons.keyboard_arrow_down_rounded, size: 20, color: ink),
          ],
        ),
      ),
    );
  }
}
