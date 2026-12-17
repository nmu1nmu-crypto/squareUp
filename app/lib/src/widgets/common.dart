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
    this.padding = const EdgeInsets.all(20),
    this.onTap,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(22),
        boxShadow: softShadow(context),
      ),
      child: Card(
        clipBehavior: Clip.antiAlias,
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

class MemberAvatar extends StatelessWidget {
  const MemberAvatar(this.member, {super.key, this.radius = 18});

  final Member member;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return CircleAvatar(
      radius: radius,
      backgroundColor: member.isPlaceholder
          ? scheme.surfaceContainerHighest
          : scheme.primaryContainer,
      child: Text(
        member.initials,
        style: TextStyle(
          fontSize: radius * 0.7,
          fontWeight: FontWeight.w600,
          color: member.isPlaceholder
              ? scheme.onSurfaceVariant
              : scheme.onPrimaryContainer,
        ),
      ),
    );
  }
}

/// Square emoji (or initial) tile used for groups and categories.
class EmojiTile extends StatelessWidget {
  const EmojiTile(this.text, {super.key, this.size = 48});

  final String text;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.primaryContainer,
        borderRadius: BorderRadius.circular(size * 0.3),
      ),
      child: Text(text, style: TextStyle(fontSize: size * 0.45)),
    );
  }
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
  if (diff < 7) return '$diff days ago';
  const months = [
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
  return '${d.day} ${months[d.month - 1]}';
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
