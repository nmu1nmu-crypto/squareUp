import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:squared_core/squared_core.dart';

import '../app_scope.dart';
import '../auth/sign_in_screen.dart' show SquaredLogo;
import '../data/models.dart';
import '../data/repository.dart';
import '../data/settle_view.dart';
import '../layout.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/app_shell.dart';
import '../widgets/balance_breakdown.dart';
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
    final UserSettings settings;
    try {
      settings = await repo.loadSettings();
    } catch (_) {
      return; // No signal: checked again next time the app opens.
    }
    final wanted = currencyForCountry(country);
    if (settings.auto && settings.settleCurrency != wanted) {
      await repo.setSettleCurrency(wanted, auto: true);
    }
  }

  Future<_HomeData> _load(SquaredRepository repo) async {
    final groups = repo.showAllGroups();
    final view = repo.showSettleView();
    // Asked for with the rest, not after the pins: Home waits for it too.
    final profile = repo
        .showProfile()
        .then<MyProfile?>((p) => p)
        .catchError((_) => null);
    await repo.pinnedGroups();
    return _data(await groups, await view, await profile);
  }

  /// Already loaded, so returning to Home shows it straight away.
  _HomeData? _ready(SquaredRepository repo) {
    final groups = repo.loadedAllGroups;
    final view = repo.loadedSettleView;
    return groups == null || view == null || repo.loadedPinnedGroups == null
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
      PendingPayment.mine(details, view),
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
  _HomeData(this.groups, this.view, this.payments, this.firstName);
  final List<GroupDetail> groups;
  final SettleView view;

  /// Every suggested payment I'm part of, for the balance cards' window.
  final List<PendingPayment> payments;
  int get pendingPayments => payments.length;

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

  /// Every group swipes right to pin. Groups where nobody owes anything
  /// (settled, or with no expenses yet) also slide left to archive, as on the
  /// Groups tab. Settled ones have a note saying so.
  Widget _homeCard(
    GroupDetail g,
    SettleView view,
    bool pinned, {
    bool pinHint = false,
  }) {
    final repo = AppScope.of(context).repository;
    return GroupSwipe(
      key: ValueKey('home-swipe-${g.summary.id}'),
      pinned: pinned,
      onPin: () => repo.setPinned(g.summary.id, !pinned),
      onArchive: g.summary.allSquare ? () => _archive(g) : null,
      child: GroupCard(
        group: g.summary,
        view: view,
        settled: g.isSettled,
        archiveHint: g.isSettled,
        pinHint: pinHint,
        pinned: pinned,
      ),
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
    final pinned =
        AppScope.of(context).repository.loadedPinnedGroups ?? const [];
    final cards = homeGroups([
      for (final g in groups)
        if (!_swiped.contains(g.summary.id)) g,
    ], pinned);
    final pinHint = pinHintFor(context, cards, groups.length);
    // The cards add up the same payments their breakdown windows list.
    final overall = OverallBalance.fromPayments(data.payments, view.currency);
    final main = overall.isEmpty
        ? OverallBalance(Money.zero(view.currency), Money.zero(view.currency))
        : overall.first;
    final extra = overall.skip(1).toList();
    final converted = groups.any((g) => view.needsConversion(g.balances.keys));
    // Smaller phones get tighter spacing, so more groups fit on screen.
    double fit(double full, double small) => Layout.fit(context, full, small);
    final side = fit(20, 16);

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
                padding: EdgeInsets.symmetric(
                  horizontal: side,
                  vertical: fit(8, 2),
                ),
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
                        padding: EdgeInsets.fromLTRB(side, fit(14, 6), side, 0),
                        sliver: SliverList.list(
                          children: [
                            // A long name shrinks to fit rather than wrapping.
                            FittedBox(
                              fit: BoxFit.scaleDown,
                              alignment: Alignment.centerLeft,
                              child: Text(
                                greeting(DateTime.now(), data.firstName),
                                style: text.headlineMedium?.copyWith(
                                  fontSize: fit(32, 26),
                                ),
                              ),
                            ),
                            SizedBox(height: fit(4, 2)),
                            Text(
                              "Here's your balance overview",
                              style: text.bodyLarge?.copyWith(
                                color: context.sq.mutedInk,
                              ),
                            ),
                            SizedBox(height: fit(16, 8)),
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
                            padding: EdgeInsets.fromLTRB(
                              side,
                              fit(6, 4),
                              side,
                              fit(10, 6),
                            ),
                            child: Row(
                              children: [
                                Expanded(
                                  child: TotalCard(
                                    label: 'You are owed',
                                    amount: main.owedToMe,
                                    owed: true,
                                    onTap: () => showBalanceBreakdown(
                                      context,
                                      owed: true,
                                      total: main.owedToMe,
                                      payments: data.payments,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: TotalCard(
                                    label: 'You owe',
                                    amount: main.iOwe,
                                    owed: false,
                                    onTap: () => showBalanceBreakdown(
                                      context,
                                      owed: false,
                                      total: main.iOwe,
                                      payments: data.payments,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      SliverPadding(
                        padding: EdgeInsets.symmetric(horizontal: side),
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
                            SizedBox(height: fit(16, 8)),
                            SectionHeader(
                              'Your Groups',
                              onAction: () => context.go('/groups'),
                            ),
                            SizedBox(height: fit(12, 8)),
                            if (groups.isEmpty) _EmptyGroups(),
                          ],
                        ),
                      ),
                      // Hold a card to drag it; it is pinned where dropped.
                      SliverPadding(
                        padding: EdgeInsets.fromLTRB(side, 0, side, 12),
                        sliver: SliverReorderableList(
                          key: const Key('home-groups'),
                          itemCount: cards.length,
                          proxyDecorator: liftedCard,
                          onReorderItem: (from, to) => moveGroup(
                            context,
                            [for (final g in cards) g.summary.id],
                            from,
                            to,
                          ),
                          itemBuilder: (context, i) {
                            final g = cards[i];
                            return ReorderableDelayedDragStartListener(
                              key: ValueKey('home-group-${g.summary.id}'),
                              index: i,
                              child: Padding(
                                padding: EdgeInsets.only(bottom: fit(12, 9)),
                                child: _homeCard(
                                  g,
                                  view,
                                  pinned.contains(g.summary.id),
                                  pinHint: g.summary.id == pinHint,
                                ),
                              ),
                            );
                          },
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
                  padding: EdgeInsets.fromLTRB(
                    side,
                    fit(8, 6),
                    side,
                    fit(10, 8),
                  ),
                  color: context.sq.canvas,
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
/// its up/down arrow, so a clear balance does not look like money moving.
class TotalCard extends StatelessWidget {
  /// Creates a balance card.
  const TotalCard({
    super.key,
    required this.label,
    required this.amount,
    required this.owed,
    this.onTap,
  });
  final String label;
  final Money amount;
  final bool owed;

  /// Opens who owes what behind the total.
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final accent = owed ? context.sq.green : context.sq.roseAccent;
    double fit(double full, double small) => Layout.fit(context, full, small);
    final amountStyle = text.headlineMedium!.copyWith(
      fontSize: fit(28, 25),
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    final amountHeight =
        MediaQuery.textScalerOf(context).scale(amountStyle.fontSize!) *
        (amountStyle.height ?? 1.3);
    // Nothing owed either way: a calm neutral card with no arrow.
    final zero = amount.isZero;
    final card = Container(
      key: Key(zero ? 'total-card-zero' : 'total-card'),
      padding: EdgeInsets.fromLTRB(fit(16, 14), fit(14, 11), 12, fit(11, 9)),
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
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: text.bodyMedium?.copyWith(
                    color: context.sq.ink.withValues(alpha: 0.75),
                  ),
                ),
              ),
              // Says the card opens something.
              if (onTap != null)
                Icon(
                  Icons.north_east_rounded,
                  key: const Key('total-card-open'),
                  size: 11,
                  color: context.sq.ink.withValues(alpha: 0.6),
                ),
            ],
          ),
          SizedBox(height: fit(11, 6)),
          Row(
            children: [
              Expanded(
                // A long amount shrinks to fit beside the arrow, but keeps
                // its line height so both cards stay the same size.
                child: SizedBox(
                  height: amountHeight,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(amount.abs().format(), style: amountStyle),
                  ),
                ),
              ),
              if (!zero) ...[
                const SizedBox(width: 6),
                Container(
                  width: 24,
                  height: 24,
                  decoration: BoxDecoration(
                    color: accent,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    owed
                        ? Icons.arrow_upward_rounded
                        : Icons.arrow_downward_rounded,
                    color: Colors.white,
                    size: 16,
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );
    if (onTap == null) return card;
    return Semantics(
      button: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: card,
      ),
    );
  }
}

/// Group row with its cover thumbnail, member count and my balance.
/// Slide a group card left to archive it (or, in the Archived view, to
/// bring it back). The parent must drop the card as soon as
/// [onDismissed] runs.
/// Swipe right to pin a group to the top (or unpin it). Groups that can be
/// archived also swipe left to archive, or with [unarchive], to bring back.
class GroupSwipe extends StatelessWidget {
  const GroupSwipe({
    required super.key,
    required this.pinned,
    required this.onPin,
    required this.child,
    this.onArchive,
    this.unarchive = false,
  });

  /// Is pinned now; a swipe right unpins it.
  final bool pinned;

  /// Null where pinning doesn't apply (the Archived list).
  final VoidCallback? onPin;

  /// Null when the group can't be archived (money still owed).
  final VoidCallback? onArchive;
  final Widget child;
  final bool unarchive;

  @override
  Widget build(BuildContext context) {
    Widget label(IconData icon, String text, Alignment side) => Container(
      alignment: side,
      padding: const EdgeInsets.symmetric(horizontal: 24),
      decoration: BoxDecoration(
        color: context.sq.green,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, color: Colors.white),
          const SizedBox(height: 2),
          Text(
            text,
            style: const TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );

    if (onPin == null && onArchive == null) return child;
    return Dismissible(
      key: key!,
      direction: onArchive == null
          ? DismissDirection.startToEnd
          : onPin == null
          ? DismissDirection.endToStart
          : DismissDirection.horizontal,
      // Pinning keeps the card; only archiving takes it away.
      dismissThresholds: const {DismissDirection.startToEnd: 0.3},
      background: label(
        pinned ? Icons.push_pin_outlined : Icons.push_pin_rounded,
        pinned ? 'Unpin' : 'Pin',
        Alignment.centerLeft,
      ),
      secondaryBackground: label(
        unarchive ? Icons.unarchive_rounded : Icons.archive_rounded,
        unarchive ? 'Unarchive' : 'Archive',
        Alignment.centerRight,
      ),
      confirmDismiss: (direction) async {
        if (direction == DismissDirection.startToEnd) {
          onPin?.call();
          return false;
        }
        return true;
      },
      onDismissed: (_) => onArchive?.call(),
      child: child,
    );
  }
}

/// How a group card looks while it is being dragged: lifted, with a soft
/// shadow.
Widget liftedCard(Widget child, int index, Animation<double> animation) =>
    AnimatedBuilder(
      animation: animation,
      builder: (context, child) {
        final t = Curves.easeOut.transform(animation.value);
        return Transform.scale(
          scale: 1 + 0.03 * t,
          child: Material(
            color: Colors.transparent,
            elevation: 8 * t,
            shadowColor: Colors.black38,
            borderRadius: BorderRadius.circular(18),
            child: child,
          ),
        );
      },
      child: child,
    );

/// Applies a drag in a group list: pins the group at its new spot, or says
/// why nothing moved.
void moveGroup(BuildContext context, List<String> shown, int from, int to) {
  final repo = AppScope.of(context).repository;
  final pinned = repo.loadedPinnedGroups ?? const [];
  final next = pinnedAfterMove(pinned, shown, from: from, to: to);
  if (next == null) {
    if (from != to) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(
            content: Text(
              'Groups go by latest activity. Drag one to the top, or swipe '
              'right, to pin it.',
            ),
          ),
        );
    }
    return;
  }
  repo.setPinnedGroups(next);
}

class GroupCard extends StatelessWidget {
  const GroupCard({
    super.key,
    required this.group,
    required this.view,
    this.details = const [],
    this.settled = false,
    this.archiveHint = false,
    this.pinHint = false,
    this.pinned = false,
  });
  final GroupSummary group;

  /// Pinned to the top: a small pin shows by the name.
  final bool pinned;
  final SettleView view;

  /// Everyone is square: drawn on a darker card so it stands back.
  final bool settled;

  /// Shows "Swipe left to archive this group" under the row.
  final bool archiveHint;

  /// Shows "Swipe right to pin this group" under the row.
  final bool pinHint;

  /// Who owes whom in this group, shown under the row.
  final List<PendingPayment> details;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final g = group;
    final total = view.myTotal(g);
    final others = g.myBalances.where((b) => b.currency != view.currency);
    double fit(double full, double small) => Layout.fit(context, full, small);
    return SoftCard(
      padding: EdgeInsets.all(fit(12, 10)),
      color: settled ? context.sq.settledCard : null,
      // Two-pane layout: the group open on the right is outlined.
      outline: OpenGroup.of(context) == g.id ? context.sq.green : null,
      onTap: () => context.go('/groups/${g.id}'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              SizedBox(
                width: fit(76, 64),
                height: fit(66, 56),
                child: GroupCover.of(
                  g,
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
              SizedBox(width: fit(14, 12)),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        if (pinned) ...[
                          Icon(
                            Icons.push_pin_rounded,
                            key: const Key('pinned-icon'),
                            size: 15,
                            color: context.sq.green,
                            semanticLabel: 'Pinned',
                          ),
                          const SizedBox(width: 4),
                        ],
                        Flexible(
                          child: Text(
                            g.name,
                            style: text.titleMedium?.copyWith(fontSize: 17),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      g.memberCount == 1
                          ? '1 member'
                          : '${g.memberCount} members',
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
              padding: EdgeInsets.only(left: _textInset(context), top: 8),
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
              padding: EdgeInsets.only(left: _textInset(context), top: 6),
              child: _OwesLine(p),
            ),
          if (archiveHint)
            const _SwipeHint(
              key: Key('archive-hint'),
              icon: Icons.swipe_left_rounded,
              text: 'Swipe left to archive this group',
            ),
          if (pinHint)
            const _SwipeHint(
              key: Key('pin-hint'),
              icon: Icons.swipe_right_rounded,
              text: 'Swipe right to pin this group',
            ),
        ],
      ),
    );
  }
}

/// Lines text under a group card's name: the cover's width plus the gap.
double _textInset(BuildContext context) =>
    Layout.fit(context, 76, 64) + Layout.fit(context, 14, 12);

/// A one-line tip under a group card, like "Swipe left to archive".
class _SwipeHint extends StatelessWidget {
  const _SwipeHint({super.key, required this.icon, required this.text});
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(left: _textInset(context), top: 6),
      child: Row(
        children: [
          Icon(icon, size: 16, color: context.sq.greenDark),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              text,
              style: Theme.of(context).textTheme.bodySmall
                  ?.copyWith(color: context.sq.mutedInk),
            ),
          ),
        ],
      ),
    );
  }
}

/// Which card gets the "Swipe right to pin" tip on screen.
String? pinHintFor(BuildContext context, List<GroupDetail> shown, int count) =>
    pinHintGroup(
      shown,
      count: count,
      due: AppScope.of(context).repository.showPinHint,
    );

/// With [count] (3 or more) groups and no pin ever used ([due]), the first
/// card that isn't showing the archive tip gets the pin tip (or the first
/// card if they all are). Null when no tip is due.
String? pinHintGroup(
  List<GroupDetail> shown, {
  required int count,
  required bool due,
}) {
  if (!due || count < 3 || shown.isEmpty) return null;
  return shown
      .firstWhere((g) => !g.isSettled, orElse: () => shown.first)
      .summary
      .id;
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
                ? '${p.from.youName} owe ${p.to.name} '
                : (p.to.isMe && !p.to.isCouple
                      ? '${p.from.name} ${p.from.owes} you '
                      : '${p.from.name} ${p.from.owes} ${p.to.youName} '),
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
          padding: EdgeInsets.symmetric(
            horizontal: 16,
            vertical: Layout.fit(context, 14, 9),
          ),
          child: Row(
            children: [
              Container(
                key: const Key('settle-banner-icon'),
                width: Layout.fit(context, 40, 36),
                height: Layout.fit(context, 40, 36),
                decoration: BoxDecoration(
                  color: context.sq.green,
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.handshake_rounded,
                  color: Colors.white,
                  size: 22,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Settle with Friends',
                      style: text.titleMedium?.copyWith(
                        fontSize: Layout.fit(context, 19, 17),
                      ),
                    ),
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
