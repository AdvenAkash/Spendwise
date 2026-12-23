import 'dart:convert';
import 'dart:typed_data';
import 'package:csv/csv.dart';
import 'package:excel/excel.dart' as x;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import '../../ledger/domain/book.dart';
import '../../planning/domain/plans.dart' show isoDay;
import '../domain/export_data.dart';

typedef ExportJob = ({ExportData data, Format format, ByteData? font});
Future<Uint8List> renderFile(ExportJob job) async {
  final data = job.data;
  switch (job.format) {
    case Format.csv:
      final safe = [for (final row in data.history) row.map(safeCell).toList()];
      return Uint8List.fromList(
        utf8.encode('\uFEFF${const ListToCsvConverter().convert(safe)}'),
      );
    case Format.xlsx:
      final file = x.Excel.createExcel();
      file.rename('Sheet1', 'Transactions');
      for (final sheet in <String, Iterable<List<String>>>{
        'Transactions': data.history,
        'Income summary': data.summary(EntryKind.income),
        'Expense summary': data.summary(EntryKind.expense),
        'Category breakdown': data.categories,
        'Monthly summary': data.monthly,
      }.entries) {
        final page = file[sheet.key];
        for (final row in sheet.value) {
          page.appendRow([for (final v in row) x.TextCellValue(safeCell(v))]);
        }
        for (var i = 0; i < sheet.value.first.length; i++) {
          page.setColumnWidth(i, i == 0 ? 30 : 22);
        }
      }
      file.setDefaultSheet('Transactions');
      return Uint8List.fromList(file.encode()!);
    case Format.pdf:
      return _pdf(data, job.font!);
  }
}

Future<Uint8List> _pdf(ExportData data, ByteData fontData) async {
  final doc = pw.Document();
  final font = pw.Font.ttf(fontData);
  final report = data.report;
  const indigo = PdfColor.fromInt(0xff4f46e5);
  const red = PdfColor.fromInt(0xffbe123c);
  const green = PdfColor.fromInt(0xff047857);
  pw.Widget heading(String text) => pw.Padding(
    padding: const pw.EdgeInsets.only(top: 16, bottom: 8),
    child: pw.Text(
      text,
      style: const pw.TextStyle(fontSize: 15, color: indigo),
    ),
  );
  pw.Widget table(List<List<String>> rows) => pw.TableHelper.fromTextArray(
    data: rows,
    border: null,
    cellStyle: const pw.TextStyle(fontSize: 8),
    headerStyle: const pw.TextStyle(color: PdfColors.white, fontSize: 9),
    headerDecoration: const pw.BoxDecoration(color: indigo),
    oddRowDecoration: const pw.BoxDecoration(color: PdfColors.grey100),
    columnWidths: {
      for (int i = 0; i < rows.first.length; i++)
        i: const pw.FlexColumnWidth(1),
    },
  );
  pw.Widget bar(String label, BigInt n, BigInt max, PdfColor color) {
    final width = max == BigInt.zero
        ? 0.0
        : ((n * BigInt.from(180)) ~/ max).toDouble();
    return pw.Padding(
      padding: const pw.EdgeInsets.symmetric(vertical: 3),
      child: pw.Row(
        children: [
          pw.SizedBox(
            width: 140,
            child: pw.Text(label, style: const pw.TextStyle(fontSize: 9)),
          ),
          pw.SizedBox(
            width: 190,
            child: pw.Align(
              alignment: pw.Alignment.centerLeft,
              child: pw.Container(width: width, height: 9, color: color),
            ),
          ),
          pw.Expanded(
            child: pw.Text(
              data.amount(n),
              style: const pw.TextStyle(fontSize: 9),
            ),
          ),
        ],
      ),
    );
  }

  final max = report.income > report.expenses ? report.income : report.expenses;
  doc.addPage(
    pw.MultiPage(
      maxPages: data.entries.length + 1000,
      theme: pw.ThemeData.withFont(base: font, bold: font),
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.all(32),
      header: (_) => pw.Text(
        'Spendwise   /   ${data.currency}   /   ${data.dates}',
        style: const pw.TextStyle(color: indigo, fontSize: 11),
      ),
      footer: (ctx) => pw.Text(
        'Generated ${isoDay(data.book.local(DateTime.now()))}    •    ${ctx.pageNumber} / ${ctx.pagesCount}',
        style: const pw.TextStyle(fontSize: 8),
      ),
      build: (_) => [
        heading('Financial overview'),
        pw.Text(
          'Net cash flow  ${data.amount(report.net)}    •    Savings rate  ${report.rate}',
        ),
        bar('Income', report.income, max, green),
        bar('Expenses', report.expenses, max, red),
        heading('Spending by category'),
        for (final id in report.categories.where(report.current.containsKey))
          bar(
            '${data.category(id)}  ${report.share(id)}',
            report.amount(id),
            report.expenses,
            indigo,
          ),
        heading('Monthly summary'),
        table(data.monthly),
        heading('Transactions · ${data.book.zone.name}'),
        table([
          ['Date', 'Account', 'Type', 'Title / category', 'Amount'],
          for (final e in data.entries)
            [
              isoDay(data.book.local(e.occurredAt)),
              data.book.accountName(e.accountId) +
                  (e.destinationId == null
                      ? ''
                      : ' → ${data.book.accountName(e.destinationId)}'),
              e.kind.name,
              e.title.isEmpty ? data.category(e.categoryId) : e.title,
              decimal(BigInt.from(e.amount.minor), data.book.currency),
            ],
        ]),
      ],
    ),
  );
  return doc.save();
}
