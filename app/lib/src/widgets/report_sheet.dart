import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../app_scope.dart';
import '../config.dart';
import '../data/models.dart';
import '../theme.dart';

/// Asks why [target] is being reported and sends it to squareUp365 support.
/// With [canBlock], also offers to block the person at the same time.
Future<void> showReportSheet(
  BuildContext context,
  ReportTarget target, {
  bool canBlock = false,
}) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  builder: (_) => _ReportSheet(target, canBlock: canBlock),
);

class _ReportSheet extends StatefulWidget {
  const _ReportSheet(this.target, {required this.canBlock});
  final ReportTarget target;
  final bool canBlock;

  @override
  State<_ReportSheet> createState() => _ReportSheetState();
}

class _ReportSheetState extends State<_ReportSheet> {
  final _details = TextEditingController();
  ReportReason? _reason;
  bool _block = false;
  bool _sending = false;
  bool _failed = false;

  @override
  void dispose() {
    _details.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final repo = AppScope.of(context).repository;
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    setState(() {
      _sending = true;
      _failed = false;
    });
    try {
      await repo.report(widget.target, _reason!, details: _details.text.trim());
    } catch (e) {
      debugPrint('Report not sent: $e');
      if (mounted) {
        setState(() {
          _sending = false;
          _failed = true;
        });
      }
      return;
    }
    // The report is in. A block that fails must not make it look unsent.
    var message = 'Report sent. Thanks, we\'ll look into it.';
    final person = widget.target.member;
    if (_block && person != null) {
      try {
        await repo.block(person);
        message = 'Report sent, and ${person.name} is blocked.';
      } catch (e) {
        debugPrint('Block after report failed: $e');
        message = 'Report sent, but ${person.name} could not be blocked.';
      }
    }
    if (mounted) navigator.pop();
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  /// If the report can't be sent from the app, the same thing by email.
  Future<void> _email() async {
    final t = widget.target;
    final body = [
      'Reporting: ${t.kind.name} "${t.name}"',
      'Reason: ${_reason?.label ?? ''}',
      if (_details.text.trim().isNotEmpty) _details.text.trim(),
      'Reference: ${t.groupId} / ${t.id}',
    ].join('\n');
    await launchUrl(
      Uri.parse(
        'mailto:${AppConfig.supportEmail}'
        '?subject=Report&body=${Uri.encodeComponent(body)}',
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final muted = context.sq.mutedInk;
    final t = widget.target;
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
        20,
        0,
        20,
        20 +
            MediaQuery.viewInsetsOf(context).bottom +
            MediaQuery.viewPaddingOf(context).bottom,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(switch (t.kind) {
            ReportKind.person => 'Report ${t.name}',
            ReportKind.expense => 'Report "${t.name}"',
            ReportKind.group => 'Report the group "${t.name}"',
          }, style: text.titleLarge),
          const SizedBox(height: 4),
          Text(
            'What\'s wrong? Your report goes to the squareUp365 team. Nobody in '
            'the group is told.',
            style: text.bodyMedium?.copyWith(color: muted),
          ),
          const SizedBox(height: 8),
          RadioGroup<ReportReason>(
            groupValue: _reason,
            onChanged: (r) => setState(() => _reason = r),
            child: Column(
              children: [
                for (final r in ReportReason.values)
                  RadioListTile<ReportReason>(
                    key: Key('report-${r.name}'),
                    contentPadding: EdgeInsets.zero,
                    visualDensity: VisualDensity.compact,
                    value: r,
                    title: Text(r.label),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          TextField(
            key: const Key('report-details'),
            controller: _details,
            maxLength: 1000,
            minLines: 2,
            maxLines: 5,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(
              hintText: 'Tell us more (optional)',
              counterText: '',
            ),
          ),
          if (widget.canBlock)
            CheckboxListTile(
              key: const Key('report-block'),
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              value: _block,
              onChanged: (v) => setState(() => _block = v ?? false),
              title: Text('Also block ${t.name}'),
            ),
          if (_failed) ...[
            const SizedBox(height: 12),
            Text(
              'Your report could not be sent. Try again, or email it to us.',
              key: const Key('report-failed'),
              style: text.bodyMedium?.copyWith(color: context.sq.owe),
            ),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                key: const Key('report-email'),
                icon: const Icon(Icons.mail_outline_rounded),
                label: const Text('Email ${AppConfig.supportEmail}'),
                onPressed: _email,
              ),
            ),
          ],
          const SizedBox(height: 16),
          FilledButton(
            key: const Key('report-send'),
            onPressed: _reason == null || _sending ? null : _send,
            child: Text(_sending ? 'Sending...' : 'Send report'),
          ),
        ],
      ),
    );
  }
}
