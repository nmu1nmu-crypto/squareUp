import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:squared_core/squared_core.dart';

import '../data/models.dart';
import '../data/settle_view.dart';
import '../theme.dart';

/// White rounded card with a soft shadow.
class SoftCard extends StatelessWidget {
  const SoftCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.onTap,
    this.color,
    this.outline,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap;

  /// Card colour. Defaults to the theme's card colour.
  final Color? color;

  /// Coloured edge, e.g. for the group that is open next to the list.
  final Color? outline;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(18),
        boxShadow: softShadow(context),
      ),
      child: Card(
        color: color,
        clipBehavior: Clip.antiAlias,
        shape: outline == null
            ? null
            : RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(18),
                side: BorderSide(color: outline!, width: 2),
              ),
        child: InkWell(
          onTap: onTap,
          child: Padding(padding: padding, child: child),
        ),
      ),
    );
  }
}

/// Coloured amount: green when you are owed, coral when you owe.
class BalanceText extends StatelessWidget {
  const BalanceText(this.money, {super.key, this.style, this.signed = true});

  final Money money;
  final TextStyle? style;
  final bool signed;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final color = money.isZero
        ? scheme.onSurfaceVariant
        : money.isPositive
        ? owedColor(context)
        : oweColor(context);
    final text = signed && money.isPositive
        ? '+${money.format()}'
        : money.format();
    return Text(
      text,
      style: (style ?? Theme.of(context).textTheme.titleMedium)?.copyWith(
        color: color,
        fontWeight: FontWeight.w700,
        fontFeatures: const [FontFeature.tabularFigures()],
      ),
    );
  }
}

/// Round avatar with the person's initials in their colour ([memberColor]).
class MemberAvatar extends StatelessWidget {
  const MemberAvatar(
    this.member, {
    super.key,
    this.radius = 18,
    this.ring = false,
  });

  final Member member;
  final double radius;

  /// White ring, for avatars that overlap each other or a photo.
  final bool ring;

  @override
  Widget build(BuildContext context) {
    // A couple who settle together: both, overlapping, in the space of one.
    if (member.isCouple) {
      final r = radius * 0.64;
      return SizedBox.square(
        dimension: radius * 2,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Positioned(
              left: 0,
              top: 0,
              child: MemberAvatar(member.couple.first, radius: r, ring: ring),
            ),
            Positioned(
              right: 0,
              bottom: 0,
              child: MemberAvatar(member.couple.last, radius: r, ring: true),
            ),
          ],
        ),
      );
    }
    var (bg, fg) = member.colors;
    if (context.sq.isDark) {
      // Same hue, but a deep tint with light initials so it sits on dark cards.
      bg = Color.alphaBlend(fg.withValues(alpha: 0.35), context.sq.card);
      fg = Color.lerp(fg, Colors.white, 0.7)!;
    }
    final initials = Text(
      member.initials,
      style: TextStyle(
        fontSize: radius * 0.72,
        fontWeight: FontWeight.w700,
        color: fg,
      ),
    );
    final photo = member.photo;
    final Widget avatar;
    if (photo == null) {
      avatar = CircleAvatar(
        radius: radius,
        backgroundColor: bg,
        child: initials,
      );
    } else {
      // Their photo inside a ring of their colour, so it still matches the
      // colour of the expenses they paid for.
      final band = (radius * 0.13).clamp(2.0, 4.0);
      final gap = (radius * 0.07).clamp(1.0, 2.5);
      avatar = Container(
        key: Key('photo-avatar-${member.id}'),
        width: radius * 2,
        height: radius * 2,
        padding: EdgeInsets.all(band),
        decoration: BoxDecoration(color: member.color, shape: BoxShape.circle),
        child: Container(
          padding: EdgeInsets.all(gap),
          decoration: BoxDecoration(
            color: context.sq.card,
            shape: BoxShape.circle,
          ),
          child: ClipOval(
            child: Image(
              image: photo,
              fit: BoxFit.cover,
              width: double.infinity,
              height: double.infinity,
              // Fall back to initials if the photo can't load.
              errorBuilder: (_, _, _) => ColoredBox(
                color: bg,
                child: Center(child: initials),
              ),
            ),
          ),
        ),
      );
    }
    if (!ring) return avatar;
    return Container(
      padding: const EdgeInsets.all(2.5),
      decoration: BoxDecoration(color: context.sq.card, shape: BoxShape.circle),
      child: avatar,
    );
  }
}

