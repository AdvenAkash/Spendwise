import 'package:flutter_test/flutter_test.dart';
import 'package:timezone/data/latest.dart' as data;
import 'package:timezone/timezone.dart' as tz;
import 'package:spendwise/features/ledger/domain/book.dart';
import 'package:spendwise/features/analytics/domain/report.dart';

void main() {
  setUpAll(data.initializeTimeZones);
  late Book b;
  setUp(() {
    b = Book(
      const [
        Account(
          id: 'bank',
          name: 'Bank',
          type: AccountType.bank,
          openingBalance: Money(10000, Currency.inr),
        ),
        Account(
          id: 'card',
          name: 'Card',
          type: AccountType.creditCard,
          openingBalance: Money(-2000, Currency.inr),
        ),
      ],
      [],
      Currency.inr,
      'en-IN',
      tz.getLocation('America/New_York'),
      false,
      DateTime.utc(2024, 3),
    );
  });
  final today = DateTime.utc(2024, 3, 11);
  void add(
    DateTime instant,
    int amount, {
    EntryKind kind = EntryKind.expense,
    String category = 'food',
  }) {
    b.postings.add((
      timestamp: instant.millisecondsSinceEpoch,
      kind: kind,
      minor: amount,
      source: 'bank',
      destination: kind == EntryKind.transfer ? 'card' : null,
      category: kind == EntryKind.transfer ? null : category,
    ));
  }

  test(
    'calendar presets use complete prior months and matching elapsed periods',
    () {
      for (final (p, start, days) in [
        (Period.today, today, 1),
        (Period.week, today, 1),
        (Period.month, DateTime.utc(2024, 3), 11),
        (Period.last, DateTime.utc(2024, 2), 29),
        (Period.three, DateTime.utc(2023, 12), 91),
        (Period.six, DateTime.utc(2023, 9), 182),
        (Period.year, DateTime.utc(2024), 71),
      ]) {
        final w = Window.resolve(p, today);
        expect(w.start, start);
        expect(w.days, days);
        expect(w.priorEnd.isAfter(w.start), isFalse);
      }
      final leap = Window.resolve(Period.year, DateTime.utc(2024, 2, 29));
      expect(leap.priorEnd, DateTime.utc(2023, 3));
      expect(
        Window.resolve(Period.month, DateTime.utc(2024, 3, 31)).priorEnd,
        DateTime.utc(2024, 3),
      );
      expect(
        () => Window.resolve(
          Period.custom,
          today,
          first: today,
          last: shift(today, -1),
        ),
        throwsArgumentError,
      );
    },
  );
  test(
    'custom dates span DST, include missing days and exclude next midnight',
    () {
      final w = Window.resolve(
        Period.custom,
        today,
        first: DateTime(2024, 3, 9),
        last: DateTime(2024, 3, 11),
      );
      expect(w.days, 3);
      expect(w.priorStart, DateTime.utc(2024, 3, 6));
      add(b.date(2024, 3, 8, 23, 59), 120);
      add(b.date(2024, 3, 9), 300);
      add(b.date(2024, 3, 11, 23, 59), 101, category: 'bus');
      add(b.date(2024, 3, 12), 500);
      final r = Report.build(b, w, Interval.daily);
      expect(r.buckets.map((p) => p.expenses), [
        BigInt.from(300),
        BigInt.zero,
        BigInt.from(101),
      ]);
      expect(r.rate, 'N/A');
      expect(r.daily, BigInt.from(134));
      expect(r.categories.first, 'food');
      expect(r.difference('food'), BigInt.from(180));
      expect(r.share('food'), '74.8%');
      expect(r.largest, BigInt.from(300));
      expect(r.buckets.last.closing, BigInt.from(7479));
      expect(Report.build(b, w, Interval.weekly).buckets.length, 2);
    },
  );
  test(
    'opening balances, prior activity and repayments affect only appropriate balances',
    () {
      final w = Window.resolve(Period.month, today);
      add(b.date(2024, 2, 20), 500);
      add(b.date(2024, 3, 1), 2000, kind: EntryKind.transfer);
      add(b.date(2024, 3, 2), 4000, kind: EntryKind.income);
      add(b.date(2024, 3, 3), 1000);
      for (final i in Interval.values) {
        final r = Report.build(b, w, i);
        expect(r.net, BigInt.from(3000));
        expect(r.rate, '75%');
        expect(r.buckets.last.closing, BigInt.from(10500));
        expect(
          Report.build(b, w, i, account: 'card').buckets.last.closing,
          BigInt.zero,
        );
        expect(
          Report.build(b, w, i, account: 'bank').buckets.last.closing,
          BigInt.from(10500),
        );
      }
    },
  );
  test('monthly year boundary and totals above signed 64-bit range', () {
    final w = Window.resolve(Period.three, today);
    const max = 9223372036854775807;
    add(b.date(2023, 12, 31), max);
    add(b.date(2024, 2, 29), max);
    final r = Report.build(b, w, Interval.monthly);
    expect(r.buckets.map((p) => p.expenses), [
      BigInt.from(max),
      BigInt.zero,
      BigInt.from(max),
    ]);
    expect(r.expenses, BigInt.from(max) * BigInt.two);
    expect(r.share('food'), '100.0%');
  });
}
