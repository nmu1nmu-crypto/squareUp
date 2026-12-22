import 'package:material_ui/material_ui.dart';

import '../app_scope.dart';
import '../data/models.dart';
import '../data/repository.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/report_sheet.dart';
import 'profile_screen.dart' show currencyLabel, pickSettleCurrency;

/// Time zones people are most likely to pick, by IANA name. The label is the
/// city people recognise.
const timeZones = <String, String>{
  'Europe/London': 'London, Edinburgh, Dublin',
  'Europe/Lisbon': 'Lisbon',
  'Europe/Paris': 'Paris, Brussels, Madrid',
  'Europe/Berlin': 'Berlin, Amsterdam, Rome',
  'Europe/Athens': 'Athens, Helsinki, Kyiv',
  'Europe/Istanbul': 'Istanbul',
  'Europe/Moscow': 'Moscow',
  'Asia/Dubai': 'Dubai, Abu Dhabi',
  'Asia/Riyadh': 'Riyadh, Doha, Kuwait',
  'Asia/Karachi': 'Karachi, Lahore, Islamabad',
  'Asia/Kolkata': 'Mumbai, Delhi, Kolkata',
  'Asia/Dhaka': 'Dhaka',
  'Asia/Bangkok': 'Bangkok, Jakarta',
  'Asia/Singapore': 'Singapore, Kuala Lumpur',
  'Asia/Hong_Kong': 'Hong Kong, Beijing',
  'Asia/Tokyo': 'Tokyo, Seoul',
  'Australia/Perth': 'Perth',
  'Australia/Sydney': 'Sydney, Melbourne',
  'Pacific/Auckland': 'Auckland',
  'Africa/Lagos': 'Lagos',
  'Africa/Cairo': 'Cairo',
  'Africa/Johannesburg': 'Johannesburg',
  'Africa/Nairobi': 'Nairobi',
  'America/Sao_Paulo': 'São Paulo',
  'America/Argentina/Buenos_Aires': 'Buenos Aires',
  'America/New_York': 'New York, Toronto (Eastern)',
  'America/Chicago': 'Chicago (Central)',
  'America/Denver': 'Denver (Mountain)',
  'America/Los_Angeles': 'Los Angeles, Vancouver (Pacific)',
  'America/Mexico_City': 'Mexico City',
  'Pacific/Honolulu': 'Honolulu',
};

/// Languages for emails and notifications.
const languages = <String, String>{
  'en': 'English',
  'es': 'Español',
  'fr': 'Français',
  'de': 'Deutsch',
  'it': 'Italiano',
  'pt': 'Português',
  'nl': 'Nederlands',
  'pl': 'Polski',
  'tr': 'Türkçe',
  'ar': 'العربية',
  'ur': 'اردو',
  'hi': 'हिन्दी',
};

/// Account settings: name, email, phone, sign-in, time zone, currency,
/// language, blocklist and signing out everywhere.
class AccountScreen extends StatelessWidget {
  const AccountScreen({super.key});

  static Future<(MyProfile, UserSettings)> _load(SquaredRepository repo) async {
    final profile = repo.loadProfile();
    final settings = repo.loadSettings();
    return (await profile, await settings);
  }

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Account settings')),
      body: ListenableBuilder(
        listenable: scope.repository,
        builder: (context, _) => FutureBuilder<(MyProfile, UserSettings)>(
          future: _load(scope.repository),
          builder: (context, snap) {
            if (!snap.hasData) return LoadingOrError(snap);
            final (me, s) = snap.data!;
            return _AccountBody(me: me, settings: s);
          },
        ),
      ),
    );
  }
}

class _AccountBody extends StatelessWidget {
  const _AccountBody({required this.me, required this.settings});
  final MyProfile me;
  final UserSettings settings;

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final repo = scope.repository;
    final muted = context.sq.mutedInk;
    final text = Theme.of(context).textTheme;

