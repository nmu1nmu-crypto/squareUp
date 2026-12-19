import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../data/booking.dart';
import '../theme.dart';

/// Search the map for the club's exact name. Returns the chosen [Venue], or
/// null if closed. The first row always lets the person keep what they
/// typed, for courts the map doesn't know.
class VenueSearchScreen extends StatefulWidget {
  const VenueSearchScreen({super.key, this.current, this.recent});

  /// What the field shows now.
  final Venue? current;

  /// The last court used, offered before anything is typed.
  final Venue? recent;

  @override
  State<VenueSearchScreen> createState() => _VenueSearchScreenState();
}

class _VenueSearchScreenState extends State<VenueSearchScreen> {
  late final _query = TextEditingController(text: widget.current?.name ?? '');
  Timer? _debounce;
  List<Venue> _results = const [];
  bool _loading = false;
  String? _error;

  /// Ignores answers to older queries that arrive late.
  int _seq = 0;

  @override
  void initState() {
    super.initState();
    if (_query.text.isNotEmpty) _run(_query.text);
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _query.dispose();
    super.dispose();
  }

  void _onChanged(String value) {
    setState(() {});
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 350), () => _run(value));
  }

  Future<void> _run(String value) async {
    final seq = ++_seq;
    if (value.trim().length < 3) {
      setState(() {
        _results = const [];
        _loading = false;
        _error = null;
      });
      return;
    }
    setState(() => _loading = true);
    try {
      final found = await venueSearch.search(value);
      if (!mounted || seq != _seq) return;
      setState(() {
        _results = found;
        _error = null;
      });
    } catch (_) {
      if (!mounted || seq != _seq) return;
      setState(() {
        _results = const [];
        _error =
            "Couldn't search the map. You can still use the name as typed.";
      });
    } finally {
      if (mounted && seq == _seq) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final typed = _query.text.trim();
    final recent = widget.recent;
    return Scaffold(
      backgroundColor: context.sq.card,
      appBar: AppBar(
        backgroundColor: context.sq.card,
        title: const Text('Venue'),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            child: TextField(
              key: const Key('venue-query'),
              controller: _query,
              autofocus: true,
              textCapitalization: TextCapitalization.words,
              textInputAction: TextInputAction.search,
              decoration: InputDecoration(
                hintText: 'Search clubs, e.g. Rocket Padel',
                prefixIcon: const Icon(Icons.search_rounded),
                suffixIcon: _loading
                    ? const Padding(
                        padding: EdgeInsets.all(14),
                        child: SizedBox.square(
                          dimension: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                      )
                    : null,
              ),
              onChanged: _onChanged,
              onSubmitted: _run,
            ),
          ),
          Expanded(
            child: ListView(
              children: [
                if (typed.isEmpty && recent != null)
                  _VenueTile(
                    key: const Key('venue-recent'),
                    venue: recent,
                    icon: Icons.history_rounded,
                    caption: 'Last used',
                  ),
                for (final v in _results)
                  _VenueTile(venue: v, icon: Icons.place_rounded),
                if (typed.isNotEmpty)
                  ListTile(
                    key: const Key('venue-typed'),
                    leading: CircleAvatar(
                      backgroundColor: context.sq.canvas,
                      child: Icon(
                        Icons.edit_rounded,
                        color: context.sq.mutedInk,
                      ),
                    ),
                    title: Text('Use "$typed"'),
                    subtitle: const Text('Not on the map'),
                    onTap: () => Navigator.pop(context, Venue(name: typed)),
                  ),
                if (_error != null)
                  Padding(
                    padding: const EdgeInsets.all(16),
                    child: Text(
                      _error!,
                      style: text.bodySmall?.copyWith(color: context.sq.owe),
                    ),
                  ),
              ],
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.all(8),
              child: Text(
                'Map data © OpenStreetMap contributors',
                style: text.labelSmall?.copyWith(color: context.sq.mutedInk),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _VenueTile extends StatelessWidget {
  const _VenueTile({
    super.key,
    required this.venue,
    required this.icon,
    this.caption,
  });

  final Venue venue;
  final IconData icon;
  final String? caption;

  @override
  Widget build(BuildContext context) {
    final sub = [?caption, ?venue.address].join(' · ');
    return ListTile(
      leading: CircleAvatar(
        backgroundColor: context.sq.green.withValues(alpha: 0.12),
        child: Icon(icon, color: context.sq.green),
      ),
      title: Text(venue.name),
      subtitle: sub.isEmpty ? null : Text(sub, maxLines: 2),
      onTap: () => Navigator.pop(context, venue),
    );
  }
}
