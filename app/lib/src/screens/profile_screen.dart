import 'package:go_router/go_router.dart';
import 'package:in_app_review/in_app_review.dart';
import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:squared_core/squared_core.dart';

import '../app_scope.dart';
import '../data/local_prefs.dart';
import '../data/models.dart';
import '../data/repository.dart';
import '../theme.dart';
import '../widgets/app_lock.dart';
import '../widgets/common.dart';
import '../widgets/photo_picker.dart';

/// Names for the currencies people are most likely to pick. Anything else is
/// shown by its code.
const currencyNames = <String, String>{
  'GBP': 'British pound',
  'EUR': 'Euro',
  'USD': 'US dollar',
  'AUD': 'Australian dollar',
  'CAD': 'Canadian dollar',
  'NZD': 'New Zealand dollar',
  'CHF': 'Swiss franc',
  'JPY': 'Japanese yen',
  'CNY': 'Chinese yuan',
  'HKD': 'Hong Kong dollar',
  'SGD': 'Singapore dollar',
  'INR': 'Indian rupee',
  'PKR': 'Pakistani rupee',
  'BDT': 'Bangladeshi taka',
  'LKR': 'Sri Lankan rupee',
  'AED': 'UAE dirham',
  'SAR': 'Saudi riyal',
  'QAR': 'Qatari riyal',
  'KWD': 'Kuwaiti dinar',
  'BHD': 'Bahraini dinar',
  'OMR': 'Omani rial',
  'TRY': 'Turkish lira',
  'SEK': 'Swedish krona',
  'NOK': 'Norwegian krone',
  'DKK': 'Danish krone',
  'PLN': 'Polish złoty',
  'CZK': 'Czech koruna',
  'HUF': 'Hungarian forint',
  'ZAR': 'South African rand',
  'NGN': 'Nigerian naira',
  'KES': 'Kenyan shilling',
  'EGP': 'Egyptian pound',
  'MAD': 'Moroccan dirham',
  'THB': 'Thai baht',
  'MYR': 'Malaysian ringgit',
  'IDR': 'Indonesian rupiah',
  'PHP': 'Philippine peso',
  'VND': 'Vietnamese dong',
  'KRW': 'South Korean won',
  'MXN': 'Mexican peso',
  'BRL': 'Brazilian real',
  'ARS': 'Argentine peso',
  'ILS': 'Israeli shekel',
};

String currencyLabel(String code) {
  final name = currencyNames[code];
  return name == null ? code : '$name ($code)';
}

