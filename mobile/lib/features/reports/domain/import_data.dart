import 'dart:convert';
import 'dart:typed_data';
import 'package:csv/csv.dart';
import '../../ledger/domain/book.dart';
import 'export_data.dart';

class CsvSource {
  CsvSource(this.columns, this.rows);
  final List<String> columns;
  final List<List<String>> rows;
  static CsvSource parse(Uint8List bytes) {
    final text = utf8
        .decode(bytes)
        .replaceAll('\r\n', '\n')
        .replaceAll('\r', '\n');
    final values = const CsvToListConverter(
      shouldParseNumbers: false,
      eol: '\n',
      allowInvalid: false,
    ).convert<String>(text);
    if (values.length < 2 || values.first.isEmpty) {
      throw const FormatException(
        'Include a header and at least one transaction.',
      );
    }
    return CsvSource(values.first, values.skip(1).toList());
  }

  Map<String, int> autoMap() => {
    for (final h in headers)
      h: columns.indexWhere((s) => s.trim().toLowerCase() == h.toLowerCase()),
  };
}

String fingerprint(LedgerEntry e) => jsonEncode([
  e.occurredAt.millisecondsSinceEpoch,
  e.kind.name,
  e.amount.minor,
  e.accountId,
  e.destinationId,
  e.categoryId,
  e.title.trim().toLowerCase(),
]);

DateTime parseTime(String text, Book book) {
  final m = RegExp(
    r'^(\d{4})-(\d{2})-(\d{2})(?:[T ](\d{2}):(\d{2})(?::(\d{2})(?:\.\d{1,6})?)?(Z|[+-]\d{2}:?\d{2})?)?$',
  ).firstMatch(text);
  if (m == null) {
    throw const FormatException('Use YYYY-MM-DD or an ISO timestamp.');
  }
  int part(int index) => int.parse(m[index] ?? '0');
  final y = part(1),
      month = part(2),
      d = part(3),
      h = part(4),
      minute = part(5);
  final check = DateTime.utc(y, month, d);
  if (y < 1900 ||
      y > 2200 ||
      check.month != month ||
      check.day != d ||
      h > 23 ||
      minute > 59 ||
      part(6) > 59) {
    throw const FormatException('Invalid date or time.');
  }
  if (m[7] != null) {
    final zone = m[7]!.replaceAll(':', '');
    if (zone != 'Z' &&
        (int.parse(zone.substring(1, 3)) > 14 ||
            int.parse(zone.substring(3)) > 59)) {
      throw const FormatException('Invalid UTC offset.');
    }
    return DateTime.parse(text).toUtc();
  }
  final local = book.date(y, month, d, h, minute);
  if (local.hour != h || local.day != d) {
    throw const FormatException('Time does not exist in this zone.');
  }
  return local.toUtc().add(
    Duration(
      seconds: part(6),
      milliseconds: text.contains('.')
          ? DateTime.parse('${text}Z').millisecond
          : 0,
    ),
  );
}

class ImportPreview {
  final entries = <LedgerEntry>[];
  final errors = <String>[];
  int duplicates = 0;
  static ImportPreview build(
    ({
      Book book,
      CsvSource source,
      Map<String, int> mapping,
      List<LedgerEntry> existing,
    })
    job,
  ) {
    final b = job.book, source = job.source;
    final mapped = job.mapping.values.where((i) => i >= 0);
    if (mapped.toSet().length != mapped.length) {
      throw const FormatException('Map each column only once.');
    }
    for (final name in ['Date', 'Type', 'Amount', 'Account']) {
      if ((job.mapping[name] ?? -1) < 0) {
        throw FormatException('Map the $name column.');
      }
    }
    final result = ImportPreview();
    final seen = job.existing.map(fingerprint).toSet();
    final ids = job.existing.map((e) => e.id).toSet();
    for (final (index, row) in source.rows.indexed) {
      if (row.every((s) => s.trim().isEmpty)) continue;
      String get(String key) {
        final i = job.mapping[key] ?? -1;
        return i < 0 ? '' : decodeCell(row[i]).trim();
      }

      try {
        if (row.length != source.columns.length) {
          throw const FormatException('Incorrect column count.');
        }
        final code = get('Currency').toUpperCase();
        if (code.isNotEmpty && code != b.currency.code) {
          throw const FormatException('Currency does not match.');
        }
        final kind = EntryKind.values
            .where((k) => k.name == get('Type').toLowerCase())
            .firstOrNull;
        if (kind == null) {
          throw const FormatException('Use income, expense or transfer.');
        }
        String account(String name) {
          final a = b.accounts
              .where(
                (a) =>
                    !a.archived && a.name.toLowerCase() == name.toLowerCase(),
              )
              .firstOrNull;
          if (a == null) {
            throw const FormatException('Unknown or archived account.');
          }
          return a.id;
        }

        final src = account(get('Account'));
        final dest = kind == EntryKind.transfer
            ? account(get('Destination'))
            : null;
        if (dest == src ||
            kind == EntryKind.transfer && get('Category').isNotEmpty ||
            kind != EntryKind.transfer && get('Destination').isNotEmpty) {
          throw const FormatException('Invalid transfer fields.');
        }
        final category = b.categories
            .where(
              (c) =>
                  !c.archived &&
                  c.kind.name == kind.name &&
                  c.name.toLowerCase() == get('Category').toLowerCase(),
            )
            .firstOrNull;
        if (kind != EntryKind.transfer && category == null) {
          throw const FormatException('Unknown or archived category.');
        }
        final raw = get('Amount');
        if (!RegExp(r'^\d+(?:\.\d+)?$').hasMatch(raw)) {
          throw const FormatException('Invalid amount.');
        }
        final value = Money.parse(raw, b.currency);
        if (value.minor <= 0) {
          throw const FormatException('Amount must be positive.');
        }
        final entry = LedgerEntry(
          id: '',
          accountId: src,
          destinationId: dest,
          categoryId: category?.id,
          kind: kind,
          amount: value,
          occurredAt: parseTime(get('Date'), b),
          title: get('Title'),
          notes: get('Notes'),
          method: get('Method'),
          tags: get(
            'Tags',
          ).split(',').map((v) => v.trim()).where((v) => v.isNotEmpty).toList(),
        );
        final id = get('ID');
        if ((id.isNotEmpty && ids.contains(id)) ||
            !seen.add(fingerprint(entry))) {
          result.duplicates++;
          continue;
        }
        if (id.isNotEmpty) ids.add(id);
        result.entries.add(entry);
      } on FormatException catch (e) {
        result.errors.add(
          'Row ${index + 2} · ${e.source == null ? e.message : 'Invalid amount or date.'}',
        );
      } on ArgumentError {
        result.errors.add(
          'Row ${index + 2} · Check text lengths and transfer accounts.',
        );
      }
    }
    return result;
  }
}