    void toast(String message) =>
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(message)));

    Future<void> editName() async {
      final name = await editText(
        context,
        title: 'Your name',
        initial: me.name,
        fieldKey: const Key('name-field'),
        saveKey: const Key('save-name'),
        maxLength: 80,
        capitalization: TextCapitalization.words,
      );
      if (name == null || name.trim().isEmpty) return;
      await repo.updateMyName(name.trim());
    }

    Future<void> editEmail() async {
      final email = await editText(
        context,
        title: 'Email address',
        initial: me.email ?? '',
        keyboard: TextInputType.emailAddress,
        help:
            'We send a link to the new address. The change happens once '
            'you open it.',
        validate: (v) => RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(v)
            ? null
            : 'Enter an email address',
      );
      if (email == null || email.trim() == me.email) return;
      try {
        await repo.changeEmail(email.trim());
        if (context.mounted && !scope.auth.isDemo) {
          toast('Check ${email.trim()} for a link to confirm the change.');
        }
      } catch (e) {
        if (context.mounted) toast('Could not change your email: $e');
      }
    }

    Future<void> editPhone() async {
      final phone = await editText(
        context,
        title: 'Phone number',
        initial: me.phone ?? '+',
        keyboard: TextInputType.phone,
        fieldKey: const Key('phone-field'),
        help:
            'With your country code, e.g. +44 7700 900123. Leave empty to '
            'remove it.',
        validate: (v) {
          final clean = v.replaceAll(RegExp(r'[\s\-()]'), '');
          if (clean.isEmpty || clean == '+') return null;
          return RegExp(r'^\+[1-9][0-9]{6,14}$').hasMatch(clean)
              ? null
              : 'Start with + and your country code';
        },
      );
      if (phone == null) return;
      final clean = phone.replaceAll(RegExp(r'[\s\-()]'), '');
      if (clean.isEmpty || clean == '+') {
        await repo.updateAccount(clearPhone: true);
      } else {
        await repo.updateAccount(phone: clean);
      }
    }

    Future<void> signOutEverywhere() async {
      final sure = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Log out on all devices?'),
          content: const Text(
            'This signs you out here and on every other phone, tablet or '
            'browser using your account. Your groups and expenses are not '
            'affected.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            TextButton(
              key: const Key('confirm-logout-all'),
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Log out everywhere'),
            ),
          ],
        ),
      );
      if (sure == true) await scope.auth.signOutEverywhere();
    }

    final zoneLabel = me.timeZone == null
        ? 'Same as this phone'
        : (timeZones[me.timeZone] ?? me.timeZone!);

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 32),
      children: [
        _Card(
          children: [
            _Field(
              label: 'Full name',
              value: me.name,
              editKey: const Key('edit-name'),
              onEdit: editName,
            ),
            _Field(
              label: 'Email address',
              value: me.email ?? 'Not set',
              note: me.pendingEmail == null
                  ? null
                  : 'Changing to ${me.pendingEmail}: open the link we '
                        'emailed to confirm.',
              editKey: const Key('edit-email'),
              onEdit: editEmail,
            ),
            _Field(
              label: 'Phone number',
              value: me.phone ?? 'Not added',
              editKey: const Key('edit-phone'),
              onEdit: editPhone,
              note: me.phone == null
                  ? 'Lets friends find you when they invite by phone.'
                  : 'Not verified yet. Text-message checks are coming.',
            ),
            _Field(
              label: 'Sign-in',
              value: scope.auth.signInMethods.join(' · '),
              note:
                  'squareUp365 has no password to forget. You sign in with '
                  'Apple or a one-tap link sent to your email.',
            ),
          ],
        ),
        const _Section('Preferences'),
        _Card(
          children: [
            _PickerRow(
              key: const Key('time-zone'),
              label: 'Time zone',
              value: zoneLabel,
              onTap: () async {
                final picked = await _pick(
                  context,
                  title: 'Time zone',
                  current: me.timeZone,
                  noneLabel: 'Same as this phone',
                  options: timeZones,
                );
                if (picked == null) return;
                await (picked.isEmpty
                    ? repo.updateAccount(clearTimeZone: true)
                    : repo.updateAccount(timeZone: picked));
              },
            ),
            _PickerRow(
              key: const Key('default-currency'),
              label: 'Default currency',
              value: settings.auto
                  ? '${currencyLabel(settings.settleCurrency)} · from your country'
                  : currencyLabel(settings.settleCurrency),
              note: 'Balances and settling up are shown in this currency.',
              onTap: () => pickSettleCurrency(context, settings),
            ),
            _PickerRow(
              key: const Key('language'),
              label: 'Language',
              hint: 'for emails and notifications',
              value: languages[me.language] ?? me.language,
              onTap: () async {
                final picked = await _pick(
                  context,
                  title: 'Language',
                  current: me.language,
                  options: languages,
                );
                if (picked != null && picked.isNotEmpty) {
                  await repo.updateAccount(language: picked);
                }
              },
            ),
          ],
        ),
        const _Section('Notifications'),
        const _Card(children: [_NotifySwitches()]),
        const _Section('Advanced'),
        _Card(
          children: [
            ListTile(
              key: const Key('blocklist'),
              leading: Icon(Icons.block_rounded, color: context.sq.mutedInk),
              title: const Text('Manage your blocklist'),
              subtitle: const Text("People you block can't add you to groups"),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => const BlocklistScreen(),
                ),
              ),
            ),
            ListTile(
              key: const Key('logout-all'),
              leading: Icon(Icons.devices_rounded, color: context.sq.mutedInk),
              title: const Text('Log out on all devices'),
              subtitle: const Text('Use this if you lost a phone'),
              onTap: signOutEverywhere,
            ),
          ],
        ),
        const SizedBox(height: 16),
        Text(
          'Changes save as you make them.',
          textAlign: TextAlign.center,
          style: text.bodySmall?.copyWith(color: muted),
        ),
      ],
    );
  }

  /// Bottom sheet list. Returns the picked key, '' for [noneLabel], or null
  /// if closed.
  static Future<String?> _pick(
    BuildContext context, {
    required String title,
    required String? current,
    required Map<String, String> options,
    String? noneLabel,
  }) => showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    builder: (context) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.7,
      builder: (context, controller) => ListView(
        controller: controller,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
            child: Text(title, style: Theme.of(context).textTheme.titleLarge),
          ),
          if (noneLabel != null) ...[
            ListTile(
              leading: const Icon(Icons.phone_iphone_rounded),
              title: Text(noneLabel),
              trailing: current == null
                  ? const Icon(Icons.check_rounded)
                  : null,
              onTap: () => Navigator.pop(context, ''),
            ),
            const Divider(),
          ],
          for (final e in options.entries)
            ListTile(
              title: Text(e.value),
              subtitle: noneLabel != null ? Text(e.key) : null,
              trailing: e.key == current
                  ? const Icon(Icons.check_rounded)
                  : null,
              onTap: () => Navigator.pop(context, e.key),
            ),
        ],
      ),
    ),
  );
}

