import 'dart:convert';
import 'dart:typed_data';

import 'package:excel/excel.dart';
import 'package:squared_core/squared_core.dart';

import '../data/models.dart';

/// Every group, expense and payment the person can see, as a spreadsheet.
/// Amounts are in each expense's own currency, exactly as entered.
class ExportData {
  ExportData(List<GroupDetail> groups, {DateTime? now})
    : groups = [...groups]
        ..sort(
          (a, b) => a.summary.name.toLowerCase().compareTo(
            b.summary.name.toLowerCase(),
          ),
        ),
      now = now ?? DateTime.now();

  final List<GroupDetail> groups;
  final DateTime now;

  /// e.g. squareUp365-export-2026-12-20
  String get baseName => 'squareUp365-export-${_date(now)}';

  static const expenseHeader = [
    'Group',
    'Date',
    'Description',
    'Category',
    'Currency',
    'Amount',
    'Paid by',
    'Split between',
    'Your share',
    'Notes',
  ];

  static const paymentHeader = [
    'Group',
    'Date',
    'From',
    'To',
    'Currency',
    'Amount',
  ];

  static const groupHeader = [
    'Group',
    'Type',
    'Members',
    'Created',
    'Expenses',
    'Your balance',
    'Archived',
  ];

  List<List<Object>> get expenseRows => [
    for (final g in groups)
      for (final e in [...g.expenses]..sort((a, b) => a.date.compareTo(b.date)))
        [
          g.summary.name,
          _date(e.date),
          e.description,
          categoryById(e.categoryId).name,
          e.amount.currency,
          _number(e.amount.minor, e.amount.currency),
          _people(g, e.paidMinor, e.amount.currency, fallback: e.paidBy),
          _people(g, e.owedMinor, e.amount.currency),
          _number(e.myCost, e.amount.currency),
          e.notes ?? '',
        ],
  ];

  List<List<Object>> get paymentRows => [
    for (final g in groups)
      for (final p in [...g.payments]..sort((a, b) => a.date.compareTo(b.date)))
        [
          g.summary.name,
          _date(p.date),
          _name(p.from),
          _name(p.to),
          p.amount.currency,
          _number(p.amount.minor, p.amount.currency),
        ],
  ];

  List<List<Object>> get groupRows => [
    for (final g in groups)
      [
        g.summary.name,
        g.summary.kind.label,
        g.members.map(_name).join(', '),
        _date(g.summary.createdAt),
        g.expenses.length,
        _myBalance(g),
        g.summary.archived ? 'Yes' : 'No',
      ],
  ];

  /// One CSV with every expense and payment, for any spreadsheet app.
  /// Payments use the same columns: "Paid by" is who paid, "Split between"
  /// who received it.
  String toCsv() {
    final rows = <List<Object>>[
      ['Type', ...expenseHeader],
      for (final r in expenseRows) ['Expense', ...r],
      for (final p in paymentRows)
        // Group, Date, Description, Category, Currency, Amount, Paid by,
        // Split between, Your share, Notes
        [
          'Payment',
          p[0],
          p[1],
          '${p[2]} paid ${p[3]}',
          'Payment',
          p[4],
          p[5],
          p[2],
          p[3],
          '',
          '',
        ],
    ];
    // A byte-order mark so Excel opens £ and € correctly.
    return '\uFEFF${rows.map((r) => r.map(_csvCell).join(',')).join('\r\n')}\r\n';
  }

  Uint8List toCsvBytes() => Uint8List.fromList(utf8.encode(toCsv()));

  /// An Excel workbook with Expenses, Payments and Groups sheets.
  Uint8List toXlsx() {
    final book = Excel.createExcel();
    final defaultSheet = book.getDefaultSheet();
    _sheet(book, 'Expenses', expenseHeader, expenseRows);
    _sheet(book, 'Payments', paymentHeader, paymentRows);
    _sheet(book, 'Groups', groupHeader, groupRows);
    if (defaultSheet != null) book.delete(defaultSheet);
    book.setDefaultSheet('Expenses');
    return Uint8List.fromList(book.encode()!);
  }

  static void _sheet(
    Excel book,
    String name,
    List<String> header,
    List<List<Object>> rows,
  ) {
    final sheet = book[name];
    final bold = CellStyle(bold: true);
    sheet.appendRow([for (final h in header) TextCellValue(h)]);
    for (var c = 0; c < header.length; c++) {
      sheet
              .cell(CellIndex.indexByColumnRow(columnIndex: c, rowIndex: 0))
              .cellStyle =
          bold;
    }
    for (final r in rows) {
      sheet.appendRow([
        for (final v in r)
          switch (v) {
            final int i => IntCellValue(i),
            final ExportAmount a => a.cell,
            _ => TextCellValue('$v'),
          },
      ]);
    }
    for (var c = 0; c < header.length; c++) {
      sheet.setColumnAutoFit(c);
    }
  }

  String _myBalance(GroupDetail g) {
    final me = g.summary.myMemberId;
    if (me == null) return '';
    final parts = [
      for (final e in g.balances.entries)
        if ((e.value[me] ?? 0) != 0)
          (e.value[me]! > 0 ? "You're owed " : 'You owe ') +
              Money(e.value[me]!.abs(), e.key).format(),
    ];
    return parts.isEmpty ? 'Settled' : parts.join(', ');
  }

  static String _name(Member m) => m.isMe ? '${m.name} (you)' : m.name;

  /// "Sam 20.00, Priya 10.00" from minor units by member id.
  static String _people(
    GroupDetail g,
    Map<String, int> byMember,
    String currency, {
    String fallback = '',
  }) {
    if (byMember.isEmpty) return fallback;
    final names = {for (final m in g.members) m.id: m.name};
    return [
      for (final e in byMember.entries)
        if (e.value != 0)
          '${names[e.key] ?? 'Someone'} '
              '${Money(e.value, currency).toDecimalString()}',
    ].join(', ');
  }

  static ExportAmount _number(int minor, String currency) =>
      ExportAmount(Money(minor, currency));

  static String _date(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-'
      '${d.month.toString().padLeft(2, '0')}-'
      '${d.day.toString().padLeft(2, '0')}';

  static String _csvCell(Object v) {
    var s = '$v';
    // Stop spreadsheet apps running text that starts like a formula.
    if (s.isNotEmpty && '=+-@\t\r'.contains(s[0]) && v is String) s = "'$s";
    if (s.contains(RegExp(r'[",\r\n]'))) s = '"${s.replaceAll('"', '""')}"';
    return s;
  }
}

/// A money amount in an export: "12.50" in CSV, a number cell in Excel.
class ExportAmount {
  const ExportAmount(this.money);
  final Money money;

  CellValue get cell => currencyExponent(money.currency) == 0
      ? IntCellValue(money.minor)
      : DoubleCellValue(double.parse(money.toDecimalString()));

  @override
  String toString() => money.toDecimalString();
}
