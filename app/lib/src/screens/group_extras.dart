import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';
import 'package:squared_core/squared_core.dart';
import 'package:url_launcher/url_launcher.dart';

import '../app_scope.dart';
import '../data/models.dart';
import '../data/settle_view.dart';
import '../theme.dart';
import '../widgets/common.dart';
import 'account_screen.dart' show editText, showMemberSheet;

const _months = [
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

/// "10–13 Apr", "28 Mar – 2 Apr", "30 Dec 2026 – 2 Jan 2027", or one day.
/// The year shows only when it isn't this year or the range crosses one.
String dateRangeLabel(DateTime start, DateTime? end, {DateTime? now}) {
  final today = now ?? DateTime.now();
  final e = end ?? start;
  final showYear = start.year != e.year || start.year != today.year;
  String day(DateTime d, {bool month = true, bool year = false}) =>
      '${d.day}${month ? ' ${_months[d.month - 1]}' : ''}'
      '${year ? ' ${d.year}' : ''}';
  if (start.year == e.year && start.month == e.month && start.day == e.day) {
    return day(start, year: showYear);
  }
  if (start.year == e.year && start.month == e.month) {
    return '${start.day}–${day(e, year: showYear)}';
  }
  return '${day(start, year: showYear)} – ${day(e, year: showYear)}';
}

/// Lets the person pick the group's dates. Returns null if cancelled, or
/// (null, null) when they chose "No dates".
Future<(DateTime?, DateTime?)?> pickGroupDates(
  BuildContext context, {
  DateTime? start,
  DateTime? end,
}) async {
  final now = DateTime.now();
  final range = await showDateRangePicker(
    context: context,
    firstDate: DateTime(now.year - 5),
    lastDate: DateTime(now.year + 5),
    initialDateRange: start == null
        ? null
        : DateTimeRange(start: start, end: end ?? start),
    helpText: 'When is it?',
    saveText: 'Save',
  );
  if (range == null) return null;
  return (range.start, range.end);
}

/// Bottom sheet from "N people" or the + button: invite with a link, or add
/// someone by name, and the current list of people.
Future<void> showPeopleSheet(
  BuildContext context,
  GroupDetail detail, {
  required VoidCallback onAddByName,
}) {
  final groupId = detail.summary.id;
  final invited = AppScope.of(context).repository.invitedMemberIds(groupId);
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (sheet) {
      final text = Theme.of(sheet).textTheme;
      return SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(sheet).height * 0.8,
          ),
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
            children: [
              Text('People', style: text.titleLarge),
              const SizedBox(height: 12),
              FilledButton.icon(
                key: const Key('people-invite-link'),
                onPressed: () {
                  Navigator.pop(sheet);
                  context.push('/groups/$groupId/invite');
                },
                icon: const Icon(Icons.link_rounded),
                label: const Text('Invite with a link'),
              ),
              const SizedBox(height: 10),
              OutlinedButton.icon(
                key: const Key('people-add-name'),
                onPressed: () {
                  Navigator.pop(sheet);
                  onAddByName();
                },
                icon: const Icon(Icons.person_add_alt_1_rounded),
                label: const Text('Add members'),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 8, 4, 12),
                child: Text(
                  'Added by name? Send them the link later and they can take '
                  'over their place, with everything already split.',
                  style: text.bodySmall?.copyWith(color: sheet.sq.mutedInk),
                ),
              ),
              for (final m in detail.members)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: MemberAvatar(m),
                  title: Text(m.isMe ? '${m.name} (you)' : m.name),
                  subtitle: m.isPlaceholder
                      ? FutureBuilder<Set<String>>(
                          future: invited,
                          builder: (_, snap) => Text(
                            (snap.data ?? const {}).contains(m.id)
                                ? 'Invite sent · Not joined yet'
                                : 'Not joined yet',
                            key: Key('member-status-${m.id}'),
                          ),
                        )
                      : const Text('On squareUp365'),
                  trailing: m.isPlaceholder
                      ? TextButton(
                          key: Key('invite-${m.id}'),
                          onPressed: () {
                            Navigator.pop(sheet);
                            context.push(
                              '/groups/$groupId/invite?member=${m.id}',
                            );
                          },
                          child: FutureBuilder<Set<String>>(
                            future: invited,
                            builder: (_, snap) => Text(
                              (snap.data ?? const {}).contains(m.id)
                                  ? 'Invite again'
                                  : 'Invite',
                            ),
                          ),
                        )
                      : null,
                  onTap: () {
                    Navigator.pop(sheet);
                    showMemberSheet(context, m, groupId: groupId);
                  },
                ),
            ],
          ),
        ),
      );
    },
  );
}

