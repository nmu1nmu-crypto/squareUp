import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../app_scope.dart';
import '../data/models.dart';
import '../auth/sign_in_screen.dart' show SquaredLogo;
import '../widgets/common.dart';

/// Opened from an invite link (`https://<invite host>/join/<token>`): shows the
/// group and joins it on a tap.
class JoinGroupScreen extends StatefulWidget {
  const JoinGroupScreen({super.key, required this.token});
  final String token;

  @override
  State<JoinGroupScreen> createState() => _JoinGroupScreenState();
}

class _JoinGroupScreenState extends State<JoinGroupScreen> {
  Future<(InvitePreview?, List<Member>)>? _load;
  bool _joining = false;

  /// Who they said they are: a placeholder's id, [_newPerson], or null
  /// while they haven't picked yet.
  String? _choice;
  static const _newPerson = '';

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _load ??= _fetch();
  }

  Future<(InvitePreview?, List<Member>)> _fetch() async {
    final repo = AppScope.of(context).repository;
    final preview = await repo.previewInvite(widget.token);
    if (preview == null) return (null, const <Member>[]);
    // Without the list they can still join, just not take over a spot.
    final names = await repo
        .invitePlaceholders(widget.token)
        .catchError((_) => const <Member>[]);
    return (preview, names);
  }

  Future<void> _join({String? claim}) async {
    setState(() => _joining = true);
    try {
      final groupId = await AppScope.of(context).repository
          .acceptInvite(widget.token, claimMemberId: claim);
      if (mounted) context.go('/groups/$groupId');
    } catch (e) {
      if (!mounted) return;
      setState(() => _joining = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not join: ${_friendly(e)}')),
      );
    }
  }

  static String _friendly(Object e) {
    final text = e.toString();
    if (text.contains('already joined')) {
      return 'that person has already joined';
    }
    if (text.contains('expired')) return 'this link has expired';
    return text;
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.close),
          onPressed: () => context.go('/'),
        ),
      ),
      body: FutureBuilder<(InvitePreview?, List<Member>)>(
        future: _load,
        builder: (context, snap) {
          if (snap.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          final p = snap.data?.$1;
          // A link made for one person already knows who they are. A group
          // link asks, so they take over their spot instead of becoming a
          // second copy of themselves.
          final names = p?.placeholderName == null
              ? snap.data?.$2 ?? const <Member>[]
              : const <Member>[];
          final picked = names.where((m) => m.id == _choice).firstOrNull;
          if (snap.hasError || p == null) {
            return _Message(
              title: snap.hasError
                  ? 'Could not open this invite'
                  : 'This invite has expired',
              body: 'Ask your friend to send you a new link.',
            );
          }
          final people = p.memberCount == 1
              ? '1 person'
              : '${p.memberCount} people';
          return ListView(
            padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
            children: [
              const Align(child: SquaredLogo()),
              const SizedBox(height: 24),
              Text(
                "You're invited to join",
                textAlign: TextAlign.center,
                style: text.titleSmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                p.groupName,
                key: const Key('join-group-name'),
                textAlign: TextAlign.center,
                style: text.headlineMedium,
              ),
              const SizedBox(height: 8),
              Text(
                p.placeholderName == null
                    ? '$people splitting costs'
                    : 'Join as ${p.placeholderName} · $people',
                textAlign: TextAlign.center,
                style: text.bodyMedium?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
              if (names.isNotEmpty) ...[
                const SizedBox(height: 28),
                Text('Which one is you?', style: text.titleMedium),
                const SizedBox(height: 4),
                Text(
                  'Pick your name to take over your place, with everything '
                  'already split.',
                  style: text.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 8),
                RadioGroup<String>(
                  groupValue: _choice,
                  onChanged: (v) => setState(() => _choice = v),
                  child: Column(
                    children: [
                      for (final m in names)
                        RadioListTile<String>(
                          key: Key('claim-${m.id}'),
                          contentPadding: EdgeInsets.zero,
                          value: m.id,
                          title: Text("I'm ${m.name}"),
                        ),
                      const RadioListTile<String>(
                        key: Key('claim-new'),
                        contentPadding: EdgeInsets.zero,
                        value: _newPerson,
                        title: Text("I'm not on the list"),
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 32),
              FilledButton(
                key: const Key('join-group'),
                onPressed: _joining || (names.isNotEmpty && _choice == null)
                    ? null
                    : () => _join(claim: picked?.id),
                child: Text(
                  _joining
                      ? 'Joining…'
                      : picked != null
                      ? 'Join as ${picked.name}'
                      : 'Join group',
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _Message extends StatelessWidget {
  const _Message({required this.title, required this.body});
  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: SoftCard(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(title, style: text.titleMedium, textAlign: TextAlign.center),
              const SizedBox(height: 8),
              Text(body, textAlign: TextAlign.center),
              const SizedBox(height: 16),
              TextButton(
                onPressed: () => context.go('/'),
                child: const Text('Go to squareUp365'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