class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key});

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  bool? _lock;
  bool _lockAvailable = false;
  String _version = '';

  @override
  void initState() {
    super.initState();
    LocalPrefs.appLock().then(
      (v) => mounted ? setState(() => _lock = v) : null,
    );
    canUseAppLock().then(
      (v) => mounted ? setState(() => _lockAvailable = v) : null,
    );
    PackageInfo.fromPlatform()
        .then((i) {
          if (mounted) {
            setState(() => _version = '${i.version} (${i.buildNumber})');
          }
        })
        .catchError((_) {});
  }

  Future<(MyProfile, UserSettings)> _load(SquaredRepository repo) async =>
      (await repo.loadProfile(), await repo.loadSettings());

  Future<void> _editName(String current) async {
    final name = await showDialog<String>(
      context: context,
      builder: (_) => _EditNameDialog(current),
    );
    if (name == null || name.trim().isEmpty || !mounted) return;
    await AppScope.of(context).repository.updateMyName(name.trim());
  }

  Future<void> _changePhoto() async {
    final photo = await pickPhoto(context);
    if (photo == null || !mounted) return;
    await AppScope.of(context).repository.setMyPhoto(photo);
  }

  Future<void> _toggleLock(bool on) async {
    final ok = await confirmOwner(
      on ? 'Turn on the squareUp lock' : 'Turn off the squareUp lock',
    );
    if (!ok) return;
    await LocalPrefs.setAppLock(on);
    if (mounted) setState(() => _lock = on);
  }

  Future<void> _rate() async {
    final review = InAppReview.instance;
    try {
      if (await review.isAvailable()) {
        await review.requestReview();
        return;
      }
    } catch (_) {}
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Rating opens once squareUp is in the App Store.'),
        ),
      );
    }
  }

  Future<void> _deleteAccount() async {
    final scope = AppScope.of(context);
    final sure = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete your account?'),
        content: const Text(
          'This deletes your squareUp account and signs you out. It cannot '
          'be undone.\n\nExpenses you shared with friends stay in their '
          'groups under your name, so their balances still add up.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            key: const Key('confirm-delete'),
            style: TextButton.styleFrom(foregroundColor: SquaredColors.owe),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete account'),
          ),
        ],
      ),
    );
    if (sure != true) return;
    try {
      await scope.repository.deleteAccount();
      await scope.auth.signOut();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not delete your account: $e')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final text = Theme.of(context).textTheme;
    const muted = SquaredColors.mutedInk;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Profile'),
        centerTitle: false,
        titleTextStyle: text.headlineMedium,
        toolbarHeight: 68,
      ),
      body: ListenableBuilder(
        listenable: scope.repository,
        builder: (context, _) => FutureBuilder<(MyProfile, UserSettings)>(
          future: _load(scope.repository),
          builder: (context, snap) {
            if (!snap.hasData) return LoadingOrError(snap);
            final (me, s) = snap.data!;
            return ListView(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 32),
              children: [
                SoftCard(
                  padding: const EdgeInsets.all(16),
                  child: Row(
                    children: [
                      GestureDetector(
                        key: const Key('change-photo'),
                        onTap: _changePhoto,
                        child: Stack(
                          clipBehavior: Clip.none,
                          children: [
                            me.photo != null
                                ? CircleAvatar(
                                    radius: 32,
                                    backgroundImage: me.photo,
                                  )
                                : MemberAvatar(
                                    Member(id: 'me', name: me.name, isMe: true),
                                    radius: 32,
                                  ),
                            const Positioned(
                              right: -4,
                              bottom: -4,
                              child: CircleAvatar(
                                radius: 13,
                                backgroundColor: Colors.white,
                                child: Icon(
                                  Icons.photo_camera_rounded,
                                  size: 15,
                                  color: SquaredColors.ink,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 16),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(me.name, style: text.titleLarge),
                            if (me.email != null)
                              Text(
                                me.email!,
                                style: text.bodySmall?.copyWith(color: muted),
                              ),
                            if (scope.auth.isDemo)
                              Text(
                                'Demo mode · sample data',
                                style: text.bodySmall?.copyWith(color: muted),
                              ),
                          ],
                        ),
                      ),
                      TextButton(
                        key: const Key('edit-name'),
                        onPressed: () => _editName(me.name),
                        child: const Text('Edit'),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                const _FreeCard(),
                const _Section('Preferences'),
                _Group(
                  children: [
                    ListTile(
                      key: const Key('settle-currency'),
                      leading: const _RowIcon(Icons.currency_exchange_rounded),
                      title: const Text('Settle currency'),
                      subtitle: Text(
                        s.auto
                            ? '${currencyLabel(s.settleCurrency)} · from your country'
                            : currencyLabel(s.settleCurrency),
                      ),
                      trailing: const Icon(Icons.chevron_right_rounded),
                      onTap: () => _pickCurrency(context, s),
                    ),
                    ListTile(
                      leading: const _RowIcon(Icons.bar_chart_rounded),
                      title: const Text('Spending charts'),
                      trailing: const Icon(Icons.chevron_right_rounded),
                      onTap: () => context.push('/spending'),
                    ),
                    ListTile(
                      leading: const _RowIcon(Icons.search_rounded),
                      title: const Text('Search expenses'),
                      trailing: const Icon(Icons.chevron_right_rounded),
                      onTap: () => context.push('/search'),
                    ),
                  ],
                ),
                const _Section('Privacy & security'),
                _Group(
                  children: [
                    SwitchListTile(
                      key: const Key('app-lock'),
                      secondary: const _RowIcon(Icons.face_rounded),
                      title: const Text('Lock with Face ID'),
                      subtitle: Text(
                        _lockAvailable
                            ? 'Ask for Face ID or your passcode when opening squareUp'
                            : 'Set up Face ID or a passcode on this phone first',
                      ),
                      activeThumbColor: SquaredColors.green,
                      value: _lock ?? false,
                      onChanged: _lockAvailable ? _toggleLock : null,
                    ),
                    ListTile(
                      leading: const _RowIcon(Icons.privacy_tip_outlined),
                      title: const Text('Privacy'),
                      subtitle: const Text('What we keep and what we never do'),
                      trailing: const Icon(Icons.chevron_right_rounded),
                      onTap: () => context.push('/privacy'),
                    ),
                    ListTile(
                      key: const Key('delete-account'),
                      leading: const _RowIcon(
                        Icons.delete_outline_rounded,
                        color: SquaredColors.owe,
                      ),
                      title: Text(
                        'Delete account',
                        style: TextStyle(color: SquaredColors.owe),
                      ),
                      onTap: _deleteAccount,
                    ),
                  ],
                ),
                const _Section('Help & support'),
                _Group(
                  children: [
                    ListTile(
                      leading: const _RowIcon(Icons.help_outline_rounded),
                      title: const Text('Help & FAQ'),
                      trailing: const Icon(Icons.chevron_right_rounded),
                      onTap: () => context.push('/help'),
                    ),
                    ListTile(
                      leading: const _RowIcon(Icons.star_outline_rounded),
                      title: const Text('Rate squareUp'),
                      trailing: const Icon(Icons.chevron_right_rounded),
                      onTap: _rate,
                    ),
                  ],
                ),
                const SizedBox(height: 24),
                OutlinedButton.icon(
                  onPressed: scope.auth.signOut,
                  icon: const Icon(Icons.logout_rounded),
                  label: const Text('Sign out'),
                ),
                const SizedBox(height: 16),
                Text(
                  _version.isEmpty
                      ? 'squareUp · free, no ads'
                      : 'squareUp $_version · free, no ads',
                  textAlign: TextAlign.center,
                  style: text.bodySmall?.copyWith(color: muted),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Future<void> _pickCurrency(BuildContext context, UserSettings current) async {
    final repo = AppScope.of(context).repository;
    final rates = await repo.loadRates();
    final device = currencyForCountry(
      WidgetsBinding.instance.platformDispatcher.locale.countryCode,
    );
    final codes =
        {
          ...currencyNames.keys,
          ...countryCurrency.values,
          ...?rates?.currencies,
        }.where((c) => rates == null || rates.supports(c)).toList()..sort((
          a,
          b,
        ) {
          // Most likely picks first, then named currencies, then the rest.
          final popular = [device, current.settleCurrency, 'GBP', 'EUR', 'USD'];
          int rank(String c) => popular.contains(c)
              ? popular.indexOf(c)
              : (currencyNames.containsKey(c) ? 10 : 20);
          final r = rank(a) - rank(b);
          return r != 0 ? r : a.compareTo(b);
        });
    if (!context.mounted) return;

    final picked = await showModalBottomSheet<(String, bool)>(
      context: context,
      isScrollControlled: true,
      builder: (context) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.7,
        builder: (context, controller) => ListView(
          controller: controller,
          children: [
            ListTile(
              leading: const Icon(Icons.public_rounded),
              title: Text('Use my country ($device)'),
              subtitle: const Text('Changes automatically if you move'),
              trailing: current.auto ? const Icon(Icons.check_rounded) : null,
              onTap: () => Navigator.pop(context, (device, true)),
            ),
            const Divider(),
            for (final c in codes)
              ListTile(
                title: Text(currencyLabel(c)),
                trailing: !current.auto && c == current.settleCurrency
                    ? const Icon(Icons.check_rounded)
                    : null,
                onTap: () => Navigator.pop(context, (c, false)),
              ),
          ],
        ),
      ),
    );
    if (picked != null) {
      await repo.setSettleCurrency(picked.$1, auto: picked.$2);
    }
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

/// White card holding a list of rows with dividers.
class _Group extends StatelessWidget {
  const _Group({required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => SoftCard(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Column(
      children: [
        for (var i = 0; i < children.length; i++) ...[
          if (i > 0) const Divider(indent: 68),
          children[i],
        ],
      ],
    ),
  );
}

class _RowIcon extends StatelessWidget {
  const _RowIcon(this.icon, {this.color = SquaredColors.green});
  final IconData icon;
  final Color color;

  @override
  Widget build(BuildContext context) => CategoryTile(icon, color, size: 38);
}

/// Where other apps sell an upgrade: everything here is included.
class _FreeCard extends StatelessWidget {
  const _FreeCard();

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    const features = [
      'Unlimited expenses and groups',
      'Currency conversion',
      'Receipt photos',
      'Split by items',
      'Spending charts',
      'Expense search',
      'Saved default splits',
    ];
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [SquaredColors.green, SquaredColors.greenDark],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Everything is free',
            style: text.titleLarge?.copyWith(color: Colors.white),
          ),
          const SizedBox(height: 2),
          Text(
            'No subscriptions, no ads, no limits.',
            style: text.bodyMedium?.copyWith(
              color: Colors.white.withValues(alpha: 0.85),
            ),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final f in features)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.check_rounded,
                        size: 14,
                        color: Colors.white,
                      ),
                      const SizedBox(width: 4),
                      Flexible(
                        child: Text(
                          f,
                          style: text.labelMedium?.copyWith(
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _EditNameDialog extends StatefulWidget {
  const _EditNameDialog(this.current);
  final String current;

  @override
  State<_EditNameDialog> createState() => _EditNameDialogState();
}

class _EditNameDialogState extends State<_EditNameDialog> {
  late final _controller = TextEditingController(text: widget.current);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Your name'),
      content: TextField(
        key: const Key('name-field'),
        controller: _controller,
        autofocus: true,
        maxLength: 80,
        textCapitalization: TextCapitalization.words,
        decoration: const InputDecoration(counterText: ''),
        onSubmitted: (v) => Navigator.pop(context, v),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        TextButton(
          key: const Key('save-name'),
          onPressed: () => Navigator.pop(context, _controller.text),
          child: const Text('Save'),
        ),
      ],
    );
  }
}
