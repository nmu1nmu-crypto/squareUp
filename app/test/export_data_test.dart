import 'package:excel/excel.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:squared/src/data/demo_repository.dart';
import 'package:squared/src/export/export_data.dart';

void main() {
  test('CSV has every expense and payment, with exact amounts', () async {
    final groups = await DemoRepository().loadAllGroups();
    final data = ExportData(groups, now: DateTime(2026, 12, 20));
    final csv = data.toCsv();
    final lines = csv.trim().split('\r\n');

    expect(data.baseName, 'squareUp365-export-2026-12-20');
    expect(csv.startsWith('\uFEFFType,Group,Date,Description'), isTrue);
    final expenses = groups.fold<int>(0, (n, g) => n + g.expenses.length);
    final payments = groups.fold<int>(0, (n, g) => n + g.payments.length);
    expect(expenses, greaterThan(0));
    expect(lines.length, 1 + expenses + payments);
    expect(lines.where((l) => l.startsWith('Expense,')).length, expenses);

    // Each expense's amount is written as a plain decimal number.
    final first = groups.first.expenses.first;
    expect(
      data.expenseRows.any(
        (r) =>
            r[2] == first.description &&
            r[5].toString() == first.amount.toDecimalString(),
      ),
      isTrue,
    );
  });

  test('An empty export still has the header row', () {
    final data = ExportData(const []);
    expect(data.toCsv(), contains('Type,Group'));
  });

  test('Excel workbook has Expenses, Payments and Groups sheets', () async {
    final groups = await DemoRepository().loadAllGroups();
    final book = Excel.decodeBytes(ExportData(groups).toXlsx());
    expect(book.tables.keys, containsAll(['Expenses', 'Payments', 'Groups']));
    expect(book.tables.keys, isNot(contains('Sheet1')));
    final sheet = book.tables['Expenses']!;
    expect(sheet.rows.first.first?.value.toString(), 'Group');
    final count = groups.fold<int>(0, (n, g) => n + g.expenses.length);
    expect(sheet.maxRows, 1 + count);
    expect(book.tables['Groups']!.maxRows, 1 + groups.length);
  });
}