/// People I've blocked, with a way to unblock.
class BlocklistScreen extends StatelessWidget {
  const BlocklistScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final repo = AppScope.of(context).repository;
    final text = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Blocklist')),
      body: ListenableBuilder(
        listenable: repo,
        builder: (context, _) => FutureBuilder<List<BlockedPerson>>(
          future: repo.loadBlocked(),
          builder: (context, snap) {
            if (!snap.hasData) return LoadingOrError(snap);
            final blocked = snap.data!;
            return ListView(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 32),
              children: [
                Text(
                  "People you block can't add you to groups, invite you, or "
                  'see your new expenses. To block or report someone, tap '
                  'their photo in a group you share.',
                  style: text.bodyMedium?.copyWith(color: context.sq.mutedInk),
                ),
                const SizedBox(height: 16),
                if (blocked.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 32),
                    child: Text(
                      "You haven't blocked anyone.",
                      textAlign: TextAlign.center,
                      style: text.titleMedium?.copyWith(
                        color: context.sq.mutedInk,
                      ),
                    ),
                  )
                else
                  _Card(
                    children: [
                      for (final b in blocked)
                        ListTile(
                          leading: MemberAvatar(
                            Member(id: b.userId, name: b.name),
                          ),
                          title: Text(b.name),
                          subtitle: Text('Blocked ${friendlyDate(b.since)}'),
                          trailing: TextButton(
                            key: Key('unblock-${b.userId}'),
                            onPressed: () => repo.unblock(b.userId),
                            child: const Text('Unblock'),
                          ),
                        ),
                    ],
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// Sheet shown when tapping someone in a group: who they are, and a way to
/// report or block them.
Future<void> showMemberSheet(
  BuildContext context,
  Member m, {
  required String groupId,
}) async {
  final outer = context;
  final repo = AppScope.of(context).repository;
  final blocked = m.userId == null
      ? false
      : (await repo.loadBlocked()).any((b) => b.userId == m.userId);
  if (!context.mounted) return;
  await showModalBottomSheet<void>(
    context: context,
    builder: (context) {
      final text = Theme.of(context).textTheme;
      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              MemberAvatar(m, radius: 32),
              const SizedBox(height: 10),
              Text(m.isMe ? '${m.name} (you)' : m.name, style: text.titleLarge),
              const SizedBox(height: 4),
              Text(
                m.isPlaceholder
                    ? 'Not on squareUp365 yet'
                    : (m.isMe ? 'This is you' : 'On squareUp365'),
                style: text.bodyMedium?.copyWith(color: context.sq.mutedInk),
              ),
              if (!m.isMe && !m.isPlaceholder) ...[
                const SizedBox(height: 16),
                OutlinedButton.icon(
                  key: const Key('block-member'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: blocked ? null : context.sq.owe,
                  ),
                  icon: Icon(
                    blocked ? Icons.lock_open_rounded : Icons.block_rounded,
                  ),
                  label: Text(
                    blocked ? 'Unblock ${m.name}' : 'Block ${m.name}',
                  ),
                  onPressed: () async {
                    Navigator.pop(context);
                    blocked
                        ? await repo.unblock(m.userId!)
                        : await repo.block(m);
                  },
                ),
                const SizedBox(height: 4),
                TextButton.icon(
                  key: const Key('report-member'),
                  icon: const Icon(Icons.flag_outlined),
                  label: Text('Report ${m.name}'),
                  onPressed: () {
                    Navigator.pop(context);
                    showReportSheet(
                      outer,
                      ReportTarget.person(groupId, m),
                      canBlock: !blocked,
                    );
                  },
                ),
              ],
            ],
          ),
        ),
      );
    },
  );
}

/// Simple one-field edit dialog. Returns the text, or null if cancelled.
Future<String?> editText(
  BuildContext context, {
  required String title,
  required String initial,
  Key? fieldKey,
  Key? saveKey,
  String? help,
  int? maxLength,
  TextInputType? keyboard,
  TextCapitalization capitalization = TextCapitalization.none,
  String? Function(String)? validate,
  bool multiline = false,
}) => showDialog<String>(
  context: context,
  builder: (_) => _EditDialog(
    title: title,
    initial: initial,
    fieldKey: fieldKey,
    saveKey: saveKey,
    help: help,
    maxLength: maxLength,
    keyboard: keyboard,
    capitalization: capitalization,
    validate: validate,
    multiline: multiline,
  ),
);

class _EditDialog extends StatefulWidget {
  const _EditDialog({
    required this.title,
    required this.initial,
    this.fieldKey,
    this.saveKey,
    this.help,
    this.maxLength,
    this.keyboard,
    this.capitalization = TextCapitalization.none,
    this.validate,
    this.multiline = false,
  });
  final bool multiline;
  final String title;
  final String initial;
  final Key? fieldKey;
  final Key? saveKey;
  final String? help;
  final int? maxLength;
  final TextInputType? keyboard;
  final TextCapitalization capitalization;
  final String? Function(String)? validate;

