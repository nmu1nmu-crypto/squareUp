import 'dart:async';

import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../app_scope.dart';
import '../contacts/phone_contacts.dart';
import '../data/models.dart';
import '../theme.dart';
import '../widgets/common.dart';

/// Someone picked to join the group: a person from one of my other groups,
/// or a new one typed in, with a phone number or email to send the invite to.
class PersonToAdd {
  const PersonToAdd({required this.name, this.contact, this.from});

  final String name;

  /// Phone number or email, if they typed one. Only used to send the
  /// invite; it isn't saved.
  final String? contact;

  /// The person in another group they came from (for their avatar).
  final Member? from;

  bool get isEmail => contact?.contains('@') ?? false;

  String get key => (from?.userId ?? name).toLowerCase();
}

/// "Add group members": pick people from my other groups or add someone new,
/// then Next adds them and offers each one their own invite link.
class AddMembersScreen extends StatefulWidget {
  const AddMembersScreen({super.key, required this.groupId});
  final String groupId;

  @override
  State<AddMembersScreen> createState() => _AddMembersScreenState();
}

class _AddMembersScreenState extends State<AddMembersScreen>
    with WidgetsBindingObserver {
  final _search = TextEditingController();
  final _picked = <PersonToAdd>[];

  /// People from my other groups, most recent group first, once loaded.
  List<Member>? _known;
  int _recentCount = 0;
  String _groupName = '';

  /// The phone's address book, listed after people from my groups.
  ContactsAccess _contactsAccess = ContactsAccess.unavailable;
  List<PhoneContact> _contacts = const [];

  /// Lower-case names already in this group or listed from my groups, so
  /// contacts don't repeat them.
  Set<String> _shownNames = const {};

  /// After Next: checking who's being added, before Send adds and invites.
  bool _reviewing = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_known == null) _load();
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  /// Back from Settings, where they may have just allowed contacts.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed &&
        _contactsAccess == ContactsAccess.denied) {
      _loadContacts();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _search.dispose();
    super.dispose();
  }

  /// One row per name. Address books often hold the same name twice, and
  /// rows are keyed (and picked) by name: two rows with one key broke the
  /// whole list on the next tap, leaving a blank screen.
  static List<PhoneContact> _oneEach(List<PhoneContact> all) {
    final byName = <String, PhoneContact>{};
    for (final c in all) {
      final key = c.name.toLowerCase();
      final had = byName[key];
      if (had == null || (had.contact == null && c.contact != null)) {
        byName[key] = c;
      }
    }
    return [
      for (final c in all)
        if (identical(byName[c.name.toLowerCase()], c)) c,
    ];
  }

  Future<void> _loadContacts({bool ask = false}) async {
    final phone = PhoneContacts.instance;
    final access = ask ? await phone.request() : await phone.access();
    var contacts = const <PhoneContact>[];
    if (access == ContactsAccess.granted) {
      try {
        contacts = await phone.load();
      } catch (_) {}
    }
    if (!mounted) return;
    setState(() {
      _contactsAccess = access;
      _contacts = _oneEach(contacts);
    });
  }

  Future<void> _load() async {
    _loadContacts();
    final repo = AppScope.of(context).repository;
    final groups = await repo.loadAllGroups();
    final here = groups
        .where((g) => g.summary.id == widget.groupId)
        .firstOrNull;
    final inGroup = {
      for (final m in here?.members ?? const <Member>[]) ...[
        m.name.toLowerCase(),
        ?m.userId,
      ],
    };
    final others = groups.where((g) => g.summary.id != widget.groupId).toList()
      ..sort(
        (a, b) => b.summary.lastActivity.compareTo(a.summary.lastActivity),
      );
    final seen = <String>{};
    final known = <Member>[];
    var recent = 0;
    for (final (i, g) in others.indexed) {
      for (final m in g.members) {
        if (m.isMe) continue;
        final key = (m.userId ?? m.name).toLowerCase();
        if (inGroup.contains(m.name.toLowerCase()) ||
            inGroup.contains(m.userId) ||
            !seen.add(key)) {
          continue;
        }
        known.add(m);
        // People from the latest two groups are "Recent".
        if (i < 2) recent++;
      }
    }
    if (!mounted) return;
    setState(() {
      _shownNames = {
        ...inGroup.map((n) => n.toLowerCase()),
        for (final m in known) m.name.toLowerCase(),
      };
      _groupName = here?.summary.name ?? '';
      _recentCount = recent.clamp(0, 5);
      // Recent first, then everyone else A to Z.
      _known = [
        ...known.take(_recentCount),
        ...known.skip(_recentCount).toList()..sort(
          (a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()),
        ),
      ];
    });
  }

  bool _contactPicked(PhoneContact c) =>
      _picked.any((p) => p.key == c.name.toLowerCase());

  void _toggleContact(PhoneContact c) => setState(() {
    final key = c.name.toLowerCase();
    if (!_picked.any((p) => p.key == key)) {
      _picked.add(PersonToAdd(name: c.name, contact: c.contact));
    } else {
      _picked.removeWhere((p) => p.key == key);
    }
  });

  bool _isPicked(Member m) =>
      _picked.any((p) => p.key == (m.userId ?? m.name).toLowerCase());

  void _toggle(Member m) => setState(() {
    final key = (m.userId ?? m.name).toLowerCase();
    if (!_picked.any((p) => p.key == key)) {
      _picked.add(PersonToAdd(name: m.name, from: m));
    } else {
      _picked.removeWhere((p) => p.key == key);
    }
  });

  Future<void> _addNew() async {
    final person = await Navigator.of(context).push<PersonToAdd>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => AddPersonScreen(initialName: _search.text.trim()),
      ),
    );
    if (person == null || !mounted) return;
    setState(() {
      _picked.removeWhere((p) => p.key == person.key);
      _picked.add(person);
      _search.clear();
    });
  }

  /// Adds everyone picked; returns each one's new member id.
  Future<List<(PersonToAdd, String)>> _addAll() async {
    final repo = AppScope.of(context).repository;
    final added = <(PersonToAdd, String)>[];
    for (final p in _picked) {
      added.add((p, await repo.addMember(widget.groupId, p.name)));
    }
    return added;
  }

  @override
  Widget build(BuildContext context) {
    if (_reviewing) {
      return _InviteStep(
        groupName: _groupName,
        people: List.of(_picked),
        addAll: _addAll,
        // Nobody is added yet, so back keeps the picks to add more.
        onBack: () => setState(() => _reviewing = false),
      );
    }
    final text = Theme.of(context).textTheme;
    final sq = context.sq;
    final q = _search.text.trim().toLowerCase();
    final known = (_known ?? const <Member>[])
        .where((m) => q.isEmpty || m.name.toLowerCase().contains(q))
        .toList();
    final recent = q.isEmpty ? known.take(_recentCount).toList() : <Member>[];
    final rest = q.isEmpty ? known.skip(_recentCount).toList() : known;
    final contacts = _contacts
        .where(
          (c) =>
              !_shownNames.contains(c.name.toLowerCase()) &&
              (q.isEmpty || c.name.toLowerCase().contains(q)),
        )
        .toList();

    Widget row(Member m) => ListTile(
      key: Key('known-${m.id}'),
      contentPadding: EdgeInsets.zero,
      leading: MemberAvatar(m, radius: 22),
      title: Text(m.name, style: text.bodyLarge),
      trailing: _Tick(on: _isPicked(m)),
      onTap: () => _toggle(m),
    );

    return Scaffold(
      backgroundColor: sq.card,
      appBar: AppBar(
        backgroundColor: sq.card,
        leading: IconButton(
          icon: const Icon(Icons.close_rounded),
          onPressed: () => context.pop(),
        ),
        title: const Text('Add group members'),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 120),
        children: [
          TextField(
            key: const Key('member-search'),
            controller: _search,
            textCapitalization: TextCapitalization.words,
            decoration: InputDecoration(
              hintText: 'Search or type a name',
              prefixIcon: const Icon(Icons.search_rounded),
              filled: true,
              fillColor: sq.canvas,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: BorderSide.none,
              ),
            ),
            onChanged: (_) => setState(() {}),
            onSubmitted: (_) => _addNew(),
          ),
          if (_picked.isNotEmpty) ...[
            const SizedBox(height: 18),
            Text('People to add', style: text.titleSmall),
            const SizedBox(height: 10),
            SizedBox(
              height: 86,
              child: ListView(
                scrollDirection: Axis.horizontal,
                children: [
                  for (final p in _picked)
                    _PickedChip(
                      person: p,
                      onRemove: () => setState(() => _picked.remove(p)),
                    ),
                ],
              ),
            ),
            Divider(color: sq.line, height: 20),
          ],
          ListTile(
            key: const Key('add-new-person'),
            contentPadding: EdgeInsets.zero,
            leading: CircleAvatar(
              radius: 22,
              backgroundColor: sq.mint,
              child: Icon(Icons.person_add_alt_1_rounded, color: sq.greenDark),
            ),
            title: Text(
              q.isEmpty ? 'Add someone new' : 'Add "${_search.text.trim()}"',
              style: text.bodyLarge?.copyWith(fontWeight: FontWeight.w600),
            ),
            subtitle: const Text('Name, plus phone or email to invite them'),
            onTap: _addNew,
          ),
          ListTile(
            key: const Key('share-group-link'),
            contentPadding: EdgeInsets.zero,
            leading: CircleAvatar(
              radius: 22,
              backgroundColor: sq.mint,
              child: Icon(Icons.link_rounded, color: sq.greenDark),
            ),
            title: Text(
              'Share a group link',
              style: text.bodyLarge?.copyWith(fontWeight: FontWeight.w600),
            ),
            subtitle: const Text('Anyone with it can join'),
            onTap: () => context.push('/groups/${widget.groupId}/invite'),
          ),
          if (_known == null)
            const Padding(
              padding: EdgeInsets.all(24),
              child: Center(child: CircularProgressIndicator()),
            ),
          if (recent.isNotEmpty) ...[
            const SizedBox(height: 14),
            Text('Recent', style: text.titleSmall),
            for (final m in recent) row(m),
          ],
          if (rest.isNotEmpty) ...[
            const SizedBox(height: 14),
            Text(
              q.isEmpty ? 'Friends on squareUp' : 'Matches',
              style: text.titleSmall,
            ),
            for (final m in rest) row(m),
          ],
          if (_contactsAccess != ContactsAccess.unavailable &&
              (q.isEmpty || contacts.isNotEmpty)) ...[
            const SizedBox(height: 14),
            Text('From your contacts', style: text.titleSmall),
            if (_contactsAccess == ContactsAccess.notAsked)
              ListTile(
                key: const Key('contacts-allow'),
                contentPadding: EdgeInsets.zero,
                leading: CircleAvatar(
                  radius: 22,
                  backgroundColor: sq.mint,
                  child: Icon(Icons.contacts_rounded, color: sq.greenDark),
                ),
                title: Text(
                  'Show my phone contacts',
                  style: text.bodyLarge?.copyWith(fontWeight: FontWeight.w600),
                ),
                subtitle: const Text('They stay on your phone'),
                onTap: () => _loadContacts(ask: true),
              ),
            if (_contactsAccess == ContactsAccess.denied)
              ListTile(
                key: const Key('contacts-settings'),
                contentPadding: EdgeInsets.zero,
                leading: CircleAvatar(
                  radius: 22,
                  backgroundColor: sq.canvas,
                  child: Icon(Icons.contacts_outlined, color: sq.mutedInk),
                ),
                title: const Text('Allow contacts in Settings'),
                subtitle: const Text('squareUp can\'t see your contacts yet'),
                onTap: () async {
                  await PhoneContacts.instance.openSettings();
                },
              ),
            for (final c in contacts)
              ListTile(
                key: Key('contact-${c.name}'),
                contentPadding: EdgeInsets.zero,
                leading: MemberAvatar(
                  Member(id: 'contact-${c.name}', name: c.name),
                  radius: 22,
                ),
                title: Text(c.name, style: text.bodyLarge),
                subtitle: c.contact == null ? null : Text(c.contact!),
                trailing: _Tick(on: _contactPicked(c)),
                onTap: () => _toggleContact(c),
              ),
          ],
        ],
      ),
      floatingActionButtonLocation: FloatingActionButtonLocation.centerFloat,
      floatingActionButton: _picked.isEmpty
          ? null
          : Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton(
                  key: const Key('add-members-next'),
                  onPressed: () => setState(() => _reviewing = true),
                  child: const Text('Next'),
                ),
              ),
            ),
    );
  }
}

