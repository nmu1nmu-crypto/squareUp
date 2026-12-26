import 'dart:math' as math;

import 'package:flutter/rendering.dart' show RenderAbstractViewport;
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:squared_core/squared_core.dart';
import 'package:url_launcher/url_launcher.dart';

import '../app_scope.dart';
import '../calendar/booking_calendar.dart';
import '../data/expense_icons.dart';
import '../data/models.dart';
import '../data/repository.dart';
import '../data/settle_view.dart';
import '../layout.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/photo_picker.dart';
import '../widgets/report_sheet.dart';
import '../widgets/settle_row.dart';
import 'account_screen.dart' show showMemberSheet;
import 'group_extras.dart';

class GroupScreen extends StatelessWidget {
  const GroupScreen({super.key, required this.groupId});
  final String groupId;

  Future<(GroupDetail, SettleView)> _load(SquaredRepository repo) async {
    final group = repo.loadGroup(groupId);
    final view = repo.loadSettleView();
    return (await group, await view);
  }

  /// What's already loaded (from Home or Groups), so the group opens
  /// straight away instead of after a spinner.
  (GroupDetail, SettleView)? _ready(SquaredRepository repo) {
    final group = repo.loadedGroup(groupId);
    final view = repo.loadedSettleView;
    return group == null || view == null ? null : (group, view);
  }

  @override
  Widget build(BuildContext context) {
    final repo = AppScope.of(context).repository;
    return ListenableBuilder(
      listenable: repo,
      builder: (context, _) => FutureBuilder<(GroupDetail, SettleView)>(
        future: _load(repo),
        initialData: _ready(repo),
        builder: (context, snap) {
          if (!snap.hasData) {
            return Scaffold(appBar: AppBar(), body: LoadingOrError(snap));
          }
          return _GroupView(detail: snap.data!.$1, view: snap.data!.$2);
        },
      ),
    );
  }
}

class _GroupView extends StatefulWidget {
  const _GroupView({required this.detail, required this.view});
  final GroupDetail detail;
  final SettleView view;

  @override
  State<_GroupView> createState() => _GroupViewState();
}

class _GroupViewState extends State<_GroupView> {
  final _settleKey = GlobalKey();
  final _scroll = ScrollController();