  @override
  State<_EditDialog> createState() => _EditDialogState();
}

class _EditDialogState extends State<_EditDialog> {
  late final _controller = TextEditingController(text: widget.initial);
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _save() {
    final error = widget.validate?.call(_controller.text.trim());
    if (error != null) {
      setState(() => _error = error);
      return;
    }
    Navigator.pop(context, _controller.text);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextField(
            key: widget.fieldKey,
            controller: _controller,
            autofocus: true,
            maxLength: widget.maxLength,
            keyboardType: widget.multiline
                ? TextInputType.multiline
                : widget.keyboard,
            minLines: widget.multiline ? 3 : 1,
            maxLines: widget.multiline ? 6 : 1,
            textCapitalization: widget.capitalization,
            decoration: InputDecoration(counterText: '', errorText: _error),
            onSubmitted: widget.multiline ? null : (_) => _save(),
          ),
          if (widget.help != null) ...[
            const SizedBox(height: 10),
            Text(
              widget.help!,
              style: Theme.of(context).textTheme.bodySmall
                  ?.copyWith(color: context.sq.mutedInk),
            ),
          ],
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        TextButton(
          key: widget.saveKey,
          onPressed: _save,
          child: const Text('Save'),
        ),
      ],
    );
  }
}

class _Section extends StatelessWidget {
  const _Section(this.title);
  final String title;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 22, 0, 8),
    child: Text(title, style: Theme.of(context).textTheme.titleMedium),
  );
}