/// Rounded tile with a category's icon on a pale tint of its colour.
class CategoryTile extends StatelessWidget {
  const CategoryTile(this.icon, this.color, {super.key, this.size = 48});

  CategoryTile.of(Category c, {Key? key, double size = 48})
    : this(c.icon, c.color, key: key, size: size);

  final IconData icon;
  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: color.withValues(alpha: context.sq.isDark ? 0.22 : 0.12),
        borderRadius: BorderRadius.circular(size * 0.3),
      ),
      child: Icon(icon, color: color, size: size * 0.52),
    );
  }
}

/// Amount in a soft pill: mint for owed, rose for owe.
class BalancePill extends StatelessWidget {
  const BalancePill(this.money, {super.key});
  final Money money;

  @override
  Widget build(BuildContext context) {
    final zero = money.isZero;
    final positive = money.isPositive;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      decoration: BoxDecoration(
        color: zero
            ? context.sq.line
            : (positive ? context.sq.mint : context.sq.rose),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        zero ? 'settled' : (positive ? '+${money.format()}' : money.format()),
        style: TextStyle(
          fontWeight: FontWeight.w700,
          fontSize: 14,
          color: zero
              ? context.sq.mutedInk
              : (positive ? context.sq.greenDark : context.sq.owe),
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
    );
  }
}

/// Group cover: the group's photo, else the stock photo for its kind, else
/// (if that asset is missing) illustrated art for its kind.
class GroupCover extends StatelessWidget {
  const GroupCover({
    super.key,
    required this.kind,
    this.image,
    this.sport,
    this.borderRadius = BorderRadius.zero,
  });

  /// Shows a group's own cover.
  GroupCover.of(GroupSummary g, {Key? key, BorderRadius? borderRadius})
    : this(
        key: key,
        kind: g.kind,
        image: g.image,
        sport: g.sport,
        borderRadius: borderRadius ?? BorderRadius.zero,
      );

  final GroupKind kind;
  final ImageProvider? image;

  /// Picks the sport's stock photo instead of the kind's.
  final Sport? sport;
  final BorderRadius borderRadius;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: borderRadius,
      child: image != null
          ? Image(
              image: image!,
              fit: BoxFit.cover,
              width: double.infinity,
              height: double.infinity,
              errorBuilder: (_, _, _) => _stock(),
            )
          : _stock(),
    );
  }

  Widget _stock() => LayoutBuilder(
    builder: (context, box) => Image.asset(
      sport?.coverAsset ?? kind.coverAsset,
      fit: BoxFit.cover,
      width: double.infinity,
      height: double.infinity,
      cacheWidth: _decodeWidth(box, MediaQuery.devicePixelRatioOf(context)),
      errorBuilder: (_, _, _) => _art(),
    ),
  );

  /// How wide to decode a stock photo to fill [box], so a thumbnail doesn't
  /// hold the full picture in memory. The photos are at most twice as wide as
  /// tall. In steps, so nearly equal sizes share one picture; null means full
  /// size, which is also right for anything from 1000 pixels up.
  static int? _decodeWidth(BoxConstraints box, double pixelRatio) {
    if (!box.hasBoundedWidth || !box.hasBoundedHeight) return null;
    final width = math.max(box.maxWidth, box.maxHeight * 2) * pixelRatio;
    final step = (width / 250).ceil() * 250;
    return step == 0 || step >= 1000 ? null : step;
  }

  Widget _art() => CustomPaint(
    painter: CoverArtPainter(kind),
    child: const SizedBox.expand(),
  );
}

