import 'package:drift/drift.dart';
import 'package:timezone/timezone.dart' as tz;
import 'package:uuid/uuid.dart';
import '../../../core/database/database.dart' as sql;
import '../domain/book.dart';

class LocalLedger implements Ledger {
  LocalLedger(this.db);
  final sql.AppDatabase db;
  int get now => DateTime.now().millisecondsSinceEpoch;
  Future<String> get owner async =>
      (await db.select(db.preferences).getSingle()).profileId;
  static const uuid = Uuid();

  @override
  Stream<Book> watch(DateTime? month, {bool includePostings = false}) => db
      .customSelect(
        'SELECT p.*,h.hidden FROM profiles p JOIN preferences s ON p.id=s.profile_id JOIN privacy h ON p.id=h.profile_id',
        readsFrom: {
          db.profiles,
          db.preferences,
          db.privacy,
          db.categories,
          db.transactions,
          db.accounts,
        },
      )
      .watchSingle()
      .asyncMap(
        (row) => db.transaction(() async {
          final id = row.read<String>('id');
          final currency = Currency.values.byName(
            row.read<String>('default_currency').toLowerCase(),
          );
          final zone = tz.getLocation(row.read('timezone'));
          final accounts =
              await (db.select(db.accounts)
                    ..where(
                      (a) =>
                          a.userId.equals(id) &
                          a.currency.equals(currency.code),
                    )
                    ..orderBy([(a) => OrderingTerm.asc(a.createdAt)]))
                  .get();
          final categories =
              await (db.select(db.categories)
                    ..where((a) => a.userId.equals(id))
                    ..orderBy([(a) => OrderingTerm.asc(a.sortOrder)]))
                  .get();
          final b = Book(
            [
              for (final a in accounts)
                Account(
                  id: a.id,
                  name: a.name,
                  type: AccountType.values.byName(a.accountType),
                  icon: a.icon,
                  openingBalance: Money(a.openingBalanceMinor, currency),
                  archived: a.isArchived,
                ),
            ],
            [
              for (final c in categories)
                Category(
                  id: c.id,
                  name: c.name,
                  kind: CategoryKind.values.byName(c.transactionType),
                  icon: c.icon,
                  color: c.color,
                  archived: c.isArchived,
                ),
            ],
            currency,
            row.read('locale'),
            zone,
            row.read('hidden'),
            month ?? tz.TZDateTime.now(zone),
          );
          for (final a in b.accounts) {
            b.balances[a.id] = BigInt.from(a.openingBalance.minor);
          }
          final previous = b
              .date(b.month.year, b.month.month - 1, 1)
              .millisecondsSinceEpoch;
          final from = b.start.millisecondsSinceEpoch,
              to = b.end.millisecondsSinceEpoch;
          final scope = [
            Variable.withString(id),
            Variable.withString(currency.code),
          ];
          if (!includePostings) {
            // Aggregate on the SQLite worker. Split positive 63-bit amounts into
            // two limbs so a small group of large values cannot overflow SUM.
            // The first posting in each group preserves recent-entry ordering.
            final totals = await db
                .customSelect(
                  '''WITH ranked AS (
                SELECT account_id, destination_account_id, category_id, transaction_type,
                  amount_minor, row_number() OVER (ORDER BY created_at DESC, rowid DESC) AS recency,
                  CASE WHEN transaction_date >= ? AND transaction_date < ? THEN 1
                       WHEN transaction_date >= ? AND transaction_date < ? THEN 2
                       ELSE 0 END AS period
                FROM transactions WHERE user_id=? AND currency=? AND deleted_at IS NULL
              )
              SELECT account_id, destination_account_id, category_id, transaction_type, period,
                SUM(amount_minor >> 32) AS upper_bits, SUM(amount_minor & 4294967295) AS lower_bits
              FROM ranked
              GROUP BY account_id, destination_account_id, category_id, transaction_type, period
              ORDER BY MIN(recency)''',
                  variables: [
                    Variable.withInt(from),
                    Variable.withInt(to),
                    Variable.withInt(previous),
                    Variable.withInt(from),
                    ...scope,
                  ],
                )
                .get();
            for (final row in totals) {
              final kind = EntryKind.values.byName(
                row.read('transaction_type'),
              );
              final source = row.read<String>('account_id');
              final category = row.readNullable<String>('category_id');
              final amount =
                  (BigInt.from(row.read<int>('upper_bits')) << 32) +
                  BigInt.from(row.read<int>('lower_bits'));
              final period = row.read<int>('period');
              b.recentAccount ??= source;
              if (category != null) b.recentCategories[kind] ??= category;
              if (period == 2 && kind == EntryKind.expense) {
                b.previousExpense += amount;
              }
              b.applyTotal(
                source,
                row.readNullable('destination_account_id'),
                category,
                kind,
                amount,
                period == 1,
              );
            }
            return b;
          }
          final rows = await db
              .customSelect(
                'SELECT account_id,destination_account_id,category_id,transaction_type,amount_minor,transaction_date FROM transactions WHERE user_id=? AND currency=? AND deleted_at IS NULL ORDER BY created_at DESC,rowid DESC',
                variables: scope,
              )
              .get();
          for (final r in rows) {
            final t = r.read<int>('transaction_date');
            final kind = EntryKind.values.byName(r.read('transaction_type'));
            final source = r.read<String>('account_id');
            final category = r.readNullable<String>('category_id');
            if (t >= previous && t < from && kind == EntryKind.expense) {
              b.previousExpense += BigInt.from(r.read<int>('amount_minor'));
            }
            b.postings.add((
              timestamp: t,
              kind: kind,
              minor: r.read<int>('amount_minor'),
              source: source,
              destination: r.readNullable<String>('destination_account_id'),
              category: category,
            ));
            b.recentAccount ??= source;
            if (category != null) b.recentCategories[kind] ??= category;
            b.apply(
              source,
              r.readNullable('destination_account_id'),
              category,
              kind,
              r.read('amount_minor'),
              t >= from && t < to,
            );
          }
          return b;
        }),
      );

