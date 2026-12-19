import 'package:material_ui/material_ui.dart';
import 'package:squared_core/squared_core.dart';

import '../app_scope.dart';
import '../data/models.dart';
import '../data/settle_view.dart';
import '../theme.dart';
import '../widgets/common.dart';

enum _Period {
  month('This month'),
  quarter('3 months'),
  year('12 months'),
  all('All time');

  const _Period(this.label);
  final String label;

  DateTime? start(DateTime now) => switch (this) {
    month => DateTime(now.year, now.month),
    quarter => DateTime(now.year, now.month - 2),
    year => DateTime(now.year, now.month - 11),
    all => null,
  };
}

/// Charts of what was spent, by category and by month. In the settle
/// currency, across all groups or one group.
class SpendingScreen extends StatefulWidget {
  const SpendingScreen({super.key, this.groupId});
  final String? groupId;

  @override
  State<SpendingScreen> createState() => _SpendingScreenState();
}

class _SpendingScreenState extends State<SpendingScreen> {
  _Period _period = _Period.quarter;
  bool _mine = true;
  (List<GroupDetail>, SettleView)? _data;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_data == null) _load();
  }

  Future<void> _load() async {
    final repo = AppScope.of(context).repository;
    final pending = repo.loadSettleView();
    final groups = widget.groupId == null
        ? [
            for (final g in await repo.loadAllGroups())
              if (!g.summary.hidden) g,
          ]
        : [await repo.loadGroup(widget.groupId!)];
    final view = await pending;
    if (mounted) setState(() => _data = (groups, view));
  }

  @override
  Widget build(BuildContext context) {
    final data = _data;
    final title = widget.groupId == null || data == null
        ? 'Spending'
        : data.$1.single.summary.name;
    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: data == null
          ? const Center(child: CircularProgressIndicator())
          : _body(context, data.$1, data.$2),
    );
  }

  Widget _body(
    BuildContext context,
    List<GroupDetail> groups,
    SettleView view,
  ) {
    final text = Theme.of(context).textTheme;
    final now = DateTime.now();
    final start = _period.start(now);
    final byCategory = <String, int>{};
    final byMonth = <DateTime, int>{};
    var total = 0;
    var skipped = false;

    for (final g in groups) {
      for (final e in g.expenses) {
        if (start != null && e.date.isBefore(start)) continue;
        final original = Money(
          _mine ? e.myCost : e.amount.minor,
          e.amount.currency,
        );
        if (original.isZero) continue;
        final m = view.convert(original);
        if (m.currency != view.currency) {
          skipped = true; // No rate for this currency.
          continue;
        }
        total += m.minor;
        byCategory[e.categoryId] = (byCategory[e.categoryId] ?? 0) + m.minor;
        final month = DateTime(e.date.year, e.date.month);
        byMonth[month] = (byMonth[month] ?? 0) + m.minor;
      }
    }
    final cats = byCategory.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final months = [
      for (var i = 5; i >= 0; i--) DateTime(now.year, now.month - i),
    ];
    final maxMonth = months
        .map((m) => byMonth[m] ?? 0)
        .fold(0, (a, b) => a > b ? a : b);

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 32),
      children: [
        SegmentedButton<bool>(
          showSelectedIcon: false,
          segments: const [
            ButtonSegment(value: true, label: Text('My share')),
            ButtonSegment(value: false, label: Text('Whole group')),
          ],
          selected: {_mine},
          onSelectionChanged: (s) => setState(() => _mine = s.first),
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          children: [
            for (final p in _Period.values)
              ChoiceChip(
                showCheckmark: false,
                label: Text(p.label),
                selected: _period == p,
                selectedColor: context.sq.mint,
                onSelected: (_) => setState(() => _period = p),
              ),
          ],
        ),
        const SizedBox(height: 16),
        SoftCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                _mine ? 'You spent' : 'Total spent',
                style: text.bodyMedium?.copyWith(color: context.sq.mutedInk),
              ),
              const SizedBox(height: 4),
              Text(
                Money(total, view.currency).format(),
                key: const Key('spending-total'),
                style: text.headlineMedium,
              ),
              if (skipped)
                Text(
                  'Some expenses in other currencies are left out until '
                  'exchange rates are available.',
                  style: text.bodySmall?.copyWith(color: context.sq.mutedInk),
                ),
            ],
          ),
        ),
        const SizedBox(height: 22),
        Text('By category', style: text.titleLarge),
        const SizedBox(height: 10),
        if (cats.isEmpty)
          Text(
            'No spending in this period.',
            style: text.bodyMedium?.copyWith(color: context.sq.mutedInk),
          )
        else
          SoftCard(
            child: Column(
              children: [
                for (final c in cats)
                  _CategoryBar(
                    category: categoryById(c.key),
                    amount: Money(c.value, view.currency),
                    share: total == 0 ? 0 : c.value / total,
                    fraction: c.value / cats.first.value,
                  ),
              ],
            ),
          ),
        const SizedBox(height: 22),
        Text('Last 6 months', style: text.titleLarge),
        const SizedBox(height: 10),
        SoftCard(
          child: SizedBox(
            height: 180,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                for (final m in months)
                  Expanded(
                    child: _MonthBar(
                      month: m,
                      amount: Money(byMonth[m] ?? 0, view.currency),
                      fraction: maxMonth == 0
                          ? 0
                          : (byMonth[m] ?? 0) / maxMonth,
                      current: m.month == now.month && m.year == now.year,
                    ),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _CategoryBar extends StatelessWidget {
  const _CategoryBar({
    required this.category,
    required this.amount,
    required this.share,
    required this.fraction,
  });

  final Category category;
  final Money amount;
  final double share;
  final double fraction;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(
        children: [
          CategoryTile.of(category, size: 36),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(category.name, style: text.bodyMedium),
                    ),
                    Text(
                      amount.format(),
                      style: text.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 5),
                Row(
                  children: [
                    Expanded(
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(4),
                        child: LinearProgressIndicator(
                          value: fraction,
                          minHeight: 8,
                          color: category.color,
                          backgroundColor: context.sq.line,
                        ),
                      ),
                    ),
                    SizedBox(
                      width: 44,
                      child: Text(
                        '${(share * 100).round()}%',
                        textAlign: TextAlign.end,
                        style: text.labelSmall?.copyWith(
                          color: context.sq.mutedInk,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _MonthBar extends StatelessWidget {
  const _MonthBar({
    required this.month,
    required this.amount,
    required this.fraction,
    required this.current,
  });

  final DateTime month;
  final Money amount;
  final double fraction;
  final bool current;

  static const _names = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Tooltip(
      message: amount.format(),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.end,
        children: [
          if (!amount.isZero)
            FittedBox(
              child: Text(
                amount.format(),
                style: text.labelSmall?.copyWith(color: context.sq.mutedInk),
              ),
            ),
          const SizedBox(height: 4),
          Container(
            height: 110 * fraction + 4,
            margin: const EdgeInsets.symmetric(horizontal: 8),
            decoration: BoxDecoration(
              color: current ? context.sq.green : context.sq.mintStrong,
              borderRadius: BorderRadius.circular(6),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            _names[month.month - 1],
            style: text.labelMedium?.copyWith(
              fontWeight: current ? FontWeight.w700 : FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }
}
