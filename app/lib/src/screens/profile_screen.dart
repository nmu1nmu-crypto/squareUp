import 'package:material_ui/material_ui.dart';
import 'package:squared_core/squared_core.dart';

import '../app_scope.dart';
import '../data/models.dart';
import '../data/repository.dart';
import '../theme.dart';
import '../widgets/common.dart';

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

class ProfileScreen extends StatelessWidget {
  const ProfileScreen({super.key});

  Future<(String, UserSettings)> _load(SquaredRepository repo) async =>
      (await repo.loadMyName(), await repo.loadSettings());

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final text = Theme.of(context).textTheme;
    const muted = SquaredColors.mutedInk;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Profile'),
        centerTitle: false,
        titleTextStyle: Theme.of(context).textTheme.headlineMedium,
        toolbarHeight: 68,
      ),
      body: ListenableBuilder(
        listenable: scope.repository,
        builder: (context, _) => FutureBuilder<(String, UserSettings)>(
          future: _load(scope.repository),
          builder: (context, snap) {
            if (!snap.hasData) return LoadingOrError(snap);
            final (name, s) = snap.data!;
            return ListView(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
              children: [
                SoftCard(
                  padding: const EdgeInsets.all(18),
                  child: Row(
                    children: [
                      MemberAvatar(
                        Member(id: 'me', name: name, isMe: true),
                        radius: 30,
                      ),
                      const SizedBox(width: 16),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(name, style: text.titleLarge),
                            if (scope.auth.isDemo)
                              Text(
                                'Demo mode · sample data',
                                style: text.bodySmall?.copyWith(color: muted),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 24),
                Text('Settings', style: text.titleMedium),
                const SizedBox(height: 10),
                SoftCard(
                  padding: EdgeInsets.zero,
                  child: ListTile(
                    key: const Key('settle-currency'),
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 6,
                    ),
                    leading: const CategoryTile(
                      Icons.currency_exchange_rounded,
                      SquaredColors.green,
                      size: 40,
                    ),
                    title: const Text('Settle currency'),
                    subtitle: Text(
                      s.auto
                          ? '${currencyLabel(s.settleCurrency)} · from your country'
                          : currencyLabel(s.settleCurrency),
                    ),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: () => _pickCurrency(context, s),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(4, 10, 4, 0),
                  child: Text(
                    'All your balances are shown in this currency, and '
                    'settle-up payments are suggested in it. Expenses keep '
                    'the currency they were paid in.\n\n'
                    'Exchange rates come from Frankfurter (central-bank '
                    'data) and are updated once a day.',
                    style: text.bodySmall?.copyWith(color: muted),
                  ),
                ),
                const SizedBox(height: 32),
                OutlinedButton.icon(
                  onPressed: scope.auth.signOut,
                  icon: const Icon(Icons.logout_rounded),
                  label: const Text('Sign out'),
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