/// Simple flat illustrations so new groups look good before a photo is added.
class CoverArtPainter extends CustomPainter {
  CoverArtPainter(this.kind);
  final GroupKind kind;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final rect = Offset.zero & size;
    Paint fill(Color c) => Paint()..color = c;
    void sky(Color top, Color bottom) => canvas.drawRect(
      rect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [top, bottom],
        ).createShader(rect),
    );
    Path hill(double y, double amp, double phase) {
      final p = Path()..moveTo(0, h);
      p.lineTo(0, y);
      p.cubicTo(
        w * (0.25 + phase),
        y - amp,
        w * (0.55 + phase),
        y + amp,
        w,
        y - amp * 0.3,
      );
      p.lineTo(w, h);
      return p..close();
    }

    switch (kind) {
      case GroupKind.trip:
        sky(const Color(0xFF7CC8F0), const Color(0xFFDDF2FF));
        canvas.drawCircle(
          Offset(w * 0.84, h * 0.2),
          h * 0.09,
          fill(const Color(0xFFFFE08A)),
        );
        // Hillside with whitewashed houses and blue domes, then the sea.
        final hillTop = h * 0.5;
        canvas.drawPath(
          Path()
            ..moveTo(0, h)
            ..lineTo(0, hillTop)
            ..quadraticBezierTo(w * 0.35, h * 0.38, w * 0.7, h * 0.52)
            ..quadraticBezierTo(w * 0.85, h * 0.58, w, h * 0.56)
            ..lineTo(w, h)
            ..close(),
          fill(const Color(0xFFD9CDB4)),
        );
        final u = h * 0.07;
        for (var i = 0; i < 9; i++) {
          final x = w * (0.04 + i * 0.075);
          final y = h * (0.47 + (i % 3) * 0.035) + (i > 4 ? h * 0.04 : 0);
          canvas.drawRect(Rect.fromLTWH(x, y, u * 1.2, u), fill(Colors.white));
          canvas.drawRect(
            Rect.fromLTWH(x + u * 0.35, y + u * 0.45, u * 0.3, u * 0.35),
            fill(const Color(0xFF3A6EA5)),
          );
          if (i % 3 == 1) {
            canvas.drawArc(
              Rect.fromCenter(
                center: Offset(x + u * 0.6, y),
                width: u * 0.9,
                height: u * 0.9,
              ),
              3.14159,
              3.14159,
              true,
              fill(const Color(0xFF2F6FD6)),
            );
          }
        }
        canvas.drawRect(
          Rect.fromLTWH(0, h * 0.66, w, h * 0.34),
          fill(const Color(0xFF2B8FD0)),
        );
        canvas.drawPath(
          hill(h * 0.78, h * 0.03, 0.2),
          fill(const Color(0xFF1C6FB0)),
        );
        // A little boat.
        canvas.drawPath(
          Path()
            ..moveTo(w * 0.62, h * 0.74)
            ..lineTo(w * 0.74, h * 0.74)
            ..lineTo(w * 0.71, h * 0.77)
            ..lineTo(w * 0.65, h * 0.77)
            ..close(),
          fill(Colors.white),
        );
      case GroupKind.home:
        sky(const Color(0xFFFFE6C7), const Color(0xFFFFF5E9));
        canvas.drawPath(
          hill(h * 0.78, h * 0.04, 0),
          fill(const Color(0xFF9AD08A)),
        );
        final body = Rect.fromLTWH(w * 0.3, h * 0.42, w * 0.4, h * 0.38);
        canvas.drawRect(body, fill(const Color(0xFFF7F1E8)));
        canvas.drawPath(
          Path()
            ..moveTo(w * 0.25, h * 0.44)
            ..lineTo(w * 0.5, h * 0.2)
            ..lineTo(w * 0.75, h * 0.44)
            ..close(),
          fill(const Color(0xFFB4533C)),
        );
        canvas.drawRect(
          Rect.fromLTWH(w * 0.46, h * 0.6, w * 0.08, h * 0.2),
          fill(const Color(0xFF6B4A3A)),
        );
        for (final x in [0.35, 0.57]) {
          canvas.drawRect(
            Rect.fromLTWH(w * x, h * 0.5, w * 0.08, h * 0.08),
            fill(const Color(0xFF8FC9EA)),
          );
        }
      case GroupKind.sport:
        sky(const Color(0xFFBFE6FF), const Color(0xFFEFF9FF));
        canvas.drawPath(
          hill(h * 0.5, h * 0.08, 0.1),
          fill(const Color(0xFF7CC576)),
        );
        canvas.drawPath(
          hill(h * 0.68, h * 0.06, -0.1),
          fill(const Color(0xFF4FA35A)),
        );
        canvas.drawLine(
          Offset(w * 0.62, h * 0.66),
          Offset(w * 0.62, h * 0.3),
          Paint()
            ..color = Colors.white
            ..strokeWidth = w * 0.012,
        );
        canvas.drawPath(
          Path()
            ..moveTo(w * 0.62, h * 0.3)
            ..lineTo(w * 0.74, h * 0.35)
            ..lineTo(w * 0.62, h * 0.4)
            ..close(),
          fill(const Color(0xFFE5484D)),
        );
        canvas.drawCircle(
          Offset(w * 0.35, h * 0.8),
          h * 0.07,
          fill(Colors.white),
        );
      case GroupKind.padel:
        // Blue court seen from above, glass walls and a yellow ball.
        canvas.drawRect(rect, fill(const Color(0xFF1E5FA8)));
        final court = Rect.fromLTWH(w * 0.08, h * 0.12, w * 0.84, h * 0.76);
        final line = Paint()
          ..color = Colors.white
          ..style = PaintingStyle.stroke
          ..strokeWidth = h * 0.02;
        canvas.drawRect(court, fill(const Color(0xFF2F7BD0)));
        canvas.drawRect(court, line);
        canvas.drawLine(
          Offset(w * 0.5, court.top),
          Offset(w * 0.5, court.bottom),
          line..strokeWidth = h * 0.035,
        );
        line.strokeWidth = h * 0.02;
        for (final x in [0.27, 0.73]) {
          canvas.drawLine(
            Offset(w * x, court.top),
            Offset(w * x, court.bottom),
            line,
          );
        }
        canvas.drawLine(
          Offset(w * 0.27, h * 0.5),
          Offset(w * 0.73, h * 0.5),
          line,
        );
        canvas.drawCircle(
          Offset(w * 0.62, h * 0.34),
          h * 0.06,
          fill(const Color(0xFFE4F542)),
        );
      case GroupKind.couple:
        sky(const Color(0xFFFFD1DC), const Color(0xFFFFEEF2));
        _heart(
          canvas,
          Offset(w * 0.5, h * 0.55),
          h * 0.28,
          const Color(0xFFF06C8E),
        );
        _heart(
          canvas,
          Offset(w * 0.22, h * 0.3),
          h * 0.1,
          const Color(0xFFFFA7BC),
        );
        _heart(
          canvas,
          Offset(w * 0.8, h * 0.28),
          h * 0.12,
          const Color(0xFFFFA7BC),
        );
      case GroupKind.friends:
        sky(const Color(0xFFD9D4FF), const Color(0xFFF3F0FF));
        const dots = [
          Color(0xFFFFB547),
          Color(0xFF6D63F0),
          Color(0xFF3F987C),
          Color(0xFFF06C8E),
          Color(0xFF3B82F6),
        ];
        for (var i = 0; i < 14; i++) {
          final x = ((i * 37) % 100) / 100, y = ((i * 53) % 100) / 100;
          canvas.drawCircle(
            Offset(w * x, h * y),
            h * (0.03 + (i % 3) * 0.015),
            fill(dots[i % dots.length]),
          );
        }
      case GroupKind.other:
        sky(const Color(0xFFBDE8D6), const Color(0xFFEAF7F1));
        canvas.drawCircle(
          Offset(w * 0.85, h * 0.1),
          h * 0.45,
          fill(Colors.white.withValues(alpha: 0.35)),
        );
        canvas.drawCircle(
          Offset(w * 0.1, h * 0.95),
          h * 0.4,
          fill(const Color(0xFF3F987C).withValues(alpha: 0.18)),
        );
    }
  }

  void _heart(Canvas canvas, Offset c, double s, Color color) {
    final p = Path()
      ..moveTo(c.dx, c.dy + s * 0.35)
      ..cubicTo(
        c.dx - s * 0.9,
        c.dy - s * 0.2,
        c.dx - s * 0.4,
        c.dy - s * 0.85,
        c.dx,
        c.dy - s * 0.35,
      )
      ..cubicTo(
        c.dx + s * 0.4,
        c.dy - s * 0.85,
        c.dx + s * 0.9,
        c.dy - s * 0.2,
        c.dx,
        c.dy + s * 0.35,
      )
      ..close();
    canvas.drawPath(p, Paint()..color = color);
  }

  @override
  bool shouldRepaint(CoverArtPainter old) => old.kind != kind;
}