  @override
  Stream<List<LedgerEntry>> history(HistoryQuery q) {
    final conditions = [
      't.deleted_at IS NULL',
      't.user_id=p.id',
      't.currency=p.default_currency',
    ];
    final args = <Variable>[];
    void filter(String sql, Object? value) {
      if (value == null) return;
      conditions.add(sql);
      args.add(
        value is int
            ? Variable.withInt(value)
            : Variable.withString(value as String),
      );
    }

    filter('t.transaction_type=?', q.kind?.name);
    if (q.category == '') {
      conditions.add('t.category_id IS NULL');
    } else {
      filter('t.category_id=?', q.category);
    }
    filter('t.transaction_date>=?', q.start?.millisecondsSinceEpoch);
    filter('t.transaction_date<?', q.end?.millisecondsSinceEpoch);
    filter('t.amount_minor>=?', q.min);
    filter('t.amount_minor<=?', q.max);
    if (q.account != null) {
      filter('(t.account_id=? OR t.destination_account_id=?)', q.account);
      args.add(Variable.withString(q.account!));
    }
    if (q.tag.trim().isNotEmpty) {
      filter(
        'EXISTS(SELECT 1 FROM entry_tags g WHERE g.transaction_id=t.id AND g.tag=?)',
        q.tag.trim(),
      );
    }
    if (q.search.trim().isNotEmpty) {
      filter(
        "instr(lower(coalesce(t.title,'')||' '||coalesce(t.notes,'')||' '||coalesce(c.name,'')),lower(?))>0",
        q.search.trim(),
      );
    }
    final sort = switch (q.order) {
      Ordering.newest => 't.transaction_date DESC',
      Ordering.oldest => 't.transaction_date ASC',
      Ordering.largest => 't.amount_minor DESC',
      Ordering.smallest => 't.amount_minor ASC',
    };
    args.add(Variable.withInt(q.limit));
    return db
        .customSelect(
          """
SELECT t.*, (SELECT group_concat(tag,',') FROM entry_tags g WHERE g.transaction_id=t.id) labels
FROM preferences s JOIN profiles p ON p.id=s.profile_id JOIN transactions t ON t.user_id=p.id
LEFT JOIN categories c ON c.id=t.category_id
WHERE ${conditions.join(' AND ')}
ORDER BY $sort,t.id LIMIT ?
""",
          variables: args,
          readsFrom: {
            db.transactions,
            db.entryTags,
            db.categories,
            db.profiles,
            db.preferences,
          },
        )
        .watch()
        .map(
          (rows) => rows.map((row) {
            final t = db.transactions.map(row.data);
            return LedgerEntry(
              id: t.id,
              accountId: t.accountId,
              amount: Money(
                t.amountMinor,
                Currency.values.byName(t.currency.toLowerCase()),
              ),
              kind: EntryKind.values.byName(t.transactionType),
              occurredAt: DateTime.fromMillisecondsSinceEpoch(
                t.transactionDate,
                isUtc: true,
              ),
              destinationId: t.destinationAccountId,
              categoryId: t.categoryId,
              title: t.title ?? '',
              notes: t.notes ?? '',
              method: t.paymentMethod ?? '',
              tags: row.readNullable<String>('labels')?.split(',') ?? [],
              version: t.version,
            );
          }).toList(),
        );
  }

