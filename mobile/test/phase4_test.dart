import 'dart:convert';
import 'package:spendwise/features/planning/domain/review.dart';
import 'package:spendwise/features/security/backup.dart';
import 'dart:io';
import 'dart:typed_data';
import 'package:drift/native.dart';
import 'package:excel/excel.dart' show Excel;
import 'package:flutter/foundation.dart' show compute;
import 'package:flutter_test/flutter_test.dart';
import 'package:timezone/data/latest.dart' as tz;
import 'package:spendwise/core/database/database.dart' as sql;
import 'package:spendwise/features/ledger/domain/book.dart';
import 'package:spendwise/features/ledger/data/local_ledger.dart';
import 'package:spendwise/features/planning/domain/plans.dart';
import 'package:spendwise/features/planning/data/local_plans.dart';
import 'package:spendwise/features/analytics/domain/report.dart';
import 'package:spendwise/features/reports/domain/export_data.dart';
import 'package:spendwise/features/reports/domain/import_data.dart';
import 'package:spendwise/features/reports/data/export_files.dart';
import 'package:spendwise/features/reports/data/import_store.dart';

void main() {
  setUpAll(tz.initializeTimeZones);
  late sql.AppDatabase db;
  late LocalPlans plans;
  late LocalLedger ledger;
  late Book b;
  late String account, category;
  Future<Book> read() => ledger.watch(DateTime(2024, 2)).first;
  setUp(() async {
    db = sql.AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    plans = LocalPlans(db);
    ledger = LocalLedger(db);
    await ledger.account(
      const Account(
        id: '',
        name: 'Cash',
        type: AccountType.cash,
        openingBalance: Money(0, Currency.inr),
      ),
    );
    b = await read();
    account = b.accounts.single.id;
    category = b.categories.firstWhere((c) => c.name == 'Groceries').id;
  });
  LedgerEntry expense(int n) => LedgerEntry(
    id: '',
    accountId: account,
    categoryId: category,
    amount: Money(n, Currency.inr),
    kind: EntryKind.expense,
    occurredAt: b.date(2024, 2, 20),
    title: '=2+3',
    notes: 'Text, "quoted"\nand more',
    tags: ['food'],
  );

  test(
    'allowance floors remaining minor units and forecast respects leap years',
    () {
      final pace = SpendingPace(
        DateTime.utc(2024, 2, 27),
        PlanBudget('a', null, 1000, BigInt.from(270), {}),
        BigInt.from(270),
      );
      expect(pace.days, 3);
      expect(pace.allowance, BigInt.from(243));
      expect(pace.forecast, BigInt.from(290));
      final over = SpendingPace(
        DateTime.utc(2024, 2, 29),
        PlanBudget('a', null, 100, BigInt.from(110), {}),
        BigInt.from(110),
      );
      expect(over.days, 1);
      expect(over.allowance, BigInt.zero);
    },
  );
  test('insights count completed days and use recorded expenses', () async {
    await ledger.save(expense(250));
    final day = DateTime.utc(2024, 2, 22);
    final report = Report.build(
      await ledger.watch(DateTime(2024, 2), includePostings: true).first,
      Window.resolve(Period.month, day),
      Interval.daily,
    );
    expect(report.completedNoSpendDays(day), 20);
    expect(report.biggestRise, category);
    expect(report.difference(category), BigInt.from(250));
  });
  test(
    'subscriptions respect anchors, inclusive ends, pauses and overdue dates',
    () {
      final start = DateTime.utc(2020, 1, 31);
      Rule rule(
        Frequency f, {
        DateTime? end,
        bool active = true,
        bool subscription = true,
      }) => Rule(
        id: '',
        account: account,
        category: category,
        kind: EntryKind.expense,
        amount: 100,
        frequency: f,
        start: start,
        due: start,
        end: end,
        active: active,
        subscription: subscription,
        leadDays: 3,
      );
      final feb = DateTime.utc(2024, 2), march = DateTime.utc(2024, 3);
      expect(rule(Frequency.monthly).reminderDay, DateTime.utc(2020, 1, 28));
      expect(
        subscriptionCost(
          [
            rule(Frequency.monthly),
            rule(Frequency.daily, active: false),
            rule(Frequency.weekly, subscription: false),
            rule(Frequency.daily, end: DateTime.utc(2024, 2, 2)),
          ],
          feb,
          march,
        ),
        BigInt.from(300),
      );
      expect(
        subscriptionCost(
          [rule(Frequency.monthly)],
          march,
          DateTime.utc(2024, 3, 31),
        ),
        BigInt.zero,
      );
      expect(
        subscriptionCost([rule(Frequency.weekly)], feb, march),
        BigInt.from(400),
      );
      expect(
        subscriptionCost(
          [rule(Frequency.quarterly), rule(Frequency.yearly)],
          feb,
          DateTime.utc(2025, 2),
        ),
        BigInt.from(500),
      );
    },
  );
  test('only use due-day fallback for late configuration', () {
    final due = DateTime.utc(2026, 3, 1);
    Rule rule(int hour) => Rule(
      id: '',
      account: account,
      category: category,
      kind: EntryKind.expense,
      amount: 100,
      frequency: Frequency.monthly,
      start: due,
      due: due,
      leadDays: 1,
      updatedAt: b.date(2026, 2, 28, hour).millisecondsSinceEpoch,
    );
    expect(rule(8).reminderDate(b), DateTime.utc(2026, 2, 28));
    expect(rule(10).reminderDate(b), due);
  });
  test('goal progress, rule metadata and private backup round trip', () async {
    final deadline = DateTime.utc(2028, 2, 29);
    await expectLater(
      plans.saveGoal(b, const SavingsGoal('', ' ', 1, 0, null)),
      throwsFormatException,
    );
    await expectLater(
      plans.saveGoal(b, const SavingsGoal('', 'Test', 0, 0, null)),
      throwsFormatException,
    );
    await expectLater(
      plans.saveGoal(b, const SavingsGoal('', 'Test', 1, -1, null)),
      throwsFormatException,
    );
    await plans.saveGoal(b, SavingsGoal('', 'Trip', 300, 100, deadline));
    final g = (await plans.goals(b)).single;
    expect(g.percent, 33);
    expect(g.deadline, deadline);
    await plans.saveGoal(b, SavingsGoal(g.id, 'Trip', 300, 301, deadline));
    expect((await plans.goals(b)).single.percent, 100);
    expect((await read()).total, b.total);
    await plans.saveRule(
      b,
      Rule(
        id: '',
        account: account,
        category: category,
        kind: EntryKind.expense,
        amount: 500,
        frequency: Frequency.monthly,
        start: deadline,
        due: deadline,
        label: 'Gym',
        subscription: true,
        reminder: true,
        leadDays: 7,
      ),
    );
    final backup = await seal(await snapshot(db));
    final copy = sql.AppDatabase(NativeDatabase.memory());
    addTearDown(copy.close);
    await restore(copy, await unseal((backup.bytes, backup.key)));
    final copied = LocalPlans(copy);
    expect((await copied.goals(b)).single.saved, 301);
    final r = (await copied.rules(b).first).single;
    expect(r.subscription, isTrue);
    expect(r.label, 'Gym');
    expect(r.leadDays, 7);
    await copied.pause(r, true);
    expect((await copied.rules(b).first).single.bill, isFalse);
    await db.customStatement('DELETE FROM rule_details');
    final old = (await plans.rules(b).first).single;
    expect(old.subscription, isFalse);
    expect(old.leadDays, 0);
    expect(old.due, deadline);
    await plans.removeGoal(b, g.id);
    expect(await plans.goals(b), isEmpty);
  });
  test('budget boundaries, re-entry and notification retry', () async {
    await plans.budget(b, null, 10000, {80, 100});
    await plans.budget(b, category, 8000, {90});
    await expectLater(
      plans.budget(b, category, 1000, {}),
      throwsFormatException,
    );
    Future<PlanBudget> overall() async =>
        (await plans.budgets(await read()).first).firstWhere(
          (v) => v.category == null,
        );
    await ledger.save(expense(7999));
    expect((await overall()).status, BudgetStatus.normal);
    await ledger.save(expense(1));
    final warning = await overall();
    expect(warning.status, BudgetStatus.warning);
    expect(warning.remaining, BigInt.from(2000));
    final sent = <int>[];
    await expectLater(
      plans.notify(warning, (n) async => throw StateError('offline')),
      throwsStateError,
    );
    await plans.notify(warning, (n) async => sent.add(n));
    await plans.notify(warning, (n) async => sent.add(n));
    await ledger.save(expense(2000));
    final full = await overall();
    expect(full.status, BudgetStatus.exceeded);
    await plans.notify(full, (n) async => sent.add(n));
    expect(sent, [80, 100]);
    expect(parseThresholds('50,50, 75'), {50, 75});
    expect(() => parseThresholds('101'), throwsFormatException);
  });
  test('month ends, leap day, quarterly, daily and weekly intervals', () {
    final jan = DateTime.utc(2024, 1, 31);
    final feb = advance(jan, 31, Frequency.monthly);
    expect(feb, DateTime.utc(2024, 2, 29));
    expect(advance(feb, 31, Frequency.monthly), DateTime.utc(2024, 3, 31));
    expect(advance(feb, 29, Frequency.yearly), DateTime.utc(2025, 2, 28));
    expect(advance(jan, 31, Frequency.quarterly), DateTime.utc(2024, 4, 30));
    expect(advance(jan, 31, Frequency.daily), DateTime.utc(2024, 2, 1));
    expect(advance(jan, 31, Frequency.weekly), DateTime.utc(2024, 2, 7));
  });
  test(
    'confirming a rule once advances atomically and honors pause/end',
    () async {
      final due = DateTime.utc(2024, 2, 1);
      await plans.saveRule(
        b,
        Rule(
          id: '',
          account: account,
          category: category,
          kind: EntryKind.expense,
          amount: 1200,
          frequency: Frequency.monthly,
          start: due,
          due: due,
          end: due,
        ),
      );
      final rule = (await plans.rules(b).first).single;
      expect((await read()).expense, BigInt.zero);
      await plans.pause(rule, true);
      await expectLater(plans.confirm(b, rule), throwsFormatException);
      await plans.pause(rule, false);
      await plans.confirm(b, rule);
      await expectLater(plans.confirm(b, rule), throwsFormatException);
      final finished = (await plans.rules(b).first).single;
      expect(finished.finished, isTrue);
      await expectLater(plans.confirm(b, finished), throwsFormatException);
      expect((await read()).expense, BigInt.from(1200));
      expect(
        (await db.select(db.transactions).getSingle()).recurringRuleId,
        rule.id,
      );
    },
  );
  test('CSV export round trips metadata and neutralizes formulas', () async {
    final entry = expense(12345);
    final data = ExportData(b, [
      entry,
    ], Window.resolve(Period.last, DateTime.utc(2024, 3)));
    final bytes = await compute(renderFile, (
      data: data,
      format: Format.csv,
      font: null,
    ));
    final csv = CsvSource.parse(bytes);
    expect(csv.rows.single[7], "'=2+3");
    final preview = ImportPreview.build((
      book: b,
      source: csv,
      mapping: csv.autoMap(),
      existing: <LedgerEntry>[],
    ));
    expect(preview.errors, isEmpty);
    expect(preview.entries.single.notes, entry.notes);
    expect(preview.entries.single.title, entry.title);
    expect(preview.entries.single.amount.minor, 12345);
    final store = ImportStore(db, ledger);
    await store.commit(preview);
    await expectLater(store.commit(preview), throwsFormatException);
    expect((await store.existing()).single.tags, ['food']);
  });
  test('CSV mapping reports errors and skips duplicate rows', () {
    final csv = CsvSource.parse(
      Uint8List.fromList(
        utf8.encode(
          'When,Cost,Account,Category,Type\n2024-02-29,4.30,Cash,Groceries,expense\n2024-02-29,4.30,Cash,Groceries,expense\n2024-02-30,1,Cash,Groceries,expense\n2024-02-29,1.234,Cash,Groceries,expense',
        ),
      ),
    );
    final mapping = csv.autoMap()
      ..['Date'] = 0
      ..['Amount'] = 1;
    final batch = ImportPreview.build((
      book: b,
      source: csv,
      mapping: mapping,
      existing: <LedgerEntry>[],
    ));
    expect(batch.entries.single.amount.minor, 430);
    expect(batch.errors, hasLength(2));
    expect(batch.duplicates, 1);
  });
  test('real XLSX and PDF output reconcile with exact report', () async {
    final data = ExportData(b, [
      expense(12345),
    ], Window.resolve(Period.last, DateTime.utc(2024, 3)));
    final bytes = await compute(renderFile, (
      data: data,
      format: Format.xlsx,
      font: null,
    ));
    final sheets = Excel.decodeBytes(bytes).tables;
    expect(
      sheets.keys,
      containsAll([
        'Transactions',
        'Income summary',
        'Expense summary',
        'Category breakdown',
        'Monthly summary',
      ]),
    );
    expect(sheets.length, 5);
    expect(sheets['Expense summary']!.rows.last[1]!.value.toString(), '123.45');
    expect(sheets['Transactions']!.rows.last[7]!.value.toString(), "'=2+3");
    final font = ByteData.sublistView(
      await File('assets/roboto-regular.ttf').readAsBytes(),
    );
    final pdf = await compute(renderFile, (
      data: data,
      format: Format.pdf,
      font: font,
    ));
    expect(ascii.decode(pdf.take(5).toList()), '%PDF-');
    expect(data.report.expenses, BigInt.from(12345));
  });
}
