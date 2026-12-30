import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../app_scope.dart';
import '../theme.dart';

/// A thin bar above the tabs while the figures on screen are a saved copy,
/// because the server can't be reached. Tries again by itself.
class NoSignalBar extends StatelessWidget {
  const NoSignalBar({super.key});

  @override
  Widget build(BuildContext context) {
    final repo = AppScope.of(context).repository;
    return ValueListenableBuilder<DateTime?>(
      valueListenable: repo.showingSavedFrom,
      builder: (context, from, _) => from == null
          ? const SizedBox.shrink()
          : _Bar(from: from, onRetry: repo.refresh),
    );
  }
}

class _Bar extends StatefulWidget {
  const _Bar({required this.from, required this.onRetry});
  final DateTime from;
  final VoidCallback onRetry;

  @override
  State<_Bar> createState() => _BarState();
}

class _BarState extends State<_Bar> {
  late final Timer _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(
      const Duration(seconds: 20),
      (_) => widget.onRetry(),
    );
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final sq = context.sq;
    return Material(
      key: const Key('no-signal-bar'),
      color: sq.mint,
      child: InkWell(
        onTap: widget.onRetry,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Row(
            children: [
              Icon(Icons.cloud_off_rounded, size: 18, color: sq.greenDark),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'No signal. Showing ${savedWhen(widget.from)}.',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
              const SizedBox(width: 10),
              Text(
                'Try again',
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: sq.greenDark,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// "figures from 14:02", with the date when it wasn't today.
String savedWhen(DateTime from, [DateTime? now]) {
  final d = from.toLocal();
  final today = now ?? DateTime.now();
  String two(int n) => '$n'.padLeft(2, '0');
  final time = '${two(d.hour)}:${two(d.minute)}';
  final sameDay =
      d.year == today.year && d.month == today.month && d.day == today.day;
  return sameDay
      ? 'figures from $time'
      : 'figures from ${two(d.day)}/${two(d.month)} at $time';
}
