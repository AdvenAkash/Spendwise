import '../../ledger/domain/book.dart';

enum Period {
  today('Today'),
  week('This week'),
  month('This month'),
  last('Last month'),
  three('Last three months'),
  six('Last six months'),
  year('This year'),
  custom('Custom range');

  const Period(this.label);
  final String label;
}

enum Interval { daily, weekly, monthly }

// UTC dates here represent calendar labels only. Convert to real instants
// through the profile zone before comparing any transaction timestamp.
DateTime civil(DateTime d) => DateTime.utc(d.year, d.month, d.day);
DateTime shift(DateTime d, int days) =>
    DateTime.utc(d.year, d.month, d.day + days);

class Window {
  Window(this.start, this.end, this.priorStart, this.priorEnd) {
    if (!end.isAfter(start) || !priorEnd.isAfter(priorStart)) {
      throw ArgumentError('Invalid date range');
    }
  }
  final DateTime start, end, priorStart, priorEnd;
  int get days => end.difference(start).inDays;
  DateTime get last => shift(end, -1);
  factory Window.resolve(
    Period period,
    DateTime today, {
    DateTime? first,
    DateTime? last,
  }) {
    final day = civil(today), tomorrow = shift(day, 1);
    final y = day.year, m = day.month;
    switch (period) {
      case Period.today:
        return Window(day, tomorrow, shift(day, -1), day);
      case Period.week:
        final monday = shift(day, 1 - day.weekday);
        return Window(monday, tomorrow, shift(monday, -7), shift(tomorrow, -7));
      case Period.month:
        final start = DateTime.utc(y, m);
        final prior = DateTime.utc(y, m - 1);
        final stop = shift(prior, day.day);
        return Window(
          start,
          tomorrow,
          prior,
          stop.isAfter(start) ? start : stop,
        );
      case Period.last:
      case Period.three:
      case Period.six:
        final n = period == Period.last
            ? 1
            : period == Period.three
            ? 3
            : 6;
        return Window(
          DateTime.utc(y, m - n),
          DateTime.utc(y, m),
          DateTime.utc(y, m - 2 * n),
          DateTime.utc(y, m - n),
        );
      case Period.year:
        final end = DateTime.utc(y - 1, m, day.day);
        return Window(
          DateTime.utc(y),
          tomorrow,
          DateTime.utc(y - 1),
          end.month == m ? shift(end, 1) : end,
        );
      case Period.custom:
        if (first == null || last == null) {
          throw ArgumentError('Select both dates');
        }
        final start = civil(first), stop = shift(last, 1);
        return Window(
          start,
          stop,
          shift(start, -stop.difference(start).inDays),
          start,
        );
    }
  }
  DateTime instant(Book book, DateTime d) => book.date(d.year, d.month, d.day);
  HistoryQuery details(Book book, String id, int limit) => HistoryQuery(
    kind: EntryKind.expense,
    category: id,
    start: instant(book, start),
    end: instant(book, end),
    limit: limit,
  );
}

class Bucket {
  Bucket(this.start, this.last);
  final DateTime start, last;
  BigInt income = BigInt.zero,
      expenses = BigInt.zero,
      change = BigInt.zero,
      closing = BigInt.zero;
  BigInt get savings => income - expenses;
}

class Report {
  Report(this.window, this.interval);
  final Window window;
  final Interval interval;
  final buckets = <Bucket>[];
  final current = <String, BigInt>{}, previous = <String, BigInt>{};
  BigInt income = BigInt.zero, expenses = BigInt.zero, largest = BigInt.zero;
  BigInt get net => income - expenses;
  String get rate => savingsRate(income, expenses);
  BigInt get daily =>
      (expenses + BigInt.from(window.days ~/ 2)) ~/ BigInt.from(window.days);
  BigInt amount(String id) => current[id] ?? BigInt.zero;
  BigInt difference(String id) => amount(id) - (previous[id] ?? BigInt.zero);
  String share(String id) {
    if (expenses == BigInt.zero) return '0%';
    final tenths =
        (amount(id) * BigInt.from(1000) + expenses ~/ BigInt.two) ~/ expenses;
    return '${tenths ~/ BigInt.from(10)}.${tenths.remainder(BigInt.from(10))}%';
  }

  late final categories = {...current.keys, ...previous.keys}.toList()
    ..sort((a, b) {
      final order = amount(b).compareTo(amount(a));
      return order == 0 ? a.compareTo(b) : order;
    });

  static Report build(
    Book book,
    Window window,
    Interval interval, {
    String? account,
  }) {
    final report = Report(window, interval);
    final start = window.start;
    final from = window.instant(book, start).millisecondsSinceEpoch;
    final to = window.instant(book, window.end).millisecondsSinceEpoch;
    final prior = window
        .instant(book, window.priorStart)
        .millisecondsSinceEpoch;
    final priorEnd = window
        .instant(book, window.priorEnd)
        .millisecondsSinceEpoch;
    var balance = book.accounts
        .where((a) => account == null || account == a.id)
        .fold(BigInt.zero, (v, a) => v + BigInt.from(a.openingBalance.minor));
    for (var d = start; d.isBefore(window.end);) {
      final next = switch (interval) {
        Interval.daily => shift(d, 1),
        Interval.weekly => shift(d, 8 - d.weekday),
        Interval.monthly => DateTime.utc(d.year, d.month + 1),
      };
      report.buckets.add(
        Bucket(d, next.isAfter(window.end) ? window.last : shift(next, -1)),
      );
      d = next;
    }
    for (final p in book.postings) {
      if (p.timestamp >= to) continue;
      final n = BigInt.from(p.minor);
      final id = p.category ?? '';
      var delta = BigInt.zero;
      if (account == null || p.source == account) {
        delta = p.kind == EntryKind.income ? n : -n;
      }
      if (p.destination != null &&
          (account == null || account == p.destination)) {
        delta += n;
      }
      if (p.timestamp < from) {
        balance += delta;
        if (p.timestamp >= prior &&
            p.timestamp < priorEnd &&
            p.kind == EntryKind.expense) {
          report.previous[id] = (report.previous[id] ?? BigInt.zero) + n;
        }
        continue;
      }
      final d = civil(
        book.local(
          DateTime.fromMillisecondsSinceEpoch(p.timestamp, isUtc: true),
        ),
      );
      final days = d.difference(start).inDays;
      final index = switch (interval) {
        Interval.daily => days,
        Interval.weekly => (days + start.weekday - 1) ~/ 7,
        Interval.monthly => (d.year - start.year) * 12 + d.month - start.month,
      };
      final bucket = report.buckets[index];
      bucket.change += delta;
      if (p.kind == EntryKind.income) {
        bucket.income += n;
        report.income += n;
      } else if (p.kind == EntryKind.expense) {
        bucket.expenses += n;
        report.expenses += n;
        report.current[id] = report.amount(id) + n;
        if (n > report.largest) report.largest = n;
      }
    }
    for (final bucket in report.buckets) {
      balance += bucket.change;
      bucket.closing = balance;
    }
    return report;
  }
}
