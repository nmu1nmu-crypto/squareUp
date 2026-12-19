import 'dart:typed_data';

import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../app_scope.dart';
import '../data/group_guess.dart';
import '../data/models.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/photo_picker.dart';
import 'add_expense_screen.dart' show expenseCurrencies;
import 'group_extras.dart' show dateRangeLabel, pickGroupDates;

class CreateGroupScreen extends StatefulWidget {
  const CreateGroupScreen({super.key});

  @override
  State<CreateGroupScreen> createState() => _CreateGroupScreenState();
}

class _CreateGroupScreenState extends State<CreateGroupScreen> {
  final _name = TextEditingController();
  final _friend = TextEditingController();
  final _friends = <String>[];
  static const _defaultKind = GroupKind.trip;
  GroupKind _kind = _defaultKind;

  /// Picked sport while [_kind] is Sport.
  Sport _sport = Sport.other;

  /// The person tapped a type or sport, so the name no longer picks it.
  bool _typePicked = false;

  /// The type shown came from the name.
  bool _guessed = false;

  final _sportKeys = {for (final s in Sport.values) s: GlobalKey()};

  final _sportScroll = ScrollController();

  /// Slides the sport row (only that row) so the picked sport is centred.
  void _revealSport() => WidgetsBinding.instance.addPostFrameCallback((_) {
    final chip = _sportKeys[_sport]?.currentContext?.findRenderObject();
    if (chip is! RenderBox || !_sportScroll.hasClients) return;
    final pos = _sportScroll.position;
    final row = pos.context.storageContext.findRenderObject() as RenderBox;
    final x = chip.localToGlobal(Offset.zero, ancestor: row).dx;
    final target =
        (pos.pixels + x - (pos.viewportDimension - chip.size.width) / 2).clamp(
          pos.minScrollExtent,
          pos.maxScrollExtent,
        );
    _sportScroll.animateTo(
      target,
      duration: const Duration(milliseconds: 250),
      curve: Curves.easeOutCubic,
    );
  });
  Uint8List? _photo;
  String? _currency;
  bool _saving = false;
  DateTime? _start;
  DateTime? _end;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_currency == null) {
      _currency = 'GBP';
      AppScope.of(context).repository.loadSettings().then((s) {
        if (mounted) setState(() => _currency = s.settleCurrency);
      });
    }
  }

  @override
  void dispose() {
    _name.dispose();
    _friend.dispose();
    _sportScroll.dispose();
    super.dispose();
  }

  void _addFriend() {
    final n = _friend.text.trim();
    if (n.isEmpty) return;
    setState(() {
      _friends.add(n);
      _friend.clear();
    });
  }

  void _nameChanged(String name) {
    setState(() {
      if (_typePicked) return;
      final g = guessGroupType(name);
      _guessed = g != null;
      _kind = g?.kind.isSport == true
          ? GroupKind.sport
          : g?.kind ?? _defaultKind;
      if (g?.sport != null && g!.sport != _sport) {
        _sport = g.sport!;
        _revealSport();
      }
    });
  }

  Future<void> _save() async {
    final repo = AppScope.of(context).repository;
    _addFriend();
    setState(() => _saving = true);
    try {
      final id = await repo.createGroup(
        name: _name.text.trim(),
        kind: _kind,
        sport: _kind == GroupKind.sport ? _sport : null,
        currency: _currency!,
        photo: _photo,
        startDate: _start,
        endDate: _end,
      );
      for (final f in _friends) {
        await repo.addMember(id, f);
      }
      if (mounted) {
        context.pop();
        context.go('/groups/$id');
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Could not create group: $e')));
        setState(() => _saving = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final ok = _name.text.trim().isNotEmpty && !_saving;
    return Scaffold(
      backgroundColor: context.sq.card,
      appBar: AppBar(
        backgroundColor: context.sq.card,
        leading: IconButton(
          icon: const Icon(Icons.close_rounded),
          onPressed: () => context.pop(),
        ),
        title: const Text('New Group'),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
        children: [
          GestureDetector(
            onTap: () async {
              final p = await pickPhoto(context);
              if (p != null) setState(() => _photo = p);
            },
            child: SizedBox(
              height: 170,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  // Crossfades as the type or sport changes, so the group
                  // looks the way it will before it's made.
                  AnimatedSwitcher(
                    duration: const Duration(milliseconds: 350),
                    child: GroupCover(
                      key: ValueKey(
                        _photo ??
                            (_kind == GroupKind.sport
                                ? _sport.coverAsset
                                : _kind.coverAsset),
                      ),
                      kind: _kind,
                      sport: _kind == GroupKind.sport ? _sport : null,
                      image: _photo == null ? null : MemoryImage(_photo!),
                      borderRadius: BorderRadius.circular(20),
                    ),
                  ),
                  Positioned(
                    right: 12,
                    bottom: 12,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: context.sq.card,
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Row(
                        children: [
                          const Icon(Icons.photo_camera_outlined, size: 18),
                          const SizedBox(width: 6),
                          Text(
                            _photo == null ? 'Add cover photo' : 'Change photo',
                            style: text.labelLarge,
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 20),
          _Label('Group name'),
          TextField(
            key: const Key('group-name'),
            controller: _name,
            autofocus: true,
            textCapitalization: TextCapitalization.words,
            decoration: const InputDecoration(hintText: 'e.g. Greece 2027'),
            onChanged: _nameChanged,
          ),
          const SizedBox(height: 18),
          Row(
            children: [
              _Label('Type'),
              const Spacer(),
              if (_guessed && !_typePicked)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Row(
                    key: const Key('type-guessed'),
                    children: [
                      Icon(
                        Icons.auto_awesome_rounded,
                        size: 14,
                        color: context.sq.green,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        'Picked from the name',
                        style: text.bodySmall?.copyWith(
                          color: context.sq.green,
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final k in GroupKind.pickable)
                ChoiceChip(
                  key: Key('type-${k.name}'),
                  showCheckmark: false,
                  avatar: Icon(
                    k.icon,
                    size: 18,
                    color: _kind == k ? Colors.white : context.sq.mutedInk,
                  ),
                  label: Text(k.label),
                  selected: _kind == k,
                  selectedColor: context.sq.green,
                  backgroundColor: context.sq.canvas,
                  labelStyle: TextStyle(
                    color: _kind == k ? Colors.white : context.sq.ink,
                    fontWeight: FontWeight.w600,
                  ),
                  onSelected: (_) {
                    setState(() {
                      _kind = k;
                      _typePicked = true;
                    });
                    if (k == GroupKind.sport) _revealSport();
                  },
                ),
            ],
          ),
          // Sports slide out under the types when Sport is picked.
          AnimatedSize(
            duration: const Duration(milliseconds: 250),
            curve: Curves.easeOutCubic,
            alignment: Alignment.topCenter,
            child: _kind != GroupKind.sport
                ? const SizedBox(width: double.infinity)
                : Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: SingleChildScrollView(
                      key: const Key('sport-chips'),
                      controller: _sportScroll,
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          for (final sp in Sport.values)
                            Padding(
                              key: _sportKeys[sp],
                              padding: const EdgeInsets.only(right: 8),
                              child: ChoiceChip(
                                key: Key('sport-${sp.name}'),
                                showCheckmark: false,
                                avatar: Icon(
                                  sp.icon,
                                  size: 18,
                                  color: _sport == sp
                                      ? Colors.white
                                      : context.sq.mutedInk,
                                ),
                                label: Text(sp.shortLabel),
                                selected: _sport == sp,
                                selectedColor: context.sq.greenDark,
                                backgroundColor: context.sq.canvas,
                                labelStyle: TextStyle(
                                  color: _sport == sp
                                      ? Colors.white
                                      : context.sq.ink,
                                  fontWeight: FontWeight.w600,
                                ),
                                onSelected: (_) => setState(() {
                                  _sport = sp;
                                  _typePicked = true;
                                }),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
          ),
          const SizedBox(height: 18),
          _Label('Dates (optional)'),
          SwitchListTile(
            key: const Key('group-has-dates'),
            contentPadding: EdgeInsets.zero,
            title: Text(
              _start == null
                  ? 'Add start and end dates'
                  : dateRangeLabel(_start!, _end),
            ),
            subtitle: Text(
              _start == null
                  ? 'Handy for trips and holidays. Leave off for ongoing '
                        'groups like house bills.'
                  : 'Tap to change',
            ),
            value: _start != null,
            activeThumbColor: context.sq.green,
            onChanged: (on) async {
              if (!on) {
                setState(() => _start = _end = null);
                return;
              }
              final picked = await pickGroupDates(context);
              if (picked != null && mounted) {
                setState(() {
                  _start = picked.$1;
                  _end = picked.$2;
                });
              }
            },
          ),
          if (_start != null)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: () async {
                  final picked = await pickGroupDates(
                    context,
                    start: _start,
                    end: _end,
                  );
                  if (picked != null && mounted) {
                    setState(() {
                      _start = picked.$1;
                      _end = picked.$2;
                    });
                  }
                },
                icon: const Icon(Icons.edit_calendar_rounded),
                label: const Text('Change dates'),
              ),
            ),
          const SizedBox(height: 18),
          _Label('Main currency'),
          DropdownButtonFormField<String>(
            initialValue: _currency,
            key: ValueKey(_currency),
            items: [
              for (final c in {...expenseCurrencies, ?_currency})
                DropdownMenuItem(value: c, child: Text(c)),
            ],
            onChanged: (c) => setState(() => _currency = c),
          ),
          const SizedBox(height: 18),
          _Label('Who is in it?'),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              const Chip(label: Text('You')),
              for (final f in _friends)
                InputChip(
                  label: Text(f),
                  onDeleted: () => setState(() => _friends.remove(f)),
                ),
            ],
          ),
          const SizedBox(height: 10),
          TextField(
            key: const Key('friend-name'),
            controller: _friend,
            textCapitalization: TextCapitalization.words,
            decoration: InputDecoration(
              hintText: "Add a friend's name",
              suffixIcon: IconButton(
                icon: const Icon(Icons.person_add_alt_1_rounded),
                onPressed: _addFriend,
              ),
            ),
            onSubmitted: (_) => _addFriend(),
          ),
          Padding(
            padding: const EdgeInsets.only(top: 6, left: 4),
            child: Text(
              'Friends can join later with an invite link and take over '
              'their place.',
              style: text.bodySmall?.copyWith(color: context.sq.mutedInk),
            ),
          ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
          child: FilledButton(
            key: const Key('create-group'),
            onPressed: ok ? _save : null,
            child: Text(_saving ? 'Creating…' : 'Create Group'),
          ),
        ),
      ),
    );
  }
}

class _Label extends StatelessWidget {
  const _Label(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 8, left: 2),
    child: Text(text, style: Theme.of(context).textTheme.titleSmall),
  );
}