  void check(bool valid, String message) {
    if (!valid) throw FormatException(message);
  }

  void nameCheck(String name) {
    check(
      name.trim().isNotEmpty && name.trim().length <= 50,
      'Enter a name up to 50 characters.',
    );
  }

  @override
  Future<void> account(Account value) => db.transaction(() async {
    nameCheck(value.name);
    final id = await owner;
    final code = value.openingBalance.currency.code;
    final rows = await (db.select(
      db.accounts,
    )..where((a) => a.userId.equals(id) & a.currency.equals(code))).get();
    check(
      !rows.any(
        (a) =>
            a.id != value.id &&
            a.name.toLowerCase() == value.name.trim().toLowerCase(),
      ),
      'That account name is already in use.',
    );
    final data = sql.AccountsCompanion(
      name: Value(value.name.trim()),
      openingBalanceMinor: Value(value.openingBalance.minor),
      accountType: Value(value.type.name),
      icon: Value(value.icon ?? value.type.name),
      isArchived: Value(value.archived),
      updatedAt: Value(now),
    );
    if (value.id.isEmpty) {
      await db
          .into(db.accounts)
          .insert(
            data.copyWith(
              id: Value(uuid.v4()),
              userId: Value(id),
              currency: Value(code),
              createdAt: Value(now),
              color: const Value(0xff4f46e5),
            ),
          );
    } else {
      check(rows.any((r) => r.id == value.id), 'Account unavailable.');
      await (db.update(
        db.accounts,
      )..where((a) => a.id.equals(value.id) & a.userId.equals(id))).write(data);
    }
  });

  @override
  Future<void> category(Category value) => db.transaction(() async {
    nameCheck(value.name);
    final id = await owner;
    final rows = await (db.select(
      db.categories,
    )..where((a) => a.userId.equals(id))).get();
    check(
      !rows.any(
        (c) =>
            c.id != value.id &&
            c.transactionType == value.kind.name &&
            c.name.toLowerCase() == value.name.trim().toLowerCase(),
      ),
      'That category already exists.',
    );
    final data = sql.CategoriesCompanion(
      name: Value(value.name.trim()),
      icon: Value(value.icon),
      color: Value(value.color),
      isArchived: Value(value.archived),
      updatedAt: Value(now),
    );
    if (value.id.isEmpty) {
      await db
          .into(db.categories)
          .insert(
            data.copyWith(
              id: Value(uuid.v4()),
              userId: Value(id),
              transactionType: Value(value.kind.name),
              sortOrder: Value(rows.length),
              createdAt: Value(now),
            ),
          );
    } else {
      check(
        await (db.update(db.categories)..where(
                  (c) =>
                      c.id.equals(value.id) &
                      c.userId.equals(id) &
                      c.transactionType.equals(value.kind.name),
                ))
                .write(data) ==
            1,
        'Category unavailable.',
      );
    }
  });
  @override
  Future<void> reorder(List<String> ids) => db.transaction(() async {
    final id = await owner;
    for (var i = 0; i < ids.length; i++) {
      await (db.update(
        db.categories,
      )..where((c) => c.id.equals(ids[i]) & c.userId.equals(id))).write(
        sql.CategoriesCompanion(sortOrder: Value(i), updatedAt: Value(now)),
      );
    }
  });