/// "Title ........ See all >" row above a list.
class SectionHeader extends StatelessWidget {
  const SectionHeader(this.title, {super.key, this.action, this.onAction});
  final String title;
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Row(
      children: [
        Expanded(child: Text(title, style: text.titleLarge)),
        if (onAction != null)
          InkWell(
            onTap: onAction,
            borderRadius: BorderRadius.circular(8),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
              child: Row(
                children: [
                  Text(
                    action ?? 'See all',
                    style: text.bodyMedium?.copyWith(
                      color: context.sq.mutedInk,
                    ),
                  ),
                  Icon(
                    Icons.chevron_right_rounded,
                    size: 18,
                    color: context.sq.mutedInk,
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

/// Box with a dashed outline (used for "Add photo").
class DashedBox extends StatelessWidget {
  const DashedBox({super.key, required this.child, this.onTap});
  final Widget child;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: CustomPaint(painter: _DashPainter(), child: child),
    );
  }
}

class _DashPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()
      ..addRRect(
        RRect.fromRectAndRadius(
          (Offset.zero & size).deflate(0.75),
          const Radius.circular(14),
        ),
      );
    final paint = Paint()
      ..color = const Color(0xFFC9CDD6)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;
    for (final metric in path.computeMetrics()) {
      for (double d = 0; d < metric.length; d += 10) {
        canvas.drawPath(metric.extractPath(d, d + 5), paint);
      }
    }
  }

  @override
  bool shouldRepaint(_DashPainter old) => false;
}

/// Small helper for FutureBuilder-driven screens that reload when the
/// repository changes.
class LoadingOrError extends StatelessWidget {
  const LoadingOrError(this.snapshot, {super.key});
  final AsyncSnapshot<Object?> snapshot;

  @override
  Widget build(BuildContext context) {
    if (snapshot.hasError) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Text(
            'Something went wrong.\n${snapshot.error}',
            textAlign: TextAlign.center,
          ),
        ),
      );
    }
    return const Center(child: CircularProgressIndicator());
  }
}

