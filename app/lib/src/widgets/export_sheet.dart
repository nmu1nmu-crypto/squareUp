import 'package:material_ui/material_ui.dart';

import '../app_scope.dart';
import '../export/export_data.dart';
import '../export/save_file.dart';
import '../theme.dart';

enum ExportFormat {
  excel(
    'Excel spreadsheet',
    'Expenses, payments and groups on separate sheets',
    'xlsx',
    'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
  ),
  csv(
    'CSV file',
    'One table, opens in Excel, Numbers or Google Sheets',
    'csv',
    'text/csv',
  );

  const ExportFormat(this.title, this.subtitle, this.extension, this.mimeType);
  final String title;
  final String subtitle;
  final String extension;
  final String mimeType;
}

/// "Download your data": every group, expense and payment as a file.
Future<void> showExportSheet(BuildContext context) => showModalBottomSheet(
  context: context,
  showDragHandle: true,
  builder: (context) => const _ExportSheet(),
);

class _ExportSheet extends StatefulWidget {
  const _ExportSheet();

  @override
  State<_ExportSheet> createState() => _ExportSheetState();
}

class _ExportSheetState extends State<_ExportSheet> {
  ExportFormat? _busy;

  Future<void> _export(ExportFormat format) async {
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    final box = context.findRenderObject() as RenderBox?;
    setState(() => _busy = format);
    try {
      final groups = await AppScope.of(context).repository.loadAllGroups();
      final data = ExportData(groups);
      final bytes = format == ExportFormat.excel
          ? data.toXlsx()
          : data.toCsvBytes();
      await saveFile(
        bytes,
        name: '${data.baseName}.${format.extension}',
        mimeType: format.mimeType,
        origin: box == null ? null : box.localToGlobal(Offset.zero) & box.size,
      );
      navigator.pop();
    } catch (_) {
      if (mounted) setState(() => _busy = null);
      messenger.showSnackBar(
        const SnackBar(content: Text("Couldn't make the file. Try again.")),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 0, 8, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
              child: Text(
                'Download your data',
                style: Theme.of(context).textTheme.titleLarge,
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Text(
                'Every group, expense and payment you can see, in the '
                'currency each was added in.',
                style: TextStyle(color: context.sq.mutedInk),
              ),
            ),
            for (final f in ExportFormat.values)
              ListTile(
                key: Key('export-${f.extension}'),
                leading: Icon(
                  f == ExportFormat.excel
                      ? Icons.table_chart_outlined
                      : Icons.description_outlined,
                  color: context.sq.green,
                ),
                title: Text(f.title),
                subtitle: Text(f.subtitle),
                trailing: _busy == f
                    ? const SizedBox.square(
                        dimension: 22,
                        child: CircularProgressIndicator(strokeWidth: 2.5),
                      )
                    : const Icon(Icons.download_rounded),
                onTap: _busy == null ? () => _export(f) : null,
              ),
          ],
        ),
      ),
    );
  }
}
