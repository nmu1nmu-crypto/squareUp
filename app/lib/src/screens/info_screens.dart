import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../config.dart';
import '../theme.dart';
import '../widgets/common.dart';

const _faq = <(String, String)>[
  (
    'How much does squareUp365 cost?',
    'squareUp365 is free to download, and it has no ads.',
  ),
  (
    'How do I add an expense?',
    'Tap the green + at the bottom of any screen, or Add Expense inside a '
        'group. Enter the amount, what it was for, who paid and how to split '
        'it.',
  ),
  (
    'What are the ways to split?',
    'Equal splits the cost evenly. By % lets you set each person\'s '
        'percentage. Custom lets you type exact amounts. Split by items lets '
        'you tick who had each item on a bill, and shares tax or tip in '
        'proportion.',
  ),
  (
    'Can I save how a group usually splits?',
    'Yes. When you choose a split other than "equal between everyone", tick '
        '"Use this split next time" and squareUp365 will start with it for that '
        'group.',
  ),
  (
    'How do different currencies work?',
    'Each expense keeps the currency it was paid in. Your balances and '
        'settle-up payments are shown in your settle currency (Profile → '
        'Settle currency), converted with daily central-bank exchange rates.',
  ),
  (
    'How does settling up work?',
    'squareUp365 works out the fewest payments that square everyone up. Tap '
        'Settle up to pay with your friend\'s Monzo, PayPal or Revolut link '
        '(the amount is filled in) or copy their bank details. Paid in cash '
        'or another way? Record it from the same screen. squareUp365 never '
        'holds your money.',
  ),
  (
    'How do friends pay me?',
    'Add your Monzo, PayPal or Revolut username or UK bank details under '
        'Profile → Get paid. Usernames are visible to people in your '
        'groups. Bank details are encrypted and only shown to someone in '
        'your groups who owes you money.',
  ),
  (
    'Can I add friends who aren\'t on squareUp365?',
    'Yes. Add them by name in a group. Their share is tracked right away, '
        'and they can take over their place when they join.',
  ),
  (
    'How do I block or report someone?',
    'Tap their photo in a group you share. You can also report an expense '
        '(tap it) or a whole group (its ... menu). Reports go to the '
        'squareUp365 team, and the person isn\'t told.',
  ),
  (
    'How do I delete my account?',
    'Profile → Delete account. Expenses you shared stay in your friends\' '
        'groups under your name so their balances still add up.',
  ),
];

class HelpScreen extends StatelessWidget {
  const HelpScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Help & FAQ')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 32),
        children: [
          SoftCard(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Column(
              children: [
                for (final (q, a) in _faq)
                  ExpansionTile(
                    shape: const Border(),
                    title: Text(
                      q,
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                    childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
                    expandedAlignment: Alignment.centerLeft,
                    children: [Text(a)],
                  ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          SoftCard(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: _LinkRow(
              icon: Icons.mail_outline_rounded,
              title: 'Contact support',
              url: AppConfig.supportUrl,
            ),
          ),
        ],
      ),
    );
  }
}

class PrivacyScreen extends StatelessWidget {
  const PrivacyScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    Widget point(IconData icon, String title, String body) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CategoryTile(icon, context.sq.green, size: 40),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: text.titleSmall),
                const SizedBox(height: 2),
                Text(
                  body,
                  style: text.bodyMedium?.copyWith(color: context.sq.mutedInk),
                ),
              ],
            ),
          ),
        ],
      ),
    );
    return Scaffold(
      appBar: AppBar(title: const Text('Privacy')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 32),
        children: [
          SoftCard(
            child: Column(
              children: [
                point(
                  Icons.block_rounded,
                  'No ads, no tracking',
                  'squareUp365 shows no ads and doesn\'t sell or share your data '
                      'with advertisers.',
                ),
                point(
                  Icons.group_rounded,
                  'Only your groups see your expenses',
                  'Expenses, receipts and notes are visible to the people in '
                      'that group and nobody else. This is enforced by the '
                      'database itself.',
                ),
                point(
                  Icons.person_outline_rounded,
                  'What we keep',
                  'Your name, email, photo, settle currency, and the groups, '
                      'expenses and payments you add. Also your Get paid '
                      'details and booking emails, if you use them. Your '
                      'phone contacts are never uploaded.',
                ),
                point(
                  Icons.cloud_off_rounded,
                  'Works without signal',
                  'A copy of your groups is kept on your phone, so they show '
                      'even offline. It is removed when you sign out.',
                ),
                point(
                  Icons.face_rounded,
                  'Face ID stays on your phone',
                  'The app lock uses your phone\'s own Face ID or passcode. '
                      'squareUp365 never sees it.',
                ),
                point(
                  Icons.delete_outline_rounded,
                  'Delete any time',
                  'Profile → Delete account removes your account. Shared '
                      'expenses stay with your friends under your name so '
                      'their balances still add up.',
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          SoftCard(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Column(
              children: [
                _LinkRow(
                  key: const Key('privacy-policy-link'),
                  icon: Icons.description_outlined,
                  title: 'Privacy policy',
                  url: AppConfig.privacyPolicyUrl,
                ),
                _LinkRow(
                  icon: Icons.gavel_rounded,
                  title: 'Terms of use',
                  url: AppConfig.termsUrl,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// A row that opens one of squareUp365's web pages in the browser.
class _LinkRow extends StatelessWidget {
  const _LinkRow({
    super.key,
    required this.icon,
    required this.title,
    required this.url,
  });

  final IconData icon;
  final String title;
  final String url;

  @override
  Widget build(BuildContext context) => ListTile(
    leading: Icon(icon, color: context.sq.green),
    title: Text(title),
    trailing: const Icon(Icons.open_in_new_rounded, size: 18),
    onTap: () =>
        launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication),
  );
}