  @override
  Future<void> save(LedgerEntry e) => db.transaction(() async {
    final user = await owner;
    final id = e.id.isEmpty ? uuid.v4() : e.id;
    final old =
        await (db.select(db.transactions)..where(
              (t) =>
                  t.id.equals(id) &
                  t.userId.equals(user) &
                  t.deletedAt.isNull(),
            ))
            .getSingleOrNull();
    check(
      e.id.isEmpty || old?.version == e.version,
      'Entry changed. Reopen it and try again.',
    );
    final accounts =
        await (db.select(db.accounts)..where(
              (a) =>
                  a.userId.equals(user) &
                  a.currency.equals(e.amount.currency.code),
            ))
            .get();
    bool valid(String? id, String? prior) =>
        accounts.any((a) => a.id == id && (!a.isArchived || id == prior));
    check(
      valid(e.accountId, old?.accountId) &&
          (e.destinationId == null ||
              valid(e.destinationId, old?.destinationAccountId)),
      'Choose active accounts in the same currency.',
    );
    if (e.kind != EntryKind.transfer) {
      final c =
          await (db.select(db.categories)..where(
                (c) => c.userId.equals(user) & c.id.equals(e.categoryId ?? ''),
              ))
              .getSingleOrNull();
      check(
        c != null &&
            c.transactionType == e.kind.name &&
            (!c.isArchived || old?.categoryId == c.id),
        'Choose an active category.',
      );
    }
    final data = sql.TransactionsCompanion(
      accountId: Value(e.accountId),
      destinationAccountId: Value(e.destinationId),
      categoryId: Value(e.categoryId),
      amountMinor: Value(e.amount.minor),
      transactionType: Value(e.kind.name),
      currency: Value(e.amount.currency.code),
      transactionDate: Value(e.occurredAt.millisecondsSinceEpoch),
      title: Value(e.title.trim()),
      notes: Value(e.notes.trim()),
      paymentMethod: Value(e.method.trim()),
      updatedAt: Value(now),
      version: Value((old?.version ?? 0) + 1),
    );
    if (old == null) {
      await db
          .into(db.transactions)
          .insert(
            data.copyWith(
              id: Value(id),
              userId: Value(user),
              createdAt: Value(now),
            ),
          );
    } else {
      await (db.update(
        db.transactions,
      )..where((t) => t.id.equals(id) & t.userId.equals(user))).write(data);
      await (db.delete(
        db.entryTags,
      )..where((t) => t.transactionId.equals(id))).go();
    }
    for (final tag in e.tags.map((t) => t.trim().toLowerCase()).toSet()) {
      await db
          .into(db.entryTags)
          .insert(
            sql.EntryTagsCompanion(transactionId: Value(id), tag: Value(tag)),
          );
    }
  });
  @override
  Future<void> deleted(String id, int version, bool deleted) async {
    final user = await owner;
    final changed =
        await (db.update(db.transactions)..where(
              (t) =>
                  t.userId.equals(user) &
                  t.id.equals(id) &
                  t.version.equals(version) &
                  (deleted ? t.deletedAt.isNull() : t.deletedAt.isNotNull()),
            ))
            .write(
              sql.TransactionsCompanion(
                deletedAt: Value(deleted ? now : null),
                version: Value(version + 1),
                updatedAt: Value(now),
              ),
            );
    check(changed == 1, 'Entry changed. Refresh and try again.');
  }

  @override
  Future<void> hide(bool value) async {
    final id = await owner;
    await db.customUpdate(
      'UPDATE privacy SET hidden=? WHERE profile_id=?',
      variables: [Variable.withBool(value), Variable.withString(id)],
      updates: {db.privacy},
    );
  }

  @override
  Future<void> preferences(
    Currency currency,
    String locale,
    String zone,
  ) async {
    check(
      ['en-IN', 'en-US', 'en-GB'].contains(locale) &&
          tz.timeZoneDatabase.locations.containsKey(zone),
      'Invalid region.',
    );
    final id = await owner;
    await (db.update(db.profiles)..where((p) => p.id.equals(id))).write(
      sql.ProfilesCompanion(
        defaultCurrency: Value(currency.code),
        locale: Value(locale),
        timezone: Value(zone),
        updatedAt: Value(now),
      ),
    );
  }
}
