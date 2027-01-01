import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';
import '../../../core/database/database.dart' as sql;
import '../../ledger/domain/book.dart';
import '../domain/plans.dart';

class LocalPlans implements Plans {
  LocalPlans(this.db);
  final sql.AppDatabase db;
  Future<String> get owner async =>
      (await db.select(db.preferences).getSingle()).profileId;
  int get now => DateTime.now().millisecondsSinceEpoch;
  static const uuid = Uuid();

  @override
  Stream<List<PlanBudget>> budgets(Book b) async* {
    final user = await owner;
    final q = db.select(db.budgets)
      ..where(
        (t) =>
            t.userId.equals(user) &
            t.currency.equals(b.currency.code) &
            t.periodStart.equals(isoDay(b.start)),
      );
    yield* q.watch().map(
      (rows) => [
        for (final r in rows)
          PlanBudget(
            r.id,
            r.categoryId,
            r.amountMinor,
            r.categoryId == null
                ? b.expense
                : b.spending[r.categoryId] ?? BigInt.zero,
            parseThresholds(r.thresholds),
          ),
      ],
    );
  }

  @override
  Future<void> budget(
    Book b,
    String? category,
    int amount,
    Set<int> thresholds, {
    String? id,
  }) => db.transaction(() async {
    if (amount <= 0) throw const FormatException('Enter a positive budget.');
    final user = await owner;
    final start = isoDay(b.start);
    final alerts = thresholds.join(',');
    parseThresholds(alerts);
    final existing =
        await (db.select(db.budgets)..where(
              (t) =>
                  t.userId.equals(user) &
                  t.currency.equals(b.currency.code) &
                  t.periodStart.equals(start) &
                  (category == null
                      ? t.categoryId.isNull()
                      : t.categoryId.equals(category)),
            ))
            .getSingleOrNull();
    if (existing?.id != id) {
      throw const FormatException(
        'A budget already exists. Edit it from the list.',
      );
    }
    if (category != null && id == null) {
      final c =
          await (db.select(db.categories)..where(
                (c) =>
                    c.id.equals(category) &
                    c.userId.equals(user) &
                    c.transactionType.equals('expense') &
                    c.isArchived.equals(false),
              ))
              .getSingleOrNull();
      if (c == null) {
        throw const FormatException('Select an active expense category.');
      }
    }
    if (existing == null) {
      await db
          .into(db.budgets)
          .insert(
            sql.BudgetsCompanion(
              id: Value(uuid.v4()),
              userId: Value(user),
              currency: Value(b.currency.code),
              categoryId: Value(category),
              amountMinor: Value(amount),
              thresholds: Value(alerts),
              periodStart: Value(start),
              periodEnd: Value(isoDay(b.end)),
              createdAt: Value(now),
              updatedAt: Value(now),
            ),
          );
    } else {
      await (db.update(
        db.budgets,
      )..where((t) => t.id.equals(existing.id))).write(
        sql.BudgetsCompanion(
          amountMinor: Value(amount),
          thresholds: Value(alerts),
          updatedAt: Value(now),
        ),
      );
    }
  });
  @override
  Future<void> notify(
    PlanBudget budget,
    Future<void> Function(int) send,
  ) async {
    for (final n in budget.reached) {
      final claimed = await db.customUpdate(
        'INSERT OR IGNORE INTO budget_receipts(budget_id,threshold,sent_at) VALUES(?,?,?)',
        variables: [
          Variable.withString(budget.id),
          Variable.withInt(n),
          Variable.withInt(now),
        ],
      );
      if (claimed == 0) continue;
      try {
        await send(n);
      } catch (_) {
        await (db.delete(db.budgetReceipts)..where(
              (r) => r.budgetId.equals(budget.id) & r.threshold.equals(n),
            ))
            .go();
        rethrow;
      }
    }
  }

  @override
  Future<List<SavingsGoal>> goals(Book b) async {
    final rows = await db
        .customSelect(
          'SELECT * FROM savings_goals WHERE user_id=? AND currency=? ORDER BY saved>=target, deadline IS NULL, deadline, name COLLATE NOCASE',
          variables: [
            Variable.withString(await owner),
            Variable.withString(b.currency.code),
          ],
        )
        .get();
    return rows.map((r) {
      final d = r.readNullable<String>('deadline');
      return SavingsGoal(
        r.read<String>('id'),
        r.read<String>('name'),
        r.read<int>('target'),
        r.read<int>('saved'),
        d == null ? null : calendar(d),
      );
    }).toList();
  }