String friendlyDate(DateTime d) {
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  final day = DateTime(d.year, d.month, d.day);
  final diff = today.difference(day).inDays;
  if (diff == 0) return 'Today';
  if (diff == 1) return 'Yesterday';
  if (diff == -1) return 'Tomorrow';
  // A future date (a booking dated on the day it's played) reads as a date.
  if (diff > 1 && diff < 7) return '$diff days ago';
  return '${d.day} ${_months[d.month - 1]}';
}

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

/// "Nov-26": the label of a collapsed month in [DatedTimeline].
String monthLabel(DateTime d) =>
    '${_months[d.month - 1]}-${(d.year % 100).toString().padLeft(2, '0')}';

/// A newest-first list where the last 14 days show as single rows and
/// anything older is folded into one collapsed section per month
/// ("Nov-26  +"), opened and closed with the +/- button.
class DatedTimeline extends StatefulWidget {
  const DatedTimeline({
    super.key,
    required this.items,
    this.gap = 10,
    this.recentDays = 14,
    this.noun = 'item',
  });

  /// Rows with their dates, in any order.
  final List<(DateTime, Widget)> items;
  final double gap;
  final int recentDays;

  /// What a row is called in a month's count, e.g. "3 expenses".
  final String noun;

  @override
  State<DatedTimeline> createState() => _DatedTimelineState();
}

