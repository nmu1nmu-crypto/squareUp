import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:squared_core/squared_core.dart';

import '../app_scope.dart';
import '../auth/sign_in_screen.dart' show SquaredLogo;
import '../data/models.dart';
import '../data/repository.dart';
import '../data/settle_view.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/app_shell.dart';
import '../widgets/notification_bell.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  bool _checkedCurrency = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_checkedCurrency) {
      _checkedCurrency = true;
      _followDeviceCountry();
    }
  }

  /// Until the person picks a settle currency, keep it in line with the
  /// country the phone is set to (a stand-in for the store country).
  Future<void> _followDeviceCountry() async {
    final repo = AppScope.of(context).repository;
    final country =
        WidgetsBinding.instance.platformDispatcher.locale.countryCode;
    if (country == null) return;
    final settings = await repo.loadSettings();
    final wanted = currencyForCountry(country);
    if (settings.auto && settings.settleCurrency != wanted) {
      await repo.setSettleCurrency(wanted, auto: true);
    }
  }

  Future<_HomeData> _load(SquaredRepository repo) async {
    final groups = repo.loadAllGroups();
    final view = repo.loadSettleView();
    final profile = repo
        .loadProfile()
        .then<MyProfile?>((p) => p)
        .catchError((_) => null);
    return _data(await groups, await view, await profile);
  }

  /// Already loaded, so returning to Home shows it straight away.
  _HomeData? _ready(SquaredRepository repo) {
    final groups = repo.loadedAllGroups;
    final view = repo.loadedSettleView;
    return groups == null || view == null
        ? null
        : _data(groups, view, repo.loadedProfile);
  }

  _HomeData _data(
    List<GroupDetail> details,
    SettleView view,
    MyProfile? profile,
  ) {
    return _HomeData(
      [
        for (final d in details)
          if (!d.summary.hidden) d,
      ],
      view,
      PendingPayment.mine(details, view).length,
      profile == null ? null : greetingName(profile.name, profile.email),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    return Scaffold(
      body: ListenableBuilder(
        listenable: scope.repository,
        builder: (context, _) => FutureBuilder<_HomeData>(
          future: _load(scope.repository),
          initialData: _ready(scope.repository),
          builder: (context, snap) {
            if (!snap.hasData) return LoadingOrError(snap);
            return _HomeBody(data: snap.data!);
          },
        ),
      ),
    );
  }
}

class _HomeData {
  _HomeData(this.groups, this.view, this.pendingPayments, this.firstName);
  final List<GroupDetail> groups;
  final SettleView view;
  final int pendingPayments;

  /// Shown after the greeting, if the person has set a name.
  final String? firstName;
}

/// "Good Morning, Naeem!" or just "Good Morning!" without a name.
String greeting(DateTime now, [String? name]) {
  final part = switch (now.hour) {
    < 12 => 'Morning',
    < 18 => 'Afternoon',
    _ => 'Evening',
  };
  return name == null ? 'Good $part!' : 'Good $part, $name!';
}

/// First name from the profile, or null when there's no real name yet.
/// Email sign-ups start with exactly the part of their email before the @
/// ("nk123"), which isn't a name, so that's left out until they change it.
String? greetingName(String profileName, String? email) {
  final name = profileName.trim();
  if (name.isEmpty) return null;
  if (name == email?.split('@').first.trim()) return null;
  final first = name.split(RegExp(r'\s+')).first;
  return first[0].toUpperCase() + first.substring(1);
}

class _HomeBody extends StatefulWidget {
  const _HomeBody({required this.data});
  final _HomeData data;

  @override
  State<_HomeBody> createState() => _HomeBodyState();
}

class _HomeBodyState extends State<_HomeBody> {
  /// True once the page has scrolled under the pinned header, which then
  /// shows a hairline so it reads as a bar.
  bool _scrolled = false;

  final _scroll = ScrollController();

  /// Settled groups swiped away to archive. Keeps the card out until the
  /// reload no longer lists it, as a swipe needs it gone straight away.
  final _swiped = <String>{};

  @override
  void didUpdateWidget(_HomeBody old) {
    super.didUpdateWidget(old);
    // Once the reload leaves an archived group out, forget the swipe, so
    // the group shows again if it is unarchived later.
    final listed = {for (final g in widget.data.groups) g.summary.id};
    _swiped.removeWhere((id) => !listed.contains(id));
  }

