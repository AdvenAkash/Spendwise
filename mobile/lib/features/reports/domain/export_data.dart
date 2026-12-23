import '../../ledger/domain/book.dart';
import '../../analytics/domain/report.dart';
import '../../planning/domain/plans.dart' show isoDay;

enum Format {
  csv('text/csv'),
  xlsx('application/vnd.openxmlformats-officedocument.spreadsheetml.sheet'),
  pdf('application/pdf');

  const Format(this.mime);
  final String mime;
}

const headers = [
  'Date',
  'Type',
  'Amount',
  'Currency',
  'Account',
  'Destination',
  'Category',
  'Title',
  'Notes',
  'Method',
  'Tags',
  'ID',
];
String safeCell(String s) =>
    RegExp(r"^[\s\uFEFF]*[=+@\-\t\r\n]").hasMatch(s) || s.startsWith("'")
    ? "'$s"
    : s;
String decodeCell(String s) =>
    s.startsWith("'") && safeCell(s.substring(1)) == s ? s.substring(1) : s;

class ExportData {
  ExportData(this.book, this.entries, this.window) {
    final copy = Book(
      book.accounts,
      book.categories,
      book.currency,
      book.locale,
      book.zone,
      false,
      book.month,
    );
    for (final e in entries) {
      if (e.amount.currency != book.currency) {
        throw const FormatException('Select one currency.');
      }
      copy.postings.add((
        timestamp: e.occurredAt.millisecondsSinceEpoch,
        kind: e.kind,
        minor: e.amount.minor,
        source: e.accountId,
        destination: e.destinationId,
        category: e.categoryId,
      ));
    }
    report = Report.build(copy, window, Interval.monthly);
  }
  final Book book;
  final List<LedgerEntry> entries;
  final Window window;
  late final Report report;
  String get dates => '${isoDay(window.start)} to ${isoDay(window.last)}';
  String get currency => book.currency.code;
  String amount(BigInt n) => decimal(n, book.currency);
  String category(String? id) => book.category(id)?.name ?? '';
  String get name =>
      'Spendwise-${isoDay(window.start)}-${isoDay(window.last)}-$currency';
  Iterable<List<String>> get history sync* {
    yield headers;
    for (final e in entries) {
      yield [
        e.occurredAt.toUtc().toIso8601String(),
        e.kind.name,
        decimal(BigInt.from(e.amount.minor), book.currency),
        currency,
        book.accountName(e.accountId),
        e.destinationId == null ? '' : book.accountName(e.destinationId),
        category(e.categoryId),
        e.title,
        e.notes,
        e.method,
        e.tags.join(','),
        e.id,
      ];
    }
  }

  List<List<String>> summary(EntryKind kind) {
    final totals = <String, BigInt>{};
    for (final e in entries.where((e) => e.kind == kind)) {
      final id = e.categoryId ?? '';
      totals[id] = (totals[id] ?? BigInt.zero) + BigInt.from(e.amount.minor);
    }
    return [
      ['Category', currency],
      for (final e in totals.entries) [category(e.key), amount(e.value)],
      [
        'Total',
        amount(kind == EntryKind.income ? report.income : report.expenses),
      ],
    ];
  }

  List<List<String>> get categories => [
    ['Spending category', currency, 'Share'],
    for (final id in report.categories.where(report.current.containsKey))
      [category(id), amount(report.amount(id)), report.share(id)],
  ];
  List<List<String>> get monthly => [
    ['Month', 'Income ($currency)', 'Expenses ($currency)', 'Net ($currency)'],
    for (final m in report.buckets)
      [
        isoDay(m.start).substring(0, 7),
        amount(m.income),
        amount(m.expenses),
        amount(m.savings),
      ],
  ];
}
