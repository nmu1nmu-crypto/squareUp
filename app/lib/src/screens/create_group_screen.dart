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
import 'group_extras.dart' show dateRangeLabel;

class CreateGroupScreen extends StatefulWidget {
  const CreateGroupScreen({super.key});

  @override
  State<CreateGroupScreen> createState() => _CreateGroupScreenState();
}

class _CreateGroupScreenState extends State<CreateGroupScreen> {
  final _name = TextEditingController();
  static const _defaultKind = GroupKind.trip;
  GroupKind _kind = _defaultKind;

  /// The sport the name suggests ("padel", "5-a-side"). Picks a Sport
  /// group's cover photo; there's no sport picker.
  Sport? _nameSport;

  Sport get _sport => _nameSport ?? Sport.other;

  /// The person tapped a type, so the name no longer picks it.
  bool _typePicked = false;

  /// The type shown came from the name.
  bool _guessed = false;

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
    super.dispose();
  }

  void _nameChanged(String name) {
    setState(() {
      final g = guessGroupType(name);
      // The name always picks the sport photo, even after Sport was tapped.
      _nameSport = g?.sport;
      if (_typePicked) return;
      _guessed = g != null;
      _kind = g?.kind.isSport == true
          ? GroupKind.sport
          : g?.kind ?? _defaultKind;
    });
  }

  Future<void> _save() async {
    final repo = AppScope.of(context).repository;
    setState(() => _saving = true);
    try {
      final id = await repo.createGroup(
        name: _name.text.trim(),
        kind: _kind,
        sport: _kind == GroupKind.sport ? _sport : null,
        currency: _currency!,
        photo: _photo,
        // Only trips have dates here; others can add them later.
        startDate: _kind == GroupKind.trip ? _start : null,
        endDate: _kind == GroupKind.trip ? _end : null,
      );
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

  Future<void> _pickDate({required bool start}) async {
    final now = DateTime.now();
    final first = start
        ? DateTime(now.year - 5)
        : (_start ?? DateTime(now.year - 5));
    final current = start ? _start : _end;
    final initial = current ?? (start ? now : (_start ?? now));
    final picked = await showDatePicker(
      context: context,
      firstDate: first,
      lastDate: DateTime(now.year + 5),
      initialDate: initial.isBefore(first) ? first : initial,
      helpText: start ? 'Start date' : 'End date',
    );
    if (picked == null || !mounted) return;
    setState(() {
      if (start) {
        _start = picked;
        if (_end != null && _end!.isBefore(picked)) _end = null;
      } else {
        _end = picked;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final sq = context.sq;
    final named = _name.text.trim().isNotEmpty;
    final ok = named && !_saving && _currency != null;
    final isTrip = _kind == GroupKind.trip;
    return Scaffold(
      backgroundColor: sq.card,
      appBar: AppBar(
        backgroundColor: sq.card,
        leading: IconButton(
          icon: const Icon(Icons.close_rounded),
          onPressed: () => context.pop(),
        ),
        title: const Text('Create a group'),
        actions: [
          // Up here it's never behind the keyboard.
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: _saving
                ? const SizedBox(
                    width: 40,
                    height: 40,
                    child: Padding(
                      padding: EdgeInsets.all(10),
                      child: CircularProgressIndicator(strokeWidth: 2.5),
                    ),
                  )
                : IconButton.filled(
                    key: const Key('create-group'),
                    tooltip: 'Create group',
                    onPressed: ok ? _save : null,
                    style: IconButton.styleFrom(
                      backgroundColor: sq.green,
                      foregroundColor: Colors.white,
                      disabledBackgroundColor: sq.canvas,
                    ),
                    icon: const Icon(Icons.check_rounded),
                  ),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
        children: [
          _CoverNameBox(
            kind: _kind,
            sport: _kind == GroupKind.sport ? _sport : null,
            photo: _photo,
            onPhoto: () async {
              final p = await pickPhoto(context);
              if (p != null) setState(() => _photo = p);
            },
            field: TextField(
              key: const Key('group-name'),
              controller: _name,
              autofocus: true,
              textCapitalization: TextCapitalization.words,
              textInputAction: TextInputAction.done,
              style: text.titleLarge?.copyWith(fontWeight: FontWeight.w600),
              decoration: InputDecoration(
                hintText: 'e.g. Greece 2027',
                filled: false,
                isDense: true,
                contentPadding: const EdgeInsets.only(bottom: 8),
                // Red underline until the group has a name.
                border: UnderlineInputBorder(
                  borderSide: BorderSide(
                    color: named ? sq.line : requiredColor(context),
                  ),
                ),
                enabledBorder: UnderlineInputBorder(
                  borderSide: BorderSide(
                    color: named ? sq.line : requiredColor(context),
                  ),
                ),
                focusedBorder: UnderlineInputBorder(
                  borderSide: BorderSide(
                    color: named ? sq.green : requiredColor(context),
                    width: 2,
                  ),
                ),
              ),
              onChanged: _nameChanged,
              onSubmitted: (_) {
                if (ok) _save();
              },
            ),
          ),
          const SizedBox(height: 26),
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
                        color: sq.green,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        'Picked from the name',
                        style: text.bodySmall?.copyWith(color: sq.green),
                      ),
                    ],
                  ),
                ),
            ],
          ),
          GridView.count(
            crossAxisCount: 3,
            padding: EdgeInsets.zero,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            mainAxisSpacing: 10,
            crossAxisSpacing: 10,
            // 20% shorter than square-ish 1.25; the box above gets the room.
            childAspectRatio: _tileAspect,
            children: [
              for (final k in GroupKind.pickable)
                GroupTypeTile(
                  key: Key('type-${k.name}'),
                  kind: k,
                  selected: _kind == k,
                  onTap: () => setState(() {
                    _kind = k;
                    _typePicked = true;
                  }),
                ),
            ],
          ),
          if (isTrip) ...[
            const SizedBox(height: 22),
            Row(
              children: [
                Expanded(
                  child: Text('Add trip dates', style: text.titleMedium),
                ),
                Switch(
                  key: const Key('group-has-dates'),
                  value: _start != null,
                  activeThumbColor: Colors.white,
                  activeTrackColor: sq.green,
                  onChanged: (on) => setState(() {
                    if (on) {
                      final now = DateTime.now();
                      _start = DateTime(now.year, now.month, now.day);
                    } else {
                      _start = _end = null;
                    }
                  }),
                ),
              ],
            ),
            Text(
              'We\'ll remind everyone to add expenses and settle up when the '
              'trip ends.',
              style: text.bodySmall?.copyWith(color: sq.mutedInk),
            ),
            if (_start != null) ...[
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: _DateField(
                      key: const Key('trip-start'),
                      label: 'Start',
                      date: _start,
                      onTap: () => _pickDate(start: true),
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: _DateField(
                      key: const Key('trip-end'),
                      label: 'End',
                      date: _end,
                      onTap: () => _pickDate(start: false),
                    ),
                  ),
                ],
              ),
            ],
          ],
          const SizedBox(height: 22),
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Main currency', style: text.titleMedium),
                    Text(
                      'Expenses can still be in any currency.',
                      style: text.bodySmall?.copyWith(color: sq.mutedInk),
                    ),
                  ],
                ),
              ),
              DropdownButton<String>(
                key: const Key('group-currency'),
                value: _currency,
                underline: const SizedBox(),
                borderRadius: BorderRadius.circular(14),
                items: [
                  for (final c in {...expenseCurrencies, ?_currency})
                    DropdownMenuItem(value: c, child: Text(c)),
                ],
                onChanged: (c) => setState(() => _currency = c),
              ),
            ],
          ),
          const SizedBox(height: 18),
          Text(
            'You\'ll add people next, from your other groups or by name.',
            style: text.bodySmall?.copyWith(color: sq.mutedInk),
          ),
        ],
      ),
    );
  }
}

