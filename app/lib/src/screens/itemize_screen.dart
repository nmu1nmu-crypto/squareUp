import 'package:material_ui/material_ui.dart';
import 'package:squared_core/squared_core.dart';

import '../data/models.dart';
import '../theme.dart';
import '../widgets/common.dart';

/// One line on a bill and who had it.
class BillItem {
  BillItem({this.name = '', this.price = '', Set<String>? people})
    : people = people ?? {};
  String name;
  String price;
  final Set<String> people;
}

/// What the itemised split works out to: the bill total and what each person
/// owes, ready for an exact split.
class ItemizeResult {
  const ItemizeResult(this.total, this.perPerson);
  final int total;
  final Map<String, int> perPerson;
}

/// Pure maths, kept apart from the screen so it can be tested.
/// Each item is split equally between the people who had it; tax, tip and
/// service ([extra]) are shared in proportion to what each person had.
ItemizeResult itemize({
  required List<Member> members,
  required List<(int price, Set<String> people)> items,
  int extra = 0,
}) {
  final order = [for (final m in members) m.id];
  final per = <String, int>{};
  var subtotal = 0;
  for (final (price, people) in items) {
    if (price <= 0 || people.isEmpty) continue;
    final who = [
      for (final id in order)
        if (people.contains(id)) id,
    ];
    splitEqual(price, who).forEach((k, v) => per[k] = (per[k] ?? 0) + v);
    subtotal += price;
  }
  if (extra > 0 && subtotal > 0) {
    splitByShares(extra, {
      for (final e in per.entries) e.key: e.value,
    }).forEach((k, v) => per[k] = (per[k] ?? 0) + v);
  }
  return ItemizeResult(subtotal + (subtotal > 0 ? extra : 0), per);
}

/// Split a bill line by line. Returns an [ItemizeResult] or null.
class ItemizeScreen extends StatefulWidget {
  const ItemizeScreen({
    super.key,
    required this.members,
    required this.currency,
  });
  final List<Member> members;
  final String currency;

  @override
  State<ItemizeScreen> createState() => _ItemizeScreenState();
}

class _ItemizeScreenState extends State<ItemizeScreen> {
  final _items = <BillItem>[];
  String _extra = '';

  @override
  void initState() {
    super.initState();
    _addItem();
  }

  void _addItem() =>
      _items.add(BillItem(people: {for (final m in widget.members) m.id}));

  int? _parse(String s) {
    if (s.trim().isEmpty) return 0;
    try {
      return Money.parse(s, widget.currency).minor;
    } on FormatException {
      return null;
    }
  }

  ItemizeResult? _result() {
    final items = <(int, Set<String>)>[];
    for (final i in _items) {
      final p = _parse(i.price);
      if (p == null) return null;
      items.add((p, i.people));
    }
    final extra = _parse(_extra);
    if (extra == null) return null;
    return itemize(members: widget.members, items: items, extra: extra);
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final r = _result();
    final ok = r != null && r.total > 0;
    String name(Member m) => m.isMe ? 'You' : m.name;

    return Scaffold(
      backgroundColor: context.sq.card,
      appBar: AppBar(
        backgroundColor: context.sq.card,
        title: const Text('Split by items'),
        leading: IconButton(
          icon: const Icon(Icons.close_rounded),
          onPressed: () => Navigator.pop(context),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
        children: [
          Text(
            'Add each item on the bill and tap who had it. Shared items are '
            'split equally between the people ticked.',
            style: text.bodyMedium?.copyWith(color: context.sq.mutedInk),
          ),
          const SizedBox(height: 14),
          for (var i = 0; i < _items.length; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: SoftCard(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: TextFormField(
                            key: Key('item-name-$i'),
                            initialValue: _items[i].name,
                            textCapitalization: TextCapitalization.sentences,
                            decoration: InputDecoration(
                              hintText: 'Item ${i + 1}',
                              isDense: true,
                            ),
                            onChanged: (v) => _items[i].name = v,
                          ),
                        ),
                        const SizedBox(width: 8),
                        SizedBox(
                          width: 100,
                          child: TextFormField(
                            key: Key('item-price-$i'),
                            initialValue: _items[i].price,
                            textAlign: TextAlign.end,
                            keyboardType: const TextInputType.numberWithOptions(
                              decimal: true,
                            ),
                            decoration: requiredDecoration(
                              context,
                              InputDecoration(
                                hintText: '0.00',
                                prefixText: currencySymbol(widget.currency)
                                    .trim(),
                                isDense: true,
                              ),
                              missing: _items[i].price.trim().isEmpty,
                            ),
                            onChanged: (v) =>
                                setState(() => _items[i].price = v),
                          ),
                        ),
                        if (_items.length > 1)
                          IconButton(
                            tooltip: 'Remove item',
                            icon: const Icon(Icons.delete_outline_rounded),
                            onPressed: () => setState(() => _items.removeAt(i)),
                          ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final m in widget.members)
                          FilterChip(
                            showCheckmark: false,
                            avatar: MemberAvatar(m, radius: 10),
                            label: Text(name(m)),
                            selected: _items[i].people.contains(m.id),
                            selectedColor: context.sq.mint,
                            onSelected: (on) => setState(
                              () => on
                                  ? _items[i].people.add(m.id)
                                  : _items[i].people.remove(m.id),
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          TextButton.icon(
            key: const Key('add-item'),
            onPressed: () => setState(_addItem),
            icon: const Icon(Icons.add_rounded),
            label: const Text('Add item'),
          ),
          const SizedBox(height: 8),
          TextFormField(
            key: const Key('item-extra'),
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(
              labelText: 'Tax, tip or service (optional)',
              prefixText: currencySymbol(widget.currency).trim(),
              helperText: 'Shared in proportion to what each person had.',
            ),
            onChanged: (v) => setState(() => _extra = v),
          ),
          const SizedBox(height: 20),
          if (r != null && r.total > 0)
            SoftCard(
              child: Column(
                children: [
                  for (final m in widget.members)
                    if ((r.perPerson[m.id] ?? 0) > 0)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        child: Row(
                          children: [
                            MemberAvatar(m, radius: 14),
                            const SizedBox(width: 10),
                            Expanded(child: Text(name(m))),
                            Text(
                              Money(
                                r.perPerson[m.id]!,
                                widget.currency,
                              ).format(),
                              style: text.titleSmall,
                            ),
                          ],
                        ),
                      ),
                  const Divider(height: 20),
                  Row(
                    children: [
                      Expanded(child: Text('Total', style: text.titleMedium)),
                      Text(
                        Money(r.total, widget.currency).format(),
                        style: text.titleMedium,
                      ),
                    ],
                  ),
                ],
              ),
            )
          else if (r == null)
            Text(
              'Check the prices: one of them is not a number.',
              style: text.bodyMedium?.copyWith(color: context.sq.owe),
            ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
          child: FilledButton(
            key: const Key('use-items'),
            onPressed: ok ? () => Navigator.pop(context, r) : null,
            child: const Text('Use this split'),
          ),
        ),
      ),
    );
  }
}
