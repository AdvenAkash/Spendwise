import 'package:spendwise/features/analytics/domain/report.dart';
import 'package:spendwise/features/transactions/domain/calculator.dart';
import 'package:spendwise/features/security/backup.dart' as backups;
import 'dart:io';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:timezone/data/latest.dart' as tz;
import 'package:timezone/timezone.dart' show getLocation;
import 'package:spendwise/core/database/database.dart' as sql;
import 'package:spendwise/features/ledger/domain/book.dart';
import 'package:spendwise/features/ledger/data/local_ledger.dart';
import 'package:spendwise/features/dashboard/presentation/summary_widget.dart';
import 'package:spendwise/features/settings/presentation/personalization.dart';

void main() {
  setUpAll(tz.initializeTimeZones);
  test(
    'calculator keeps exact fractions until the final currency rounding',
    () {
      expect(calculateAmount('0.1+0.2', Currency.inr).minor, 30);
      expect(calculateAmount('2+3×4−5÷2', Currency.inr).minor, 1150);
      expect(calculateAmount('1÷3×3', Currency.kwd).minor, 1000);
      expect(calculateAmount('5/2', Currency.jpy).minor, 3);
      expect(
        calculateAmount('90071992547409.91+0.01', Currency.usd).minor,
        9007199254740992,
      );
      for (final bad in [
        '1/0',
        '2+',
        '3-3',
        '0',
        '1.1.2',
        '9223372036854775808',
      ]) {
        expect(() => calculateAmount(bad, Currency.inr), throwsFormatException);
      }
    },
  );
  setUpAll(() => initializeDateFormatting());
  test('widget shares only opted-in formatted monthly totals', () {
    Book sample(bool hidden) =>
        Book(
            [],
            [],
            Currency.inr,
            'en',
            getLocation('Asia/Kolkata'),
            hidden,
            DateTime(2027, 12),
          )
          ..income = BigInt.parse('123456789123456789123')
          ..expense = BigInt.from(4123);
    const enabled = DisplayPreferences(
      accent: Accent.teal,
      options: {DisplayOption.widgetAmounts},
    );
    final book = sample(false);
    final public = summarySnapshot(book, enabled);
    expect(public['income'], book.format(book.income));
    expect(public['expense'], book.format(book.expense));
    expect(public['month'], 'Dec 2027');
    expect(
      public['expires'],
      DateTime.utc(2027, 12, 31, 18, 30).millisecondsSinceEpoch,
    );
    expect(public['accent'], Accent.teal.banner);
    for (final masked in [
      summarySnapshot(null, enabled),
      summarySnapshot(book, const DisplayPreferences()),
      summarySnapshot(sample(true), enabled),
    ]) {
      expect(masked.containsKey('income'), isFalse);
      expect(masked.containsKey('expense'), isFalse);
    }
  });
  for (final version in [1, 2, 3, 4, 5, 6, 7]) {
    test(
      'v$version upgrade keeps local owner, theme and account balances',
      () async {
        final dir = await Directory.systemTemp.createTemp('spendwise_upgrade');
        addTearDown(() => dir.delete(recursive: true));
        final file = File('${dir.path}/upgrade.sqlite');
        final original = sql.AppDatabase(NativeDatabase(file));
        await LocalLedger(original).account(
          const Account(
            id: '',
            name: 'Wallet',
            type: AccountType.wallet,
            openingBalance: Money(1200, Currency.inr),
          ),
        );
        final owner = (await original.select(original.profiles).getSingle()).id;
        await original.customStatement("UPDATE preferences SET theme='dark'");
        if (version == 1) {
          await original.customStatement('DELETE FROM categories');
        } else {
          final repo = LocalLedger(original);
          final b = await repo.watch(null).first;
          await repo.save(
            LedgerEntry(
              id: '',
              accountId: b.accounts.single.id,
              categoryId: b.categories
                  .firstWhere((c) => c.kind == CategoryKind.expense)
                  .id,
              amount: const Money(200, Currency.inr),
              kind: EntryKind.expense,
              occurredAt: DateTime.now(),
              tags: const ['old'],
            ),
          );
          await repo.hide(true);
        }
        await original.customStatement('DROP TABLE finance_items');
        if (version < 7) {
          await original.customStatement('DROP TABLE rule_details');
          await original.customStatement('DROP TABLE savings_goals');
        }
        if (version < 6) {
          await original.customStatement('DROP TABLE entry_templates');
          await original.customStatement('DROP TABLE favourite_categories');
        }
        if (version < 5) {
          await original.customStatement('DROP TABLE expense_reminders');
        }
        if (version < 4) {
          for (final t
              in await original
                  .customSelect(
                    "SELECT name FROM sqlite_master WHERE type='trigger' AND name LIKE 'queue_%'",
                  )
                  .get()) {
            await original.customStatement("DROP TRIGGER ${t.data['name']}");
          }
          for (final table in ['sync_state', 'sync_queue', 'sync_versions']) {
            await original.customStatement('DROP TABLE $table');
          }
        }
        if (version < 3) {
          await original.customStatement('DROP TABLE budget_receipts');
          await original.customStatement(
            'ALTER TABLE budgets DROP COLUMN thresholds',
          );
          await original.customStatement(
            'ALTER TABLE recurring_rules DROP COLUMN reminder',
          );
        }
        if (version == 1) {
          await original.customStatement('DROP TABLE entry_tags');
          await original.customStatement('DROP TABLE privacy');
        }
        await original.customStatement('PRAGMA user_version=$version');
        await original.close();
        final upgraded = sql.AppDatabase(NativeDatabase(file));
        addTearDown(upgraded.close);
        final snapshot = await LocalLedger(upgraded).watch(null).first;
        expect(await upgraded.select(upgraded.expenseReminders).get(), isEmpty);
        expect(snapshot.total, BigInt.from(version == 1 ? 1200 : 1000));
        if (version >= 2) {
          expect(snapshot.hidden, isTrue);
          expect(
            (await LocalLedger(
              upgraded,
            ).history(const HistoryQuery()).first).single.tags,
            ['old'],
          );
        }
        expect(snapshot.categories, hasLength(31));
        expect(
          (await upgraded.select(upgraded.preferences).getSingle()).theme,
          'dark',
        );
        expect(
          (await upgraded.select(upgraded.profiles).getSingle()).id,
          owner,
        );
      },
    );
  }
  group('offline ledger', () {
    late sql.AppDatabase db;
    late LocalLedger ledger;
    late Book book;
    late String bank, card, food, pay;
    Future<Book> read() => ledger.watch(DateTime(2024, 2)).first;
    setUp(() async {
      db = sql.AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      ledger = LocalLedger(db);
      for (final name in ['Bank', 'Card']) {
        await ledger.account(
          Account(
            id: '',
            name: name,
            type: name == 'Card' ? AccountType.creditCard : AccountType.bank,
            openingBalance: Money(name == 'Bank' ? 10000 : -2000, Currency.inr),
          ),
        );
      }
      book = await read();
      bank = book.accounts.firstWhere((a) => a.name == 'Bank').id;
      card = book.accounts.firstWhere((a) => a.name == 'Card').id;
      food = book.categories.firstWhere((c) => c.name == 'Food and Dining').id;
      pay = book.categories.firstWhere((c) => c.name == 'Salary').id;
    });
    LedgerEntry entry(
      EntryKind kind,
      int n, {
      DateTime? date,
      LedgerEntry? edit,
    }) => LedgerEntry(
      id: edit?.id ?? '',
      version: edit?.version ?? 0,
      accountId: bank,
      amount: Money(n, Currency.inr),
      kind: kind,
      occurredAt: date ?? book.date(2024, 2, 29, 23, 59),
      destinationId: kind == EntryKind.transfer ? card : null,
      categoryId: kind == EntryKind.transfer
          ? null
          : kind == EntryKind.income
          ? pay
          : food,
      title: 'Lunch',
      notes: 'Meet up',
      tags: ['Work', 'work'],
    );
    test(
      'template snapshots and favourites survive encrypted restore without posting',
      () async {
        await ledger.favourite(food, true);
        expect((await read()).favourites, contains(food));
        await ledger.saveTemplate('Lunch', entry(EntryKind.expense, 1299));
        await ledger.saveTemplate('Pay card', entry(EntryKind.transfer, 2000));
        await expectLater(
          ledger.saveTemplate(' lunch ', entry(EntryKind.income, 5)),
          throwsFormatException,
        );
        expect((await read()).total, BigInt.from(8000));
        final backup = await backups.seal(await backups.snapshot(db));
        final other = sql.AppDatabase(NativeDatabase.memory());
        addTearDown(other.close);
        await backups.restore(
          other,
          await backups.unseal((backup.bytes, backup.key)),
        );
        final restored = LocalLedger(other);
        final entries = await restored.templates();
        expect((await restored.watch(null).first).favourites, contains(food));
        expect(entries.first.entry.amount.minor, 1299);
        expect(entries.last.entry.destinationId, card);
        expect(entries.first.entry.tags, ['Work', 'work']);
        await restored.removeTemplate(entries.first.id);
        expect(await restored.templates(), hasLength(1));
        await ledger.favourite(food, false);
        expect((await read()).favourites, isEmpty);
      },
    );
    test(
      'calendar uses local days and search matches terms across fields',
      () async {
        await ledger.save(entry(EntryKind.transfer, 120));
        await ledger.save(
          entry(EntryKind.expense, 105, date: book.date(2024, 3, 1)),
        );
        expect(await ledger.activeDays(book, DateTime(2024, 2)).first, {29});
        expect(await ledger.activeDays(book, DateTime(2024, 3)).first, {1});
        final hits = await ledger
            .history(const HistoryQuery(search: 'card WORK bank'))
            .first;
        expect(hits.single.kind, EntryKind.transfer);
        await ledger.deleted(hits.single.id, hits.single.version, true);
        expect(await ledger.activeDays(book, DateTime(2024, 2)).first, isEmpty);
      },
    );
    test(
      'defaults, liability repayment, leap day and previous month comparison',
      () async {
        expect(book.categories, hasLength(31));
        expect(book.rate, 'N/A');
        expect(book.total, BigInt.from(8000));
        await ledger.save(entry(EntryKind.transfer, 2000));
        await ledger.save(entry(EntryKind.income, 5000));
        await ledger.save(entry(EntryKind.expense, 1250));
        await ledger.save(
          entry(EntryKind.expense, 200, date: book.date(2024, 3, 1)),
        );
        book = await read();
        expect(book.balances[card], BigInt.zero);
        expect(book.total, BigInt.from(11550));
        expect(book.savings, BigInt.from(3750));
        expect(book.rate, '75%');
        final march = await ledger.watch(DateTime(2024, 3)).first;
        expect(march.previousExpense, BigInt.from(1250));
        expect(march.spendingComparison, contains('10.50 less'));
        expect(book.spending[food], BigInt.from(1250));
        expect(book.format(BigInt.from(123456789)), '₹12,34,567.89');
        await ledger.preferences(Currency.inr, 'en-US', 'America/New_York');
        expect((await read()).expense, BigInt.from(1450));
        await ledger.preferences(Currency.usd, 'en-US', 'UTC');
        expect((await read()).total, BigInt.zero);
        expect(await ledger.history(const HistoryQuery()).first, isEmpty);
      },
    );
    test(
      'edit, stale writes, delete, undo, archived categories and filters',
      () async {
        await ledger.save(entry(EntryKind.expense, 123));
        final before =
            (await ledger.history(const HistoryQuery()).first).single;
        await ledger.save(entry(EntryKind.expense, 234, edit: before));
        await expectLater(ledger.save(before), throwsFormatException);
        await ledger.category(
          Category(
            id: food,
            name: 'Lunch out',
            kind: CategoryKind.expense,
            archived: true,
          ),
        );
        await expectLater(
          ledger.save(entry(EntryKind.expense, 30)),
          throwsFormatException,
        );
        for (final search in ['Lunch out', 'meet UP', 'Lunch']) {
          final row =
              (await ledger
                      .history(
                        HistoryQuery(
                          search: search,
                          account: bank,
                          category: food,
                          kind: EntryKind.expense,
                          start: book.start,
                          end: book.end,
                          tag: 'WORK',
                          min: 234,
                          max: 234,
                        ),
                      )
                      .first)
                  .single;
          expect(row.tags, ['work']);
          expect(row.version, 2);
        }
        await ledger.deleted(before.id, 2, true);
        expect((await read()).expense, BigInt.zero);
        await ledger.deleted(before.id, 3, false);
        expect((await read()).expense, BigInt.from(234));
        await ledger.hide(true);
        expect((await read()).format(BigInt.one), '••••');
      },
    );
    test('archiving keeps balances and blocks new transactions', () async {
      await ledger.account(
        Account(
          id: bank,
          name: 'Checking',
          type: AccountType.bank,
          openingBalance: const Money(10000, Currency.inr),
          archived: true,
        ),
      );
      await expectLater(
        ledger.save(entry(EntryKind.transfer, 500)),
        throwsFormatException,
      );
      expect((await read()).total, BigInt.from(8000));
      await ledger.category(
        const Category(id: '', name: 'Coffee', kind: CategoryKind.expense),
      );
      final ids = (await read()).categories
          .map((c) => c.id)
          .toList()
          .reversed
          .toList();
      await ledger.reorder(ids);
      expect((await read()).categories.first.name, 'Coffee');
    });
    test(
      'summary stays exact when a group exceeds SQLite integer range',
      () async {
        const max = 9223372036854775807;
        for (var i = 0; i < 3; i++) {
          await ledger.save(entry(EntryKind.expense, max));
        }
        final result = await read();
        expect(result.expense, BigInt.from(max) * BigInt.from(3));
        expect(result.total, BigInt.from(8000) - result.expense);
        expect(result.spending[food], result.expense);
      },
    );
    test('10,000 entries preserve exact totals and bounded history', () async {
      final user = (await db.select(db.profiles).getSingle()).id;
      await db.customStatement(
        """WITH RECURSIVE n(x) AS (SELECT 1 UNION ALL SELECT x+1 FROM n WHERE x<10000)
INSERT INTO transactions(id,user_id,account_id,category_id,transaction_type,amount_minor,currency,transaction_date,created_at,updated_at)
SELECT 'row'||x,?,?,?,'expense',x,'INR',?+x,0,0 FROM n""",
        [user, bank, food, book.start.millisecondsSinceEpoch],
      );
      final clock = Stopwatch()..start();
      final summary = await read();
      final summaryTime = clock.elapsedMilliseconds;
      clock.reset();
      final snapshot = await ledger
          .watch(DateTime(2024, 2), includePostings: true)
          .first;
      final detailTime = clock.elapsedMilliseconds;
      expect(summary.postings, isEmpty);
      expect(summary.balances, snapshot.balances);
      expect(summary.spending, snapshot.spending);
      expect(summary.recentAccount, snapshot.recentAccount);
      expect(summary.recentCategories, snapshot.recentCategories);
      expect(summary.previousExpense, snapshot.previousExpense);
      expect(snapshot.expense, BigInt.from(50005000));
      final report = Report.build(
        snapshot,
        Window.resolve(Period.last, DateTime.utc(2024, 3)),
        Interval.daily,
      );
      expect(report.expenses, snapshot.expense);
      expect(report.buckets.last.closing, snapshot.total);
      expect(report.current, snapshot.spending);
      expect(report.buckets.first.expenses, snapshot.expense);
      clock.reset();
      final rows = await ledger
          .history(const HistoryQuery(limit: 40, order: Ordering.largest))
          .first;
      // ignore: avoid_print
      print(
        '10k rows (ms) summary=$summaryTime postings=$detailTime history=${clock.elapsedMilliseconds}',
      );
      expect(rows, hasLength(40));
      expect(rows.first.amount.minor, 10000);
    });
  });
}
