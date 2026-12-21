import 'dart:typed_data';

import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:squared_core/squared_core.dart';

import '../app_scope.dart';
import '../data/booking.dart';
import '../data/expense_icons.dart';
import '../data/local_prefs.dart';
import '../data/models.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/photo_picker.dart';
import 'itemize_screen.dart';
import 'split_draft.dart';
import 'venue_search_screen.dart';

const expenseCurrencies = [
  'GBP',
  'EUR',
  'USD',
  'AUD',
  'CAD',
  'CHF',
  'JPY',
  'INR',
  'AED',
  'PKR',
];

class AddExpenseScreen extends StatefulWidget {
  const AddExpenseScreen({super.key, this.groupId});

  /// Pre-selected group. If null the newest group is used and can be changed.
  final String? groupId;

  @override
  State<AddExpenseScreen> createState() => _AddExpenseScreenState();
}

class _AddExpenseScreenState extends State<AddExpenseScreen> {
  List<GroupSummary>? _groups;
  GroupDetail? _group;
  SplitDraft? _draft;
  String _categoryId = 'general';

  /// True once the person picks a category themselves; until then it
  /// follows what they type in the description.
  bool _categoryPicked = false;
  final _description = TextEditingController();
  final _notes = TextEditingController();
  final _amount = TextEditingController();
  Uint8List? _receipt;

  /// Save this split as the group's default.
  bool _remember = false;

  /// People who joined the group after its remembered split was saved.
  /// They are added to the split; with percentages their share still has
  /// to be typed in, so the screen points them out.
  List<String> _newcomers = const [];

  // Padel court bookings (Padel groups, description says "booking").
  Venue? _venue;

  /// The court used last time: from this group's bookings, else this phone.
  Venue? _recentVenue;

  /// The person cleared the venue, so don't fill it in again.
  bool _venueCleared = false;
  DateTime? _bookDate;
  TimeOfDay? _bookStart;
  TimeOfDay? _bookEnd;

  /// Start and end of the group's last booking, offered for the next one.
  (TimeOfDay, TimeOfDay)? _lastTimes;