  /// 0 while the cover's own name is in view, 1 once it has scrolled under
  /// the sticky bar.
  final _sticky = ValueNotifier<double>(0);

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
  }

  @override
  void dispose() {
    _scroll.dispose();
    _sticky.dispose();
    super.dispose();
  }

  void _onScroll() {
    _sticky.value =
        ((_scroll.offset - _StickyBar.showFrom) /
                (_StickyBar.showTo - _StickyBar.showFrom))
            .clamp(0.0, 1.0);
  }

  void _people() => showPeopleSheet(context, detail, onAddByName: _addMember);

  Future<void> _dates() async {
    final g = detail.summary;
    final picked = await pickGroupDates(
      context,
      start: g.startDate,
      end: g.endDate,
    );
    if (picked == null || !mounted) return;
    await AppScope.of(context).repository
        .setGroupDates(g.id, picked.$1, picked.$2);
  }

  Future<void> _clearDates() =>
      AppScope.of(context).repository
          .setGroupDates(detail.summary.id, null, null);

  /// Whether anyone in the group still owes anyone (set on each build).
  bool _hasDebts = false;

  Future<void> _settleUp() async {
    if (!_hasDebts) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(content: Text('Everyone in this group is square.')),
        );
      return;
    }
    if (!_scroll.hasClients) return;
    // The list builds lazily, so on a long page the section (at the end)
    // may not exist yet: step down a screen at a time until it does.
    for (var i = 0; i < 40 && _settleKey.currentContext == null; i++) {
      final p = _scroll.position;
      if (p.pixels >= p.maxScrollExtent) break;
      _scroll.jumpTo(
        (p.pixels + p.viewportDimension).clamp(0.0, p.maxScrollExtent),
      );
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted) return;
    }
    final target = _settleKey.currentContext?.findRenderObject();
    if (target == null) return;
    // Land just below the sticky bar, not hidden under it.
    final reveal = RenderAbstractViewport.of(target)
        .getOffsetToReveal(target, 0)
        .offset;
    final bar = _StickyBar.height(context) + 8;
    final to = (reveal - bar).clamp(0.0, _scroll.position.maxScrollExtent);
    if ((to - _scroll.offset).abs() < 1) return;
    _scroll.animateTo(
      to,
      duration: const Duration(milliseconds: 350),
      curve: Curves.easeOutCubic,
    );
  }

  GroupDetail get detail => widget.detail;

  void _addMember() => context.push('/groups/${detail.summary.id}/add-members');

  Future<void> _changeCover() async {
    final photo = await pickPhoto(context);
    if (photo == null || !mounted) return;
    await AppScope.of(context).repository
        .setGroupPhoto(detail.summary.id, photo);
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final view = widget.view;
    final g = detail.summary;
    final suggestions = view.transfers(detail);
    _hasDebts = suggestions.isNotEmpty;

    // Expenses and payments in one timeline, newest first.
    final timeline = <(DateTime, Widget)>[
      for (final e in detail.expenses) (e.date, _ExpenseCard(e, detail)),
      for (final p in detail.payments) (p.date, _PaymentCard(p)),
    ];

    return Scaffold(
      body: Stack(
        children: [
          CustomScrollView(
            controller: _scroll,
            slivers: [
              SliverToBoxAdapter(
                child: _Header(
                  detail: detail,
                  view: view,
                  onAddMember: _addMember,
                  onPeople: _people,
                  onChangeCover: _changeCover,
                  onDates: _dates,
                  onClearDates: _clearDates,
                  onSettleUp: _settleUp,
                  onBalances: _balances,
                ),
              ),
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
                sliver: SliverList.list(
                  children: [
                    if (detail.members.length < 2)
                      _OnlyYouCard(
                        onAddMembers: _addMember,
                        onShareLink: () =>
                            context.push('/groups/${g.id}/invite'),
                      ),
                    const SectionHeader('Expenses'),
                    const SizedBox(height: 12),
                    if (timeline.isEmpty)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 24),
                        child: Text(
                          'No expenses yet. Add the first one below.',
                          textAlign: TextAlign.center,
                          style: text.bodyMedium?.copyWith(
                            color: context.sq.mutedInk,
                          ),
                        ),
                      ),
                    DatedTimeline(items: timeline, noun: 'item'),
                    if (suggestions.isNotEmpty) ...[
                      const SizedBox(height: 14),
                      SectionHeader('Settle up', key: _settleKey),
                      const SizedBox(height: 4),
                      Text(
                        'The fewest payments that square everyone up.',
                        style: text.bodySmall?.copyWith(
                          color: context.sq.mutedInk,
                        ),
                      ),
                      const SizedBox(height: 12),
                      SoftCard(
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        child: Column(
                          children: [
                            for (final (t, currency) in suggestions)
                              SettleRow(
                                groupId: g.id,
                                groupLabel: g.name,
                                from: detail.settleMember(t.from),
                                to: detail.settleMember(t.to),
                                amount: Money(t.amount, currency),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
          // The group name stays pinned at the top once the cover scrolls away.
          ValueListenableBuilder<double>(
            valueListenable: _sticky,
            builder: (context, shown, _) => _StickyBar(
              shown: shown,
              detail: detail,
              view: view,
              // A brand-new group has nothing to manage or settle yet.
              menu: _menu(),
            ),
          ),
        ],
      ),
    );
  }

  _MoreMenu _menu() => _MoreMenu(
    group: detail.summary,
    isNew: _isNew(detail),
    onAddMember: _addMember,
    onChangeCover: _changeCover,
    onDates: _dates,
    onClearDates: _clearDates,
    onSettleUp: _settleUp,
    onBalances: _balances,
  );

  void _balances() => showBalancesSheet(context, detail, widget.view);
}

class _Header extends StatelessWidget {
  const _Header({
    required this.detail,
    required this.view,
    required this.onAddMember,
    required this.onPeople,
    required this.onChangeCover,
    required this.onDates,
    required this.onClearDates,
    required this.onSettleUp,
    required this.onBalances,
  });

  final GroupDetail detail;
  final SettleView view;
  final VoidCallback onAddMember;
  final VoidCallback onPeople;
  final VoidCallback onChangeCover;
  final VoidCallback onDates;
  final VoidCallback onClearDates;
  final VoidCallback onSettleUp;
  final VoidCallback onBalances;

  // 25% shorter than the first version so expenses show sooner.
  static const _fullCoverHeight = 308.0;

  /// On short screens (the iPhone Duo's cover screen, or its inner screen
  /// on its side) the photo takes at most 40% of the height, so expenses
  /// still show. It never gets so short that the chips meet the avatars.
  static double _coverHeight(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final top = MediaQuery.paddingOf(context).top;
    final least = top + 220;
    return (size.height * 0.4).clamp(least, math.max(least, _fullCoverHeight));
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final g = detail.summary;
    final total = view.myTotal(g);
    final top = MediaQuery.paddingOf(context).top;
    final shownMembers = detail.members.take(5).toList();

    return SizedBox(
      height: _coverHeight(context) + 36,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned.fill(bottom: 36, child: GroupCover.of(g)),
          // Darken the lower part so white text stays readable.
          Positioned.fill(
            bottom: 36,
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Colors.black.withValues(alpha: 0.10),
                    Colors.black.withValues(alpha: 0.0),
                    Colors.black.withValues(alpha: 0.45),
                  ],
                  stops: const [0, 0.35, 1],
                ),
              ),
            ),
          ),
          // Rounded top of the content sheet.
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            height: 64,
            child: Container(
              decoration: BoxDecoration(
                color: context.sq.canvas,
                borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
              ),
            ),
          ),
          Positioned(
            top: top + 8,
            left: 16,
            // Next to the group list there is nothing to go back to.
            child: SplitPane.of(context)
                ? const SizedBox.shrink()
                : _RoundButton(
                    icon: Icons.chevron_left_rounded,
                    tooltip: 'Back',
                    onTap: () =>
                        context.canPop() ? context.pop() : context.go('/'),
                  ),
          ),
          Positioned(
            top: top + 8,
            right: 16,
            child: _MoreMenu(
              group: g,
              isNew: _isNew(detail),
              onAddMember: onAddMember,
              onChangeCover: onChangeCover,
              onDates: onDates,
              onClearDates: onClearDates,
              onSettleUp: onSettleUp,
              onBalances: onBalances,
            ),
          ),
          Positioned(
            left: 20,
            right: 20,
            top: top + 62,
            child: Row(
              children: [
                Container(
                  width: 76,
                  height: 76,
                  padding: const EdgeInsets.all(3),
                  decoration: BoxDecoration(
                    color: context.sq.card,
                    shape: BoxShape.circle,
                  ),
                  child: ClipOval(
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        GroupCover.of(g),
                        if (g.image == null)
                          Icon(g.typeIcon, color: Colors.white, size: 30),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        g.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: text.headlineMedium?.copyWith(
                          color: Colors.white,
                          shadows: const [
                            Shadow(color: Colors.black38, blurRadius: 8),
                          ],
                        ),
                      ),
                      Text(
                        g.typeLabel,
                        style: text.bodyLarge?.copyWith(
                          color: Colors.white,
                          shadows: const [
                            Shadow(color: Colors.black38, blurRadius: 6),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                if (!_isNew(detail)) ...[
                  const SizedBox(width: 8),
                  _BalanceBadge(
                    g: g,
                    total: total,
                    paymentsLeft: view.transfers(detail).length,
                    hasSpending:
                        detail.expenses.isNotEmpty ||
                        detail.payments.isNotEmpty,
                  ),
                ],
              ],
            ),
          ),
          // Dates, people and notes, like a trip card.
          Positioned(
            left: 0,
            right: 0,
            top: top + 148,
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Row(
                children: [
                  // Padel groups have no trip dates: each booking has its own.
                  if (g.kind != GroupKind.padel) ...[
                    _HeaderChip(
                      key: const Key('chip-dates'),
                      icon: Icons.calendar_today_rounded,
                      label: g.startDate == null
                          ? 'Add dates'
                          : dateRangeLabel(g.startDate!, g.endDate),
                      onTap: onDates,
                    ),
                    const SizedBox(width: 8),
                  ],
                  // Jumps to the Settle up section. People are still one tap
                  // away on the avatars below.
                  if (!_isNew(detail)) ...[
                    _HeaderChip(
                      key: const Key('chip-settle'),
                      icon: Icons.payments_rounded,
                      label: 'Settle up',
                      onTap: onSettleUp,
                    ),
                    const SizedBox(width: 8),
                  ],
                  _HeaderChip(
                    key: const Key('chip-notes'),
                    icon: g.notes == null
                        ? Icons.edit_rounded
                        : Icons.sticky_note_2_outlined,
                    // Fixed short label so the chip never grows off screen.
                    // Same plain style as Settle up.
                    label: g.notes == null ? 'Add notes' : 'Notes',
                    onTap: () => editGroupNotes(context, g),
                  ),
                ],
              ),
            ),
          ),
          Positioned(
            left: 20,
            bottom: 10,
            child: Row(
              children: [
                for (var i = 0; i < shownMembers.length; i++)
                  Align(
                    widthFactor: 0.82,
                    child: GestureDetector(
                      key: Key('member-${shownMembers[i].id}'),
                      onTap: () => showMemberSheet(
                        context,
                        shownMembers[i],
                        groupId: g.id,
                      ),
                      child: MemberAvatar(
                        shownMembers[i],
                        radius: 27,
                        ring: true,
                      ),
                    ),
                  ),
                if (detail.members.length > shownMembers.length)
                  Padding(
                    padding: const EdgeInsets.only(left: 12),
                    child: Text(
                      '+${detail.members.length - shownMembers.length}',
                      style: text.titleMedium,
                    ),
                  ),
                const SizedBox(width: 14),
                Material(
                  color: context.sq.card,
                  shape: const CircleBorder(),
                  elevation: 2,
                  shadowColor: Colors.black26,
                  child: InkWell(
                    key: const Key('add-member'),
                    customBorder: const CircleBorder(),
                    onTap: onPeople,
                    child: const SizedBox(
                      width: 56,
                      height: 56,
                      child: Icon(Icons.add_rounded, size: 30),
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

/// Translucent chip on the cover photo.
class _HeaderChip extends StatelessWidget {
  const _HeaderChip({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
  });
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.black.withValues(alpha: 0.42),
      shape: const StadiumBorder(),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 18, color: Colors.white),
              const SizedBox(width: 8),
              Text(
                label,
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w600,
                  fontSize: 15,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Just made: only me, and nothing spent or paid yet. The cover then hides
/// the balance pill and Settle up, and the menu hides its money items.
bool _isNew(GroupDetail d) =>
    d.members.length < 2 && d.expenses.isEmpty && d.payments.isEmpty;

/// The "..." menu on the cover and on the sticky bar.
class _MoreMenu extends StatelessWidget {
  const _MoreMenu({
    required this.group,
    required this.isNew,
    required this.onAddMember,
    required this.onChangeCover,
    required this.onDates,
    required this.onClearDates,
    required this.onSettleUp,
    required this.onBalances,
  });
  final GroupSummary group;

  /// Only me and nothing spent: Settle up, Balances and Charts are hidden
  /// until someone is added.
  final bool isNew;
  final VoidCallback onAddMember;
  final VoidCallback onChangeCover;
  final VoidCallback onDates;
  final VoidCallback onClearDates;
  final VoidCallback onSettleUp;
  final VoidCallback onBalances;

  @override
  Widget build(BuildContext context) {
    final g = group;
    PopupMenuItem<String> item(String value, IconData icon, String label) =>
        PopupMenuItem(
          key: Key('menu-$value'),
          value: value,
          child: Row(
            children: [
              Icon(icon, size: 20),
              const SizedBox(width: 12),
              Text(label),
            ],
          ),
        );
    return PopupMenuButton<String>(
      tooltip: 'More',
      onSelected: (v) => switch (v) {
        'cover' => onChangeCover(),
        'spending' => context.push('/spending?group=${g.id}'),
        'invite' => context.push('/groups/${g.id}/invite'),
        'emails' => context.push('/groups/${g.id}/emails'),
        'dates' => onDates(),
        'nodates' => onClearDates(),
        'settle' => onSettleUp(),
        'balances' => onBalances(),
        'notes' => editGroupNotes(context, g),
        'report' => showReportSheet(context, ReportTarget.group(g)),
        _ => onAddMember(),
      },
      itemBuilder: (_) => [
        item('invite', Icons.person_add_alt_1_rounded, 'Invite'),
        if (!isNew) ...[
          item('settle', Icons.handshake_outlined, 'Settle up'),
          item('balances', Icons.balance_rounded, 'Balances'),
          item('spending', Icons.pie_chart_outline_rounded, 'Charts'),
        ],
        if (g.kind == GroupKind.padel)
          item('emails', Icons.forward_to_inbox_rounded, 'Booking emails'),
        const PopupMenuDivider(),
        const PopupMenuItem(
          value: 'member',
          child: Text('Add someone by name'),
        ),
        // Padel bookings carry their own dates.
        if (g.kind != GroupKind.padel)
          PopupMenuItem(
            value: 'dates',
            child: Text(g.startDate == null ? 'Add dates' : 'Change dates'),
          ),
        if (g.kind != GroupKind.padel && g.startDate != null)
          const PopupMenuItem(value: 'nodates', child: Text('Remove dates')),
        const PopupMenuItem(value: 'notes', child: Text('Group notes')),
        const PopupMenuItem(value: 'cover', child: Text('Change cover photo')),
        if (!isNew) ...[
          const PopupMenuDivider(),
          item('report', Icons.flag_outlined, 'Report group'),
        ],
      ],
      child: const _RoundButton(icon: Icons.more_horiz_rounded),
    );
  }
}

/// Compact bar pinned to the top of the group page: the cover photo, darkened,
/// with back, the group's picture and name, your balance, and the menu. It
/// fades in as the cover's own name scrolls up under it.
class _StickyBar extends StatelessWidget {
  const _StickyBar({
    required this.shown,
    required this.detail,
    required this.view,
    required this.menu,
  });
  final double shown;
  final GroupDetail detail;
  final SettleView view;
  final Widget menu;

  /// Scroll offsets over which the bar fades in: the cover's name sits about
  /// 62-110 points below the status bar, so it is fully hidden by 90.
  static const showFrom = 40.0;
  static const showTo = 90.0;

  static double height(BuildContext context) =>
      MediaQuery.paddingOf(context).top + 60;

  @override
  Widget build(BuildContext context) {
    if (shown == 0) return const SizedBox.shrink();
    final text = Theme.of(context).textTheme;
    final g = detail.summary;
    final total = view.myTotal(g);
    final amounts = total != null ? [total] : g.myBalances;
    final settled = amounts.every((m) => m.isZero);
    final top = MediaQuery.paddingOf(context).top;
    return Positioned(
      key: const Key('group-sticky-bar'),
      left: 0,
      right: 0,
      top: 0,
      height: height(context),
      child: Opacity(
        opacity: shown,
        child: IgnorePointer(
          ignoring: shown < 0.5,
          child: DecoratedBox(
            decoration: BoxDecoration(
              boxShadow: const [
                BoxShadow(color: Colors.black26, blurRadius: 10),
              ],
            ),
            child: Stack(
              fit: StackFit.expand,
              children: [
                GroupCover.of(g),
                // Dark enough that the white name always reads clearly.
                ColoredBox(color: Colors.black.withValues(alpha: 0.58)),
                Padding(
                  padding: EdgeInsets.fromLTRB(16, top + 9, 16, 9),
                  child: Row(
                    children: [
                      if (!SplitPane.of(context)) ...[
                        _RoundButton(
                          icon: Icons.chevron_left_rounded,
                          tooltip: 'Back',
                          onTap: () => context.canPop()
                              ? context.pop()
                              : context.go('/'),
                        ),
                        const SizedBox(width: 12),
                      ],
                      ClipOval(
                        child: SizedBox(
                          width: 34,
                          height: 34,
                          child: Stack(
                            fit: StackFit.expand,
                            children: [
                              GroupCover.of(g),
                              if (g.image == null)
                                Icon(g.typeIcon, color: Colors.white, size: 18),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          g.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: text.titleLarge?.copyWith(
                            color: Colors.white,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      if (!settled && amounts.isNotEmpty) ...[
                        const SizedBox(width: 8),
                        Text(
                          amounts.first.isPositive
                              ? '+${amounts.first.format()}'
                              : amounts.first.format(),
                          style: text.titleMedium?.copyWith(
                            color: amounts.first.isPositive
                                ? const Color(0xFFB9F5DA)
                                : const Color(0xFFFFC7D4),
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                      const SizedBox(width: 10),
                      menu,
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The balance pill on the group cover. A solid chip in the theme's colours
/// so it reads on any cover photo. Five stages: I owe, I'm owed, I'm square
/// but others still owe, everyone square, and no expenses yet.
class _BalanceBadge extends StatelessWidget {
  const _BalanceBadge({
    required this.g,
    required this.total,
    required this.paymentsLeft,
    required this.hasSpending,
  });
  final GroupSummary g;
  final Money? total;

  /// Payments still needed in the group, even if I'm square.
  final int paymentsLeft;

  /// Whether any expense or payment has been added yet.
  final bool hasSpending;

  @override
  Widget build(BuildContext context) {
    final sq = context.sq;
    final amounts = total != null ? [total!] : g.myBalances;
    final settled = amounts.every((m) => m.isZero);
    final positive = amounts.isNotEmpty && amounts.first.isPositive;

    final String key;
    final Color fill;
    final Widget child;
    if (!settled) {
      key = positive ? 'balance-badge-owed' : 'balance-badge-owe';
      fill = positive ? sq.mint : sq.rose;
      final ink = positive ? sq.greenDark : sq.owe;
      child = Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                positive
                    ? Icons.arrow_upward_rounded
                    : Icons.arrow_downward_rounded,
                size: 13,
                color: ink,
              ),
              const SizedBox(width: 3),
              Text(
                positive ? "You're owed" : 'You owe',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: ink,
                ),
              ),
            ],
          ),
          for (final m in amounts)
            Text(
              m.abs().format(),
              style: TextStyle(
                fontSize: 20,
                height: 1.15,
                fontWeight: FontWeight.w800,
                color: m.isPositive == positive
                    ? ink
                    : (m.isPositive ? sq.greenDark : sq.owe),
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
        ],
      );
    } else if (paymentsLeft > 0) {
      key = 'balance-badge-you-settled';
      fill = sq.card;
      child = Column(
        key: const Key('badge-you-settled'),
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.check_rounded, size: 16, color: sq.greenDark),
              const SizedBox(width: 4),
              Text(
                "You're settled",
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: sq.ink,
                ),
              ),
            ],
          ),
          Text(
            paymentsLeft == 1
                ? '1 payment left in group'
                : '$paymentsLeft payments left in group',
            style: TextStyle(fontSize: 12, color: sq.mutedInk),
          ),
        ],
      );
    } else if (hasSpending) {
      key = 'balance-badge-settled';
      fill = sq.isDark ? const Color(0xFF2C7A61) : sq.green;
      child = const Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.check_circle_rounded, size: 17, color: Colors.white),
          SizedBox(width: 5),
          Text(
            'All settled up',
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w700,
              color: Colors.white,
            ),
          ),
        ],
      );
    } else {
      key = 'balance-badge-empty';
      fill = sq.card;
      child = Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.receipt_long_rounded, size: 16, color: sq.mutedInk),
          const SizedBox(width: 5),
          Text(
            'No expenses yet',
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w600,
              color: sq.mutedInk,
            ),
          ),
        ],
      );
    }
    return Container(
      key: Key(key),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
      decoration: BoxDecoration(
        color: fill,
        borderRadius: BorderRadius.circular(26),
        boxShadow: const [
          BoxShadow(
            color: Color(0x40000000),
            blurRadius: 14,
            offset: Offset(0, 4),
          ),
        ],
      ),
      // Long amounts or big text sizes shrink rather than push the name off.
      constraints: const BoxConstraints(maxWidth: 190),
      child: FittedBox(fit: BoxFit.scaleDown, child: child),
    );
  }
}

class _RoundButton extends StatelessWidget {
  const _RoundButton({required this.icon, this.onTap, this.tooltip});
  final IconData icon;
  final VoidCallback? onTap;
  final String? tooltip;

  @override
  Widget build(BuildContext context) {
    final button = Container(
      width: 42,
      height: 42,
      decoration: BoxDecoration(
        color: context.sq.card,
        shape: BoxShape.circle,
        boxShadow: const [BoxShadow(color: Colors.black12, blurRadius: 8)],
      ),
      child: Icon(icon, color: context.sq.ink, size: 28),
    );
    if (onTap == null) return button;
    return Tooltip(
      message: tooltip ?? '',
      child: GestureDetector(onTap: onTap, child: button),
    );
  }
}

class _ExpenseCard extends StatelessWidget {
  const _ExpenseCard(this.e, this.detail);
  final ExpenseItem e;
  final GroupDetail detail;

  @override
  Widget build(BuildContext context) {
    if (e.booking == null) return _build(context, false);
    calendarAdded.ensureLoaded();
    return ValueListenableBuilder(
      valueListenable: calendarAdded,
      builder: (context, _, _) => _build(context, calendarAdded.canAdd(e)),
    );
  }

  /// [canAdd]: a booking not yet added to the calendar on this phone.
  Widget _build(BuildContext context, bool canAdd) {
    final text = Theme.of(context).textTheme;
    final c = categoryById(e.categoryId);
    final people = e.peopleCount == 1 ? '1 person' : '${e.peopleCount} people';
    final card = SoftCard(
      padding: const EdgeInsets.all(14),
      onTap: () => _showDetails(context),
      child: Row(
        children: [
          CategoryTile(
            expenseIcon(c.id, e.description, sport: detail.summary.sport),
            e.colorOr(c.color),
            size: 48,
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        e.description,
                        style: text.titleMedium,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    if (canAdd)
                      Padding(
                        padding: const EdgeInsets.only(left: 6),
                        child: Tooltip(
                          message: 'Swipe left to add to calendar',
                          child: Icon(
                            Icons.event_available_rounded,
                            key: Key('calendar-icon-${e.id}'),
                            size: 16,
                            color: context.sq.green,
                          ),
                        ),
                      ),
                    if (e.receipt != null)
                      Padding(
                        padding: EdgeInsets.only(left: 6),
                        child: Icon(
                          Icons.receipt_long_rounded,
                          size: 16,
                          color: context.sq.mutedInk,
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  'Paid by ${e.iPaid ? 'You' : e.paidBy} • $people',
                  style: text.bodySmall?.copyWith(color: context.sq.mutedInk),
                ),
                if (bookingLine(e) case final line?)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Row(
                      children: [
                        Icon(
                          Icons.place_rounded,
                          size: 14,
                          color: context.sq.green,
                        ),
                        const SizedBox(width: 3),
                        Flexible(
                          child: Text(
                            line,
                            key: Key('booking-line-${e.id}'),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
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
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                e.amount.format(),
                style: text.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
              const SizedBox(height: 2),
              Text(
                friendlyDate(e.date),
                style: text.bodySmall?.copyWith(color: context.sq.mutedInk),
              ),
            ],
          ),
        ],
      ),
    );
    if (!canAdd) return card;
    // Swipe left adds the booking to the calendar; the row springs back.
    return Dismissible(
      key: Key('calendar-swipe-${e.id}'),
      direction: DismissDirection.endToStart,
      confirmDismiss: (_) async {
        await addBookingToCalendar(context, e, groupName: detail.summary.name);
        return false;
      },
      background: Container(
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: 24),
        decoration: BoxDecoration(
          color: context.sq.green,
          borderRadius: BorderRadius.circular(18),
        ),
        child: const Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.event_available_rounded, color: Colors.white),
            SizedBox(width: 8),
            Text(
              'Add to calendar',
              style: TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
      child: card,
    );
  }

  void _showDetails(BuildContext context) {
    final outerContext = context;
    final text = Theme.of(context).textTheme;
    final c = categoryById(e.categoryId);
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  CategoryTile(
                    expenseIcon(
                      c.id,
                      e.description,
                      sport: detail.summary.sport,
                    ),
                    e.colorOr(c.color),
                    size: 52,
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(e.description, style: text.titleLarge),
                        Text(
                          '${c.name} · ${friendlyDate(e.date)}',
                          style: text.bodySmall?.copyWith(
                            color: context.sq.mutedInk,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Text(e.amount.format(), style: text.titleLarge),
                ],
              ),
              const SizedBox(height: 16),
              Text(
                '${e.iPaid ? 'You' : e.paidBy} paid, split between '
                '${e.peopleCount} people.',
                style: text.bodyMedium,
              ),
              const SizedBox(height: 6),
              if (e.myShare.isZero)
                Text(
                  "You're not involved.",
                  style: text.bodyMedium?.copyWith(color: context.sq.mutedInk),
                )
              else
                Row(
                  children: [
                    Text(
                      e.myShare.isPositive ? 'You lent ' : 'You borrowed ',
                      style: text.bodyMedium,
                    ),
                    BalanceText(e.myShare, signed: false),
                  ],
                ),
              if (e.venue != null || e.booking != null) ...[
                const SizedBox(height: 16),
                Text('Booking', style: text.titleSmall),
                const SizedBox(height: 4),
                if (e.venue case final v?)
                  Row(
                    children: [
                      Icon(Icons.place_rounded, color: context.sq.green),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(v.name, style: text.bodyLarge),
                            if (v.address != null)
                              Text(
                                v.address!,
                                style: text.bodySmall?.copyWith(
                                  color: context.sq.mutedInk,
                                ),
                              ),
                          ],
                        ),
                      ),
                      TextButton(
                        onPressed: () => launchUrl(
                          v.mapsUri(
                            apple:
                                Theme.of(context).platform ==
                                TargetPlatform.iOS,
                          ),
                          mode: LaunchMode.externalApplication,
                        ),
                        child: const Text('Map'),
                      ),
                    ],
                  ),
                if (e.booking case final b?)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Row(
                      children: [
                        Icon(
                          Icons.schedule_rounded,
                          color: context.sq.mutedInk,
                        ),
                        const SizedBox(width: 8),
                        Expanded(child: Text(b.label, style: text.bodyMedium)),
                      ],
                    ),
                  ),
                if (e.booking != null)
                  ValueListenableBuilder(
                    valueListenable: calendarAdded,
                    builder: (context, _, child) => calendarAdded.canAdd(e)
                        ? child!
                        : const SizedBox.shrink(),
                    child: Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: SizedBox(
                        width: double.infinity,
                        child: FilledButton.tonalIcon(
                          key: const Key('add-to-calendar'),
                          icon: const Icon(Icons.event_available_rounded),
                          label: const Text('Add to calendar'),
                          onPressed: () => addBookingToCalendar(
                            context,
                            e,
                            groupName: detail.summary.name,
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
              if (e.notes != null && e.notes!.trim().isNotEmpty) ...[
                const SizedBox(height: 16),
                Text('Notes', style: text.titleSmall),
                const SizedBox(height: 4),
                Text(e.notes!, style: text.bodyMedium),
              ],
              if (e.receipt != null) ...[
                const SizedBox(height: 16),
                Text('Receipt', style: text.titleSmall),
                const SizedBox(height: 8),
                ClipRRect(
                  borderRadius: BorderRadius.circular(14),
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      maxHeight: MediaQuery.sizeOf(context).height * 0.45,
                    ),
                    child: Image(image: e.receipt!, fit: BoxFit.contain),
                  ),
                ),
              ],
              const SizedBox(height: 20),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  key: const Key('edit-split'),
                  icon: const Icon(Icons.group_outlined),
                  label: const Text('Edit split'),
                  onPressed: () {
                    Navigator.pop(context);
                    GoRouter.of(outerContext).push(
                      '/groups/${detail.summary.id}/expenses/${e.id}/split',
                    );
                  },
                ),
              ),
              if (e.addedByMe) ...[
                const SizedBox(height: 10),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    key: const Key('delete-expense'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: context.sq.owe,
                    ),
                    icon: const Icon(Icons.delete_outline_rounded),
                    label: const Text('Delete expense'),
                    onPressed: () => _delete(context),
                  ),
                ),
              ] else ...[
                const SizedBox(height: 4),
                SizedBox(
                  width: double.infinity,
                  child: TextButton.icon(
                    key: const Key('report-expense'),
                    icon: const Icon(Icons.flag_outlined),
                    label: const Text('Report expense'),
                    onPressed: () {
                      Navigator.pop(context);
                      showReportSheet(
                        outerContext,
                        ReportTarget.expense(detail.summary.id, e),
                      );
                    },
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  /// Only offered to the person who added the expense (the database checks
  /// this too). The expense stays in Activity, crossed out.
  Future<void> _delete(BuildContext sheetContext) async {
    final repo = AppScope.of(sheetContext).repository;
    final messenger = ScaffoldMessenger.of(sheetContext);
    // null = cancelled; otherwise the (possibly empty) note.
    final note = await showDialog<String>(
      context: sheetContext,
      builder: (context) => _DeleteExpenseDialog(e.description),
    );
    if (note == null || !sheetContext.mounted) return;
    Navigator.pop(sheetContext);
    try {
      await repo.deleteExpense(detail.summary.id, e.id, note: note);
      messenger.showSnackBar(
        SnackBar(content: Text('Deleted "${e.description}"')),
      );
    } catch (err) {
      messenger.showSnackBar(SnackBar(content: Text('Could not delete: $err')));
    }
  }
}

/// Confirms a delete and takes an optional note. Pops the note ('' if none),
/// or null when cancelled.
class _DeleteExpenseDialog extends StatefulWidget {
  const _DeleteExpenseDialog(this.description);
  final String description;

  @override
  State<_DeleteExpenseDialog> createState() => _DeleteExpenseDialogState();
}

class _DeleteExpenseDialogState extends State<_DeleteExpenseDialog> {
  final _note = TextEditingController();

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text('Delete "${widget.description}"?'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            "It will no longer count towards anyone's balance. Everyone in "
            'the group will still see it crossed out in Activity, with your '
            'name.',
          ),
          const SizedBox(height: 16),
          TextField(
            key: const Key('delete-expense-note'),
            controller: _note,
            maxLength: 500,
            minLines: 1,
            maxLines: 3,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(
              labelText: 'Add a note (optional)',
              hintText: 'e.g. Added twice by mistake',
              counterText: '',
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        TextButton(
          key: const Key('confirm-delete-expense'),
          style: TextButton.styleFrom(foregroundColor: context.sq.owe),
          onPressed: () => Navigator.pop(context, _note.text.trim()),
          child: const Text('Delete'),
        ),
      ],
    );
  }
}

class _PaymentCard extends StatelessWidget {
  const _PaymentCard(this.p);
  final PaymentItem p;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    String name(Member m) => m.isMe ? 'You' : m.name;
    return SoftCard(
      padding: const EdgeInsets.all(14),
      child: Row(
        children: [
          CategoryTile(Icons.handshake_rounded, context.sq.green, size: 48),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${name(p.from)} paid ${name(p.to)}',
                  style: text.titleMedium,
                ),
                const SizedBox(height: 2),
                Text(
                  'Settle-up payment',
                  style: text.bodySmall?.copyWith(color: context.sq.mutedInk),
                ),
              ],
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                p.amount.format(),
                style: text.titleMedium?.copyWith(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 2),
              Text(
                friendlyDate(p.date),
                style: text.bodySmall?.copyWith(color: context.sq.mutedInk),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// A new group with just me in it: add people, or share the invite link.
class _OnlyYouCard extends StatelessWidget {
  const _OnlyYouCard({required this.onAddMembers, required this.onShareLink});
  final VoidCallback onAddMembers;
  final VoidCallback onShareLink;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.only(top: 8, bottom: 20),
      child: SoftCard(
        key: const Key('only-you-card'),
        padding: const EdgeInsets.fromLTRB(20, 18, 20, 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              "You're the only one here!",
              textAlign: TextAlign.center,
              style: text.titleMedium,
            ),
            const SizedBox(height: 14),
            FilledButton.icon(
              key: const Key('only-you-add'),
              onPressed: onAddMembers,
              icon: const Icon(Icons.person_add_alt_1_rounded),
              label: const Text('Add members'),
            ),
            const SizedBox(height: 10),
            OutlinedButton.icon(
              key: const Key('only-you-link'),
              onPressed: onShareLink,
              icon: const Icon(Icons.link_rounded),
              label: const Text('Share a link'),
            ),
          ],
        ),
      ),
    );
  }
}

/// "Rocket Padel · 20/12/2027 10:30 - 12:30" under a booking in the list.
String? bookingLine(ExpenseItem e) {
  final parts = [
    ?e.venue?.name,
    if (e.booking case final b?) '${b.dateText} ${b.timeText}',
  ];
  return parts.isEmpty ? null : parts.join(' · ');
}