/// Everyone's net balance in the group, in my settle currency where possible.
Future<void> showBalancesSheet(
  BuildContext context,
  GroupDetail detail,
  SettleView view,
) {
  final converted = view.consolidated(detail.balances);
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (sheet) {
      final text = Theme.of(sheet).textTheme;
      List<Money> amounts(Member m) => converted != null
          ? [Money(converted[m.id] ?? 0, view.currency)]
          : [
              for (final e in detail.balances.entries)
                if ((e.value[m.id] ?? 0) != 0) Money(e.value[m.id]!, e.key),
            ];
      return SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(sheet).height * 0.8,
          ),
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
            children: [
              Text('Balances', style: text.titleLarge),
              const SizedBox(height: 4),
              Text(
                'What each person is owed (+) or owes (−) in this group.',
                style: text.bodySmall?.copyWith(color: sheet.sq.mutedInk),
              ),
              const SizedBox(height: 8),
              for (final m in detail.members)
                ListTile(
                  key: Key('balance-${m.id}'),
                  contentPadding: EdgeInsets.zero,
                  leading: MemberAvatar(m),
                  title: Text(m.isMe ? 'You' : m.name),
                  trailing: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      for (final a
                          in amounts(m).isEmpty
                              ? [Money.zero(view.currency)]
                              : amounts(m))
                        a.isZero
                            ? Text(
                                'settled',
                                style: text.titleSmall?.copyWith(
                                  color: sheet.sq.mutedInk,
                                ),
                              )
                            : BalanceText(a),
                    ],
                  ),
                ),
              if (converted != null &&
                  view.needsConversion(detail.balances.keys))
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    ratesNote(view),
                    style: text.bodySmall?.copyWith(color: sheet.sq.mutedInk),
                  ),
                ),
            ],
          ),
        ),
      );
    },
  );
}

/// Edit the group's notes in a dialog.
Future<void> editGroupNotes(BuildContext context, GroupSummary g) async {
  final repo = AppScope.of(context).repository;
  final notes = await editText(
    context,
    title: 'Group notes',
    initial: g.notes ?? '',
    fieldKey: const Key('group-notes-field'),
    maxLength: 500,
    capitalization: TextCapitalization.sentences,
    help:
        'Everyone in the group can see these: flight times, the address, '
        'door codes…',
    multiline: true,
  );
  if (notes != null) await repo.setGroupNotes(g.id, notes);
}

/// The group's join link with share, copy and change.
class InviteLinkScreen extends StatefulWidget {
  const InviteLinkScreen({super.key, required this.groupId, this.memberId});
  final String groupId;

  /// Set for a link just for one friend added by name: whoever opens it
  /// takes over that person's spot.
  final String? memberId;

  @override
  State<InviteLinkScreen> createState() => _InviteLinkScreenState();
}