class _Card extends StatelessWidget {
  const _Card({required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => SoftCard(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Column(
      children: [
        for (var i = 0; i < children.length; i++) ...[
          if (i > 0) const Divider(indent: 16),
          children[i],
        ],
      ],
    ),
  );
}

/// "Label / value / Edit" row like the account page on the web.
class _Field extends StatelessWidget {
  const _Field({
    required this.label,
    required this.value,
    this.onEdit,
    this.editKey,
    this.note,
  });
  final String label;
  final String value;
  final VoidCallback? onEdit;
  final Key? editKey;
  final String? note;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: text.bodyMedium?.copyWith(color: context.sq.mutedInk),
                ),
                const SizedBox(height: 2),
                Text(value, style: text.titleMedium),
                if (note != null) ...[
                  const SizedBox(height: 4),
                  Text(
                    note!,
                    style: text.bodySmall?.copyWith(color: context.sq.mutedInk),
                  ),
                ],
              ],
            ),
          ),
          if (onEdit != null)
            TextButton.icon(
              key: editKey,
              onPressed: onEdit,
              icon: const Icon(Icons.edit_rounded, size: 16),
              label: const Text('Edit'),
            ),
        ],
      ),
    );
  }
}

/// Label above a value that opens a picker.
class _PickerRow extends StatelessWidget {
  const _PickerRow({
    super.key,
    required this.label,
    required this.value,
    required this.onTap,
    this.hint,
    this.note,
  });
  final String label;
  final String value;
  final String? hint;
  final String? note;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final muted = context.sq.mutedInk;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text.rich(
                    TextSpan(
                      text: label,
                      children: [
                        if (hint != null)
                          TextSpan(
                            text: ' ($hint)',
                            style: text.bodySmall?.copyWith(color: muted),
                          ),
                      ],
                    ),
                    style: text.bodyMedium?.copyWith(color: muted),
                  ),
                  const SizedBox(height: 2),
                  Text(value, style: text.titleMedium),
                  if (note != null) ...[
                    const SizedBox(height: 4),
                    Text(note!, style: text.bodySmall?.copyWith(color: muted)),
                  ],
                ],
              ),
            ),
            Icon(Icons.unfold_more_rounded, color: muted),
          ],
        ),
      ),
    );
  }
}

/// Which pushes this person gets. The bell in the app always counts
/// everything; these only decide what reaches the phone.
class _NotifySwitches extends StatelessWidget {
  const _NotifySwitches();

  @override
  Widget build(BuildContext context) {
    final repo = AppScope.of(context).repository;
    return FutureBuilder<NotifySettings>(
      future: repo.loadNotifySettings(),
      builder: (context, snap) {
        final s = snap.data;
        return Column(
          children: [
            SwitchListTile(
              key: const Key('notify-expenses'),
              title: const Text('Expenses'),
              subtitle: const Text(
                'When someone adds, edits or deletes an expense',
              ),
              value: s?.expenses ?? true,
              onChanged: s == null
                  ? null
                  : (v) => repo.setNotifySettings(expenses: v),
            ),
            const Divider(indent: 16),
            SwitchListTile(
              key: const Key('notify-payments'),
              title: const Text('Settle-ups and new members'),
              subtitle: const Text(
                'When someone records a payment or joins a group, and a '
                'reminder the day after a trip with dates ends',
              ),
              value: s?.payments ?? true,
              onChanged: s == null
                  ? null
                  : (v) => repo.setNotifySettings(payments: v),
            ),
            const Divider(indent: 16),
            SwitchListTile(
              key: const Key('notify-email'),
              title: const Text('Email me too'),
              subtitle: const Text(
                'How each settle-up with you was worked out, and settle '
                'reminders',
              ),
              value: (s?.email ?? true) && (s?.payments ?? true),
              onChanged: s == null || !s.payments
                  ? null
                  : (v) => repo.setNotifySettings(email: v),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
              child: Text(
                'Phone alerts also need notifications allowed for squareUp365 '
                'in iPhone Settings.',
                style: Theme.of(context).textTheme.bodySmall
                    ?.copyWith(color: context.sq.mutedInk),
              ),
            ),
          ],
        );
      },
    );
  }
}
