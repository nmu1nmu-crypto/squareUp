import 'package:flutter/foundation.dart';
import 'package:go_router/go_router.dart';
import 'package:in_app_review/in_app_review.dart';
import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:squared_core/squared_core.dart';
import 'package:url_launcher/url_launcher.dart';

import '../app_scope.dart';
import '../config.dart';
import '../appearance.dart';
import '../auth/auth_service.dart';
import '../data/local_prefs.dart';
import '../data/models.dart';
import '../data/repository.dart';
import '../theme.dart';
import '../widgets/app_lock.dart';
import '../widgets/common.dart';
import '../widgets/export_sheet.dart';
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

  Future<(MyProfile, UserSettings)> _load(SquaredRepository repo) async {
    final profile = repo.loadProfile();
    final settings = repo.loadSettings();
    return (await profile, await settings);
  }

  /// Already loaded (Home reads both), so the tab opens without a spinner.
  (MyProfile, UserSettings)? _ready(SquaredRepository repo) {
    final profile = repo.loadedProfile;
    final settings = repo.loadedSettings;
    return profile == null || settings == null ? null : (profile, settings);
  }

  Future<void> _changePhoto() async {
    final photo = await pickPhoto(
      context,
      maxSide: 512, // Only ever shown as a small circle.
    );
    if (photo == null || !mounted) return;
    await AppScope.of(context).repository.setMyPhoto(photo);
  }

  Future<void> _toggleLock(bool on) async {
    final ok = await confirmOwner(
      on ? 'Turn on the squareUp365 lock' : 'Turn off the squareUp365 lock',
    );
    if (!ok) return;
    await LocalPrefs.setAppLock(on);
    if (mounted) setState(() => _lock = on);
  }

  /// Opens the store's own review page, like other apps' "Rate us" rows: the
  /// App Store's Write a Review sheet on iPhone, the Play listing on Android.
  /// Apple's pop-up prompt (requestReview) is only a fallback for builds with
  /// no App Store ID: Apple shows it at most 3 times a year, never in
  /// TestFlight, and asks apps not to use it behind a button.
  Future<void> _rate() async {
    if (kIsWeb) {
      // A browser has no store sheet: open the App Store page instead.
      await launchUrl(
        Uri.parse('https://apps.apple.com/app/id${AppConfig.appStoreId}'),
        webOnlyWindowName: '_blank',
      );
      return;
    }
    final review = InAppReview.instance;
    final hasStoreId =
        AppConfig.appStoreId.isNotEmpty ||
        defaultTargetPlatform == TargetPlatform.android;
    try {
      if (hasStoreId) {
        await review.openStoreListing(
          appStoreId: AppConfig.appStoreId.isEmpty
              ? null
              : AppConfig.appStoreId,
        );
        return;
      }
      if (await review.isAvailable()) {
        await review.requestReview();
        return;
      }
    } catch (_) {}
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Rating opens once squareUp365 is in the App Store.'),
        ),
      );
    }
  }

  /// They closed Apple's sheet: carry on deleting, or keep the account?
  Future<bool> _deleteWithoutApple() async {
    final sure = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Not confirmed with Apple'),
        content: const Text(
          'Your account has not been deleted yet. You can still delete it, '
          'but you would need to remove squareUp365 from your Apple Account '
          'yourself.',
        ),
        actions: [
          TextButton(
            key: const Key('keep-account'),
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Keep account'),
          ),
          TextButton(
            key: const Key('delete-without-apple'),
            style: TextButton.styleFrom(foregroundColor: context.sq.owe),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete anyway'),
          ),
        ],
      ),
    );
    return sure == true;
  }

  Future<void> _deleteAccount() async {
    final scope = AppScope.of(context);
    final sure = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete your account?'),
        content: const Text(
          'This deletes your squareUp365 account and signs you out. It cannot '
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
            style: TextButton.styleFrom(foregroundColor: context.sq.owe),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete account'),
          ),
        ],
      ),
    );
    if (sure != true || !mounted) return;
    // Outlives this screen, which closes once they're signed out.
    final messenger = ScaffoldMessenger.of(context);
    var appleByHand = false;
    if (scope.auth.usesApple) {
      final apple = await scope.auth.disconnectApple();
      if (apple == AppleDisconnect.cancelled) {
        if (!mounted || !await _deleteWithoutApple()) return;
      }
      appleByHand = apple != AppleDisconnect.done;
    }
    try {
      await scope.repository.deleteAccount();
      await scope.auth.signOut();
      if (appleByHand) {
        messenger.showSnackBar(
          SnackBar(
            duration: const Duration(seconds: 15),
            content: const Text(
              'Account deleted. To finish, remove squareUp365 from "Sign in '
              'with Apple" in your Apple Account.',
            ),
            action: SnackBarAction(
              label: 'Open',
              onPressed: () => launchUrl(
                Uri.parse('https://account.apple.com/account/manage'),
                mode: LaunchMode.externalApplication,
              ),
            ),
          ),
        );
      }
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
    final muted = context.sq.mutedInk;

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
          initialData: _ready(scope.repository),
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
                            Positioned(
                              right: -4,
                              bottom: -4,
                              child: CircleAvatar(
                                radius: 13,
                                backgroundColor: context.sq.card,
                                child: Icon(
                                  Icons.photo_camera_rounded,
                                  size: 15,
                                  color: context.sq.ink,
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
                      IconButton(
                        key: const Key('open-account'),
                        tooltip: 'Account settings',
                        onPressed: () => context.push('/account'),
                        icon: const Icon(Icons.chevron_right_rounded),
                      ),
                    ],
                  ),
                ),
                const _Section('Preferences'),
                _Group(
                  children: [
                    ListTile(
                      key: const Key('account-settings'),
                      leading: const _RowIcon(Icons.person_outline_rounded),
                      title: const Text('Account settings'),
                      subtitle: const Text(
                        'Email, phone, time zone, language, blocklist',
                      ),
                      trailing: const Icon(Icons.chevron_right_rounded),
                      onTap: () => context.push('/account'),
                    ),
                    ListTile(
                      key: const Key('get-paid'),
                      leading: const _RowIcon(Icons.account_balance_rounded),
                      title: const Text('Get paid'),
                      subtitle: const Text(
                        'Monzo, PayPal, Revolut or bank details',
                      ),
                      trailing: const Icon(Icons.chevron_right_rounded),
                      onTap: () => context.push('/get-paid'),
                    ),
                    const _AppearanceRow(),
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
                      onTap: () => pickSettleCurrency(context, s),
                    ),
                    ListTile(
                      key: const Key('settled-groups'),
                      leading: const _RowIcon(Icons.inventory_2_outlined),
                      title: const Text('Archived groups'),
                      subtitle: const Text('Settled groups you have archived'),
                      trailing: const Icon(Icons.chevron_right_rounded),
                      onTap: () => context.push('/settled-groups'),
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
                    ListTile(
                      key: const Key('export-data'),
                      leading: const _RowIcon(Icons.download_rounded),
                      title: const Text('Download your data'),
                      subtitle: const Text(
                        'All groups and expenses as Excel or CSV',
                      ),
                      trailing: const Icon(Icons.chevron_right_rounded),
                      onTap: () => showExportSheet(context),
                    ),
                  ],
                ),
                const _Section('Privacy & security'),
                _Group(
                  children: [
                    if (!kIsWeb)
                      SwitchListTile(
                        key: const Key('app-lock'),
                        secondary: const _RowIcon(Icons.face_rounded),
                        title: const Text('Lock with Face ID'),
                        subtitle: Text(
                          _lockAvailable
                              ? 'Ask for Face ID or your passcode when opening squareUp365'
                              : 'Set up Face ID or a passcode on this phone first',
                        ),
                        activeThumbColor: context.sq.green,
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
                      leading: _RowIcon(
                        Icons.delete_outline_rounded,
                        color: context.sq.owe,
                      ),
                      title: Text(
                        'Delete account',
                        style: TextStyle(color: context.sq.owe),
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
                      key: const Key('rate-app'),
                      leading: const _RowIcon(Icons.star_outline_rounded),
                      title: const Text('Rate squareUp365'),
                      subtitle: Text(
                        defaultTargetPlatform == TargetPlatform.android
                            ? 'Write a review on Google Play'
                            : 'Write a review on the App Store',
                      ),
                      trailing: const Icon(Icons.chevron_right_rounded),
                      onTap: _rate,
                    ),
                    ListTile(
                      key: const Key('website'),
                      leading: const _RowIcon(Icons.language_rounded),
                      title: const Text('squareUp365.com'),
                      subtitle: const Text(
                        'Our website, to share squareUp365 with friends',
                      ),
                      trailing: const Icon(Icons.open_in_new_rounded),
                      onTap: () => launchUrl(
                        Uri.parse(AppConfig.websiteUrl),
                        mode: LaunchMode.externalApplication,
                      ),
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
                      ? 'squareUp365 · no ads'
                      : 'squareUp365 $_version · no ads',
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
}

/// Lets the person pick the currency balances are shown and settled in.
Future<void> pickSettleCurrency(
  BuildContext context,
  UserSettings current,
) async {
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
      }.where((c) => rates == null || rates.supports(c)).toList()..sort((a, b) {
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
  const _RowIcon(this.icon, {this.color});
  final IconData icon;
  final Color? color;

  @override
  Widget build(BuildContext context) =>
      CategoryTile(icon, color ?? context.sq.green, size: 38);
}

/// Light / Dark / System switch.
class _AppearanceRow extends StatelessWidget {
  const _AppearanceRow();

  @override
  Widget build(BuildContext context) {
    final appearance = AppScope.of(context).appearance;
    return ValueListenableBuilder<ThemeMode>(
      valueListenable: appearance,
      builder: (context, mode, _) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
        child: Row(
          children: [
            const _RowIcon(Icons.dark_mode_outlined),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Appearance',
                    style: Theme.of(context).textTheme.bodyLarge,
                  ),
                  const SizedBox(height: 8),
                  SizedBox(
                    width: double.infinity,
                    child: SegmentedButton<ThemeMode>(
                      key: const Key('appearance'),
                      showSelectedIcon: false,
                      style: SegmentedButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        selectedBackgroundColor: context.sq.mint,
                        selectedForegroundColor: context.sq.greenDark,
                        side: BorderSide(color: context.sq.line),
                      ),
                      segments: [
                        for (final m in const [
                          ThemeMode.light,
                          ThemeMode.dark,
                          ThemeMode.system,
                        ])
                          ButtonSegment(
                            value: m,
                            label: Text(
                              m.label,
                              key: Key('appearance-${m.name}'),
                            ),
                          ),
                      ],
                      selected: {mode},
                      onSelectionChanged: (s) => appearance.set(s.first),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