class _InviteLinkScreenState extends State<InviteLinkScreen> {
  Uri? _link;
  String? _groupName;
  String? _memberName;
  Object? _error;
  bool _whatsApp = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_link == null && _error == null) _load();
  }

  Future<void> _load({bool renew = false}) async {
    final repo = AppScope.of(context).repository;
    try {
      final pending = repo.loadGroup(widget.groupId);
      final memberId = widget.memberId;
      final link = memberId == null
          ? await repo.inviteLink(widget.groupId, renew: renew)
          : await repo.memberInviteLink(memberId);
      final group = await pending;
      if (!mounted) return;
      setState(() {
        _groupName = group.summary.name;
        _memberName = group.members
            .where((m) => m.id == memberId)
            .firstOrNull
            ?.name;
        _link = link;
        _error = null;
      });
      // WhatsApp goes first when it's installed; check without holding up
      // the screen.
      _canOpen(Uri.parse('whatsapp://send?text=hi')).then((wa) {
        if (mounted && wa != _whatsApp) setState(() => _whatsApp = wa);
      });
    } catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  static Future<bool> _canOpen(Uri uri) async {
    try {
      return await canLaunchUrl(uri);
    } catch (_) {
      return false; // No plugin (tests, web).
    }
  }

  String get _message => _memberName == null
      ? 'Join "$_groupName" on squareUp365 to split costs with me: $_link'
      : 'Hi $_memberName, join "$_groupName" on squareUp365 to see what you '
            'owe and split costs with me: $_link';

  void _toast(String text) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text)));

  Future<void> _shareWhatsApp() async {
    final uri = Uri.parse(
      'whatsapp://send?text=${Uri.encodeComponent(_message)}',
    );
    if (!await launchUrl(uri)) await _shareMore();
  }

  Future<void> _shareMessages() async {
    // iOS and Android both accept sms:?&body=
    final uri = Uri.parse('sms:?&body=${Uri.encodeComponent(_message)}');
    try {
      if (await launchUrl(uri)) return;
    } catch (_) {}
    await _shareMore();
  }

  Future<void> _shareMore() async {
    final box = context.findRenderObject() as RenderBox?;
    await SharePlus.instance.share(
      ShareParams(
        text: _message,
        subject: 'Join $_groupName on squareUp365',
        sharePositionOrigin: box == null
            ? null
            : box.localToGlobal(Offset.zero) & box.size,
      ),
    );
  }

  Future<void> _copy() async {
    await Clipboard.setData(ClipboardData(text: _link.toString()));
    _toast('Link copied');
  }

  Future<void> _change() async {
    final sure = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Change the link?'),
        content: const Text(
          'The current link will stop working. People who already joined '
          'stay in the group.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            key: const Key('confirm-change-link'),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Change link'),
          ),
        ],
      ),
    );
    if (sure != true) return;
    await _load(renew: true);
    if (mounted) _toast('New link ready. The old one no longer works.');
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final sq = context.sq;
    return Scaffold(
      appBar: AppBar(
        title: Text(
          widget.memberId == null
              ? 'Invite link'
              : 'Invite ${_memberName ?? ''}',
        ),
      ),
      body: _error != null
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(32),
                child: Text(
                  'Could not make an invite link. Check your connection and '
                  'try again.\n\n$_error',
                  textAlign: TextAlign.center,
                ),
              ),
            )
          : _link == null
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
              children: [
                SoftCard(
                  child: Row(
                    children: [
                      CircleAvatar(
                        radius: 30,
                        backgroundColor: sq.mint,
                        child: Icon(
                          Icons.link_rounded,
                          size: 32,
                          color: sq.greenDark,
                        ),
                      ),
                      const SizedBox(width: 16),
                      Expanded(
                        child: SelectableText(
                          _link.toString(),
                          key: const Key('invite-url'),
                          style: text.bodyLarge?.copyWith(
                            color: sq.greenDark,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(4, 12, 4, 20),
                  child: Text(
                    _memberName != null
                        ? 'This link is just for $_memberName. Whoever opens '
                              'it joins "$_groupName" as $_memberName, with '
                              'everything already split. It works once.'
                        : 'Anyone with this link can join "$_groupName". '
                              'Only share it with people you trust. If they '
                              'are new to squareUp365, the link helps them get '
                              'the app and sign up first.',
                    style: text.bodyMedium?.copyWith(color: sq.mutedInk),
                  ),
                ),
                if (_whatsApp) ...[
                  FilledButton.icon(
                    key: const Key('share-whatsapp'),
                    style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFF25D366),
                      foregroundColor: Colors.white,
                    ),
                    onPressed: _shareWhatsApp,
                    icon: const Icon(Icons.chat_rounded),
                    label: const Text('Share on WhatsApp'),
                  ),
                  const SizedBox(height: 16),
                ],
                SoftCard(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Column(
                    children: [
                      _Action(
                        key: const Key('share-messages'),
                        icon: Icons.sms_outlined,
                        label: 'Send in Messages',
                        onTap: _shareMessages,
                      ),
                      const Divider(indent: 60),
                      _Action(
                        key: const Key('share-more'),
                        icon: Icons.ios_share_rounded,
                        label: 'More ways to share',
                        onTap: _shareMore,
                      ),
                      const Divider(indent: 60),
                      _Action(
                        key: const Key('copy-link'),
                        icon: Icons.copy_rounded,
                        label: 'Copy link',
                        onTap: _copy,
                      ),
                      if (widget.memberId == null) ...[
                        const Divider(indent: 60),
                        _Action(
                          key: const Key('change-link'),
                          icon: Icons.link_off_rounded,
                          label: 'Change link',
                          color: sq.owe,
                          onTap: _change,
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
    );
  }
}

class _Action extends StatelessWidget {
  const _Action({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
    this.color,
  });
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final Color? color;

  @override
  Widget build(BuildContext context) => ListTile(
    leading: Icon(icon, color: color ?? context.sq.ink),
    title: Text(label, style: TextStyle(color: color)),
    onTap: onTap,
  );
}