class _DatedTimelineState extends State<DatedTimeline> {
  final _open = <(int, int)>{};

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final cutoff = DateTime(
      now.year,
      now.month,
      now.day,
    ).subtract(Duration(days: widget.recentDays - 1));
    final sorted = [...widget.items]..sort((a, b) => b.$1.compareTo(a.$1));
    final recent = [
      for (final t in sorted)
        if (!t.$1.isBefore(cutoff)) t,
    ];
    final months = <(int, int), List<(DateTime, Widget)>>{};
    for (final t in sorted) {
      if (!t.$1.isBefore(cutoff)) continue;
      months.putIfAbsent((t.$1.year, t.$1.month), () => []).add(t);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final t in recent) ...[t.$2, SizedBox(height: widget.gap)],
        for (final MapEntry(key: m, value: rows) in months.entries) ...[
          _MonthHeader(
            label: monthLabel(DateTime(m.$1, m.$2)),
            count: rows.length,
            noun: widget.noun,
            open: _open.contains(m),
            onTap: () => setState(
              () => _open.contains(m) ? _open.remove(m) : _open.add(m),
            ),
          ),
          SizedBox(height: widget.gap),
          if (_open.contains(m))
            for (final t in rows) ...[t.$2, SizedBox(height: widget.gap)],
        ],
      ],
    );
  }
}

class _MonthHeader extends StatelessWidget {
  const _MonthHeader({
    required this.label,
    required this.count,
    required this.noun,
    required this.open,
    required this.onTap,
  });
  final String label;
  final int count;
  final String noun;
  final bool open;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final sq = context.sq;
    return Semantics(
      button: true,
      expanded: open,
      child: SoftCard(
        key: Key('month-$label'),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        onTap: onTap,
        child: Row(
          children: [
            Expanded(child: Text(label, style: text.titleMedium)),
            Text(
              '$count ${count == 1 ? noun : '${noun}s'}',
              style: text.bodySmall?.copyWith(color: sq.mutedInk),
            ),
            const SizedBox(width: 10),
            Container(
              width: 28,
              height: 28,
              decoration: BoxDecoration(color: sq.mint, shape: BoxShape.circle),
              child: Icon(
                open ? Icons.remove_rounded : Icons.add_rounded,
                key: Key(open ? 'month-collapse' : 'month-expand'),
                size: 18,
                color: sq.greenDark,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// One line explaining how amounts were converted.
String ratesNote(SettleView view) {
  if (view.sampleRates) {
    return 'Shown in ${view.currency} using example exchange rates (demo).';
  }
  final asOf = view.rates?.asOf;
  return 'Shown in ${view.currency} at '
      '${asOf == null ? "the latest" : "${friendlyDate(asOf).toLowerCase()}'s"} '
      'exchange rates.';
}