  /// Bumped when "Split by items" fills the per-person fields.
  int _itemsVersion = 0;
  bool _saving = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_groups == null) _load();
  }

  Future<void> _load() async {
    final repo = AppScope.of(context).repository;
    // Archived settled groups stay out of the picker, unless asked for.
    final groups = [
      for (final g in await repo.loadGroups())
        if (!g.hidden || g.id == widget.groupId) g,
    ];
    if (!mounted) return;
    setState(() => _groups = groups);
    // Newest group, skipping ones I archived.
    final id =
        widget.groupId ??
        (groups.where((g) => !g.archived).firstOrNull ?? groups.firstOrNull)
            ?.id;
    if (id != null) await _selectGroup(id);
  }

  Future<void> _selectGroup(String id) async {
    final detail = await AppScope.of(context).repository.loadGroup(id);
    final saved = await LocalPrefs.defaultSplit(id);
    final lastBooking = detail.expenses
        .where((e) => e.venue != null || e.booking != null)
        .firstOrNull;
    final recent =
        detail.expenses.map((e) => e.venue).whereType<Venue>().firstOrNull ??
        await LocalPrefs.lastVenue();
    if (!mounted) return;
    final active = detail.members.map((m) => m.id).toList();
    // Someone who joined after the split was saved was not left out on
    // purpose, so they take part too.
    final newcomers = saved?.newcomers(active) ?? const <String>[];
    final savedPeople = [
      for (final m in active)
        if ((saved?.participants.contains(m) ?? false) || newcomers.contains(m))
          m,
    ];
    setState(() {
      _group = detail;
      if (!_categoryPicked) _categoryId = _guessCategory(_description.text);
      _recentVenue = recent;
      _lastTimes = switch (lastBooking?.booking) {
        final b? => (b.start, b.end),
        null => null,
      };
      if (!_venueCleared) _venue = null;
      _fillVenue();
      _remember = saved != null;
      _newcomers = newcomers;
      _draft = SplitDraft(
        currency: detail.defaultCurrency,
        participants: savedPeople.isNotEmpty ? savedPeople : active,
        payers: [detail.me?.id ?? active.first],
        amountText: _draft?.amountText ?? '',
        method: saved?.method ?? SplitMethod.equal,
        inputs: saved == null ? null : {...saved.inputs},
      );
    });
  }

  @override
  void dispose() {
    _description.dispose();
    _notes.dispose();
    _amount.dispose();
    super.dispose();
  }

  Future<void> _save(SplitResult result) async {
    final g = _group!;
    final d = _draft!;
    setState(() => _saving = true);
    try {
      await AppScope.of(context).repository.addExpense(
        NewExpense(
          groupId: g.summary.id,
          description: _description.text.trim(),
          currency: d.currency,
          amountMinor: result.total,
          method: d.method,
          categoryId: _categoryId,
          paid: result.paid,
          owed: result.owed,
          inputs: result.inputs,
          notes: _notes.text.trim().isEmpty ? null : _notes.text.trim(),
          receipt: _receipt,
          venue: _showBooking ? _venue : null,
          booking: _showBooking ? _slot : null,
        ),
      );
      if (_showBooking && _venue != null) {
        await LocalPrefs.setLastVenue(_venue!);
      }
      await LocalPrefs.setDefaultSplit(
        g.summary.id,
        _remember && _canRemember(d, g)
            ? DefaultSplit(
                method: d.method,
                participants: d.participants,
                inputs: d.method == SplitMethod.percentage ? {...d.inputs} : {},
                members: [for (final m in g.members) m.id],
              )
            : null,
      );
      if (mounted) context.pop();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Could not save: $e')));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  /// Asks for the share of people who joined since the remembered split was
  /// saved, while it is split in a way that needs a value per person.
  String? _newcomerNote(SplitDraft d, GroupDetail g) {
    if (d.method == SplitMethod.equal) return null;
    final names = [
      for (final id in _newcomers)
        if (d.participants.contains(id) && (d.inputs[id] ?? '').trim().isEmpty)
          g.member(id).name,
    ];
    if (names.isEmpty) return null;
    final who = names.length == 1
        ? names.single
        : '${names.sublist(0, names.length - 1).join(', ')} and ${names.last}';
    return '$who joined since this split was saved. '
        'Add their share and check everyone still adds up.';
  }

  /// Exact amounts belong to one bill, so only equal and % splits can be
  /// remembered.
  bool _canRemember(SplitDraft d, GroupDetail g) =>
      d.method != SplitMethod.exact &&
      (d.method != SplitMethod.equal ||
          d.participants.length != g.members.length);

  Future<void> _splitByItems() async {
    final g = _group!;
    final d = _draft!;
    final r = await Navigator.of(context).push<ItemizeResult>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => ItemizeScreen(members: g.members, currency: d.currency),
      ),
    );
    if (r == null || !mounted) return;
    setState(() {
      _itemsVersion++;
      d.method = SplitMethod.exact;
      d.amountText = Money(r.total, d.currency).toDecimalString();
      _amount.text = d.amountText;
      d.participants = [
        for (final m in g.members)
          if ((r.perPerson[m.id] ?? 0) > 0) m.id,
      ];
      d.inputs
        ..clear()
        ..addAll({
          for (final e in r.perPerson.entries)
            e.key: Money(e.value, d.currency).toDecimalString(),
        });
    });
  }

  Future<void> _addReceipt({ImageSource? source}) async {
    final photo = await pickPhoto(context, source: source);
    if (photo != null) setState(() => _receipt = photo);
  }

  // ---------------------------------------------------------------- pickers

  /// Puts the keyboard away before a picker opens, so the picker is not
  /// hidden behind it (and the keyboard does not pop back when it closes).
  void _hideKeyboard() => FocusManager.instance.primaryFocus?.unfocus();

  Future<T?> _sheet<T>(String title, List<Widget> Function(BuildContext) rows) {
    _hideKeyboard();
    return showModalBottomSheet<T>(
      context: context,
      isScrollControlled: true,
      builder: (context) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * 0.7,
          ),
          child: ListView(
            shrinkWrap: true,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                child: Text(
                  title,
                  style: Theme.of(context).textTheme.titleLarge,
                ),
              ),
              ...rows(context),
              const SizedBox(height: 12),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _pickGroup() async {
    final id = await _sheet<String>(
      'Group',
      (context) => [
        for (final x in _groups!)
          ListTile(
            leading: SizedBox(
              width: 44,
              height: 44,
              child: GroupCover.of(x, borderRadius: BorderRadius.circular(10)),
            ),
            title: Text(x.name),
            trailing: x.id == _group!.summary.id
                ? Icon(Icons.check_rounded, color: context.sq.green)
                : null,
            onTap: () => Navigator.pop(context, x.id),
          ),
      ],
    );
    if (id != null && id != _group!.summary.id) await _selectGroup(id);
  }

  Future<void> _pickCurrency() async {
    final d = _draft!;
    final c = await _sheet<String>(
      'Currency',
      (context) => [
        for (final c in {d.currency, ...expenseCurrencies})
          ListTile(
            title: Text('${currencySymbol(c).trim()}  $c'),
            trailing: c == d.currency
                ? Icon(Icons.check_rounded, color: context.sq.green)
                : null,
            onTap: () => Navigator.pop(context, c),
          ),
      ],
    );
    if (c != null) setState(() => d.currency = c);
  }

  Future<void> _pickPayer() async {
    final g = _group!;
    final d = _draft!;
    final picked = await _sheet<String>(
      'Paid by',
      (context) => [
        for (final m in g.members)
          ListTile(
            leading: MemberAvatar(m),
            title: Text(m.isMe ? 'You' : m.name),
            trailing: d.payers.length == 1 && d.payers.single == m.id
                ? Icon(Icons.check_rounded, color: context.sq.green)
                : null,
            onTap: () => Navigator.pop(context, m.id),
          ),
        ListTile(
          leading: CircleAvatar(
            backgroundColor: context.sq.canvas,
            child: Icon(Icons.group_rounded, color: context.sq.mutedInk),
          ),
          title: const Text('Several people'),
          subtitle: const Text('Enter how much each person paid'),
          trailing: d.payers.length > 1
              ? Icon(Icons.check_rounded, color: context.sq.green)
              : null,
          onTap: () => Navigator.pop(context, '*'),
        ),
      ],
    );
    if (picked == null) return;
    setState(() {
      d.payers = picked == '*' ? [for (final m in g.members) m.id] : [picked];
    });
  }

  Future<void> _pickParticipants() async {
    final g = _group!;
    final d = _draft!;
    _hideKeyboard();
    await showModalBottomSheet<void>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setSheet) => SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                child: Text(
                  'Split between',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
              ),
              for (final m in g.members)
                CheckboxListTile(
                  secondary: MemberAvatar(m),
                  title: Text(m.isMe ? 'You' : m.name),
                  value: d.participants.contains(m.id),
                  activeColor: context.sq.green,
                  onChanged: (on) {
                    // Keep the group's member order so rounding stays
                    // predictable.
                    final set = d.participants.toSet();
                    on == true ? set.add(m.id) : set.remove(m.id);
                    d.participants = [
                      for (final x in g.members)
                        if (set.contains(x.id)) x.id,
                    ];
                    setSheet(() {});
                    setState(() {});
                  },
                ),
              const SizedBox(height: 12),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _pickCategory() async {
    final id = await _sheet<String>(
      'Category',
      (context) => [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Wrap(
            children: [
              for (final c in categories)
                SizedBox(
                  width: (MediaQuery.sizeOf(context).width - 24) / 4,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: () => Navigator.pop(context, c.id),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      child: Column(
                        children: [
                          CategoryTile.of(c, size: 50),
                          const SizedBox(height: 6),
                          Text(
                            c.name,
                            textAlign: TextAlign.center,
                            maxLines: 2,
                            style: Theme.of(context).textTheme.labelSmall,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
    if (id != null) {
      setState(() {
        _categoryId = id;
        _categoryPicked = true;
      });
    }
  }

  /// Category from the description, else the group's type.
  String _guessCategory(String description) =>
      guessExpense(description)?.categoryId ??
      _group?.summary.kind.defaultCategoryId ??
      'general';

  void _onDescriptionChanged(String value) {
    setState(() {
      if (!_categoryPicked) {
        _categoryId = _guessCategory(value);
      }
      _fillVenue();
    });
  }

  // ---------------------------------------------------------------- booking

  /// Padel groups get venue and time fields when the description mentions a
  /// booking.
  bool get _showBooking =>
      _group?.summary.kind == GroupKind.padel &&
      mentionsBooking(_description.text);

  /// The booking slot, once the date and both times are set and make sense.
  BookingSlot? get _slot {
    final d = _bookDate, s = _bookStart, e = _bookEnd;
    if (d == null || s == null || e == null) return null;
    final slot = BookingSlot(date: d, start: s, end: e);
    return slot.isValid ? slot : null;
  }

  /// Starts with the last court used, unless the person cleared it.
  void _fillVenue() {
    if (_showBooking && _venue == null && !_venueCleared) {
      _venue = _recentVenue;
    }
  }

  Future<void> _pickVenue() async {
    final v = await Navigator.of(context).push<Venue>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) =>
            VenueSearchScreen(current: _venue, recent: _recentVenue),
      ),
    );
    if (v != null && mounted) {
      setState(() {
        _venue = v;
        _venueCleared = false;
      });
    }
  }

  Future<void> _pickBookingDate() async {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    _hideKeyboard();
    final d = await showDatePicker(
      context: context,
      initialDate: _bookDate ?? today,
      firstDate: DateTime(today.year - 1),
      lastDate: DateTime(today.year + 3, 12, 31),
      helpText: 'Booking date',
    );
    if (d == null || !mounted) return;
    setState(() {
      _bookDate = d;
      // Same slot as last time, if there was one.
      if (_bookStart == null && _lastTimes != null) {
        _bookStart = _lastTimes!.$1;
        _bookEnd = _lastTimes!.$2;
      }
    });
    if (_bookStart == null) await _pickBookingTimes();
  }

  Future<void> _pickBookingTimes() async {
    _hideKeyboard();
    final start = await showTimePicker(
      context: context,
      initialTime:
          _bookStart ??
          TimeOfDay(hour: (TimeOfDay.now().hour + 1) % 24, minute: 0),
      helpText: 'Start time',
    );
    if (start == null || !mounted) return;
    // Keep the same length as before (90 minutes for a first booking).
    final minutes = _bookStart != null && _bookEnd != null
        ? (_bookEnd!.hour * 60 + _bookEnd!.minute) -
              (_bookStart!.hour * 60 + _bookStart!.minute)
        : 90;
    final guess = start.hour * 60 + start.minute + (minutes > 0 ? minutes : 90);
    final end = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(
        hour: (guess ~/ 60).clamp(0, 23),
        minute: guess >= 24 * 60 ? 59 : guess % 60,
      ),
      helpText: 'End time',
    );
    if (end == null || !mounted) return;
    setState(() {
      _bookStart = start;
      _bookEnd = end;
      _bookDate ??= DateTime(
        DateTime.now().year,
        DateTime.now().month,
        DateTime.now().day,
      );
    });
  }

  List<Widget> _bookingFields(TextTheme text) {
    final v = _venue;
    final slot = _slot;
    final badTimes =
        _bookStart != null &&
        _bookEnd != null &&
        slot == null &&
        _bookDate != null;
    return [
      _Label('Venue'),
      Material(
        key: const Key('venue'),
        color: context.sq.card,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: context.sq.line),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: _pickVenue,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 10, 6, 10),
            child: Row(
              children: [
                SizedBox(
                  width: 32,
                  child: Icon(Icons.place_rounded, color: context.sq.green),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        v?.name ?? 'Search for the club',
                        style: text.bodyLarge?.copyWith(
                          fontWeight: FontWeight.w500,
                          color: v == null ? context.sq.mutedInk : null,
                        ),
                      ),
                      if (v?.address != null)
                        Text(
                          v!.address!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: text.bodySmall?.copyWith(
                            color: context.sq.mutedInk,
                          ),
                        ),
                    ],
                  ),
                ),
                if (v != null)
                  IconButton(
                    key: const Key('venue-clear'),
                    tooltip: 'Clear venue',
                    icon: const Icon(Icons.close_rounded, size: 20),
                    onPressed: () => setState(() {
                      _venue = null;
                      _venueCleared = true;
                    }),
                  )
                else
                  const Padding(
                    padding: EdgeInsets.only(right: 8),
                    child: Icon(Icons.search_rounded),
                  ),
              ],
            ),
          ),
        ),
      ),
      _Label('Booked'),
      Row(
        children: [
          Expanded(
            child: _SelectTile(
              key: const Key('booking-date'),
              leading: Icon(
                Icons.calendar_today_rounded,
                size: 20,
                color: context.sq.mutedInk,
              ),
              label: _bookDate == null
                  ? 'Date'
                  : BookingSlot(
                      date: _bookDate!,
                      start: const TimeOfDay(hour: 0, minute: 0),
                      end: const TimeOfDay(hour: 0, minute: 0),
                    ).dateText,
              onTap: _pickBookingDate,
              chevron: false,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: _SelectTile(
              key: const Key('booking-time'),
              leading: Icon(
                Icons.schedule_rounded,
                size: 20,
                color: context.sq.mutedInk,
              ),
              label: _bookStart == null || _bookEnd == null
                  ? 'Time'
                  : '${BookingSlot.formatTime(_bookStart!)} - '
                        '${BookingSlot.formatTime(_bookEnd!)}',
              onTap: _pickBookingTimes,
              chevron: false,
            ),
          ),
        ],
      ),
      if (slot != null || badTimes)
        Padding(
          padding: const EdgeInsets.only(top: 8, left: 4),
          child: Text(
            badTimes ? 'The end time must be after the start.' : slot!.label,
            key: const Key('booking-summary'),
            style: text.bodyMedium?.copyWith(
              color: badTimes ? context.sq.owe : context.sq.mutedInk,
            ),
          ),
        ),
    ];
  }

  // ---------------------------------------------------------------- build

  @override
  Widget build(BuildContext context) {
    final groups = _groups;
    final appBar = AppBar(
      backgroundColor: context.sq.card,
      leadingWidth: 64,
      leading: Center(
        child: _CircleIcon(
          icon: Icons.close_rounded,
          tooltip: 'Close',
          onTap: () => context.pop(),
        ),
      ),
      title: const Text('Add Expense'),
      actions: [
        Padding(
          padding: const EdgeInsets.only(right: 16),
          child: _CircleIcon(
            icon: Icons.photo_camera_outlined,
            tooltip: 'Photograph receipt',
            tinted: true,
            onTap: () => _addReceipt(source: ImageSource.camera),
          ),
        ),
      ],
    );
    if (groups == null || (groups.isNotEmpty && _group == null)) {
      return Scaffold(
        backgroundColor: context.sq.card,
        appBar: appBar,
        body: const Center(child: CircularProgressIndicator()),
      );
    }
    if (groups.isEmpty) {
      return Scaffold(
        backgroundColor: context.sq.card,
        appBar: appBar,
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(32),
            child: FilledButton(
              onPressed: () {
                context.pop();
                context.push('/new-group');
              },
              child: const Text('Create a group first'),
            ),
          ),
        ),
      );
    }

    final g = _group!;
    final d = _draft!;
    final result = d.compute();
    final descriptionOk = _description.text.trim().isNotEmpty;
    final text = Theme.of(context).textTheme;
    final category = categoryById(_categoryId);
    final icon = expenseIcon(
      _categoryId,
      _description.text,
      sport: _group?.summary.sport,
    );
    final payer = d.payers.length == 1 ? g.member(d.payers.single) : null;
    final everyone = d.participants.length == g.members.length;

    return Scaffold(
      backgroundColor: context.sq.card,
      appBar: appBar,
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
        children: [
          // Group chip.
          // A large pill with a dropdown arrow, so it is clear the group
          // can be changed.
          Center(
            child: Material(
              color: context.sq.canvas,
              shape: StadiumBorder(side: BorderSide(color: context.sq.line)),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                key: const Key('group-chip'),
                onTap: groups.length > 1 ? _pickGroup : null,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(8, 8, 14, 8),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SizedBox(
                        width: 36,
                        height: 36,
                        child: ClipOval(
                          child: Stack(
                            fit: StackFit.expand,
                            children: [
                              GroupCover.of(g.summary),
                              if (g.summary.image == null)
                                Icon(
                                  g.summary.typeIcon,
                                  color: Colors.white,
                                  size: 18,
                                ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 220),
                        child: Text(
                          g.summary.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: text.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      if (groups.length > 1) ...[
                        const SizedBox(width: 4),
                        Icon(
                          Icons.keyboard_arrow_down_rounded,
                          size: 26,
                          color: context.sq.mutedInk,
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 12),

          // Amount.
          Center(
            child: IntrinsicWidth(
              child: Column(
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.baseline,
                    textBaseline: TextBaseline.alphabetic,
                    children: [
                      GestureDetector(
                        onTap: _pickCurrency,
                        child: Text(
                          currencySymbol(d.currency).trim(),
                          style: text.displayMedium?.copyWith(fontSize: 44),
                        ),
                      ),
                      ConstrainedBox(
                        constraints: const BoxConstraints(
                          minWidth: 100,
                          maxWidth: 220,
                        ),
                        child: IntrinsicWidth(
                          child: TextField(
                            key: const Key('amount'),
                            controller: _amount,
                            autofocus: true,
                            keyboardType: const TextInputType.numberWithOptions(
                              decimal: true,
                            ),
                            style: text.displayMedium?.copyWith(fontSize: 44),
                            decoration: InputDecoration(
                              hintText: '0.00',
                              hintStyle: text.displayMedium?.copyWith(
                                fontSize: 44,
                                color: context.sq.ink,
                              ),
                              filled: false,
                              border: InputBorder.none,
                              enabledBorder: InputBorder.none,
                              focusedBorder: InputBorder.none,
                              contentPadding: EdgeInsets.zero,
                              isDense: true,
                            ),
                            onChanged: (v) => setState(() => d.amountText = v),
                          ),
                        ),
                      ),
                    ],
                  ),
                  Container(
                    height: 3,
                    margin: const EdgeInsets.only(top: 6),
                    decoration: BoxDecoration(
                      // Red until an amount is typed in.
                      color: d.amountText.trim().isEmpty
                          ? requiredColor(context)
                          : context.sq.green,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ],
              ),
            ),
          ),
          Center(
            child: TextButton(
              onPressed: _pickCurrency,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(d.currency),
                  const Icon(Icons.expand_more_rounded, size: 18),
                ],
              ),
            ),
          ),
          const SizedBox(height: 8),

          // Description, with the category icon in front.
          TextField(
            key: const Key('description'),
            controller: _description,
            textCapitalization: TextCapitalization.sentences,
            style: text.bodyLarge?.copyWith(fontWeight: FontWeight.w500),
            decoration: requiredDecoration(
              context,
              InputDecoration(
                hintText: 'What was it for?',
                prefixIcon: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 200),
                  child: Icon(icon, key: ValueKey(icon), color: category.color),
                ),
              ),
              missing: !descriptionOk,
            ),
            onChanged: _onDescriptionChanged,
          ),
          if (_showBooking) ..._bookingFields(text),

          _Label('Paid by'),
          _SelectTile(
            key: const Key('paid-by'),
            leading: payer != null
                ? MemberAvatar(payer, radius: 16)
                : Icon(Icons.group_rounded, color: context.sq.mutedInk),
            label: payer != null
                ? (payer.isMe ? 'You' : payer.name)
                : '${d.payers.length} people',
            onTap: _pickPayer,
          ),
          if (d.payers.length > 1)
            for (final id in d.payers)
              _PersonInput(
                member: g.member(id),
                label: g.member(id).isMe
                    ? 'You paid'
                    : '${g.member(id).name} paid',
                hint: '0.00',
                value: d.payerInputs[id],
                onChanged: (v) => setState(() => d.payerInputs[id] = v),
              ),

          _Label('Split between'),
          _SelectTile(
            key: const Key('split-between'),
            leading: Icon(Icons.group_rounded, color: context.sq.mutedInk),
            label: everyone
                ? 'All ${g.members.length} members'
                : '${d.participants.length} of ${g.members.length} members',
            onTap: _pickParticipants,
          ),
          if (_newcomerNote(d, g) case final note?)
            Padding(
              padding: const EdgeInsets.only(top: 8, left: 4),
              child: Text(
                note,
                key: const Key('newcomer-note'),
                style: text.bodyMedium?.copyWith(color: context.sq.owe),
              ),
            ),

          _Label('Split method'),
          SplitMethodToggle(
            value: d.method,
            onChanged: (m) => setState(() {
              d.method = m;
              d.inputs.clear();
              _newcomers = const [];
            }),
          ),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              key: const Key('split-items'),
              onPressed: _splitByItems,
              icon: const Icon(Icons.format_list_bulleted_rounded, size: 20),
              label: const Text('Split by items'),
            ),
          ),
          if (d.method == SplitMethod.equal)
            Padding(
              padding: const EdgeInsets.only(left: 4),
              child: Text(
                result.isValid && d.participants.isNotEmpty
                    ? _equalSummary(result, d)
                    : 'Split equally between ${d.participants.length} people',
                key: const Key('equal-summary'),
                style: text.bodyMedium?.copyWith(color: context.sq.mutedInk),
              ),
            )
          else
            for (final id in d.participants)
              _PersonInput(
                key: ValueKey('person-$id-$_itemsVersion'),
                member: g.member(id),
                label: g.member(id).isMe ? 'You' : g.member(id).name,
                hint: d.method == SplitMethod.percentage ? '%' : '0.00',
                value: d.inputs[id],
                share: result.owed[id] == null
                    ? null
                    : Money(result.owed[id]!, d.currency),
                onChanged: (v) => setState(() => d.inputs[id] = v),
              ),
          if (result.error != null && d.amountText.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 10, left: 4),
              child: Text(
                result.error!,
                style: text.bodyMedium?.copyWith(color: context.sq.owe),
              ),
            ),

          if (_canRemember(d, g))
            CheckboxListTile(
              key: const Key('remember-split'),
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              activeColor: context.sq.green,
              value: _remember,
              title: Text('Use this split next time in ${g.summary.name}'),
              onChanged: (v) => setState(() => _remember = v ?? false),
            ),

          _Label('Category'),
          _SelectTile(
            key: const Key('category'),
            leading: Icon(icon, color: category.color),
            label: category.name,
            onTap: _pickCategory,
          ),

          _Label('Add receipt (optional)'),
          Row(
            children: [
              if (_receipt != null) ...[
                Stack(
                  clipBehavior: Clip.none,
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: Image.memory(
                        _receipt!,
                        width: 64,
                        height: 56,
                        fit: BoxFit.cover,
                      ),
                    ),
                    Positioned(
                      right: -8,
                      top: -8,
                      child: GestureDetector(
                        onTap: () => setState(() => _receipt = null),
                        child: CircleAvatar(
                          radius: 11,
                          backgroundColor: context.sq.ink,
                          child: Icon(
                            Icons.close_rounded,
                            size: 14,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(width: 12),
              ],
              Expanded(
                child: DashedBox(
                  onTap: _addReceipt,
                  child: SizedBox(
                    height: 56,
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        const Icon(Icons.photo_camera_outlined, size: 22),
                        const SizedBox(width: 8),
                        Text(
                          _receipt == null ? 'Add photo' : 'Replace photo',
                          style: text.titleSmall,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),

          _Label('Notes (optional)'),
          TextField(
            key: const Key('notes'),
            controller: _notes,
            minLines: 1,
            maxLines: 4,
            maxLength: 2000,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(
              hintText: 'Add a note...',
              counterText: '',
            ),
          ),
          if (!descriptionOk && result.isValid)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(
                'Add a description to save.',
                textAlign: TextAlign.center,
                style: text.bodySmall?.copyWith(color: context.sq.mutedInk),
              ),
            ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            20,
            8,
            20,
            12 + MediaQuery.viewInsetsOf(context).bottom,
          ),
          child: FilledButton(
            key: const Key('save'),
            onPressed: result.isValid && descriptionOk && !_saving
                ? () => _save(result)
                : null,
            child: Text(_saving ? 'Saving…' : 'Save Expense'),
          ),
        ),
      ),
    );
  }

  String _equalSummary(SplitResult result, SplitDraft d) {
    final shares = result.owed.values.toSet();
    final n = d.participants.length;
    if (shares.length == 1) {
      return '${Money(shares.single, d.currency).format()} each · $n people';
    }
    // Uneven by a penny: show the range.
    final lo = shares.reduce((a, b) => a < b ? a : b);
    final hi = shares.reduce((a, b) => a > b ? a : b);
    return '${Money(lo, d.currency).format()}–${Money(hi, d.currency).format()} '
        'each · $n people';
  }
}

class _Label extends StatelessWidget {
  const _Label(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(2, 18, 0, 8),
    child: Text(
      text,
      style: Theme.of(context).textTheme.titleSmall
          ?.copyWith(fontWeight: FontWeight.w600),
    ),
  );
}

/// Looks like a dropdown field; opens a sheet.
class _SelectTile extends StatelessWidget {
  const _SelectTile({
    super.key,
    required this.leading,
    required this.label,
    required this.onTap,
    this.chevron = true,
  });

  final Widget leading;
  final String label;
  final VoidCallback onTap;

  /// Hidden on the narrow half-width date and time fields.
  final bool chevron;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: context.sq.card,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: context.sq.line),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Row(
            children: [
              SizedBox(
                width: chevron ? 32 : 24,
                child: Center(child: leading),
              ),
              SizedBox(width: chevron ? 12 : 8),
              Expanded(
                child: Text(
                  label,
                  style: Theme.of(context).textTheme.bodyLarge
                      ?.copyWith(fontWeight: FontWeight.w500),
                ),
              ),
              if (chevron) const Icon(Icons.keyboard_arrow_down_rounded),
            ],
          ),
        ),
      ),
    );
  }
}

/// Equal / By % / Custom pill toggle.
class SplitMethodToggle extends StatelessWidget {
  const SplitMethodToggle({
    super.key,
    required this.value,
    required this.onChanged,
  });
  final SplitMethod value;
  final ValueChanged<SplitMethod> onChanged;

  static const _options = [
    (SplitMethod.equal, 'Equal'),
    (SplitMethod.percentage, 'By %'),
    (SplitMethod.exact, 'Custom'),
  ];

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: context.sq.canvas,
        borderRadius: BorderRadius.circular(26),
      ),
      child: Row(
        children: [
          for (final (m, label) in _options)
            Expanded(
              child: GestureDetector(
                onTap: () => onChanged(m),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  height: 42,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: value == m ? context.sq.green : null,
                    borderRadius: BorderRadius.circular(22),
                  ),
                  child: Text(
                    label,
                    style: TextStyle(
                      fontWeight: FontWeight.w600,
                      fontSize: 15,
                      color: value == m ? Colors.white : context.sq.ink,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _CircleIcon extends StatelessWidget {
  const _CircleIcon({
    required this.icon,
    required this.onTap,
    this.tooltip,
    this.tinted = false,
  });

  final IconData icon;
  final VoidCallback onTap;
  final String? tooltip;
  final bool tinted;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: tooltip,
      onPressed: onTap,
      style: IconButton.styleFrom(
        backgroundColor: tinted
            ? (context.sq.isDark
                  ? const Color(0xFF223040)
                  : const Color(0xFFE8EEF6))
            : context.sq.card,
        side: tinted ? null : BorderSide(color: context.sq.line),
        fixedSize: const Size(42, 42),
      ),
      icon: Icon(
        icon,
        color: tinted
            ? (context.sq.isDark
                  ? const Color(0xFF9DB8D6)
                  : const Color(0xFF4A6A8A))
            : null,
      ),
    );
  }
}

class _PersonInput extends StatelessWidget {
  const _PersonInput({
    super.key,
    required this.member,
    required this.label,
    required this.hint,
    required this.value,
    required this.onChanged,
    this.share,
  });

  final Member member;
  final String label;
  final String hint;
  final String? value;
  final ValueChanged<String> onChanged;
  final Money? share;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Row(
        children: [
          MemberAvatar(member, radius: 16),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: text.bodyLarge),
                if (share != null)
                  Text(
                    share!.format(),
                    style: text.bodySmall?.copyWith(color: context.sq.mutedInk),
                  ),
              ],
            ),
          ),
          SizedBox(
            width: 110,
            child: TextFormField(
              key: ValueKey('input-${member.id}-$hint'),
              initialValue: value,
              textAlign: TextAlign.end,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: requiredDecoration(
                context,
                InputDecoration(isDense: true, hintText: hint),
                missing: (value ?? '').trim().isEmpty,
              ),
              onChanged: onChanged,
            ),
          ),
        ],
      ),
    );
  }
}