  Future<void> _archive(GroupDetail g) async {
    final id = g.summary.id;
    setState(() => _swiped.add(id));
    try {
      await AppScope.of(context).repository.setGroupArchived(id, true);
    } catch (_) {
      if (!mounted) return;
      setState(() => _swiped.remove(id));
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text("Couldn't archive ${g.summary.name}.")),
      );
    }
  }

  @override
  void initState() {
    super.initState();
    AppShell.homeTapped.addListener(_toTop);
  }

  @override
  void dispose() {
    AppShell.homeTapped.removeListener(_toTop);
    _scroll.dispose();
    super.dispose();
  }

  /// Fully settled groups slide left to archive, with a note saying so.
  Widget _homeCard(GroupDetail g, SettleView view) {
    final card = GroupCard(
      group: g.summary,
      view: view,
      settled: g.isSettled,
      archiveHint: g.isSettled,
    );
    if (!g.isSettled) return card;
    return ArchiveSwipe(
      key: ValueKey('home-swipe-${g.summary.id}'),
      onDismissed: () => _archive(g),
      child: card,
    );
  }

  /// Tapping Home in the tab bar brings the page back to the top.
  void _toTop() {
    if (!_scroll.hasClients || _scroll.offset <= 0) return;
    if (AppShell.homeTapped.animate) {
      _scroll.animateTo(
        0,
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeOutCubic,
      );
    } else {
      _scroll.jumpTo(0);
    }
  }

  bool _onScroll(ScrollNotification n) {
    if (n.depth != 0 || n.metrics.axis != Axis.vertical) return false;
    final scrolled = n.metrics.pixels > 0.5;
    if (scrolled != _scrolled) setState(() => _scrolled = scrolled);
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final data = widget.data;
    final text = Theme.of(context).textTheme;
    final groups = data.groups;
    final view = data.view;
    final overall = OverallBalance.from([
      for (final g in groups) g.summary,
    ], view);
    final main = overall.isEmpty
        ? OverallBalance(Money.zero(view.currency), Money.zero(view.currency))
        : overall.first;
    final extra = overall.skip(1).toList();
    final converted = groups.any((g) => view.needsConversion(g.balances.keys));

    return Stack(
      children: [
        // Soft green circles behind the header.
        Positioned(top: -90, right: -70, child: _Blob(size: 260, alpha: 0.22)),
        Positioned(top: 40, right: -40, child: _Blob(size: 160, alpha: 0.14)),
        Positioned(top: -60, left: -80, child: _Blob(size: 200, alpha: 0.10)),
        SafeArea(
          bottom: false,
          child: Column(
            children: [
              // Logo, name and bell stay pinned while the page scrolls.
              AnimatedContainer(
                key: const Key('home-sticky-header'),
                duration: const Duration(milliseconds: 150),
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 8),
                decoration: BoxDecoration(
                  border: Border(
                    bottom: BorderSide(
                      color: _scrolled
                          ? context.sq.line
                          : context.sq.line.withValues(alpha: 0),
                    ),
                  ),
                ),
                child: const Row(
                  children: [
                    SquaredLogo(size: 38),
                    SizedBox(width: 10),
                    Wordmark(),
                    Spacer(),
                    NotificationBell(),
                  ],
                ),
              ),
              Expanded(
                child: NotificationListener<ScrollNotification>(
                  onNotification: _onScroll,
                  child: CustomScrollView(
                    key: const Key('home-list'),
                    controller: _scroll,
                    slivers: [
                      // The greeting scrolls away...
                      SliverPadding(
                        padding: const EdgeInsets.fromLTRB(20, 14, 20, 0),
                        sliver: SliverList.list(
                          children: [
                            // A long name shrinks to fit rather than wrapping.
                            FittedBox(
                              fit: BoxFit.scaleDown,
                              alignment: Alignment.centerLeft,
                              child: Text(
                                greeting(DateTime.now(), data.firstName),
                                style: text.headlineMedium?.copyWith(
                                  fontSize: 32,
                                ),
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              "Here's your balance overview",
                              style: text.bodyLarge?.copyWith(
                                color: context.sq.mutedInk,
                              ),
                            ),
                            const SizedBox(height: 16),
                          ],
                        ),
                      ),
                      // ...then the two totals stick under the logo while
                      // the groups scroll beneath them.
                      PinnedHeaderSliver(
                        child: ColoredBox(
                          key: const Key('home-sticky-totals'),
                          color: context.sq.canvas,
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(20, 6, 20, 10),
                            child: Row(
                              children: [
                                Expanded(
                                  child: TotalCard(
                                    label: 'You are owed',
                                    amount: main.owedToMe,
                                    owed: true,
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: TotalCard(
                                    label: 'You owe',
                                    amount: main.iOwe,
                                    owed: false,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      SliverPadding(
                        padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
                        sliver: SliverList.list(
                          children: [
                            for (final b in extra)
                              Padding(
                                padding: const EdgeInsets.only(top: 2),
                                child: Text(
                                  'Also ${b.net.format()} that could not be '
                                  'converted.',
                                  style: text.bodySmall?.copyWith(
                                    color: context.sq.mutedInk,
                                  ),
                                ),
                              ),
                            if (converted)
                              Padding(
                                padding: const EdgeInsets.only(top: 2, left: 2),
                                child: Text(
                                  ratesNote(view),
                                  style: text.bodySmall?.copyWith(
                                    color: context.sq.mutedInk,
                                  ),
                                ),
                              ),
                            const SizedBox(height: 16),
                            SectionHeader(
                              'Your Groups',
                              onAction: () => context.go('/groups'),
                            ),
                            const SizedBox(height: 12),
                            if (groups.isEmpty)
                              _EmptyGroups()
                            else
                              for (final g
                                  in groups
                                      .where(
                                        (g) => !_swiped.contains(g.summary.id),
                                      )
                                      .take(4)) ...[
                                _homeCard(g, view),
                                const SizedBox(height: 12),
                              ],
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              // Settle up sits just above the bottom menu and stays put.
              if (data.pendingPayments > 0)
                Container(
                  key: const Key('home-settle-footer'),
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 10),
                  decoration: BoxDecoration(
                    color: context.sq.canvas,
                    border: Border(top: BorderSide(color: context.sq.line)),
                  ),
                  child: _SettleBanner(count: data.pendingPayments),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _Blob extends StatelessWidget {
  const _Blob({required this.size, required this.alpha});
  final double size;
  final double alpha;

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(
      shape: BoxShape.circle,
      color: context.sq.green.withValues(alpha: alpha),
    ),
  );
}

/// One of the two balance cards on Home. At zero it turns neutral and drops
/// its arrow, so a clear balance does not look like money moving.
class TotalCard extends StatelessWidget {
  /// Creates a balance card.
  const TotalCard({
    super.key,
    required this.label,
    required this.amount,
    required this.owed,
  });
  final String label;
  final Money amount;
  final bool owed;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final accent = owed ? context.sq.green : context.sq.roseAccent;
    // Nothing owed either way: a calm neutral card with no arrow.
    final zero = amount.isZero;
    return Container(
      key: Key(zero ? 'total-card-zero' : 'total-card'),
      // 15% shorter than the original 16/18 padding and 8 gap.
      padding: const EdgeInsets.fromLTRB(16, 10, 12, 11),
      decoration: BoxDecoration(
        color: zero
            ? context.sq.card
            : (owed ? context.sq.mint : context.sq.rose),
        borderRadius: BorderRadius.circular(20),
      ),
      // Drawn on top so the outline does not nudge the content.
      foregroundDecoration: zero
          ? BoxDecoration(
              border: Border.all(color: context.sq.line),
              borderRadius: BorderRadius.circular(20),
            )
          : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  label,
                  style: text.bodyMedium?.copyWith(
                    color: context.sq.ink.withValues(alpha: 0.75),
                  ),
                ),
              ),
              if (zero)
                // Keeps the same height as a card with its arrow badge.
                const SizedBox(height: 28)
              else
                Container(
                  width: 28,
                  height: 28,
                  decoration: BoxDecoration(
                    color: accent,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    owed
                        ? Icons.arrow_upward_rounded
                        : Icons.arrow_downward_rounded,
                    color: Colors.white,
                    size: 18,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 5),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              amount.abs().format(),
              style: text.headlineMedium?.copyWith(
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Group row with its cover thumbnail, member count and my balance.
/// Slide a group card left to archive it (or, in the Archived view, to
/// bring it back). The parent must drop the card as soon as
/// [onDismissed] runs.
class ArchiveSwipe extends StatelessWidget {
  const ArchiveSwipe({
    required super.key,
    required this.onDismissed,
    required this.child,
    this.unarchive = false,
  });

  final VoidCallback onDismissed;
  final Widget child;
  final bool unarchive;

  @override
  Widget build(BuildContext context) {
    return Dismissible(
      key: key!,
      direction: DismissDirection.endToStart,
      background: Container(
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: 24),
        decoration: BoxDecoration(
          color: context.sq.green,
          borderRadius: BorderRadius.circular(18),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              unarchive ? Icons.unarchive_rounded : Icons.archive_rounded,
              color: Colors.white,
            ),
            const SizedBox(height: 2),
            Text(
              unarchive ? 'Unarchive' : 'Archive',
              style: const TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
      onDismissed: (_) => onDismissed(),
      child: child,
    );
  }
}

class GroupCard extends StatelessWidget {
  const GroupCard({
    super.key,
    required this.group,
    required this.view,
    this.details = const [],
    this.settled = false,
    this.archiveHint = false,
  });
  final GroupSummary group;
  final SettleView view;

  /// Everyone is square: drawn on a darker card so it stands back.
  final bool settled;

  /// Shows "Swipe left to archive this group" under the row.
  final bool archiveHint;

  /// Who owes whom in this group, shown under the row.
  final List<PendingPayment> details;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final g = group;
    final total = view.myTotal(g);
    final others = g.myBalances.where((b) => b.currency != view.currency);
    return SoftCard(
      padding: const EdgeInsets.all(12),
      color: settled ? context.sq.settledCard : null,
      onTap: () => context.go('/groups/${g.id}'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              SizedBox(
                width: 76,
                height: 66,
                child: GroupCover(
                  kind: g.kind,
                  image: g.image,
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      g.name,
                      style: text.titleMedium?.copyWith(fontSize: 17),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${g.memberCount} members',
                      style: text.bodyMedium?.copyWith(
                        color: context.sq.mutedInk,
                      ),
                    ),
                    if (total != null && others.isNotEmpty)
                      Text(
                        'incl. ${others.map((b) => b.format()).join(', ')}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: text.labelSmall?.copyWith(
                          color: context.sq.mutedInk,
                        ),
                      ),
                  ],
                ),
              ),
              if (g.iAmSquare)
                const _YouSettledPill()
              else if (total != null)
                BalancePill(total)
              else
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  mainAxisSize: MainAxisSize.min,
                  children: [for (final b in g.myBalances) BalancePill(b)],
                ),
              const SizedBox(width: 4),
              Icon(Icons.chevron_right_rounded, color: context.sq.ink),
            ],
          ),
          if (g.iAmSquare && details.isNotEmpty)
            Padding(
              key: const Key('still-outstanding'),
              padding: const EdgeInsets.only(left: 90, top: 8),
              child: Text(
                'Still outstanding',
                style: text.labelMedium?.copyWith(
                  color: context.sq.mutedInk,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          for (final p in details)
            Padding(
              padding: const EdgeInsets.only(left: 90, top: 6),
              child: _OwesLine(p),
            ),
          if (archiveHint)
            Padding(
              key: const Key('archive-hint'),
              padding: const EdgeInsets.only(left: 90, top: 6),
              child: Row(
                children: [
                  Icon(
                    Icons.swipe_left_rounded,
                    size: 16,
                    color: context.sq.greenDark,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      'Swipe left to archive this group',
                      style: text.bodySmall?.copyWith(
                        color: context.sq.mutedInk,
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// I've paid my part, but others in the group still owe each other.
class _YouSettledPill extends StatelessWidget {
  const _YouSettledPill();

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const Key('you-settled-pill'),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      decoration: BoxDecoration(
        border: Border.all(color: context.sq.green, width: 1.5),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.check_rounded, size: 14, color: context.sq.greenDark),
          const SizedBox(width: 3),
          Text(
            "you're settled",
            style: TextStyle(
              fontWeight: FontWeight.w700,
              fontSize: 12,
              color: context.sq.greenDark,
            ),
          ),
        ],
      ),
    );
  }
}

class _OwesLine extends StatelessWidget {
  const _OwesLine(this.p);
  final PendingPayment p;

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme.bodySmall
        ?.copyWith(color: context.sq.mutedInk);
    final iPay = p.from.isMe;
    final mine = iPay || p.to.isMe;
    return Text.rich(
      TextSpan(
        style: style,
        children: [
          TextSpan(
            text: iPay
                ? 'You owe ${p.to.name} '
                : (p.to.isMe
                      ? '${p.from.name} owes you '
                      : '${p.from.name} owes ${p.to.name} '),
          ),
          TextSpan(
            text: p.amount.format(),
            style: TextStyle(
              fontWeight: FontWeight.w700,
              color: !mine
                  ? context.sq.ink
                  : (iPay ? context.sq.owe : context.sq.greenDark),
            ),
          ),
        ],
      ),
    );
  }
}

class _SettleBanner extends StatelessWidget {
  const _SettleBanner({required this.count});
  final int count;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Material(
      color: context.sq.mint,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: () => context.go('/settle'),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          child: Row(
            children: [
              const Text('🥂', style: TextStyle(fontSize: 30)),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Settle up made easy!', style: text.titleSmall),
                    Text(
                      count == 1
                          ? '1 payment to complete'
                          : '$count payments to complete',
                      style: text.bodySmall?.copyWith(
                        color: context.sq.mutedInk,
                      ),
                    ),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right_rounded),
            ],
          ),
        ),
      ),
    );
  }
}

class _EmptyGroups extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return SoftCard(
      padding: const EdgeInsets.all(20),
      child: Column(
        children: [
          Text(
            'No groups yet. Create one for your next trip or your house bills.',
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodyMedium
                ?.copyWith(color: context.sq.mutedInk),
          ),
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: () => context.push('/new-group'),
            icon: const Icon(Icons.add_rounded),
            label: const Text('Create a group'),
          ),
        ],
      ),
    );
  }
}