  @override
  Future<void> saveGoal(Book b, SavingsGoal g) async {
    final name = g.name.trim();
    if (name.isEmpty || name.length > 50 || g.target <= 0 || g.saved < 0) {
      throw const FormatException(
        'Enter a name, a positive target and a non-negative saved amount.',
      );
    }
    final values = [
      name,
      g.target,
      g.saved,
      g.deadline == null ? null : isoDay(g.deadline!),
      g.id.isEmpty ? uuid.v4() : g.id,
      await owner,
      b.currency.code,
    ];
    if (g.id.isEmpty) {
      await db.customStatement(
        'INSERT INTO savings_goals(name,target,saved,deadline,id,user_id,currency) VALUES(?,?,?,?,?,?,?)',
        values,
      );
    } else {
      await db.transaction(() async {
        await db.customStatement(
          'UPDATE savings_goals SET name=?,target=?,saved=?,deadline=? WHERE id=? AND user_id=? AND currency=?',
          values,
        );
        if ((await db.customSelect('SELECT changes() AS n').getSingle())
                .read<int>('n') !=
            1) {
          throw const FormatException('Goal unavailable.');
        }
      });
    }
  }

  @override
  Future<void> removeGoal(Book b, String id) async {
    await db.customStatement(
      'DELETE FROM savings_goals WHERE id=? AND user_id=? AND currency=?',
      [id, await owner, b.currency.code],
    );
  }

  Rule _map(sql.RecurringRule r, [QueryRow? details]) => Rule(
    label: details?.readNullable<String>('label') ?? '',
    subscription: details?.readNullable<int>('subscription') == 1,
    leadDays: details?.readNullable<int>('lead_days') ?? 0,
    id: r.id,
    updatedAt: r.updatedAt,
    account: r.accountId,
    category: r.categoryId,
    kind: EntryKind.values.byName(r.transactionType),
    amount: r.amountMinor,
    frequency: Frequency.values.byName(r.frequency),
    start: calendar(r.startDate),
    due: calendar(r.nextDueDate),
    end: r.endDate == null ? null : calendar(r.endDate!),
    active: r.isActive,
    reminder: r.reminder,
  );
  @override
  Stream<List<Rule>> rules(Book b) async* {
    final user = await owner;
    final q = db.customSelect(
      '''SELECT r.*,d.label,d.subscription,d.lead_days FROM recurring_rules r
 LEFT JOIN rule_details d ON d.rule_id=r.id WHERE r.user_id=? AND r.currency=? ORDER BY r.next_due_date''',
      variables: [
        Variable.withString(user),
        Variable.withString(b.currency.code),
      ],
      readsFrom: {db.recurringRules},
    );
    yield* q.watch().map(
      (rows) => [
        for (final row in rows) _map(db.recurringRules.map(row.data), row),
      ],
    );
  }

  Future<void> _validate(String user, Rule r, Currency currency) async {
    if (r.kind == EntryKind.transfer ||
        r.amount <= 0 ||
        r.due.isBefore(r.start) ||
        r.end?.isBefore(r.start) == true) {
      throw const FormatException('Check the amount, start and end dates.');
    }
    final account =
        await (db.select(db.accounts)..where(
              (a) =>
                  a.userId.equals(user) &
                  a.id.equals(r.account) &
                  a.currency.equals(currency.code) &
                  a.isArchived.equals(false),
            ))
            .getSingleOrNull();
    final category =
        await (db.select(db.categories)..where(
              (c) =>
                  c.userId.equals(user) &
                  c.id.equals(r.category) &
                  c.transactionType.equals(r.kind.name) &
                  c.isArchived.equals(false),
            ))
            .getSingleOrNull();
    if (account == null || category == null) {
      throw const FormatException(
        'Choose an active account and matching category.',
      );
    }
  }