/// Full-width box with the group's picture faded right down behind the
/// name field: the photo they picked, else the cover its type (or the sport
/// in its name) will get. The camera pill picks a photo.
const _oldTileAspect = 1.25;
const _tileAspect = _oldTileAspect / 0.8;

/// Height the two rows of type tiles gave up when they got 20% shorter.
double _savedByTiles(BuildContext context) {
  final width = MediaQuery.sizeOf(context).width - 40; // page padding
  final tile = (width - 20) / 3; // three across, 10pt gaps
  return 2 * (tile / _oldTileAspect - tile / _tileAspect);
}

class _CoverNameBox extends StatelessWidget {
  const _CoverNameBox({
    required this.kind,
    required this.sport,
    required this.photo,
    required this.onPhoto,
    required this.field,
  });

  final GroupKind kind;
  final Sport? sport;
  final Uint8List? photo;
  final VoidCallback onPhoto;
  final Widget field;

  @override
  Widget build(BuildContext context) {
    final sq = context.sq;
    final text = Theme.of(context).textTheme;
    final radius = BorderRadius.circular(20);
    return Container(
      key: const Key('group-cover-box'),
      decoration: BoxDecoration(
        color: sq.canvas,
        borderRadius: radius,
        border: Border.all(color: sq.line),
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        children: [
          // Very faint, so what's typed stays easy to read. Crossfades as
          // the type or sport changes.
          Positioned.fill(
            child: Opacity(
              opacity: sq.isDark ? 0.22 : 0.16,
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 350),
                child: GroupCover(
                  key: ValueKey(
                    photo ?? (sport?.coverAsset ?? kind.coverAsset),
                  ),
                  kind: kind,
                  sport: sport,
                  image: photo == null ? null : MemoryImage(photo!),
                  borderRadius: radius,
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 12, 12, 18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text('Group name', style: text.titleSmall),
                    const Spacer(),
                    Semantics(
                      button: true,
                      label: photo == null
                          ? 'Add cover photo'
                          : 'Change cover photo',
                      child: InkWell(
                        key: const Key('group-photo'),
                        onTap: onPhoto,
                        borderRadius: BorderRadius.circular(20),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            color: sq.card.withValues(alpha: 0.85),
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(color: sq.line),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.photo_camera_outlined,
                                size: 16,
                                color: sq.ink,
                              ),
                              const SizedBox(width: 6),
                              Text(
                                photo == null ? 'Photo' : 'Change',
                                style: text.labelMedium,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                // Taller by what the shorter type tiles saved.
                SizedBox(height: 14 + _savedByTiles(context)),
                field,
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// One of the type tiles: a big icon over its name, filled green when picked.
class GroupTypeTile extends StatelessWidget {
  const GroupTypeTile({
    super.key,
    required this.kind,
    required this.selected,
    required this.onTap,
  });

  final GroupKind kind;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final sq = context.sq;
    final fg = selected ? Colors.white : sq.ink;
    return Semantics(
      selected: selected,
      button: true,
      child: Material(
        color: selected ? sq.green : sq.canvas,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: selected ? sq.green : sq.line),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(kind.icon, size: 28, color: fg),
              const SizedBox(height: 6),
              Text(
                kind.label,
                style: Theme.of(context).textTheme.labelLarge
                    ?.copyWith(color: fg, fontWeight: FontWeight.w600),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// "Start  20 Dec 2026  📅" with a line under it, like a text field.
class _DateField extends StatelessWidget {
  const _DateField({
    super.key,
    required this.label,
    required this.date,
    required this.onTap,
  });

  final String label;
  final DateTime? date;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final sq = context.sq;
    final d = date;
    return InkWell(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.only(bottom: 8, top: 2),
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: sq.line, width: 1.5)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: text.titleSmall),
            const SizedBox(height: 6),
            Row(
              children: [
                Expanded(
                  child: Text(
                    d == null ? 'Optional' : dateRangeLabel(d, null),
                    style: text.bodyLarge?.copyWith(
                      color: d == null ? sq.mutedInk : sq.ink,
                    ),
                  ),
                ),
                Icon(Icons.calendar_today_rounded, size: 20, color: sq.ink),
              ],
            ),
          ],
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
