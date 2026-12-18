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
  Future<InvitePreview?>? _preview;
  bool _joining = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _preview ??= AppScope.of(context).repository.previewInvite(widget.token);
  }

  Future<void> _join() async {
    setState(() => _joining = true);
    try {
      final groupId = await AppScope.of(context).repository
          .acceptInvite(widget.token);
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
      body: FutureBuilder<InvitePreview?>(
        future: _preview,
        builder: (context, snap) {
          if (snap.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          final p = snap.data;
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
              const SizedBox(height: 32),
              FilledButton(
                key: const Key('join-group'),
                onPressed: _joining ? null : _join,
                child: Text(_joining ? 'Joining…' : 'Join group'),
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
                child: const Text('Go to squareUp'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