class _Tick extends StatelessWidget {
  const _Tick({required this.on});
  final bool on;

  @override
  Widget build(BuildContext context) {
    final sq = context.sq;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 150),
      width: 26,
      height: 26,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: on ? sq.green : Colors.transparent,
        border: Border.all(color: on ? sq.green : sq.mutedInk, width: 1.5),
      ),
      child: on
          ? const Icon(Icons.check_rounded, size: 18, color: Colors.white)
          : null,
    );
  }
}

class _PickedChip extends StatelessWidget {
  const _PickedChip({required this.person, required this.onRemove});
  final PersonToAdd person;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final sq = context.sq;
    final m = person.from ?? Member(id: person.name, name: person.name);
    return Padding(
      padding: const EdgeInsets.only(right: 14),
      child: SizedBox(
        width: 64,
        child: Column(
          children: [
            Stack(
              clipBehavior: Clip.none,
              children: [
                MemberAvatar(m, radius: 26),
                Positioned(
                  right: -4,
                  top: -4,
                  child: GestureDetector(
                    key: Key('unpick-${person.name}'),
                    onTap: onRemove,
                    child: Container(
                      padding: const EdgeInsets.all(2),
                      decoration: BoxDecoration(
                        color: sq.card,
                        shape: BoxShape.circle,
                        border: Border.all(color: sq.line),
                      ),
                      child: Icon(Icons.close_rounded, size: 14, color: sq.ink),
                    ),
                  ),
                ),
                if (person.contact != null)
                  Positioned(
                    right: -4,
                    bottom: -2,
                    child: CircleAvatar(
                      radius: 10,
                      backgroundColor: sq.green,
                      child: Icon(
                        person.isEmail ? Icons.mail_rounded : Icons.sms_rounded,
                        size: 12,
                        color: Colors.white,
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              person.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
      ),
    );
  }
}

/// "Add someone": their name, and a phone number or email to send the
/// invite to. Nothing is sent from here.
class AddPersonScreen extends StatefulWidget {
  const AddPersonScreen({super.key, this.initialName = ''});
  final String initialName;

  @override
  State<AddPersonScreen> createState() => _AddPersonScreenState();
}

class _AddPersonScreenState extends State<AddPersonScreen> {
  late final _name = TextEditingController(text: widget.initialName);
  final _contact = TextEditingController();

  @override
  void dispose() {
    _name.dispose();
    _contact.dispose();
    super.dispose();
  }

  void _done() {
    final name = _name.text.trim();
    if (name.isEmpty) return;
    final c = _contact.text.trim();
    Navigator.pop(
      context,
      PersonToAdd(name: name, contact: c.isEmpty ? null : c),
    );
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final sq = context.sq;
    final ok = _name.text.trim().isNotEmpty;
    return Scaffold(
      backgroundColor: sq.card,
      appBar: AppBar(
        backgroundColor: sq.card,
        leading: IconButton(
          icon: const Icon(Icons.close_rounded),
          onPressed: () => Navigator.pop(context),
        ),
        title: const Text('Add someone'),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
        children: [
          Text('Name', style: text.titleSmall),
          const SizedBox(height: 8),
          TextField(
            key: const Key('member-name'),
            controller: _name,
            autofocus: widget.initialName.isEmpty,
            textCapitalization: TextCapitalization.words,
            textInputAction: TextInputAction.next,
            decoration: const InputDecoration(hintText: 'Their name'),
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: 20),
          Text('Phone number or email (optional)', style: text.titleSmall),
          const SizedBox(height: 8),
          TextField(
            key: const Key('member-contact'),
            controller: _contact,
            autofocus: widget.initialName.isNotEmpty,
            keyboardType: TextInputType.emailAddress,
            autocorrect: false,
            textInputAction: TextInputAction.done,
            decoration: const InputDecoration(
              hintText: 'To send them an invite',
            ),
            onSubmitted: (_) => _done(),
          ),
          const SizedBox(height: 16),
          Text(
            "Nothing sends yet. You'll get to send their invite after adding "
            'them. Everything split before they join is waiting for them.',
            textAlign: TextAlign.center,
            style: text.bodySmall?.copyWith(color: sq.mutedInk),
          ),
          const SizedBox(height: 24),
          FilledButton(
            key: const Key('member-add'),
            onPressed: ok ? _done : null,
            child: const Text('Next'),
          ),
        ],
      ),
    );
  }
}

/// Sends invites. Tests swap [instance] so nothing waits on a real share
/// sheet or Messages app.
class InviteSender {
  static InviteSender instance = InviteSender();

  /// The system share sheet. False when it was closed without sending.
  Future<bool> share(String text, String subject, Rect? origin) async {
    final r = await SharePlus.instance.share(
      ShareParams(text: text, subject: subject, sharePositionOrigin: origin),
    );
    return r.status != ShareResultStatus.dismissed;
  }

  /// Opens Messages or Mail. True when the app opened.
  Future<bool> open(Uri uri) => launchUrl(uri);
}

/// After Next: who's about to be added. Send adds them all and opens the
/// invite straight away (their own text or email for one person, one shared
/// message with everyone's own link for several). Once it's sent we go back
/// to the group; closing the share sheet without sending stays here, so they
/// can send it again.
class _InviteStep extends StatefulWidget {
  const _InviteStep({
    required this.groupName,
    required this.people,
    required this.addAll,
    required this.onBack,
  });

  final String groupName;
  final List<PersonToAdd> people;
  final Future<List<(PersonToAdd, String)>> Function() addAll;
  final VoidCallback onBack;

  @override
  State<_InviteStep> createState() => _InviteStepState();
}

class _InviteStepState extends State<_InviteStep> {
  bool _sending = false;

  /// Everyone added so far with their own link. Set once they're in the
  /// group, so sending again only reopens the invite.
  List<(PersonToAdd, Uri)>? _added;

  String get _groupName => widget.groupName;

  void _toast(String text) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text)));

  Future<void> _sendAll(BuildContext button) async {
    final repo = AppScope.of(context).repository;
    final messenger = ScaffoldMessenger.of(context);
    final box = button.findRenderObject() as RenderBox?;
    final origin = box == null
        ? null
        : box.localToGlobal(Offset.zero) & box.size;
    setState(() => _sending = true);
    var added = _added;
    if (added == null) {
      final List<(PersonToAdd, String)> ids;
      try {
        ids = await widget.addAll();
      } catch (e) {
        if (mounted) {
          setState(() => _sending = false);
          _toast('Could not add everyone: $e');
        }
        return;
      }
      try {
        added = [
          for (final (p, id) in ids) (p, await repo.memberInviteLink(id)),
        ];
      } catch (e) {
        // They're in the group; the links can be sent from People later.
        if (mounted) context.pop();
        messenger.showSnackBar(
          SnackBar(content: Text('Added. Invite them later from People: $e')),
        );
        return;
      }
      if (!mounted) return;
      setState(() => _added = added);
    }
    var sent = false;
    try {
      sent = await _invite(added, origin);
    } catch (_) {}
    if (!mounted) return;
    if (sent) {
      context.pop();
    } else {
      setState(() => _sending = false);
    }
  }

  /// True once the invite went out (or an app opened to send it).
  Future<bool> _invite(List<(PersonToAdd, Uri)> added, Rect? origin) async {
    final sender = InviteSender.instance;
    final subject = 'Join $_groupName on squareUp';
    if (added.length == 1) {
      final (p, link) = added.single;
      final message =
          'Hi ${p.name}, join "$_groupName" on squareUp to see what you owe '
          'and split costs with me: $link';
      final c = p.contact;
      if (c != null) {
        final uri = p.isEmail
            ? Uri(
                scheme: 'mailto',
                path: c,
                query:
                    'subject=${Uri.encodeComponent(subject)}'
                    '&body=${Uri.encodeComponent(message)}',
              )
            : Uri.parse(
                'sms:${c.replaceAll(RegExp(r'[^0-9+]'), '')}'
                '?&body=${Uri.encodeComponent(message)}',
              );
        try {
          if (await sender.open(uri)) return true;
        } catch (_) {}
      }
      return sender.share(message, subject, origin);
    }
    final lines = [for (final (p, link) in added) '${p.name}: $link'];
    return sender.share(
      'Join "$_groupName" on squareUp to see what you owe and split costs '
      'with me. Tap your own link:\n\n${lines.join('\n')}',
      subject,
      origin,
    );
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final sq = context.sq;
    final people = widget.people;
    final one = people.length == 1;
    final added = _added != null;
    return Scaffold(
      backgroundColor: sq.card,
      appBar: AppBar(
        backgroundColor: sq.card,
        leading: IconButton(
          key: const Key('invites-back'),
          // Once they're in the group, back goes to the group.
          tooltip: added ? 'Back to the group' : 'Add more people',
          icon: const Icon(Icons.arrow_back_rounded),
          onPressed: _sending
              ? null
              : added
              ? () => context.pop()
              : widget.onBack,
        ),
        title: Text(one ? 'Send invite' : 'Send invites'),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
        children: [
          Text(
            added
                ? (one
                      ? '${people.first.name} is in the group. Send the '
                            'invite whenever you\'re ready.'
                      : 'They\'re in the group. Send the invites whenever '
                            'you\'re ready.')
                : one
                ? '${people.first.name} joins the group now, so you can add '
                      'expenses with them straight away. Their own link '
                      'lets them take over their spot with everything '
                      'already split.'
                : 'They join the group now, so you can add expenses with '
                      'them straight away. Each gets their own link to take '
                      'over their spot with everything already split.',
            key: const Key('invites-intro'),
            style: text.bodyMedium?.copyWith(color: sq.mutedInk),
          ),
          const SizedBox(height: 12),
          for (final p in people)
            ListTile(
              key: Key('invitee-${p.name}'),
              contentPadding: EdgeInsets.zero,
              leading: MemberAvatar(
                p.from ?? Member(id: p.name, name: p.name),
                radius: 22,
              ),
              title: Text(p.name, style: text.bodyLarge),
              subtitle: Text(
                one ? p.contact ?? 'Share their link' : 'In the group message',
              ),
            ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
          child: Builder(
            builder: (button) => FilledButton(
              key: const Key('invites-send'),
              onPressed: _sending ? null : () => _sendAll(button),
              child: Text(
                _sending && !added
                    ? 'Adding…'
                    : one
                    ? 'Send Invite'
                    : 'Send Invites',
              ),
            ),
          ),
        ),
      ),
    );
  }
}