  @override
  Future<void> saveRule(Book b, Rule value) => db.transaction(() async {
    final user = await owner;
    await _validate(user, value, b.currency);
    if (value.label.trim().length > 50 ||
        (value.subscription && value.kind != EntryKind.expense) ||
        !const [0, 1, 3, 7].contains(value.leadDays)) {
      throw const FormatException(
        'Check the name, subscription type and reminder.',
      );
    }
    final id = value.id.isEmpty ? uuid.v4() : value.id;
    final data = sql.RecurringRulesCompanion(
      accountId: Value(value.account),
      categoryId: Value(value.category),
      amountMinor: Value(value.amount),
      transactionType: Value(value.kind.name),
      frequency: Value(value.frequency.name),
      startDate: Value(isoDay(value.start)),
      nextDueDate: Value(isoDay(value.due)),
      endDate: Value(value.end == null ? null : isoDay(value.end!)),
      isActive: Value(value.active),
      reminder: Value(value.reminder),
      updatedAt: Value(now),
    );
    if (value.id.isEmpty) {
      await db
          .into(db.recurringRules)
          .insert(
            data.copyWith(
              id: Value(id),
              userId: Value(user),
              currency: Value(b.currency.code),
              createdAt: Value(now),
            ),
          );
    } else {
      final latest =
          await (db.select(db.transactions)
                ..where(
                  (t) =>
                      t.recurringRuleId.equals(value.id) &
                      t.userId.equals(user),
                )
                ..orderBy([(t) => OrderingTerm.desc(t.occurrenceDate)])
                ..limit(1))
              .getSingleOrNull();
      if (latest != null &&
          latest.occurrenceDate!.compareTo(isoDay(value.due)) >= 0) {
        throw const FormatException(
          'Select a date after the last recorded occurrence.',
        );
      }
      final changed =
          await (db.update(db.recurringRules)..where(
                (t) =>
                    t.id.equals(value.id) &
                    t.userId.equals(user) &
                    t.currency.equals(b.currency.code),
              ))
              .write(data);
      if (changed != 1) throw const FormatException('Rule unavailable.');
    }
    await db.customStatement(
      'INSERT OR REPLACE INTO rule_details(rule_id,label,subscription,lead_days) VALUES(?,?,?,?)',
      [id, value.label.trim(), value.subscription ? 1 : 0, value.leadDays],
    );
  });
  @override
  Future<void> pause(Rule rule, bool paused) async {
    final user = await owner;
    await (db.update(
      db.recurringRules,
    )..where((t) => t.id.equals(rule.id) & t.userId.equals(user))).write(
      sql.RecurringRulesCompanion(
        isActive: Value(!paused),
        updatedAt: Value(now),
      ),
    );
  }

  @override
  Future<void> confirm(Book b, Rule rule) => db.transaction(() async {
    final user = await owner;
    final row =
        await (db.select(db.recurringRules)..where(
              (t) =>
                  t.userId.equals(user) &
                  t.id.equals(rule.id) &
                  t.currency.equals(b.currency.code) &
                  t.isActive.equals(true),
            ))
            .getSingleOrNull();
    if (row == null || row.nextDueDate != isoDay(rule.due)) {
      throw const FormatException('This occurrence is no longer available.');
    }
    final r = _map(row);
    if (r.finished ||
        r.due.isAfter(today(b)) ||
        r.amount != rule.amount ||
        r.category != rule.category ||
        r.account != rule.account) {
      throw const FormatException('Check the rule and due date.');
    }
    await _validate(user, r, b.currency);
    final d = r.due;
    await db
        .into(db.transactions)
        .insert(
          sql.TransactionsCompanion(
            id: Value(uuid.v4()),
            userId: Value(user),
            accountId: Value(r.account),
            categoryId: Value(r.category),
            transactionType: Value(r.kind.name),
            amountMinor: Value(r.amount),
            currency: Value(b.currency.code),
            recurringRuleId: Value(r.id),
            occurrenceDate: Value(isoDay(d)),
            transactionDate: Value(
              b.date(d.year, d.month, d.day, 0).millisecondsSinceEpoch,
            ),
            createdAt: Value(now),
            updatedAt: Value(now),
          ),
        );
    await (db.update(db.recurringRules)..where((t) => t.id.equals(r.id))).write(
      sql.RecurringRulesCompanion(
        nextDueDate: Value(isoDay(r.next)),
        updatedAt: Value(now),
      ),
    );
  });
}
