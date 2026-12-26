import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../app_scope.dart';
import '../data/models.dart';
import '../theme.dart';
import '../widgets/common.dart';

/// Group menu → "Forward booking emails": my private address for this group,
/// how to make Gmail forward booking confirmations to it automatically, and
/// what arrived lately.
/// Where people ask for other booking systems to be supported.
const bookingSystemsEmail = 'info@squareup365.com';

class BookingEmailsScreen extends StatefulWidget {
  const BookingEmailsScreen({super.key, required this.groupId});
  final String groupId;

  @override
  State<BookingEmailsScreen> createState() => _BookingEmailsScreenState();
}

class _BookingEmailsScreenState extends State<BookingEmailsScreen> {
  BookingInbox? _inbox;
  String? _groupName;
  Object? _error;

  /// Gmail's settings page for forwarding. The Gmail app can't set up
  /// forwarding, so this opens Gmail on the web.
  static final gmailForwarding = Uri.parse(
    'https://mail.google.com/mail/u/0/#settings/fwdandpop',
  );
  static final gmailFilters = Uri.parse(
    'https://mail.google.com/mail/u/0/#settings/filters',
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_inbox == null && _error == null) _load();
  }

  Future<void> _load({bool renew = false}) async {
    final repo = AppScope.of(context).repository;
    try {
      final group = repo.loadGroup(widget.groupId);
      final inbox = await repo.bookingInbox(widget.groupId, renew: renew);
      final name = (await group).summary.name;
      if (!mounted) return;
      setState(() {
        _inbox = inbox;
        _groupName = name;
        _error = null;
      });
    } catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  void _toast(String text) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text)));

  Future<void> _copy(String value, String what) async {
    await Clipboard.setData(ClipboardData(text: value));
    _toast('$what copied');
  }

  Future<void> _open(Uri uri) async {
    try {
      if (await launchUrl(uri, mode: LaunchMode.externalApplication)) return;
    } catch (_) {}
    _toast('Could not open $uri');
  }

  Future<void> _change() async {
    final sure = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Change your address?'),
        content: const Text(
          'Emails sent to the current address will stop being added. You '
          'will need to add the new address in Gmail and update your filter.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            key: const Key('confirm-change-address'),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Change address'),
          ),
        ],
      ),
    );
    if (sure != true) return;
    await _load(renew: true);
    if (mounted) _toast('New address ready. The old one no longer works.');
  }

  @override
  Widget build(BuildContext context) {
    final inbox = _inbox;
    return Scaffold(
      appBar: AppBar(title: const Text('Forward booking emails')),
      body: _error != null
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(32),
                child: Text(
                  'Could not load your forwarding address. Check your '
                  'connection and try again.\n\n$_error',
                  textAlign: TextAlign.center,
                ),
              ),
            )
          : inbox == null
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(
                key: const Key('booking-emails-list'),
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
                children: _body(inbox),
              ),
            ),
    );
  }

  List<Widget> _body(BookingInbox inbox) {
    final text = Theme.of(context).textTheme;
    final sq = context.sq;
    final address = inbox.address;
    final muted = text.bodyMedium?.copyWith(color: sq.mutedInk);
    // Gmail's confirmation is only useful for a while after it arrives.
    // Gmail now often sends just a link, with no code.
    final fresh =
        inbox.gmailCodeAt != null &&
        DateTime.now().difference(inbox.gmailCodeAt!).inDays < 7;
    final code = fresh ? inbox.gmailCode : null;
    final link = fresh ? inbox.gmailLink : null;

    return [
      SoftCard(
        child: Row(
          children: [
            CircleAvatar(
              radius: 26,
              backgroundColor: sq.mint,
              child: Icon(
                Icons.forward_to_inbox_rounded,
                size: 28,
                color: sq.greenDark,
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: address == null
                  ? Text(
                      'Forwarding isn\'t switched on yet. Check back soon.',
                      style: muted,
                    )
                  : SelectableText(
                      address,
                      key: const Key('booking-email-address'),
                      style: text.bodyLarge?.copyWith(
                        color: sq.greenDark,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
            ),
            if (address != null)
              IconButton(
                key: const Key('copy-booking-address'),
                tooltip: 'Copy address',
                icon: const Icon(Icons.copy_rounded),
                onPressed: () => _copy(address, 'Address'),
              ),
          ],
        ),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(4, 12, 4, 20),
        child: Text(
          'Booking confirmations sent to this address are added to '
          '"$_groupName" as paid by you and split equally, with the date, '
          'time, venue and booking reference filled in. The same booking is '
          'never added twice, and a cancellation email crosses it out. This address is just for you, so keep it '
          'private.',
          style: muted,
        ),
      ),
      SoftCard(
        key: const Key('booking-systems-note'),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.info_outline_rounded, color: sq.green),
                const SizedBox(width: 8),
                Expanded(
                  child: Text('Works with Padelstars', style: text.titleSmall),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              'This works with booking emails from Padelstars. Using a '
              'different booking system? Email us its name and a sample '
              "booking email, and we'll look at adding it.",
              style: muted,
            ),
            const SizedBox(height: 4),
            TextButton.icon(
              key: const Key('booking-systems-email'),
              style: TextButton.styleFrom(padding: EdgeInsets.zero),
              icon: const Icon(Icons.mail_outline_rounded, size: 18),
              label: const Text(bookingSystemsEmail),
              onPressed: () => _open(
                Uri(
                  scheme: 'mailto',
                  path: bookingSystemsEmail,
                  query:
                      'subject=${Uri.encodeComponent('Booking system request')}',
                ),
              ),
            ),
          ],
        ),
      ),
      const SizedBox(height: 20),
      if (code != null || link != null) ...[
        SoftCard(
          key: const Key('gmail-code-card'),
          color: sq.mint,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                code != null
                    ? 'Gmail confirmation code'
                    : 'Gmail wants you to confirm',
                style: text.titleMedium,
              ),
              const SizedBox(height: 6),
              if (code != null)
                Row(
                  children: [
                    Expanded(
                      child: SelectableText(
                        code,
                        key: const Key('gmail-code'),
                        style: text.headlineSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                          letterSpacing: 1.5,
                          color: sq.greenDark,
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Copy code',
                      icon: const Icon(Icons.copy_rounded),
                      onPressed: () => _copy(code, 'Code'),
                    ),
                  ],
                ),
              Text(
                code == null
                    ? 'Tap below to let Gmail forward to this address.'
                    : 'Enter it in Gmail next to the forwarding address'
                          '${link != null ? ', or confirm with the link' : ''}.',
                style: muted,
              ),
              if (link != null) ...[
                const SizedBox(height: 10),
                FilledButton.icon(
                  key: const Key('gmail-confirm-link'),
                  onPressed: () => _open(Uri.parse(link)),
                  icon: const Icon(Icons.verified_rounded),
                  label: const Text('Confirm in Gmail'),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 20),
      ],
      Text('Forward them automatically from Gmail', style: text.titleMedium),
      const SizedBox(height: 10),
      SoftCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _Step(
              n: 1,
              text:
                  'Open Gmail in a web browser (the Gmail app can\'t do '
                  'this). Go to Settings → Forwarding and POP/IMAP → Add a '
                  'forwarding address, and paste your address.',
              action: 'Open Gmail forwarding settings',
              onAction: () => _open(gmailForwarding),
            ),
            _Step(
              n: 2,
              text:
                  'Gmail emails a confirmation to that address. Pull down '
                  'to refresh this page and a Confirm button (or code) '
                  'appears above. You can leave "Disable forwarding" '
                  'selected: the filter does the forwarding.',
            ),
            _Step(
              n: 3,
              text:
                  'In Gmail, search for your booking emails. For '
                  'Padelstars that is: from:no-reply@nettla.co '
                  'subject:"court booking" (this catches both bookings '
                  'and cancellations; Padelstars bookings come from '
                  'nettla.co, not padelstars.co.uk). Then open the search '
                  'options and choose Create filter → Forward it to → your '
                  'squareUp365 address → Create filter. A cancellation '
                  'crosses out its booking\'s expense.',
              action: 'Open Gmail filters',
              onAction: () => _open(gmailFilters),
              last: true,
            ),
          ],
        ),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(4, 10, 4, 20),
        child: Text(
          'You can also forward any booking email by hand from any email '
          'app.',
          style: muted,
        ),
      ),
      SectionHeader('Recent emails'),
      const SizedBox(height: 8),
      if (inbox.imports.isEmpty)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
          child: Text('Nothing has arrived yet.', style: muted),
        )
      else
        SoftCard(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Column(
            children: [
              for (final (i, e) in inbox.imports.indexed) ...[
                if (i > 0) const Divider(indent: 60),
                _ImportRow(e),
              ],
            ],
          ),
        ),
      const SizedBox(height: 20),
      if (address != null)
        TextButton.icon(
          key: const Key('change-booking-address'),
          onPressed: _change,
          style: TextButton.styleFrom(foregroundColor: sq.owe),
          icon: const Icon(Icons.autorenew_rounded),
          label: const Text('Change my address'),
        ),
    ];
  }
}

class _Step extends StatelessWidget {
  const _Step({
    required this.n,
    required this.text,
    this.action,
    this.onAction,
    this.last = false,
  });
  final int n;
  final String text;
  final String? action;
  final VoidCallback? onAction;
  final bool last;

  @override
  Widget build(BuildContext context) {
    final sq = context.sq;
    return Padding(
      padding: EdgeInsets.only(bottom: last ? 0 : 14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CircleAvatar(
            radius: 13,
            backgroundColor: sq.mint,
            child: Text(
              '$n',
              style: TextStyle(
                color: sq.greenDark,
                fontWeight: FontWeight.w700,
                fontSize: 13,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(text),
                if (action != null)
                  TextButton(
                    style: TextButton.styleFrom(
                      padding: EdgeInsets.zero,
                      visualDensity: VisualDensity.compact,
                    ),
                    onPressed: onAction,
                    child: Text(action!),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ImportRow extends StatelessWidget {
  const _ImportRow(this.e);
  final EmailImport e;

  @override
  Widget build(BuildContext context) {
    final sq = context.sq;
    final (icon, color, label) = switch (e.status) {
      'added' => (Icons.check_circle_rounded, sq.greenDark, 'Added'),
      'duplicate' => (Icons.content_copy_rounded, sq.mutedInk, 'Already added'),
      'gmail_code' => (
        Icons.mark_email_read_rounded,
        sq.greenDark,
        'Gmail confirmation code',
      ),
      'rejected' => (Icons.block_rounded, sq.owe, 'Not added'),
      'cancelled' => (
        Icons.event_busy_rounded,
        sq.mutedInk,
        'Booking cancelled, expense crossed out',
      ),
      'no_match' => (
        Icons.event_busy_rounded,
        sq.owe,
        'Cancellation, no matching booking',
      ),
      _ => (Icons.help_outline_rounded, sq.owe, 'Couldn\'t read this email'),
    };
    final from = [
      if (e.fromName != null && e.fromName!.isNotEmpty) e.fromName!,
      if (e.subject != null && e.subject!.isNotEmpty) e.subject!,
    ].join(' · ');
    final when = MaterialLocalizations.of(context);
    return ListTile(
      leading: Icon(icon, color: color),
      title: Text(label),
      subtitle: Text(
        [
          if (from.isNotEmpty) from,
          if (e.detail != null && e.status != 'added') e.detail!,
          '${when.formatShortDate(e.receivedAt)}, '
              '${when.formatTimeOfDay(TimeOfDay.fromDateTime(e.receivedAt))}',
        ].join('\n'),
      ),
      isThreeLine: from.isNotEmpty,
    );
  }
}
